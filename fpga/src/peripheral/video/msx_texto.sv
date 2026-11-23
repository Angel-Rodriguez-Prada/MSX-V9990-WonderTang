//
// msx_texto.sv -- V9990B6: el texto del MSX (SCREEN 0, 40 y 80 columnas) por el HDMI de la Tang
//
// Copyright (c) 2026 Angel Rodriguez Prada. Licencia MIT.
//
// Dos modulos (docs/informe-texto-msx.md en C:\msx-v9990\docs):
//
//  MSX_VDP_SOMBRA (CLK_BASE): mira en el bus del cartucho las E/S que el Z80 hace al VDP del propio
//   MSX (98h-9Bh) sin contestar ni poner /WAIT, y lleva una copia de sus registros, del puntero de
//   VRAM, de la paleta y de los 16 KB de VRAM 0000h-3FFFh (8 BSRAM, puerto de escritura en CLK_BASE
//   y de lectura en el reloj del HDMI). Tambien mira en el V9990 (64h/63h y 67h) si tiene la imagen
//   encendida (R#8 bit 7), y lleva el registro de control del texto (6Eh, ver abajo).
//
//  MSX_TEXTO (reloj del HDMI, CLK_TMDS_P): dibuja TEXT1 o TEXT2 con la copia, con el parpadeo de
//   TEXT2, en una ventana de 512x(384|424) (las lineas del MSX dobladas) mas un marco de 16 puntos del
//   color de fondo, encima de la imagen del V9990 o en el centro de la pantalla entera.
//
// Registro de control, puerto 6Eh (P#14 del V9990: el nucleo no hace nada con el; lectura FFh), solo
// escritura:
//   00xx xxmm  modo: 0 apagado, 1 ventana, 2 pantalla completa, 3 automatico (pantalla completa
//              mientras el V9990 tiene la imagen apagada, nada cuando la tiene encendida). Al encender: 3.
//   01xx xxxx  X de la ventana, en unidades de 8 puntos desde el borde izquierdo de la imagen
//   10xx xxxx  Y de la ventana, en unidades de 4 lineas desde arriba
//   11xx xxxx  (libre)
// En pantalla completa la ventana va en el centro (X e Y no cuentan) y el resto, del color de fondo.
// Si el MSX no esta en TEXT1 ni TEXT2 (o sus tablas no caen en 0000h-3FFFh), no se dibuja nada.
//

`default_nettype none

module MSX_VDP_SOMBRA (
    input  wire         RESET_n,
    input  wire         CLK,            // CLK_BASE
    input  wire         BUS_RESET_n,    // /RESET del MSX
    input  wire [7:0]   ADDR,           // A7-A0 del bus (ya filtrados por BOARD_REV1_BUS)
    input  wire [7:0]   DIN,
    input  wire         IORQ_n,
    input  wire         RD_n,
    input  wire         WR_n,
    input  wire         M1_n,

    // lectura de la copia de la VRAM (reloj del HDMI)
    input  wire         RD_CLK,
    input  wire [13:0]  RD_ADDR,
    output logic [7:0]  RD_DATA,

    // registros del VDP del MSX
    output logic [7:0]  R0,
    output logic [7:0]  R1,
    output logic [7:0]  R2,
    output logic [7:0]  R3,
    output logic [7:0]  R4,
    output logic [7:0]  R7,
    output logic [7:0]  R8,
    output logic [7:0]  R9,
    output logic [7:0]  R10,
    output logic [7:0]  R12,
    output logic [7:0]  R13,
    output logic [7:0]  R23,
    output logic        R13_TGL,        // cambia en cada escritura de R#13 (reinicia el parpadeo)
    output logic [143:0] PALETA,        // 16 x {R[2:0], G[2:0], B[2:0]}, el color 0 en los bits 8-0

    // control (puerto 6Eh) y V9990
    output logic [1:0]  CTL_MODO,
    output logic [5:0]  CTL_X,
    output logic [5:0]  CTL_Y,
    output logic        V9990_DISP
);
    /***************************************************************
     * Ciclos de E/S: uno por pulso de /RD o /WR, con el rearme de 3
     * muestras de cartridge_v9990.sv (los rebotes de IORQ del bus
     * multiplexado no dan un segundo ciclo: en la copia, un 98h doble
     * avanzaria el puntero dos veces). El dato es el de la primera
     * muestra con /WR, el mismo que toma el nucleo del V9990.
     ***************************************************************/
    wire io_rd   = !IORQ_n && M1_n && !RD_n;
    wire io_wr   = !IORQ_n && M1_n && !WR_n;
    wire io_any  = io_rd || io_wr;
    wire rw_idle = RD_n && WR_n;

    logic served;
    logic [1:0] idle_cnt;
    logic ev_wr, ev_rd;
    logic [7:0] ev_port, ev_data;
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            served   <= 0;
            idle_cnt <= 0;
            ev_wr    <= 0;
            ev_rd    <= 0;
            ev_port  <= 0;
            ev_data  <= 0;
        end
        else begin
            ev_wr <= 0;
            ev_rd <= 0;
            if(io_any && !served) begin
                served  <= 1;
                ev_wr   <= io_wr;
                ev_rd   <= io_rd && !io_wr;
                ev_port <= ADDR;
                ev_data <= DIN;
            end
            if(!rw_idle)                idle_cnt <= 0;
            else if(idle_cnt != 2'd3)   idle_cnt <= idle_cnt + 2'd1;
            if(rw_idle && idle_cnt >= 2'd2) served <= 0;
        end
    end

    /***************************************************************
     * VDP del MSX (V9938/V9958): como openMSX (VDP.cc)
     ***************************************************************/
    logic        latch_lleno;   // primer byte de 99h recibido
    logic [7:0]  latch;
    logic [13:0] puntero;
    logic [2:0]  r14;
    logic [7:0]  r16, r17;
    logic        pal_segundo;   // segundo byte de la paleta
    logic [7:0]  pal_primero;

    // escritura en la copia de la VRAM
    logic        vram_we;
    logic [13:0] vram_wa;
    logic [7:0]  vram_wd;

    // modos de la familia TMS9918 (sin acarreo del puntero a R#14): TEXT1, G1, G2, MC
    wire modo_tms = !R0[3] && !R0[2];

    function automatic [143:0] paleta_msx2();
        // la paleta del MSX2 al encender (la que pone la BIOS)
        logic [8:0] p [0:15];
        p[ 0] = 9'o000; p[ 1] = 9'o000; p[ 2] = 9'o161; p[ 3] = 9'o373;
        p[ 4] = 9'o117; p[ 5] = 9'o327; p[ 6] = 9'o511; p[ 7] = 9'o267;
        p[ 8] = 9'o711; p[ 9] = 9'o733; p[10] = 9'o661; p[11] = 9'o664;
        p[12] = 9'o141; p[13] = 9'o625; p[14] = 9'o555; p[15] = 9'o777;
        for(int i = 0; i < 16; i++) paleta_msx2[i*9 +: 9] = p[i];
    endfunction

    task automatic escribe_reg(input [5:0] n, input [7:0] v);
        case(n)
            6'd0:  R0  <= v;
            6'd1:  R1  <= v;
            6'd2:  R2  <= v;
            6'd3:  R3  <= v;
            6'd4:  R4  <= v;
            6'd7:  R7  <= v;
            6'd8:  R8  <= v;
            6'd9:  R9  <= v;
            6'd10: R10 <= v;
            6'd12: R12 <= v;
            6'd13: begin R13 <= v; R13_TGL <= !R13_TGL; end
            6'd14: r14 <= v[2:0];
            6'd16: begin r16 <= v; pal_segundo <= 0; end
            6'd17: r17 <= v;
            6'd23: R23 <= v;
            default: ;
        endcase
    endtask

    // incremento del puntero de VRAM (con acarreo a R#14 fuera de los modos TMS)
    task automatic avanza_puntero();
        puntero <= puntero + 14'd1;
        if(puntero == 14'h3FFF && !modo_tms) r14 <= r14 + 3'd1;
    endtask

    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            latch_lleno <= 0; latch <= 0; puntero <= 0; r14 <= 0; r16 <= 0; r17 <= 0;
            pal_segundo <= 0; pal_primero <= 0;
            R0 <= 0; R1 <= 0; R2 <= 0; R3 <= 0; R4 <= 0; R7 <= 0; R8 <= 0; R9 <= 0; R10 <= 0;
            R12 <= 0; R13 <= 0; R23 <= 0; R13_TGL <= 0;
            PALETA <= paleta_msx2();
            vram_we <= 0; vram_wa <= 0; vram_wd <= 0;
        end
        else if(!BUS_RESET_n) begin
            // /RESET del MSX: el VDP vuelve a sus registros a 0 (la VRAM y la paleta se quedan)
            latch_lleno <= 0; r14 <= 0; r16 <= 0; r17 <= 0; pal_segundo <= 0;
            R0 <= 0; R1 <= 0; R2 <= 0; R3 <= 0; R4 <= 0; R7 <= 0; R8 <= 0; R9 <= 0; R10 <= 0;
            R12 <= 0; R13 <= 0; R23 <= 0;
            vram_we <= 0;
        end
        else begin
            vram_we <= 0;
            if((ev_wr || ev_rd) && ev_port[7:2] == 6'b1001_10) begin
                case({ev_wr, ev_port[1:0]})
                    3'b1_00: begin      // 98h escritura: VRAM
                        latch_lleno <= 0;
                        vram_we <= (r14 == 3'd0);
                        vram_wa <= puntero;
                        vram_wd <= ev_data;
                        avanza_puntero();
                    end
                    3'b0_00: begin      // 98h lectura: el puntero avanza (lectura adelantada)
                        latch_lleno <= 0;
                        avanza_puntero();
                    end
                    3'b1_01: begin      // 99h escritura: registros y puntero
                        if(!latch_lleno) begin
                            latch <= ev_data;
                            latch_lleno <= 1;
                            puntero[7:0] <= ev_data;    // como openMSX en el V9938
                        end
                        else begin
                            latch_lleno <= 0;
                            if(ev_data[7]) begin
                                if(!ev_data[6]) escribe_reg(ev_data[5:0], latch);
                            end
                            else begin
                                // 01: puntero para escribir; 00: para leer, con la lectura adelantada
                                puntero <= ev_data[6] ? {ev_data[5:0], latch} : ({ev_data[5:0], latch} + 14'd1);
                                if(!ev_data[6] && {ev_data[5:0], latch} == 14'h3FFF && !modo_tms) r14 <= r14 + 3'd1;
                            end
                        end
                    end
                    3'b0_01: latch_lleno <= 0;  // 99h lectura (estado)
                    3'b1_10: begin      // 9Ah: paleta
                        if(!pal_segundo) begin
                            pal_primero <= ev_data;
                            pal_segundo <= 1;
                        end
                        else begin
                            PALETA[r16[3:0]*9 +: 9] <= {pal_primero[6:4], ev_data[2:0], pal_primero[2:0]};
                            pal_segundo <= 0;
                            r16[3:0] <= r16[3:0] + 4'd1;
                        end
                    end
                    3'b1_11: begin      // 9Bh: registro indirecto
                        if(r17[5:0] != 6'd17) escribe_reg(r17[5:0], ev_data);
                        if(!r17[7]) r17[5:0] <= r17[5:0] + 6'd1;
                    end
                    default: ;
                endcase
            end
        end
    end

    /***************************************************************
     * Copia de la VRAM: 16 KB en BSRAM, dos relojes
     ***************************************************************/
    logic [7:0] vram [0:16383];
    always_ff @(posedge CLK) begin
        if(vram_we) vram[vram_wa] <= vram_wd;
    end
    always_ff @(posedge RD_CLK) begin
        RD_DATA <= vram[RD_ADDR];
    end

    /***************************************************************
     * Control (6Eh) e imagen del V9990 (R#8 bit 7 por 64h/63h; el
     * reset del V9990 por 67h bit 1 la apaga)
     ***************************************************************/
    logic [5:0] v99_reg;
    logic       v99_wii;
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            CTL_MODO <= 2'd3; CTL_X <= 6'd8; CTL_Y <= 6'd12;
            v99_reg <= 0; v99_wii <= 0; V9990_DISP <= 0;
        end
        else if(!BUS_RESET_n) begin
            v99_reg <= 0; v99_wii <= 0; V9990_DISP <= 0;
        end
        else if(ev_wr && ev_port[7:4] == 4'h6) begin
            case(ev_port[3:0])
                4'hE: case(ev_data[7:6])
                        2'b00: CTL_MODO <= ev_data[1:0];
                        2'b01: CTL_X <= ev_data[5:0];
                        2'b10: CTL_Y <= ev_data[5:0];
                        default: ;
                    endcase
                4'h4: begin v99_reg <= ev_data[5:0]; v99_wii <= ev_data[7]; end
                4'h3: begin
                    if(v99_reg == 6'd8) V9990_DISP <= ev_data[7];
                    if(!v99_wii) v99_reg <= v99_reg + 6'd1;
                end
                4'h7: if(ev_data[1]) V9990_DISP <= 0;
                default: ;
            endcase
        end
    end
endmodule


/***********************************************************************
 * MSX_TEXTO: el dibujo, en el reloj del HDMI
 *
 * H y V: posicion del punto relativa al primer punto con DE de la
 * linea (H) y a la primera linea con DE (V), con signo (negativos antes).
 * Salida (EN y el color) un ciclo despues: quien lo usa le pasa H
 * adelantado en ese ciclo (BOARD_REV1_TMDS_OUT).
 *
 * Calendario por caracter (cw = 6 puntos en TEXT2, 12 en TEXT1; ph es
 * el punto dentro del caracter que se pinta, cc el caracter siguiente,
 * el que se pide). La BSRAM da el dato 2 ciclos despues de pedirlo
 * (VRAM_A registrada aqui y RD_DATA registrado en la sombra):
 *   ph 0: pide el nombre de cc
 *   ph 1: pide el atributo de parpadeo de cc
 *   ph 2: llega el nombre: pide el patron con el
 *   ph 3: llega el atributo
 *   ph 4: llega el patron
 *   ph cw-1: el patron de cc pasa al registro de desplazamiento; en el
 *        ciclo siguiente (ph 0) se pinta su primer punto
 * El caracter 0 se pide en los cw puntos de antes del texto.
 ***********************************************************************/
module MSX_TEXTO #(
    parameter           MARCO = 16          // marco del color de fondo alrededor de la zona del MSX
)(
    input  wire         CLK,                // CLK_TMDS_P
    input  wire         RESET_n,
    input  wire         VSYNC,              // un ciclo al empezar el cuadro de salida (fuera de la imagen)
    input  wire signed [11:0] H,            // punto
    input  wire signed [11:0] V,            // linea
    input  wire [10:0]  ANCHO,              // puntos con DE (720 o 640)
    input  wire [10:0]  ALTO,               // lineas con DE (480 o 576)

    output logic [13:0] VRAM_A,
    input  wire  [7:0]  VRAM_D,

    input  wire  [7:0]  R0, R1, R2, R3, R4, R7, R8, R9, R10, R12, R13, R23,
    input  wire         R13_TGL,
    input  wire [143:0] PALETA,
    input  wire  [1:0]  CTL_MODO,
    input  wire  [5:0]  CTL_X,
    input  wire  [5:0]  CTL_Y,
    input  wire         V9990_DISP,

    output logic        EN,                 // 1 = este punto es del texto (ventana o pantalla completa)
    output logic [7:0]  OR, OG, OB
);
    /***************************************************************
     * Registros pasados al dominio del HDMI en VSYNC (vienen de
     * CLK_BASE, grupos de reloj asincronos: un valor tomado a medio
     * cambiar dura un cuadro)
     ***************************************************************/
    logic [7:0] q0, q1, q2, q3, q4, q7, q8, q9, q10, q12, q13, q23;
    logic [1:0] modo_ctl;
    logic [5:0] cx, cy;
    logic       v99;
    logic [2:0] tgl_ff;
    always_ff @(posedge CLK) begin
        tgl_ff <= {tgl_ff[1:0], R13_TGL};
        if(VSYNC) begin
            q0 <= R0; q1 <= R1; q2 <= R2; q3 <= R3; q4 <= R4; q7 <= R7; q8 <= R8; q9 <= R9;
            q10 <= R10; q12 <= R12; q13 <= R13; q23 <= R23;
            modo_ctl <= CTL_MODO; cx <= CTL_X; cy <= CTL_Y; v99 <= V9990_DISP;
        end
    end

    // TEXT1 = M1; TEXT2 = M1 + M4 (M1 = R#1 bit 4, M2 = R#1 bit 3, M3..M5 = R#0 bits 1..3)
    wire m1 = q1[4], m2 = q1[3], m3 = q0[1], m4 = q0[2], m5 = q0[3];
    wire text1 = m1 && !m2 && !m3 && !m4 && !m5;
    wire text2 = m1 && !m2 && !m3 &&  m4 && !m5;
    wire bl = q1[6];                    // imagen del MSX encendida
    wire ln = q9[7];                    // 212 lineas
    // las tablas de nombres y letras tienen que caer en la copia (0000h-3FFFh); la de parpadeo, si no, no parpadea
    wire en_copia   = (q2[6:4] == 3'd0) && (q4[5:3] == 3'd0);
    wire parp_copia = (q10[2:0] == 3'd0);

    /***************************************************************
     * Parpadeo de TEXT2 (openMSX, VDP.cc: updateBlinkState al escribir
     * R#13 y la cuenta en cada cuadro), en unidades de 10 cuadros
     ***************************************************************/
    function automatic [7:0] diez(input [3:0] n);
        diez = {1'b0, n, 3'b000} + {3'b000, n, 1'b0};
    endfunction
    logic       parpadeo;               // 1 = colores de R#12 en los caracteres marcados
    logic [7:0] parp_cnt;
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            parpadeo <= 0; parp_cnt <= 0;
        end
        else if(tgl_ff[2] != tgl_ff[1]) begin
            // escritura de R#13 (R13 ya trae el valor nuevo: cambia a la vez que el aviso, dos ciclos antes)
            if(R13[7:4] == 0)      begin parpadeo <= 0; parp_cnt <= 0; end
            else if(R13[3:0] == 0) begin parpadeo <= 1; parp_cnt <= 0; end
            else                   begin parpadeo <= 1; parp_cnt <= diez(R13[7:4]); end
        end
        else if(VSYNC && parp_cnt != 0) begin
            if(parp_cnt == 8'd1) begin
                parpadeo <= !parpadeo;
                parp_cnt <= parpadeo ? diez(q13[3:0]) : diez(q13[7:4]);
            end
            else parp_cnt <= parp_cnt - 8'd1;
        end
    end

    /***************************************************************
     * Ventana: zona del MSX de 512 x (384|424) + MARCO a cada lado
     ***************************************************************/
    wire [10:0] alto_msx = ln ? 11'd424 : 11'd384;
    wire [10:0] win_w    = 11'd512 + 11'(2*MARCO);
    wire [10:0] win_h    = alto_msx + 11'(2*MARCO);
    wire completa = (modo_ctl == 2'd2) || (modo_ctl == 2'd3 && !v99);
    wire activo   = (text1 || text2) && en_copia && (modo_ctl == 2'd1 || completa);
    wire [10:0] wx = completa ? ((ANCHO - win_w) >> 1) : {2'b00, cx, 3'b000};
    wire [10:0] wy = completa ? ((ALTO - win_h) >> 1) : {3'b000, cy, 2'b00};

    wire signed [11:0] xw = H - $signed({1'b0, wx});           // dentro de la ventana con el marco
    wire signed [11:0] yw = V - $signed({1'b0, wy});
    wire signed [11:0] x  = xw - 12'sd16;                      // dentro de la zona del MSX (MARCO = 16)
    wire signed [11:0] y  = yw - 12'sd16;
    wire signed [11:0] xt = x - 12'sd16;                       // dentro de los 480 puntos del texto
    wire en_ventana  = (xw >= 0) && (xw < $signed({1'b0, win_w})) && (yw >= 0) && (yw < $signed({1'b0, win_h}));
    wire en_pantalla = (H >= 0) && (H < $signed({1'b0, ANCHO})) && (V >= 0) && (V < $signed({1'b0, ALTO}));
    wire en_msx      = (x >= 0) && (x < 12'sd512) && (y >= 0) && (y < $signed({1'b0, alto_msx}));
    wire en_txt      = (xt >= 0) && (xt < 12'sd480);

    /***************************************************************
     * Lectura de los caracteres
     ***************************************************************/
    wire [7:0]  ly    = y[8:1] + q23;       // linea del MSX, con el desplazamiento vertical de R#23
    wire [4:0]  fila  = ly[7:3];
    wire [2:0]  lin   = ly[2:0];
    wire [3:0]  cw1   = text2 ? 4'd5 : 4'd11;

    logic [3:0] ph;
    logic [6:0] cc;
    logic [7:0] atrib;
    logic [5:0] pat_sig;
    logic [5:0] sh;
    logic       sh_blk;

    wire [11:0] idx   = text2 ? ({1'b0, fila, 6'b0} + {3'b0, fila, 4'b0} + {5'b0, cc})
                              : ({2'b0, fila, 5'b0} + {4'b0, fila, 3'b0} + {5'b0, cc});
    wire [16:0] a_nom = text2 ? ({q2[6:0], 10'h3FF} & {5'h1F, idx}) : {q2[6:0], idx[9:0]};
    wire [16:0] a_atr = {q10[2:0], q3[7:0], 6'h3F} & {8'hFF, idx[11:3]};
    wire [16:0] a_pat = {q4[5:0], VRAM_D, lin};     // con el nombre que llega en ph 2

    always_ff @(posedge CLK) begin
        // el caracter 0 se pide en los cw puntos antes del texto: ph 0 en xt = -cw
        if(xt == (text2 ? -12'sd7 : -12'sd13)) begin
            ph <= 0; cc <= 0;
        end
        else if(ph == cw1) begin
            ph <= 0; cc <= cc + 7'd1;
        end
        else ph <= ph + 4'd1;

        case(ph)
            4'd0: VRAM_A <= a_nom[13:0];
            4'd1: VRAM_A <= a_atr[13:0];
            4'd2: VRAM_A <= a_pat[13:0];
            4'd3: atrib <= VRAM_D;
            4'd4: pat_sig <= VRAM_D[7:2];
            default: ;
        endcase

        // registro de desplazamiento: carga en ph cw-1; TEXT2 desplaza en los demas ciclos,
        // TEXT1 en los impares (cada punto del MSX son dos de salida)
        if(ph == cw1) begin
            sh <= pat_sig;
            sh_blk <= text2 && parp_copia && atrib[3'd7 - cc[2:0]];
        end
        else if(text2 || ph[0]) sh <= {sh[4:0], 1'b0};
    end

    /***************************************************************
     * Color
     ***************************************************************/
    function automatic [23:0] rgb(input [8:0] c);       // 3 bits por componente -> 8
        rgb = {c[8:6], c[8:6], c[8:7], c[5:3], c[5:3], c[5:4], c[2:0], c[2:0], c[2:1]};
    endfunction

    wire        alt = sh_blk && parpadeo;
    wire [3:0]  tc  = alt ? q12[7:4] : q7[7:4];
    wire [3:0]  bc  = alt ? q12[3:0] : q7[3:0];
    wire [3:0]  bd  = q7[3:0];
    wire        tp0 = !q8[5];               // TP = 0: el color 0 deja ver el de fondo

    logic [3:0] ci;
    always_comb begin
        if(!bl || !en_msx || !en_txt)   ci = bd;
        else                            ci = sh[5] ? tc : bc;
        if(ci == 4'd0 && tp0)           ci = bd;
    end

    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            EN <= 0; OR <= 0; OG <= 0; OB <= 0;
        end
        else begin
            EN <= activo && en_pantalla && (completa || en_ventana);
            {OR, OG, OB} <= rgb(PALETA[ci*9 +: 9]);
        end
    end
endmodule

`default_nettype wire
