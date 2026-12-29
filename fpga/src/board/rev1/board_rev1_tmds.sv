//
// board_rev1_tmds.sv
//
// BSD 3-Clause License
// 
// Copyright (c) 2024, Shinobu Hashimoto
// 
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions are met:
// 
// 1. Redistributions of source code must retain the above copyright notice, this
//    list of conditions and the following disclaimer.
// 
// 2. Redistributions in binary form must reproduce the above copyright notice,
//    this list of conditions and the following disclaimer in the documentation
//    and/or other materials provided with the distribution.
// 
// 3. Neither the name of the copyright holder nor the names of its
//    contributors may be used to endorse or promote products derived from
//    this software without specific prior written permission.
// 
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
// AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
// IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
// DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
// FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
// DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
// SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
// CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
// OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
// OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//

`default_nettype none

/***********************************************************************
 * rev1 基板用 TMDS 出力モジュール
 *
 * V9990TANG: con IN.PAL = 0 la salida es la de tnCart (720x480 visibles en
 * 855 x 524 a 27 MHz, DE en las lineas 35-514), bit a bit. Con IN.PAL = 1
 * (cuadro de 313 lineas del V9990, 626 lineas de salida) la ventana de DE
 * pasa a 576 lineas (V_ACTIVE_PAL) desde la linea V_SYNC + V_BACKPORCH_PAL
 * = 42 hasta la 617 (8 lineas de portico delantero). La zona de borde e
 * imagen del V9990 PAL son 41 + 212 + 37 = 290 lineas (openMSX,
 * V9990DisplayTiming.hh, displayPAL_MCLK) que, con el mismo arranque que el
 * NTSC del tiny9990 (3 de sincronismo + 15 de borrado: la linea 18), son las
 * lineas 18-307 de entrada; el upscan muestra la linea k de entrada en las
 * de salida 2(k+2) y 2(k+2)+1, asi que salen en las 40-619 y la ventana
 * 42-617 las centra quitando 2 arriba y 2 abajo. Ver docs/notas/video.md.
 * IN.PAL se toma una vez por cuadro, en la linea V_PAL_LATCH = 20: el
 * upscan lo cambia al acabar su VSYNC de entrada, hacia la linea 6.
 ***********************************************************************/
module BOARD_REV1_TMDS_OUT #(
    parameter           V_ACTIVE = 480,
    parameter           V_SYNC = 2,
    parameter           V_BACKPORCH = 33,
    parameter           V_ACTIVE_PAL = 576,
    parameter           V_BACKPORCH_PAL = 40,
    parameter           V_PAL_LATCH = 20,       // linea en la que se toma IN.PAL: > 7 y < V_SYNC + V_BACKPORCH
    parameter           H_ACTIVE = 720,
    parameter           H_SYNC = 62,
    parameter           H_BACKPORCH = 7,
    parameter           HSCN_SALIDA = 0,        // V9990B6: ver VIDEO_UPSCAN (2 = B: 640x480 nativo en B5/B6)
    parameter           TEXTO = 0,              // V9990B6: 1 = el texto del MSX encima (MSX_TEXTO, msx_texto.sv)
    parameter           CAPA = 0                // V9990 Pro (fase 5): 1 = la capa transparente encima (PRO_CAPA, pro_capa.sv)
)(
    input  wire         RESET_n,
    VIDEO_IF.IN         IN,

    input  wire         TMDS_READY,
    input  wire         CLK_S,
    input  wire         CLK_P,
    output wire         TMDS_CLKP,
    output wire         TMDS_CLKN,
    output wire [2:0]   TMDS_DATAP,
    output wire [2:0]   TMDS_DATAN,

    // V9990B6: el texto del MSX (solo con TEXTO = 1; si no, sin conectar)
    output wire [13:0]  TX_VRAM_A,
    input  wire [7:0]   TX_VRAM_D,
    input wire [255:0] TX_SOMBRA,      // registros de MSX_VDP_SOMBRA, empaquetados en el top

    // V9990 Pro (fase 5): escrituras de la capa transparente (CLK_BASE; ver t9990_port.sv)
    input wire          CAPA_CLK,
    input wire [39:0]   CAPA_IN
);
    /***************************************************************
     * 
     ***************************************************************/
    logic [$bits(IN.R)-1:0]  in_r;
    logic [$bits(IN.G)-1:0]  in_g;
    logic [$bits(IN.B)-1:0]  in_b;
    logic                    in_hs_n;
    logic                    in_vs_n;
    logic                    in_pal;

    always_ff @(posedge IN.DCLK) begin
        in_r <= IN.R;
        in_g <= IN.G;
        in_b <= IN.B;
        in_hs_n <= IN.HS_n;
        in_vs_n <= IN.VS_n;
        in_pal <= IN.PAL;
    end

    /***************************************************************
     * HSYNC の検出
     ***************************************************************/
    logic prev_hs;
    always_ff @(posedge CLK_P or negedge TMDS_READY) begin
        if(!TMDS_READY) prev_hs <= 1;
        else            prev_hs <= in_hs_n;
    end

    /***************************************************************
     * VSYNC の検出
     ***************************************************************/
    logic prev_vs;
    always_ff @(posedge CLK_P or negedge TMDS_READY) begin
        if(!TMDS_READY) prev_vs <= 1;
        else            prev_vs <= in_vs_n;
    end

    /***************************************************************
     * クロックのカウント
     ***************************************************************/
    logic [9:0] h_cnt;
    always_ff @(posedge CLK_P or negedge TMDS_READY) begin
        if(!TMDS_READY) begin
            h_cnt <= 0;
        end
        else if(prev_hs && !in_hs_n) begin
            h_cnt <= 0;
        end
        else begin
            h_cnt <= h_cnt + 1'd1;
        end
    end

    logic [9:0] v_cnt;
    always_ff @(posedge CLK_P or negedge TMDS_READY) begin
        if(!TMDS_READY) begin
            v_cnt <= 0;
        end
        else if(prev_vs && !in_vs_n) begin
            v_cnt <= 0;
        end
        else if(prev_hs && !in_hs_n) begin
            v_cnt <= v_cnt + 1'd1;
        end
    end

    /***************************************************************
     * 輝度信号の遅延
     ***************************************************************/
    localparam DLY_COUNT = 1;
    reg [$bits(in_r)-1:0] delay_r[0:DLY_COUNT-1];
    reg [$bits(in_g)-1:0] delay_g[0:DLY_COUNT-1];
    reg [$bits(in_b)-1:0] delay_b[0:DLY_COUNT-1];
    BOARD_REV1_TMDS_OUT_DELAY u_dly0_r (.CLK(CLK_P), .IN(in_r), .OUT(delay_r[0]));
    BOARD_REV1_TMDS_OUT_DELAY u_dly0_g (.CLK(CLK_P), .IN(in_g), .OUT(delay_g[0]));
    BOARD_REV1_TMDS_OUT_DELAY u_dly0_b (.CLK(CLK_P), .IN(in_b), .OUT(delay_b[0]));

    /***************************************************************
     * PAL del cuadro: se toma durante la linea V_PAL_LATCH (despues
     * de que el upscan lo actualice, hacia la linea 6, y antes del
     * primer DE, linea 35) y no cambia hasta el cuadro siguiente
     ***************************************************************/
    logic frame_pal;
    always_ff @(posedge CLK_P or negedge TMDS_READY) begin
        if(!TMDS_READY)                     frame_pal <= 0;
        else if(v_cnt == 10'(V_PAL_LATCH))  frame_pal <= in_pal;
    end

    // Ventana vertical de DE: NTSC [V_SYNC+V_BACKPORCH, +V_ACTIVE) como en tnCart; PAL [V_SYNC+V_BACKPORCH_PAL, +V_ACTIVE_PAL)
    // V9990B6: en B5/B6 (IN.HSCAN) el upscan saca la linea de entrada k en la de salida k + 2 (sin doblar):
    // la imagen de B6 (lineas 35-514 de entrada) en las 37-516; la ventana, 2 lineas mas abajo. Horizontal:
    // con B, 640 puntos tras 96 de sincronismo y 48 de portico (640x480@60 de VESA)
    wire       hscn       = IN.HSCAN;
    wire       hscn_b     = (HSCN_SALIDA == 2) && hscn;
    wire [9:0] v_de_start = frame_pal ? 10'(V_SYNC+V_BACKPORCH_PAL) : hscn ? 10'(V_SYNC+V_BACKPORCH+2) : 10'(V_SYNC+V_BACKPORCH);
    wire [9:0] v_de_end   = frame_pal ? 10'(V_SYNC+V_BACKPORCH_PAL+V_ACTIVE_PAL) : hscn ? 10'(V_SYNC+V_BACKPORCH+2+V_ACTIVE) : 10'(V_SYNC+V_BACKPORCH+V_ACTIVE);
    wire [9:0] h_de_start = hscn_b ? 10'(96+48-1) : 10'(H_SYNC+H_BACKPORCH-1);
    wire [9:0] h_de_end   = hscn_b ? 10'(96+48+640-1) : 10'(H_SYNC+H_BACKPORCH+H_ACTIVE-1);
    wire [9:0] h_sync_w   = hscn_b ? 10'd96 : 10'(H_SYNC);

    /***************************************************************
     * DE 信号の生成
     ***************************************************************/
    logic de;
    always_ff @(posedge CLK_P or negedge TMDS_READY) begin
        if(!TMDS_READY) de <= 00;
        else            de <= (v_cnt >= v_de_start) && (v_cnt < v_de_end) &&
                              (h_cnt >= h_de_start) && (h_cnt < h_de_end);
    end

    /***************************************************************
     * HSYNC 信号の生成
     ***************************************************************/
    logic hs;
    always_ff @(posedge CLK_P or negedge TMDS_READY) begin
        if(!TMDS_READY) hs <= 0;
        else            hs <= h_cnt >= 0 && h_cnt < h_sync_w;
    end

    /***************************************************************
     * VSYNC 信号の生成
     ***************************************************************/
    logic vs;
    always_ff @(posedge CLK_P or negedge TMDS_READY) begin
        if(!TMDS_READY) vs <= 0;
        else            vs <= v_cnt >= 0 && v_cnt < V_SYNC;
    end

    /***************************************************************
     * TMDS へ出力
     ***************************************************************/
    /***************************************************************
     * V9990B6: el texto del MSX encima (TEXTO = 1). MSX_TEXTO saca el
     * punto un ciclo despues de recibir su posicion, como de (registrado
     * desde h_cnt): con H = h_cnt - h_de_start el punto H = 0 sale con el
     * primer DE, alineado con delay_r/g/b.
     ***************************************************************/
    logic       tx_en;
    logic [7:0] tx_r, tx_g, tx_b;
    generate if(TEXTO) begin : g_texto
        wire signed [11:0] tx_h = $signed({2'b00, h_cnt}) - $signed({2'b00, h_de_start});
        wire signed [11:0] tx_v = $signed({2'b00, v_cnt}) - $signed({2'b00, v_de_start});
        wire tx_vsync = (v_cnt == 10'd0) && (h_cnt == 10'd0);
        MSX_TEXTO u_texto (
            .CLK        (CLK_P),
            .RESET_n    (TMDS_READY),
            .VSYNC      (tx_vsync),
            .H          (tx_h),
            .V          (tx_v),
            .ANCHO      (hscn_b ? 11'd640 : 11'(H_ACTIVE)),
            .ALTO       (frame_pal ? 11'(V_ACTIVE_PAL) : 11'(V_ACTIVE)),
            .VRAM_A     (TX_VRAM_A),
            .VRAM_D     (TX_VRAM_D),
            .R0 (TX_SOMBRA[  7:  0]), .R1 (TX_SOMBRA[ 15:  8]), .R2 (TX_SOMBRA[ 23: 16]), .R3 (TX_SOMBRA[ 31: 24]),
            .R4 (TX_SOMBRA[ 39: 32]), .R7 (TX_SOMBRA[ 47: 40]), .R8 (TX_SOMBRA[ 55: 48]), .R9 (TX_SOMBRA[ 63: 56]),
            .R10(TX_SOMBRA[ 71: 64]), .R12(TX_SOMBRA[ 79: 72]), .R13(TX_SOMBRA[ 87: 80]), .R23(TX_SOMBRA[ 95: 88]),
            .R13_TGL    (TX_SOMBRA[96]),
            .PALETA     (TX_SOMBRA[240:97]),
            .CTL_MODO   (TX_SOMBRA[242:241]),
            .CTL_X      (TX_SOMBRA[248:243]),
            .CTL_Y      (TX_SOMBRA[254:249]),
            .V9990_DISP (TX_SOMBRA[255]),
            .EN         (tx_en),
            .OR         (tx_r),
            .OG         (tx_g),
            .OB         (tx_b)
        );
    end
    else begin : g_sin_texto
        assign TX_VRAM_A = 0;
        assign tx_en = 0;
        assign tx_r = 0;
        assign tx_g = 0;
        assign tx_b = 0;
    end
    endgenerate
    /***************************************************************
     * V9990 Pro (fase 5): la capa transparente encima de todo (CAPA = 1),
     * con la misma posicion y el mismo retraso que el texto del MSX
     ***************************************************************/
    logic       cp_en;
    logic [7:0] cp_r, cp_g, cp_b;
    generate if(CAPA) begin : g_capa
        wire signed [11:0] cp_h = $signed({2'b00, h_cnt}) - $signed({2'b00, h_de_start});
        wire signed [11:0] cp_v = $signed({2'b00, v_cnt}) - $signed({2'b00, v_de_start});
        wire cp_vsync = (v_cnt == 10'd0) && (h_cnt == 10'd0);
        PRO_CAPA u_capa (
            .CLK_W      (CAPA_CLK),
            .W_EN       (CAPA_IN[22]),
            .W_A        (CAPA_IN[21:8]),
            .W_D        (CAPA_IN[7:0]),
            .CTL        (CAPA_IN[30:23]),
            .ARRIBA     (CAPA_IN[35:31]),
            .CLK        (CLK_P),
            .RESET_n    (TMDS_READY),
            .VSYNC      (cp_vsync),
            .H          (cp_h),
            .V          (cp_v),
            .ANCHO      (hscn_b ? 11'd640 : 11'(H_ACTIVE)),
            .ALTO       (frame_pal ? 11'(V_ACTIVE_PAL) : 11'(V_ACTIVE)),
            .EN         (cp_en),
            .OR         (cp_r),
            .OG         (cp_g),
            .OB         (cp_b)
        );
    end
    else begin : g_sin_capa
        assign cp_en = 0;
        assign cp_r = 0;
        assign cp_g = 0;
        assign cp_b = 0;
    end
    endgenerate
    wire [7:0] out_r = cp_en ? cp_r : tx_en ? tx_r : delay_r[DLY_COUNT-1];
    wire [7:0] out_g = cp_en ? cp_g : tx_en ? tx_g : delay_g[DLY_COUNT-1];
    wire [7:0] out_b = cp_en ? cp_b : tx_en ? tx_b : delay_b[DLY_COUNT-1];

    DVI_TX_Top DVI_TX_Top_inst
    (
        .I_rst_n        (TMDS_READY          ),
        .I_serial_clk   (CLK_S               ),
        .I_rgb_clk      (CLK_P               ),
        .I_rgb_vs       (vs                  ),
        .I_rgb_hs       (hs                  ),
        .I_rgb_de       (de                  ), 
        .I_rgb_r        (out_r               ),
        .I_rgb_g        (out_g               ),  
        .I_rgb_b        (out_b               ),  
        .O_tmds_clk_p   (TMDS_CLKP           ),
        .O_tmds_clk_n   (TMDS_CLKN           ),
        .O_tmds_data_p  (TMDS_DATAP          ),
        .O_tmds_data_n  (TMDS_DATAN          )
    );

endmodule

// 信号の1clk遅延
module BOARD_REV1_TMDS_OUT_DELAY (
    input wire CLK,
    input wire [7:0] IN,
    output reg [7:0] OUT
);
    always_ff @(posedge CLK) begin
        OUT <= IN;
    end
endmodule

`default_nettype wire
