//
// pro_ventanas.sv -- V9990 Pro Escritorio: ventanas por hardware (docs/pro-ventanas.md en C:\msx-v9990\docs)
//
// Copyright (c) 2026 Angel Rodriguez Prada. Licencia MIT.
//
// 16 entradas (ventanas, menus, avisos...), cada una con su imagen entera en la VRAM. Al sacar la imagen
// en B5/B6, en cada palabra de la linea (8 puntos; 16 a 2 bpp) se lee la palabra de la ventana mas alta
// que cubre ese sitio, o la del fondo si no hay ninguna: una sola lectura por sitio, como sin ventanas.
//
// Como:
//  - durante cada linea se prepara el mapa de la siguiente: 128 columnas (una por palabra), cada una con
//    la entrada que se ve (o ninguna). Se pintan las entradas de abajo arriba (la de arriba gana). Dos
//    mapas: con uno se lee la linea de ahora mientras se prepara el otro; se cambian al empezar la linea
//    (cuando cambia LINE). La linea siguiente es LINE + 1, o la 0 en el borrado (VR);
//  - al leer la palabra n (n = lecturas desde START), el mapa da la entrada e y la tabla, su
//    desplazamiento: X = n * puntos + (X de la imagen - X en pantalla), Y = LINE + (Y de la imagen -
//    Y en pantalla), y su banco. Se recalcula en cada ciclo (tres etapas) y la lectura siguiente llega
//    20 ciclos despues como poco.
//
// Registros (los escribe T9990_PRO; solo escritura):
//  E#80 entrada (0-15); E#81-E#93 sus datos (X, Y en pantalla con signo; ancho, alto; X, Y de su imagen;
//  banco): al escribir E#93 se aplica la entrada entera. E#95 cuantas hay en la lista; E#96-E#103 la
//  lista de arriba abajo, 4 bits por entrada (E#96 bits 7-4, la de arriba).
//

`default_nettype none

module T9990_PRO_VENTANAS (
    input  wire             RESET_n,
    input  wire             CLK,
    input  wire             SRS,            // reset del V9990
    input  wire             ON,             // desbloqueada, E#13 bit 2 y B5/B6
    input  wire             E_WR,           // escritura de E#E_IDX = E_DAT
    input  wire [7:0]       E_IDX,
    input  wire [7:0]       E_DAT,
    input  wire [1:0]       CLRM,
    T9990_PRO_VEN_IF.PRO    VEN
);
    // ---- registros ----
    logic [3:0]  r_ent;
    logic [7:0]  r_b [81:93];
    logic [4:0]  r_cnt;
    logic [63:0] r_orden;                   // r_orden[63:60] la de arriba
    logic        r_apl;                     // aplicar la entrada (E#93 escrito)
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            r_ent <= 0; r_cnt <= 0; r_orden <= 0; r_apl <= 0;
            for(int i = 81; i <= 93; i++) r_b[i] <= 0;
        end
        else if(SRS) begin
            r_cnt <= 0; r_apl <= 0;
        end
        else begin
            r_apl <= 0;
            if(E_WR) begin
                if(E_IDX == 8'd80) r_ent <= E_DAT[3:0];
                if(E_IDX >= 8'd81 && E_IDX <= 8'd93) r_b[E_IDX] <= E_DAT;
                if(E_IDX == 8'd93) r_apl <= 1;
                if(E_IDX == 8'd95) r_cnt <= (E_DAT[4:0] > 5'd16) ? 5'd16 : E_DAT[4:0];
                if(E_IDX >= 8'd96 && E_IDX <= 8'd103) r_orden[(8'd103 - E_IDX) * 8 +: 8] <= E_DAT;
            end
        end
    end
    // la entrada escrita, con lo que se necesita ya calculado
    wire signed [12:0] f_wx  = $signed({r_b[82][3], r_b[82][3:0], r_b[81]});    // X con signo (12 bits)
    wire signed [12:0] f_wy  = $signed({r_b[84][3], r_b[84][3:0], r_b[83]});
    wire        [12:0] f_w   = {2'b00, r_b[86][2:0], r_b[85]};
    wire        [12:0] f_h   = {1'b0,  r_b[88][3:0], r_b[87]};
    wire        [10:0] f_vx  = {r_b[90][2:0], r_b[89]};
    wire        [11:0] f_vy  = {r_b[92][3:0], r_b[91]};
    logic        [3:0] a_ent;
    logic              a_we;
    logic signed [12:0] a_wx, a_xe, a_wy, a_ye;
    logic        [10:0] a_dx;
    logic        [12:0] a_dy;
    logic         [1:0] a_bank;
    logic               a_ok;
    always_ff @(posedge CLK) begin
        a_we   <= r_apl;
        a_ent  <= r_ent;
        a_wx   <= f_wx;
        a_xe   <= f_wx + $signed(f_w);                      // X final (sin incluir)
        a_wy   <= f_wy;
        a_ye   <= f_wy + $signed(f_h);
        a_dx   <= f_vx - f_wx[10:0];                        // X de la imagen - X en pantalla
        a_dy   <= {1'b0, f_vy} - f_wy[12:0];
        a_bank <= r_b[93][1:0];
        a_ok   <= (f_w != 13'd0) && (f_h != 13'd0);
    end
    // tabla para preparar el mapa (geometria) y tabla para leer (desplazamientos)
    logic [52:0] t_geo [0:15];              // ok, wx, xe, wy, ye
    logic [25:0] t_des [0:15];              // dx, dy, banco
    always_ff @(posedge CLK) if(a_we) begin
        t_geo[a_ent] <= {a_ok, a_wx, a_xe, a_wy, a_ye};
        t_des[a_ent] <= {a_dx, a_dy, a_bank};
    end

    // ---- el mapa de la linea siguiente ----
    wire       c16 = (CLRM == T9990_REG::CLRM_2BPP);    // columnas de 16 puntos (a 2 bpp)
    logic [4:0] mapa [0:255];               // {mapa, columna}: {vale, entrada}
    logic       m_sel;                      // el mapa que se lee (el otro se prepara)
    logic [9:0] lin_ant;
    logic [9:0] obj;                        // la linea que se prepara
    typedef enum logic [2:0] { P_NADA, P_BORRA, P_ENT, P_LEE, P_MIRA, P_PINTA } pstate_t;
    pstate_t     p;
    logic [6:0]  p_col, p_c1;
    logic [4:0]  p_pos;                     // posicion en la lista (de abajo arriba)
    logic [3:0]  p_e;
    logic [52:0] p_g;
    // la posicion k de la lista (0 = arriba) esta en r_orden[(15 - k) * 4 +: 4]; se pinta de abajo arriba,
    // k = 15 - p_pos con p_pos de 16 - cnt (k = cnt - 1) a 15 (k = 0)
    wire  [3:0]  p_e_pos = r_orden[p_pos[3:0] * 4 +: 4];
    // de la geometria leida: dentro de la linea y las columnas
    wire               g_ok = p_g[52];
    wire signed [12:0] g_wx = p_g[51:39];
    wire signed [12:0] g_xe = p_g[38:26];
    wire signed [12:0] g_wy = p_g[25:13];
    wire signed [12:0] g_ye = p_g[12:0];
    wire signed [12:0] lin_s = $signed({3'b000, obj});
    wire signed [12:0] g_c0 = c16 ? (g_wx >>> 4) : (g_wx >>> 3);
    wire signed [12:0] g_c1 = c16 ? ((g_xe - 13'sd1) >>> 4) : ((g_xe - 13'sd1) >>> 3);
    logic m_we;
    logic [7:0] m_wa;
    logic [4:0] m_wd;
    always_ff @(posedge CLK) if(m_we) mapa[m_wa] <= m_wd;

    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            p <= P_NADA; m_sel <= 0; lin_ant <= 0; obj <= 0; m_we <= 0;
            p_col <= 0; p_c1 <= 0; p_pos <= 0; p_e <= 0;
        end
        else begin
            m_we <= 0;
            lin_ant <= VEN.LINE;
            if(VEN.LINE != lin_ant) begin
                // empieza una linea: se lee el mapa preparado y se prepara el de la siguiente
                m_sel <= !m_sel;
                obj   <= VEN.VR ? 10'd0 : VEN.LINE + 10'd1;
                p     <= P_BORRA; p_col <= 0;
            end
            else case(p)
                P_BORRA: begin
                    m_we <= 1; m_wa <= {!m_sel, p_col}; m_wd <= 5'd0;
                    p_col <= p_col + 7'd1;
                    if(p_col == 7'd127) begin p <= P_ENT; p_pos <= 5'd16 - r_cnt; end
                end
                P_ENT: begin                                    // la entrada siguiente (de abajo arriba)
                    if(p_pos == 5'd16) p <= P_NADA;
                    else begin p_e <= p_e_pos; p <= P_LEE; end
                end
                P_LEE:  begin p_g <= t_geo[p_e]; p <= P_MIRA; end
                P_MIRA: begin
                    p_pos <= p_pos + 5'd1;
                    if(g_ok && lin_s >= g_wy && lin_s < g_ye && g_c1 >= 13'sd0 && g_c0 <= 13'sd127 && g_c0 <= g_c1) begin
                        p_col <= (g_c0 < 13'sd0) ? 7'd0 : g_c0[6:0];
                        p_c1  <= (g_c1 > 13'sd127) ? 7'd127 : g_c1[6:0];
                        p <= P_PINTA;
                    end
                    else p <= P_ENT;
                end
                P_PINTA: begin
                    m_we <= 1; m_wa <= {!m_sel, p_col}; m_wd <= {1'b1, p_e};
                    p_col <= p_col + 7'd1;
                    if(p_col == p_c1) p <= P_ENT;
                end
                default: ;
            endcase
        end
    end

    // ---- la lectura: la palabra n ----
    logic [6:0]  n;
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n)        n <= 0;
        else if(VEN.START)  n <= 0;
        else if(VEN.REQ && n != 7'd127) n <= n + 7'd1;
    end
    logic [4:0]  l_m;
    logic [25:0] l_d;
    logic [6:0]  l_n1, l_n2;
    always_ff @(posedge CLK) begin
        l_m  <= mapa[{m_sel, n}];
        l_n1 <= n;
        l_d  <= t_des[l_m[3:0]];
        l_n2 <= l_n1;
    end
    logic l_v2;
    always_ff @(posedge CLK) l_v2 <= l_m[4];
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin VEN.OVR <= 0; VEN.X <= 0; VEN.Y <= 0; VEN.BANK <= 0; end
        else begin
            VEN.OVR  <= ON && l_v2;
            VEN.X    <= (c16 ? {l_n2, 4'b0000} : {1'b0, l_n2, 3'b000}) + l_d[25:15];
            VEN.Y    <= {3'b000, VEN.LINE} + l_d[14:2];
            VEN.BANK <= l_d[1:0];
        end
    end
endmodule

`default_nettype wire
