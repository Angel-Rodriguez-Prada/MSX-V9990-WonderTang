//
// t9990_priority.sv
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

/***************************************************************
 * パレット画面の合成
 ***************************************************************/
module T9990_PRIORITY #(
    parameter           ENABLE_CURSOR_EOR = 1       // V9990TANG: cursor con EOR
) (
    input wire          RESET_n,
    input wire          CLK,
    input wire          DCLK_EN,

    input wire          MUX_VDE,
    input wire          MUX_HDE,

    input wire          P1,             // V9990B6 (25-11-2026): R#27 solo vale en P1 (manual p. 85)
    input wire [1:0]    PRX,            // R#27 b1-b0: la capa B delante desde el punto 64 * PRX
    input wire [1:0]    PRY,            // R#27 b3-b2: la capa B delante desde la linea 64 * PRY (incluida)

    input wire          SP_DISABLE,
    input wire [1:0]    SP_PRI,
    input wire [5:0]    SP_PA,
    input wire          SP_EOR,         // V9990TANG: EOR del cursor (solo en modos Bx)
    input wire          SP_IS_CUR,      // V9990TANG: la capa SP es el cursor (modos Bx)

    input wire          PA_DISABLE,
    input wire [1:0]    PA_PRI,
    input wire [5:0]    PA_PA,

    input wire          PB_DISABLE,
    input wire [1:0]    PB_PRI,
    input wire [5:0]    PB_PA,

    input wire          BP_DISABLE,
    input wire [0:0]    BP_PRI,
    input wire [7:0]    BP_PA,          // V9990 Pro 0.5: 8 bits (paleta de 256); las demas capas, 6
    input wire [5:0]    BDC,

    output reg [7:0]    PA,
    output reg [0:0]    PRI,
    output reg          EOR,            // V9990TANG: XOR 7FFFh de este pixel, alineado con PA/PRI
    output reg          CUR             // V9990TANG: este pixel lo pinta el cursor (opaco), alineado con PA/PRI
);
    // V9990TANG: el EOR del cursor solo vale dentro de la zona activa (openMSX dibuja el cursor sobre la
    // linea del bitmap, sin bordes) y con el cursor habilitado (SPD): con SP_DISABLE la salida del modulo
    // del cursor se congela y podria quedarse a 1. CUR marca los puntos en que gana el cursor opaco (la
    // misma condicion que elige SP_PA abajo); la paleta lo usa para alinear su color (T9990_PALETTE).
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            EOR <= 0;
            CUR <= 0;
        end
        else if(DCLK_EN) begin
            EOR <= (ENABLE_CURSOR_EOR != 0) && MUX_VDE && MUX_HDE && !SP_DISABLE && SP_EOR;
            CUR <= (ENABLE_CURSOR_EOR != 0) && MUX_VDE && MUX_HDE && !SP_DISABLE && SP_IS_CUR && SP_PRI == 2'b00;
        end
    end

    /*
     * V9990B6 (25-11-2026, revision contra el manual de Yamaha, p. 29 y 85): en P1, a la derecha del punto
     * 64 * PRX (PRX != 0) o desde la linea 64 * PRY (PRY != 0) la capa B va delante y la A detras. Son
     * coordenadas de pantalla (no dependen del scroll): se cuentan aqui, con el punto que sale. En P2 la capa
     * va siempre delante. Las capas dan A delante (PRI[1] = 0) y B detras (1); con b_del se cambian.
     */
    logic [9:0] px;
    logic [8:0] py;
    logic       hde_q;
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin px <= 0; py <= 0; hde_q <= 0; end
        else if(DCLK_EN) begin
            hde_q <= MUX_HDE;
            px <= MUX_HDE ? px + 10'd1 : 10'd0;
            if(!MUX_VDE)                py <= 0;
            else if(hde_q && !MUX_HDE)  py <= py + 9'd1;
        end
    end
    wire b_del = P1 && ((PRX != 0 && px[9:6] >= {2'b00, PRX}) || (PRY != 0 && py[8:6] >= {1'b0, PRY}));
    wire [1:0] PA_PRI_e = {PA_PRI[1] ^ b_del, PA_PRI[0]};
    wire [1:0] PB_PRI_e = {PB_PRI[1] ^ b_del, PB_PRI[0]};

    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n)                            PA <= 0;
        else if(DCLK_EN) begin
            if(!MUX_VDE)                            PA <= {2'b00, BDC};
            else if(!MUX_HDE)                       PA <= {2'b00, BDC};
            else if(!SP_DISABLE && SP_PRI == 2'b00) PA <= {2'b00, SP_PA};   // スプライト全面
            else if(!PA_DISABLE && PA_PRI_e == 2'b00) PA <= {2'b00, PA_PA};   // P1A/P2
            else if(!PB_DISABLE && PB_PRI_e == 2'b00) PA <= {2'b00, PB_PA};   // P1B
            else if(!SP_DISABLE && SP_PRI == 2'b10) PA <= {2'b00, SP_PA};   // スプライト背面
            else if(!PA_DISABLE && PA_PRI_e == 2'b10) PA <= {2'b00, PA_PA};   // P1A/P2
            else if(!PB_DISABLE && PB_PRI_e == 2'b10) PA <= {2'b00, PB_PA};   // P1B
            else if(!BP_DISABLE && !BP_PRI)         PA <= BP_PA;   // ビットマップ(YAE / BP6 / BP4 / BP2)
            else                                    PA <= {2'b00, BDC};     // バックドロップ
        end
    end

    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n)                            PRI <= 1;
        else if(DCLK_EN) begin
            if(!MUX_VDE)                            PRI <= 0;
            else if(!MUX_HDE)                       PRI <= 0;
            else if(!SP_DISABLE && SP_PRI == 2'b00) PRI <= 0;   // スプライト全面
            else if(!PA_DISABLE && PA_PRI_e == 2'b00) PRI <= 0;   // P1A/P2
            else if(!PB_DISABLE && PB_PRI_e == 2'b00) PRI <= 0;   // P1B
            else if(!SP_DISABLE && SP_PRI == 2'b10) PRI <= 0;   // スプライト背面
            else if(!PA_DISABLE && PA_PRI_e == 2'b10) PRI <= 0;   // P1A/P2
            else if(!PB_DISABLE && PB_PRI_e == 2'b10) PRI <= 0;   // P1B
            else if(!BP_DISABLE && !BP_PRI)         PRI <= 0;   // ビットマップ(YAE / BP6 / BP4 / BP2)
            else                                    PRI <= 1;   // バックドロップ
        end
    end
endmodule

`default_nettype wire
