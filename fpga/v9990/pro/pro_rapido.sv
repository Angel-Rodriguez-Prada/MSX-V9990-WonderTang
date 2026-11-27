//
// pro_rapido.sv -- V9990 Pro: las ordenes rapidas (docs/pro-rapidas.md en C:\msx-v9990\docs)
//
// Copyright (c) 2026 Angel Rodriguez Prada. Licencia MIT.
//
// El blitter del V9990 escribe un byte en cada turno de la memoria, aunque cada turno es de 32 bits
// (medido el 23-11-2026: un LMMV de 4 KB a 8 bpp, 82.375 ciclos, un turno por byte). Con las ordenes
// rapidas encendidas (E#13 bit 1), el LMMV y el LMMM de los casos sencillos no los hace el blitter: los
// hace este coprocesador, palabra a palabra (32 bits por turno), por su propia entrada a la memoria
// (EXT_MEM, la misma que la copia girada: T9990_PRO_MEM_MUX). Los casos sencillos (LISTO_MMV/LISTO_MMM):
//  - mapa de bits, LO = IMP (0Ch), sin TP, WM = FFFFh, DIX = DIY = 0, NX y NY distintos de 0 y el
//    rectangulo sin salirse de las 2048 columnas ni de las 4096 lineas;
//  - el LMMM, ademas: el origen y el destino en la misma posicion dentro de la palabra (SX y DX con los
//    mismos bits bajos), y sin solaparse de la forma en que el resultado dependeria del orden (en el
//    mismo banco, el destino mas abajo que el origen y pisando sus lineas, o en la misma linea y mas a la
//    derecha pisandolo).
// Lo demas lo hace el blitter, como siempre. El recorte de la Pro se respeta: se rellena o se copia solo
// la parte del rectangulo que queda dentro. Las palabras enteras se escriben sin leer; las de los bordes
// (a medias) se leen, se cambian los puntos de dentro y se escriben.
//

`default_nettype none

// (T9990_RAP_IF, lo que T9990_PRO le pasa a este modulo, esta en pro.sv)

module T9990_PRO_RAPIDO (
    input wire              RESET_n,
    input wire              CLK,
    input wire              HS,             // ordenes rapidas encendidas (E#13 bit 1, desbloqueada)
    T9990_RAP_IF.RAP        RAP,
    T9990_REGISTER_IF.VDP   REG,
    T9990_CMD_MEM_IF.VDP    MEM
);
    /***************************************************************
     * Se puede hacer deprisa? En dos pasos registrados: los registros
     * cambian cuando la CPU los escribe (cientos de ciclos entre dos
     * escrituras) y la cola espera unos ciclos antes de mirarlo.
     ***************************************************************/
    logic        a_base, a_bank;
    logic [11:0] a_dxe, a_sxe, a_sxn;       // DX + NX - 1, SX + NX - 1, SX + NX
    logic [12:0] a_dye, a_sye, a_syn;       // DY + NY - 1, SY + NY - 1, SY + NY
    logic [10:0] a_dx, a_sx;
    logic [11:0] a_dy, a_sy;
    logic        a_alin;
    always_ff @(posedge CLK) begin
        a_base <= HS && (REG.DSPM == T9990_REG::DSPM_BITMAP) && (REG.LO == 4'hC) && !REG.TP &&
                  (REG.WM == 16'hFFFF) && !REG.DIX && !REG.DIY && (REG.NX != 11'd0) && (REG.NY != 12'd0);
        a_bank <= (REG.PRO_BSRC == REG.PRO_BDST);
        a_dxe  <= {1'b0, REG.DX} + {1'b0, REG.NX} - 12'd1;
        a_sxe  <= {1'b0, REG.SX} + {1'b0, REG.NX} - 12'd1;
        a_sxn  <= {1'b0, REG.SX} + {1'b0, REG.NX};
        a_dye  <= {1'b0, REG.DY} + {1'b0, REG.NY} - 13'd1;
        a_sye  <= {1'b0, REG.SY} + {1'b0, REG.NY} - 13'd1;
        a_syn  <= {1'b0, REG.SY} + {1'b0, REG.NY};
        a_dx <= REG.DX; a_sx <= REG.SX; a_dy <= REG.DY; a_sy <= REG.SY;
        case(REG.CLRM)
            T9990_REG::CLRM_2BPP:  a_alin <= (REG.SX[3:0] == REG.DX[3:0]);
            T9990_REG::CLRM_4BPP:  a_alin <= (REG.SX[2:0] == REG.DX[2:0]);
            T9990_REG::CLRM_8BPP:  a_alin <= (REG.SX[1:0] == REG.DX[1:0]);
            default:               a_alin <= (REG.SX[0]   == REG.DX[0]);
        endcase
    end
    // el LMMM que depende del orden: en el mismo banco, el destino mas abajo pisando lineas del origen
    // que aun no se han leido, o en la misma linea y a la derecha pisandolo
    wire b_pisa = a_bank && (( ({1'b0, a_dy} > {1'b0, a_sy}) && ({1'b0, a_dy} < a_syn) ) ||
                             ( (a_dy == a_sy) && (a_dx > a_sx) && ({1'b0, a_dx} < a_sxn) ));
    always_ff @(posedge CLK) begin
        RAP.LISTO_MMV <= a_base && !a_dxe[11] && !a_dye[12];
        RAP.LISTO_MMM <= a_base && !a_dxe[11] && !a_dye[12] && !a_sxe[11] && !a_sye[12] && a_alin && !b_pisa;
    end

    /***************************************************************
     * La palabra
     ***************************************************************/
    typedef enum logic [3:0] {
        S_IDLE,
        S_I1,
        S_I2,
        S_I3,
        S_FILA,
        S_DIR,
        S_MASC,
        S_RS_ACK,
        S_RS_BUSY,
        S_RD,
        S_RD_ACK,
        S_RD_BUSY,
        S_WR,
        S_WR_ACK,
        S_WR_BUSY,
        S_SIG
    } state_t;
    state_t state;

    logic        mmm, para;
    logic [1:0]  clrm;
    logic [11:0] x1e;                       // DX + NX - 1 (al arrancar)
    logic [12:0] y1e;
    logic [10:0] x0, x1, x1w, xw, sxw;      // la primera y la ultima columna, la ultima palabra, la de ahora
    logic [11:0] y, y1, sy;
    logic [10:0] dsx;                       // SX - DX
    logic [11:0] dsy;                       // SY - DY
    logic        primera;
    logic [31:0] m, srcw, dstw;
    logic [18:0] sa, da;

    T9990_BLIT_ADDR u_sa (.CLK, .XIMM(REG.XIMM), .CLRM(clrm), .P1(1'b0), .X(sxw), .Y(sy), .ADDR(sa));
    T9990_BLIT_ADDR u_da (.CLK, .XIMM(REG.XIMM), .CLRM(clrm), .P1(1'b0), .X(xw),  .Y(y),  .ADDR(da));

    // puntos por palabra - 1
    wire [10:0] msk = (clrm == T9990_REG::CLRM_2BPP) ? 11'd15 :
                      (clrm == T9990_REG::CLRM_4BPP) ? 11'd7  :
                      (clrm == T9990_REG::CLRM_8BPP) ? 11'd3  : 11'd1;
    // el punto k de la palabra (orden de la VRAM, el punto 0 arriba): desplazamiento k * bpp bits
    function automatic [4:0] desp(input [1:0] c, input [10:0] px);
        case(c)
            T9990_REG::CLRM_2BPP:  desp = {px[3:0], 1'b0};
            T9990_REG::CLRM_4BPP:  desp = {px[2:0], 2'b00};
            T9990_REG::CLRM_8BPP:  desp = {px[1:0], 3'b000};
            default:               desp = {px[0],   4'b0000};
        endcase
    endfunction
    wire [5:0] bpp = (clrm == T9990_REG::CLRM_2BPP) ? 6'd2 :
                     (clrm == T9990_REG::CLRM_4BPP) ? 6'd4 :
                     (clrm == T9990_REG::CLRM_8BPP) ? 6'd8 : 6'd16;
    wire       ultima = (xw == x1w);
    wire [4:0] d_izq  = desp(clrm, x0);                     // la primera columna en su palabra
    wire [5:0] d_der  = {1'b0, desp(clrm, x1)} + bpp;       // hasta donde llega la ultima (1..32)
    wire [31:0] m_izq = primera ? (32'hFFFF_FFFF >> d_izq) : 32'hFFFF_FFFF;
    wire [31:0] m_der = (!ultima || d_der[5]) ? 32'hFFFF_FFFF : ~(32'hFFFF_FFFF >> d_der[4:0]);

    // el color, como el blitter (fc_fifo): a 16 bpp, R#48 (el byte bajo) en la direccion par. El blitter
    // empieza el dibujo de los 16 bits de FC en la columna DX (no en la direccion): el punto x lleva el
    // trozo (x - DX) de FC. Aqui la palabra va alineada a la direccion, asi que FC se gira DX puntos.
    logic [15:0] fcr;
    wire  [15:0] fc  = (clrm == T9990_REG::CLRM_16BPP) ? {REG.FC[7:0], REG.FC[15:8]} : REG.FC;
    logic [3:0]  fc_giro;                   // (DX mod puntos en 16 bits) * bpp, al arrancar
    wire  [31:0] fc2 = {fc, fc} >> fc_giro;
    wire  [31:0] dat = mmm ? srcw : {fcr, fcr};
    wire [31:0] w   = (dat & m) | (dstw & ~m);
    wire [31:0] dout_be = {MEM.DOUT[7:0], MEM.DOUT[15:8], MEM.DOUT[23:16], MEM.DOUT[31:24]};   // el byte de la direccion menor arriba

    assign RAP.BUSY = (state != S_IDLE);

    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            state <= S_IDLE;
            RAP.FIN <= 0;
            para <= 0;
            mmm <= 0;
            MEM.OE_n <= 1;
            MEM.WE_n <= 1;
            MEM.ADDR <= 0;
            MEM.BANK <= 0;
            MEM.DIN <= 0;
            MEM.DIN_SIZE <= RAM::DIN_SIZE_32;
            MEM.ADDR_MODE <= 0;
        end
        else begin
            RAP.FIN <= 0;
            if(RAP.STOP && state != S_IDLE) para <= 1;
            case(state)
                S_IDLE: begin
                    para <= 0;
                    if(RAP.START) begin
                        mmm  <= RAP.MMM;
                        clrm <= REG.CLRM;
                        x0   <= REG.DX;
                        y    <= REG.DY;
                        x1e  <= {1'b0, REG.DX} + {1'b0, REG.NX} - 12'd1;
                        y1e  <= {1'b0, REG.DY} + {1'b0, REG.NY} - 13'd1;
                        dsx  <= REG.SX - REG.DX;
                        dsy  <= REG.SY - REG.DY;
                        case(REG.CLRM)
                            T9990_REG::CLRM_2BPP:  fc_giro <= {REG.DX[2:0], 1'b0};
                            T9990_REG::CLRM_4BPP:  fc_giro <= {REG.DX[1:0], 2'b00};
                            T9990_REG::CLRM_8BPP:  fc_giro <= {REG.DX[0], 3'b000};
                            default:               fc_giro <= 4'd0;
                        endcase
                        state <= S_I1;
                    end
                end
                // el recorte: lo que queda dentro (CX1 y CY1 incluidos, como el blitter y la copia girada)
                S_I1: begin
                    fcr <= fc2[15:0];                       // {FC, FC} girado: cualquier media vale
                    x1 <= x1e[10:0];
                    y1 <= y1e[11:0];
                    if(REG.PRO_CLIP) begin
                        if(x0 < REG.PRO_CX0) x0 <= REG.PRO_CX0;
                        if(y  < REG.PRO_CY0) y  <= REG.PRO_CY0;
                        if(x1e[10:0] > REG.PRO_CX1) x1 <= REG.PRO_CX1;
                        if(y1e[11:0] > REG.PRO_CY1) y1 <= REG.PRO_CY1;
                    end
                    state <= S_I2;
                end
                S_I2: begin
                    x1w   <= x1 & ~msk;
                    state <= (x0 > x1 || y > y1) ? S_I3 : S_FILA;
                end
                S_I3: begin                                 // nada dentro del recorte: acaba sin hacer nada
                    RAP.FIN <= 1;
                    state <= S_IDLE;
                end
                // principio de una linea
                S_FILA: begin
                    xw  <= x0 & ~msk;
                    sxw <= (x0 & ~msk) + dsx;
                    sy  <= y + dsy;
                    primera <= 1;
                    state <= S_DIR;
                end
                // las direcciones (T9990_BLIT_ADDR registra) y la mascara de la palabra
                S_DIR: begin
                    m <= m_izq & m_der;
                    state <= S_MASC;
                end
                S_MASC: begin
                    MEM.ADDR_MODE <= REG.DSPM;
                    MEM.DIN_SIZE  <= RAM::DIN_SIZE_32;
                    if(mmm) begin
                        MEM.OE_n <= 0; MEM.ADDR <= sa; MEM.BANK <= REG.PRO_BSRC;
                        state <= S_RS_ACK;
                    end
                    else state <= (m == 32'hFFFF_FFFF) ? S_WR : S_RD;
                end
                S_RS_ACK: if(MEM.BUSY) begin MEM.OE_n <= 1; state <= S_RS_BUSY; end
                S_RS_BUSY: if(!MEM.BUSY) begin
                    srcw  <= dout_be;
                    state <= (m == 32'hFFFF_FFFF) ? S_WR : S_RD;
                end
                // la palabra del destino, si va a medias
                S_RD: begin
                    MEM.ADDR_MODE <= REG.DSPM;
                    MEM.DIN_SIZE  <= RAM::DIN_SIZE_32;
                    MEM.OE_n <= 0; MEM.ADDR <= da; MEM.BANK <= REG.PRO_BDST;
                    state <= S_RD_ACK;
                end
                S_RD_ACK: if(MEM.BUSY) begin MEM.OE_n <= 1; state <= S_RD_BUSY; end
                S_RD_BUSY: if(!MEM.BUSY) begin
                    dstw  <= dout_be;
                    state <= S_WR;
                end
                S_WR: begin
                    MEM.ADDR_MODE <= REG.DSPM;
                    MEM.DIN_SIZE  <= RAM::DIN_SIZE_32;
                    MEM.WE_n <= 0; MEM.ADDR <= da; MEM.BANK <= REG.PRO_BDST;
                    MEM.DIN  <= {w[7:0], w[15:8], w[23:16], w[31:24]};
                    state <= S_WR_ACK;
                end
                S_WR_ACK: if(MEM.BUSY) begin MEM.WE_n <= 1; state <= S_WR_BUSY; end
                S_WR_BUSY: if(!MEM.BUSY) state <= S_SIG;
                S_SIG: begin
                    if(para || RAP.STOP || (ultima && y == y1)) begin
                        RAP.FIN <= !(para || RAP.STOP);     // como el blitter: un STOP no da la interrupcion
                        state <= S_IDLE;
                    end
                    else if(ultima) begin
                        y <= y + 12'd1;
                        state <= S_FILA;
                    end
                    else begin
                        xw  <= xw + msk + 11'd1;
                        sxw <= sxw + msk + 11'd1;
                        primera <= 0;
                        state <= S_DIR;
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end
endmodule

/***************************************************************
 * La entrada a la memoria del coprocesador (EXT_MEM), para la copia
 * girada y las ordenes rapidas. Nunca trabajan a la vez (pro.sv no
 * arranca una mientras la otra trabaja): va la que esta en marcha.
 ***************************************************************/
module T9990_PRO_MEM_MUX (
    input wire              SEL_RAP,        // las ordenes rapidas trabajan
    T9990_CMD_MEM_IF.VDP    MEM,            // EXT_MEM
    T9990_CMD_MEM_IF.RAM    GIRO,
    T9990_CMD_MEM_IF.RAM    RAP
);
    assign MEM.OE_n      = SEL_RAP ? RAP.OE_n      : GIRO.OE_n;
    assign MEM.WE_n      = SEL_RAP ? RAP.WE_n      : GIRO.WE_n;
    assign MEM.ADDR      = SEL_RAP ? RAP.ADDR      : GIRO.ADDR;
    assign MEM.BANK      = SEL_RAP ? RAP.BANK      : GIRO.BANK;
    assign MEM.DIN       = SEL_RAP ? RAP.DIN       : GIRO.DIN;
    assign MEM.DIN_SIZE  = SEL_RAP ? RAP.DIN_SIZE  : GIRO.DIN_SIZE;
    assign MEM.ADDR_MODE = SEL_RAP ? RAP.ADDR_MODE : GIRO.ADDR_MODE;
    assign GIRO.DOUT = MEM.DOUT;
    assign RAP.DOUT  = MEM.DOUT;
    assign GIRO.BUSY = SEL_RAP ? 1'b0 : MEM.BUSY;
    assign RAP.BUSY  = SEL_RAP ? MEM.BUSY : 1'b0;
    assign GIRO.REQ  = MEM.REQ;
    assign RAP.REQ   = MEM.REQ;
endmodule

`default_nettype wire
