//
// pro_giro.sv -- V9990 Pro, fase 4: el coprocesador de la copia escalada y girada (docs/pro-fase4.md)
//
// Copyright (c) 2026 Angel Rodriguez Prada. Licencia MIT.
//
// Fuera del blitter del V9990: su propia maquina y su propia entrada a la memoria (EXT_MEM, la tercera
// del reparto de T9990_URB_RAM_VC, detras de la CPU y del blitter). Puede trabajar a la vez que el
// blitter; con la cola (pro.sv) van uno detras de otro.
//
// Recorre el rectangulo de destino (DX, DY, NX, NY: R#36-R#43) punto a punto, de izquierda a derecha y
// de arriba abajo. Para cada punto, (u, v) es el punto del origen en 1/256 de punto: empieza en
// (U0, V0), avanza (DUX, DVX) por punto y (DUY, DVY) por linea (desde el principio de la linea
// anterior). Si la parte entera cae dentro de 0..SNX-1 x 0..SNY-1 (y el destino dentro del recorte,
// si esta encendido), lee el punto (SX + u, SY + v) del banco de origen y lo escribe con la operacion
// logica (LO) y la transparencia (TP) en el banco de destino: leer la palabra del origen, leer la del
// destino, cambiar el punto, escribir. Solo sumas: los pasos los calcula el programa.
//

`default_nettype none

module T9990_PRO_GIRO (
    input wire              RESET_n,
    input wire              CLK,
    T9990_GIRO_IF.GIRO      GIRO,
    T9990_REGISTER_IF.VDP   REG,
    T9990_CMD_MEM_IF.VDP    MEM
);
    typedef enum logic [3:0] {
        S_IDLE,
        S_CALC,
        S_CALC2,
        S_CALC3,
        S_RS_ACK,
        S_RS_BUSY,
        S_RD,
        S_RD_ACK,
        S_RD_BUSY,
        S_OP,
        S_WR,
        S_WR_ACK,
        S_WR_BUSY,
        S_NEXT
    } state_t;
    state_t state;

    // los parametros, tomados al arrancar (el programa puede preparar la copia siguiente)
    logic [15:0] dux, dvx, duy, dvy;
    logic [11:0] snx, sny;
    logic [10:0] dx0, nx1, sx0;
    logic [11:0] sy0;
    logic [3:0]  lo0;
    logic        tp0;
    logic [11:0] ny1;
    logic        para;                  // STOP pedido: se para al acabar el punto

    logic signed [23:0] u, v, ur, vr;
    logic [10:0] col, x;
    logic [11:0] row, y;
    logic [10:0] sx;
    logic [11:0] sy;
    logic [31:0] sp, sd, dw, m, w;
    logic        ok;
    logic [18:0] sa, da;

    wire fin_x = (col == nx1);
    wire last  = fin_x && (row == ny1);

    /***************************************************************
     * Un ciclo: dentro o fuera y el punto del origen; otro: las
     * direcciones (T9990_BLIT_ADDR registra). (u, v) no cambia hasta
     * S_NEXT, asi que en S_CALC3 esta todo listo.
     ***************************************************************/
    wire [15:0] ui = u[23:8];
    wire [15:0] vi = v[23:8];
    wire clip_ok = !REG.PRO_CLIP || ((x >= REG.PRO_CX0) && (x <= REG.PRO_CX1) && (y >= REG.PRO_CY0) && (y <= REG.PRO_CY1));
    always_ff @(posedge CLK) begin
        ok <= !ui[15] && (ui[14:0] < {3'b000, snx}) && !vi[15] && (vi[14:0] < {3'b000, sny}) && clip_ok;
        sx <= sx0 + ui[10:0];
        sy <= sy0 + vi[11:0];
    end
    T9990_BLIT_ADDR u_sa (.CLK, .XIMM(REG.XIMM), .CLRM(REG.CLRM), .P1(1'b0), .X(sx), .Y(sy), .ADDR(sa));
    T9990_BLIT_ADDR u_da (.CLK, .XIMM(REG.XIMM), .CLRM(REG.CLRM), .P1(1'b0), .X(x),  .Y(y),  .ADDR(da));

    // el punto k de la palabra (orden de la VRAM, el punto 0 arriba): desplazamiento k * bpp bits
    function automatic [4:0] desp(input [1:0] clrm, input [10:0] px);
        case(clrm)
            T9990_REG::CLRM_2BPP:  desp = {px[3:0], 1'b0};
            T9990_REG::CLRM_4BPP:  desp = {px[2:0], 2'b00};
            T9990_REG::CLRM_8BPP:  desp = {px[1:0], 3'b000};
            default:               desp = {px[0],   4'b0000};
        endcase
    endfunction
    wire [31:0] m_top = (REG.CLRM == T9990_REG::CLRM_2BPP) ? 32'hC000_0000 :
                        (REG.CLRM == T9990_REG::CLRM_4BPP) ? 32'hF000_0000 :
                        (REG.CLRM == T9990_REG::CLRM_8BPP) ? 32'hFF00_0000 : 32'hFFFF_0000;
    logic [4:0] ds, dd;
    always_ff @(posedge CLK) begin
        ds <= desp(REG.CLRM, sx);
        dd <= desp(REG.CLRM, x);
    end
    wire [31:0] dout_be = {MEM.DOUT[7:0], MEM.DOUT[15:8], MEM.DOUT[23:16], MEM.DOUT[31:24]};   // el byte de la direccion menor arriba

    // el banco de cada acceso: el de destino al leer y escribir el destino, el de origen al leer el origen
    wire acc_dst = (state == S_RD) || (state == S_RD_ACK) || (state == S_RD_BUSY) || (state == S_OP) ||
                   (state == S_WR) || (state == S_WR_ACK) || (state == S_WR_BUSY);
    always_ff @(posedge CLK) MEM.BANK <= acc_dst ? REG.PRO_BDST : REG.PRO_BSRC;

    assign GIRO.BUSY = (state != S_IDLE);

    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            state <= S_IDLE;
            GIRO.FIN <= 0;
            para <= 0;
            MEM.OE_n <= 1;
            MEM.WE_n <= 1;
            MEM.ADDR <= 0;
            MEM.DIN <= 0;
            MEM.DIN_SIZE <= RAM::DIN_SIZE_32;
            MEM.ADDR_MODE <= 0;
        end
        else begin
            GIRO.FIN <= 0;
            if(GIRO.STOP && state != S_IDLE) para <= 1;
            case(state)
                S_IDLE: begin
                    para <= 0;
                    if(GIRO.START) begin
                        dux <= GIRO.DUX; dvx <= GIRO.DVX; duy <= GIRO.DUY; dvy <= GIRO.DVY;
                        snx <= GIRO.SNX; sny <= GIRO.SNY;
                        dx0 <= REG.DX; sx0 <= REG.SX; sy0 <= REG.SY; lo0 <= REG.LO; tp0 <= REG.TP;
                        nx1 <= REG.NX - 11'd1;          // NX = 0: 2048
                        ny1 <= REG.NY - 12'd1;          // NY = 0: 4096
                        u <= GIRO.U0; v <= GIRO.V0; ur <= GIRO.U0; vr <= GIRO.V0;
                        col <= 0; row <= 0; x <= REG.DX; y <= REG.DY;
                        state <= S_CALC;
                    end
                end
                S_CALC:  state <= S_CALC2;
                S_CALC2: state <= S_CALC3;
                S_CALC3: begin
                    if(!ok) state <= S_NEXT;
                    else begin
                        MEM.ADDR_MODE <= REG.DSPM;
                        MEM.OE_n <= 0;
                        MEM.ADDR <= sa;
                        MEM.DIN_SIZE <= RAM::DIN_SIZE_32;
                        state <= S_RS_ACK;
                    end
                end
                S_RS_ACK: if(MEM.BUSY) begin MEM.OE_n <= 1; state <= S_RS_BUSY; end
                S_RS_BUSY: if(!MEM.BUSY) begin
                    sp <= (dout_be << ds) & m_top;          // el punto, arriba
                    state <= S_RD;
                end
                S_RD: begin
                    if(tp0 && sp == 32'h0) state <= S_NEXT;     // transparente: no se pinta
                    else begin
                        MEM.ADDR_MODE <= REG.DSPM;
                        MEM.OE_n <= 0;
                        MEM.ADDR <= da;
                        MEM.DIN_SIZE <= RAM::DIN_SIZE_32;
                        state <= S_RD_ACK;
                    end
                end
                S_RD_ACK: if(MEM.BUSY) begin MEM.OE_n <= 1; state <= S_RD_BUSY; end
                S_RD_BUSY: if(!MEM.BUSY) begin
                    dw <= dout_be;
                    sd <= sp >> dd;                         // el punto, en su sitio del destino
                    m  <= m_top >> dd;
                    state <= S_OP;
                end
                S_OP: begin
                    w <= (((lo0[2'b00] ? (~sd & ~dw) : 32'b0) |
                           (lo0[2'b01] ? (~sd &  dw) : 32'b0) |
                           (lo0[2'b10] ? ( sd & ~dw) : 32'b0) |
                           (lo0[2'b11] ? ( sd &  dw) : 32'b0)) & m) | (dw & ~m);
                    state <= S_WR;
                end
                S_WR: begin
                    MEM.ADDR_MODE <= REG.DSPM;
                    MEM.WE_n <= 0;
                    MEM.ADDR <= da;
                    MEM.DIN <= {w[7:0], w[15:8], w[23:16], w[31:24]};
                    MEM.DIN_SIZE <= RAM::DIN_SIZE_32;
                    state <= S_WR_ACK;
                end
                S_WR_ACK: if(MEM.BUSY) begin MEM.WE_n <= 1; state <= S_WR_BUSY; end
                S_WR_BUSY: if(!MEM.BUSY) state <= S_NEXT;
                S_NEXT: begin
                    if(last || para || GIRO.STOP) begin
                        GIRO.FIN <= !(para || GIRO.STOP);   // como el blitter: un STOP no da la interrupcion
                        state <= S_IDLE;
                    end
                    else begin
                        if(fin_x) begin
                            col <= 0; row <= row + 12'd1; x <= dx0; y <= y + 12'd1;
                            ur  <= ur + {{8{duy[15]}}, duy};
                            vr  <= vr + {{8{dvy[15]}}, dvy};
                            u   <= ur + {{8{duy[15]}}, duy};
                            v   <= vr + {{8{dvy[15]}}, dvy};
                        end
                        else begin
                            col <= col + 11'd1; x <= x + 11'd1;
                            u   <= u + {{8{dux[15]}}, dux};
                            v   <= v + {{8{dvx[15]}}, dvx};
                        end
                        state <= S_CALC;
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire
