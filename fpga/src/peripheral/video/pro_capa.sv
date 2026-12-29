//
// pro_capa.sv -- V9990 Pro, fase 5: la capa transparente (docs/pro-fase5.md en C:\msx-v9990\docs)
//
// Copyright (c) 2026 Angel Rodriguez Prada. Licencia MIT.
//
// Una capa de texto de 80 x 30 letras de 8 x 16 puntos (640 x 480) encima de la imagen del V9990,
// en la salida HDMI (como MSX_TEXTO): no usa la VRAM ni sus turnos. Cada letra tiene su color de
// letra y de fondo (16 colores de una paleta propia de 4096); el color 0 es transparente, asi que
// se ve la imagen del V9990 debajo. Las 256 letras se pueden redefinir (8 x 16 puntos cada una).
//
// La escribe el MSX por los registros extendidos de la V9990 Pro (t9990_port.sv: E#64-E#68), que
// llegan aqui como escrituras de un byte en CLK_BASE:
//   0000h-12BFh  texto: la letra n (fila * 80 + columna) en 2n y su color en 2n + 1
//                (bits 7-4 el de la letra, 3-0 el del fondo)
//   2000h-2FFFh  dibujos: la letra c, fila r (0-15) en 2000h + c * 16 + r; bit 7 el punto de la izquierda
//   3000h-301Fh  paleta: el color k en 3000h + 2k ({R, G}, 4 bits cada uno) y 3001h + 2k (B en los bits 7-4)
// CTL: bit 0 la capa encendida; ARRIBA: la fila del texto que sale arriba (0-29: el scroll de la consola).
// La capa va centrada en la imagen de salida (en 720 x 480, con 40 puntos a cada lado).
//

`default_nettype none

module PRO_CAPA (
    // escritura (CLK_BASE)
    input  wire         CLK_W,
    input  wire         W_EN,
    input  wire [13:0]  W_A,
    input  wire  [7:0]  W_D,
    input  wire  [7:0]  CTL,
    input  wire  [4:0]  ARRIBA,

    // dibujo (reloj del HDMI)
    input  wire         CLK,
    input  wire         RESET_n,
    input  wire         VSYNC,              // un ciclo al empezar el cuadro de salida (fuera de la imagen)
    input  wire signed [11:0] H,            // punto
    input  wire signed [11:0] V,            // linea
    input  wire [10:0]  ANCHO,              // puntos con DE (720 o 640)
    input  wire [10:0]  ALTO,               // lineas con DE (480 o 576)

    output logic        EN,                 // 1 = este punto es de la capa (no transparente)
    output logic [7:0]  OR, OG, OB
);
    /***************************************************************
     * Memorias (BSRAM de dos relojes)
     ***************************************************************/
    logic [7:0]  letras  [0:4095];      // la letra de cada sitio (2400 usados)
    logic [7:0]  colores [0:4095];      // su color
    logic [7:0]  dibujos [0:4095];      // 256 letras x 16 filas
    logic [11:0] paleta  [0:15];
    logic [7:0]  pal_lo;                // el primer byte de un color, hasta que llega el segundo
    always_ff @(posedge CLK_W) begin
        if(W_EN && W_A[13] == 1'b0 && W_A[0] == 1'b0) letras[W_A[12:1]]  <= W_D;
        if(W_EN && W_A[13] == 1'b0 && W_A[0] == 1'b1) colores[W_A[12:1]] <= W_D;
        if(W_EN && W_A[13:12] == 2'b10)               dibujos[W_A[11:0]] <= W_D;
        if(W_EN && W_A[13:12] == 2'b11 && W_A[0] == 1'b0) pal_lo <= W_D;
        if(W_EN && W_A[13:12] == 2'b11 && W_A[0] == 1'b1) paleta[W_A[4:1]] <= {pal_lo, W_D[7:4]};
    end

    /***************************************************************
     * Control, pasado al dominio del HDMI en VSYNC (grupos de reloj
     * asincronos: un valor tomado a medio cambiar dura un cuadro)
     ***************************************************************/
    logic       on;
    logic [4:0] arriba;
    always_ff @(posedge CLK) begin
        if(VSYNC) begin on <= CTL[0]; arriba <= (ARRIBA > 5'd29) ? 5'd0 : ARRIBA; end
    end

    /***************************************************************
     * Dibujo, en cuatro pasos. El punto que sale (EN, OR...) un ciclo
     * despues de recibir H es el H; se empieza 3 puntos antes:
     *  1: el sitio (fila, columna) -> letras y colores
     *  2: la letra y su fila -> dibujos
     *  3: el punto del dibujo -> el color (0 transparente) -> paleta
     *  4: la salida
     ***************************************************************/
    wire [10:0] wx = (ANCHO - 11'd640) >> 1;
    wire [10:0] wy = (ALTO  - 11'd480) >> 1;
    wire signed [11:0] x = H + 12'sd3 - $signed({1'b0, wx});
    wire signed [11:0] y = V - $signed({1'b0, wy});
    wire        dentro = (x >= 0) && (x < 12'sd640) && (y >= 0) && (y < 12'sd480);
    wire [4:0]  fila_p = y[8:4];                                // fila de la pantalla (0-29)
    wire [5:0]  fila_s = {1'b0, fila_p} + {1'b0, arriba};
    wire [4:0]  fila   = (fila_s >= 6'd30) ? 5'(fila_s - 6'd30) : fila_s[4:0];
    wire [11:0] sitio  = {fila, 6'b0} + {2'b0, fila, 4'b0} + {5'b0, x[9:3]};   // fila * 80 + columna

    logic       d1, d2, d3;
    logic [2:0] px1, px2;
    logic [3:0] ln1;
    logic [7:0] letra, color, color2, dib;
    logic [3:0] ci;
    always_ff @(posedge CLK) begin
        // 1
        letra <= letras[sitio];
        color <= colores[sitio];
        d1    <= on && dentro;
        px1   <= x[2:0];
        ln1   <= y[3:0];
        // 2
        dib    <= dibujos[{letra, ln1}];
        color2 <= color;
        d2     <= d1;
        px2    <= px1;
        // 3
        ci  <= dib[3'd7 - px2] ? color2[7:4] : color2[3:0];
        d3  <= d2;
    end
    wire [3:0]  ci_c = dib[3'd7 - px2] ? color2[7:4] : color2[3:0];
    logic [11:0] pal_q;
    always_ff @(posedge CLK) pal_q <= paleta[ci_c];
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            EN <= 0; OR <= 0; OG <= 0; OB <= 0;
        end
        else begin
            // 4
            EN <= d3 && (ci != 4'd0);
            OR <= {pal_q[11:8], pal_q[11:8]};
            OG <= {pal_q[7:4],  pal_q[7:4]};
            OB <= {pal_q[3:0],  pal_q[3:0]};
        end
    end
endmodule

`default_nettype wire
