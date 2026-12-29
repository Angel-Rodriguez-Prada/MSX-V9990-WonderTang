//
// tb_pro_capa.sv -- V9990 Pro, fase 5: banco de PRO_CAPA (src/peripheral/video/pro_capa.sv)
//
// Copyright (c) 2026 Angel Rodriguez Prada. Licencia MIT.
//
// Escribe la paleta, las 256 letras, el texto y los colores por las escrituras de CLK_BASE (con
// otro reloj que el del HDMI), enciende la capa y recorre cuadros enteros de 720 x 480 y de 640 x 480
// (y 720 x 576, PAL) como lo hace BOARD_REV1_TMDS_OUT: H y V de cada punto, y la salida un ciclo
// despues. Cada punto se compara con un modelo. Luego: la fila de arriba (scroll) y la capa apagada.
// Imprime CAPA_OK.
//

`timescale 1ns/1ps
`default_nettype none

module tb_pro_capa;
    logic clk_w = 0, clk = 0;
    always #4.63 clk_w = !clk_w;        // 108 MHz
    always #18.5 clk = !clk;            // 27 MHz

    logic        w_en = 0;
    logic [13:0] w_a = 0;
    logic [7:0]  w_d = 0;
    logic [7:0]  ctl = 0;
    logic [4:0]  arriba = 0;
    logic        reset_n = 0;
    logic        vsync = 0;
    logic signed [11:0] h = 0, v = 0;
    logic [10:0] ancho = 720, alto = 480;
    wire         en;
    wire [7:0]   o_r, o_g, o_b;

    PRO_CAPA dut (
        .CLK_W(clk_w), .W_EN(w_en), .W_A(w_a), .W_D(w_d), .CTL(ctl), .ARRIBA(arriba),
        .CLK(clk), .RESET_n(reset_n), .VSYNC(vsync), .H(h), .V(v), .ANCHO(ancho), .ALTO(alto),
        .EN(en), .OR(o_r), .OG(o_g), .OB(o_b)
    );

    // modelo
    logic [7:0]  m_letra [0:2399];
    logic [7:0]  m_color [0:2399];
    logic [7:0]  m_dib   [0:4095];
    logic [11:0] m_pal   [0:15];

    task wr(input [13:0] a, input [7:0] d);
        begin
            @(posedge clk_w); w_en <= 1; w_a <= a; w_d <= d;
            @(posedge clk_w); w_en <= 0;
            repeat (3) @(posedge clk_w);
        end
    endtask

    integer nerr = 0;
    // un cuadro: VSYNC, y luego las lineas 0..alto-1, cada una de -20 a ancho+20
    task cuadro(input [4:0] arr_mod, input integer on_mod, output integer mal, output integer pintados);
        integer x, y, hp, vp, xm, ym, fila, sitio, bit_, ci, e_en, an, al;
        reg [11:0] c;
        reg [7:0] letra;
        begin
            mal = 0; pintados = 0; an = ancho; al = alto;
            @(posedge clk); vsync <= 1; h <= -100; v <= -10;
            @(posedge clk); vsync <= 0;
            repeat (4) @(posedge clk);
            for (y = 0; y < al; y = y + 1) begin
                for (x = -20; x < an + 20; x = x + 1) begin
                    @(posedge clk); h <= x; v <= y;
                    // la salida de ahora es la del punto de antes (hp, vp), si lo hubo en esta linea
                    if (x > -18) begin
                        @(negedge clk);
                        hp = x - 1; vp = y;
                        xm = hp - (an - 640) / 2; ym = vp - (al - 480) / 2;
                        e_en = 0; c = 0;
                        if (on_mod && xm >= 0 && xm < 640 && ym >= 0 && ym < 480) begin
                            fila  = (ym / 16 + arr_mod) % 30;
                            sitio = fila * 80 + xm / 8;
                            letra = m_letra[sitio];
                            bit_  = (m_dib[letra * 16 + ym % 16] >> (7 - xm % 8)) & 1;
                            ci    = bit_ ? (m_color[sitio] >> 4) : (m_color[sitio] & 15);
                            e_en  = (ci != 0);
                            c     = m_pal[ci];
                        end
                        if (en !== e_en[0] || (e_en && (o_r !== {c[11:8], c[11:8]} || o_g !== {c[7:4], c[7:4]} || o_b !== {c[3:0], c[3:0]}))) begin
                            mal = mal + 1;
                            if (mal <= 6) $display("  (%0d,%0d): EN %0d RGB %02h%02h%02h, esperado EN %0d RGB %03h", hp, vp, en, o_r, o_g, o_b, e_en, c);
                        end
                        if (en) pintados = pintados + 1;
                    end
                end
            end
        end
    endtask

    initial begin
        integer i, k, mal, pint;
        repeat (10) @(posedge clk);
        reset_n = 1;
        // paleta: el 0 tambien se escribe (no debe verse nunca)
        for (i = 0; i < 16; i = i + 1) begin
            m_pal[i] = 12'((i * 273 + 77) & 12'hFFF);
            wr(14'h3000 + 2 * i, m_pal[i][11:4]);
            wr(14'h3001 + 2 * i, {m_pal[i][3:0], 4'h0});
        end
        // dibujos
        for (i = 0; i < 4096; i = i + 1) begin
            m_dib[i] = 8'((i * 97 + (i >> 4) * 13) & 8'hFF);
            wr(14'h2000 + i, m_dib[i]);
        end
        // texto y colores (algunos con letra o fondo 0: transparente)
        for (i = 0; i < 2400; i = i + 1) begin
            m_letra[i] = 8'((i * 7 + 3) & 8'hFF);
            k = (i * 29 + 5) & 8'hFF;
            if (i % 7 == 0) k = k & 8'hF0;          // fondo transparente
            if (i % 11 == 0) k = k & 8'h0F;         // letra transparente
            m_color[i] = 8'(k);
            wr(14'(2 * i), m_letra[i]);
            wr(14'(2 * i + 1), m_color[i]);
        end
        ctl = 8'h01; arriba = 0;
        ancho = 720; alto = 480;
        cuadro(0, 1, mal, pint); $display("720 x 480: %0d puntos mal, %0d pintados", mal, pint); nerr = nerr + mal + (pint < 100000);
        arriba = 7;
        cuadro(7, 1, mal, pint); $display("720 x 480, fila de arriba 7: %0d puntos mal", mal); nerr = nerr + mal;
        ancho = 640;
        cuadro(7, 1, mal, pint); $display("640 x 480: %0d puntos mal", mal); nerr = nerr + mal;
        ancho = 720; alto = 576; arriba = 29;
        cuadro(29, 1, mal, pint); $display("720 x 576 (PAL), fila de arriba 29: %0d puntos mal", mal); nerr = nerr + mal;
        alto = 480; ctl = 8'h00;
        cuadro(29, 0, mal, pint); $display("apagada: %0d puntos mal, %0d pintados", mal, pint); nerr = nerr + mal + pint;
        if (nerr == 0) $display("CAPA_OK"); else $display("CAPA_ERRORS %0d", nerr);
        $finish;
    end
endmodule

`default_nettype wire
