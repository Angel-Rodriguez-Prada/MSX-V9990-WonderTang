// tb_t9990_core.sv -- banco del core T9990 (fpga/v9990/tiny9990) con los
// enables y la VRAM de la WonderTANG: el UMA real de tnCart a DIV = 30 (21,6 /
// 14,4 / 25,2 MHz y una ranura de VRAM cada 20 ciclos, 2 ciclos despues del
// enable de 21 MHz) y un modelo ciclo a ciclo de sdram.sv (tb_vram_uma.sv).
// Derivado de tb_t9990_timing.sv del MSXimus Z (mismo autor): se sustituyen el
// generador de enables de la Zynq (/4, /6, /16) y su VRAM de mentira, se quitan
// la cache AXI y el stall, y se anaden las pruebas del hito 2/7 del V9990TANG.
//
// Pruebas (plusargs; se corren con run_t9990_core.sh):
//   (siempre)  geometria medida en DCLK_EN como la muestrea el upscan: puntos
//              y ciclos de CLK por linea, lineas y ciclos por cuadro, anchos de
//              HS/VS, ventana de DE (HD && VD registrado en DCLK_EN, como el
//              selector), PAL, EO/IL, fase de DCLK_EN, latencia de la VRAM y
//              ranuras perdidas (cuenta de la asercion de t9990_ram.sv).
//              +R6= +R7= +MCS=1 +R16= (hex) +FRAMES=
//              +VIDDUMP=f vuelca la salida de video de los cuadros medidos
//              (prueba hito1: compilado con +define+CORE_HITO1 el banco
//              instancia el core del hito 1, sin PAL ni parametros)
//   +BLIT=1    motor de comandos en B1 8 bpp (LMMV/LMMM/LMMC/PSET/LINE/POINT/
//              LMCM + coherencia P#0) -> BLIT_OK
//   +PORTS=1   lecturas de P#4, P#7, P#8-P#11 (ROM kanji) y P#12-P#15 -> FFh
//              como openMSX -> PORTS_OK
//   +EOR=1     cursores sobre un fondo conocido, semantica de openMSX: B1 BD16
//              (EOR, CC, solapes, oculto, R#28, fuera de pantalla, Y con vuelta
//              por arriba), B1 BD16 entrelazado (los dos campos), B1 BP4 y el
//              overscan B2 BP4 en NTSC y PAL -> EOR_OK
//   +HPOS=1    diagnostico (no falla): que punto del bitmap sale en el primer
//              punto de la imagen con el scroll a 0
//   +R16T=1    R#16: desplazamiento de la imagen (ventana) frente al
//              sincronismo en B1/B3/B2/B4, NTSC y PAL -> R16_OK
//   +R16CHG=1  R#16 cambiado en marcha (cruzando el limite del cuadro de
//              sincronismo) en B1 entrelazado, B4 PAL entrelazado y B5: el
//              sincronismo no cambia nunca (cuadros y lineas exactos), la
//              ventana se reajusta en su borrado -> R16CHG_OK
//   +PALT=1    cuadro PAL de 313 lineas en B1 y B2 y vuelta a NTSC -> PALT_OK
//   +BDBP=1    puntos transparentes (indice 0) de BP4 desde el reset y despues
//              de BD16: color de fondo (R#15) -> BDBP_OK
//   +CMMC=1    CMMC a 2/4/8/16 bpp (8 pixeles por byte de P#2, bits seguidos entre
//              filas, sobrantes tirados, ningun byte de mas) contra el modelo del
//              manual y de openMSX; con +P2NOTR=1 los bytes se mandan sin mirar TR
//              (SymbOS G9K) y ademas un LMMC 16x2 seguido y R#6 -> comando/P#0
//              inmediato -> CMMC_OK (y P2NOTR_OK)
//   +CMMM=1    CMMM a 2/4/8/16 bpp (bytes de la VRAM lineal desde SA, SA en las 4
//              posiciones de la palabra, lecturas contadas) -> CMMM_OK
//   +ORDEN=1   orden de los bytes del color a 16 bpp (R#48 = byte bajo = direccion
//              par) en LMMV/LMMC/PSET/LINE/LMCM/SRCH/CMMC y CMMM con SA = 7FFFEh
//              a 8 bpp (vuelta de 512 KB) -> ORDEN_OK
//   +YCC=1     YJK y YUV en B1 contra el modelo de openMSX (grupo de 4 pixeles de
//              la VRAM), con el desfase calibrado con BD8 -> YCC_OK
//   +REPLAY=f  traza de openMSX (mk_replay.py) con +VRAMOUT=f volcado de la VRAM
//   +CH0=1     carga en el canal 0 del UMA (lecturas en todas sus ranuras)
//   +ACKDLY=n  retrasa n ciclos el ACK de la VRAM: la asercion tiene que saltar
//
// Solo Verilator (Icarus no traga los interfaces/modports del core).
// V9990TANG. Copyright (c) 2026, Papipapito. BSD 3-Clause (ver LICENSE).
`timescale 1ns/1ps
module tb_t9990_core;
    parameter ENABLE_PAL        = 1;
    parameter ENABLE_CURSOR_EOR = 1;
    parameter ENABLE_R16        = 1;

    // ------------------------------------------------------------------
    // reloj (108 MHz: el periodo no importa, todo se mide en ciclos)
    // ------------------------------------------------------------------
    reg clk = 0; always #4.63 clk = ~clk;
    reg rst_n = 0;
    integer ackdly = 0;
    reg ch0 = 0;

    // ------------------------------------------------------------------
    // core + VRAM por el UMA
    // ------------------------------------------------------------------
    reg csr_n = 1, csw_n = 1; reg [3:0] mode = 4'd0; reg [7:0] cd_in = 8'd0;
    wire [7:0] cd_out; wire wait_n, int0_n, int1_n, dreq_n, vmreq_n;
    wire ram_oe_n, ram_we_n, ram_rfsh_n; wire [20:0] ram_addr; wire [31:0] ram_din; wire [2:0] ram_din_size;
    wire [31:0] ram_dout, ram_dout2; wire ram_ack_n, ram_req;
    wire clk21_en, clk14_en, clk25_en;
    wire hs, vs, dclk_en, il, eo, ys, hscn, pal; wire [4:0] r, g, b; wire [2:0] reso;

    TB_VRAM_UMA u_vram (
        .RESET_n(rst_n), .CLK(clk), .CH0_LOAD(ch0), .ACK_DELAY(ackdly),
        .CLK21M_EN(clk21_en), .CLK14M_EN(clk14_en), .CLK25M_EN(clk25_en),
        .RAM_REQ(ram_req), .RAM_OE_n(ram_oe_n), .RAM_WE_n(ram_we_n), .RAM_RFSH_n(ram_rfsh_n),
        .RAM_ADDR(ram_addr), .RAM_DIN(ram_din), .RAM_DIN_SIZE(ram_din_size),
        .RAM_DOUT(ram_dout), .RAM_DOUT2(ram_dout2), .RAM_ACK_n(ram_ack_n));

`ifndef CORE_HITO1
    T9990 #(
        .ENABLE_PAL(ENABLE_PAL), .ENABLE_CURSOR_EOR(ENABLE_CURSOR_EOR), .ENABLE_R16(ENABLE_R16)
    ) dut (
        .RESET_n(rst_n), .CLK(clk),
        .CLK_21M_EN(clk21_en), .CLK_14M_EN(clk14_en), .CLK_25M_EN(clk25_en),
        .CSR_n(csr_n), .CSW_n(csw_n), .MODE(mode), .CD_IN(cd_in), .CD_OUT(cd_out),
        .WAIT_n(wait_n), .INT0_n(int0_n), .INT1_n(int1_n), .DREQ_n(dreq_n), .VMREQ_n(vmreq_n),
        .RAM_REQ(ram_req), .RAM_ACK_n(ram_ack_n),
        .RAM_OE_n(ram_oe_n), .RAM_WE_n(ram_we_n), .RAM_RFSH_n(ram_rfsh_n),
        .RAM_ADDR(ram_addr), .RAM_DIN(ram_din), .RAM_DIN_SIZE(ram_din_size), .RAM_DOUT(ram_dout), .RAM_DOUT2(ram_dout2),
        .HS(hs), .VS(vs), .R(r), .G(g), .B(b), .Ys(ys), .DCLK_EN(dclk_en),
        .RESO(reso), .HSCN(hscn), .IL(il), .EO(eo), .PAL(pal));
`else
    // +define+CORE_HITO1: el core del hito 1 (tiny9990 de tnCart sin parches, con char -> chr para que
    // compile aqui), sin la salida PAL ni los parametros: solo para la prueba hito1 de run_t9990_core.sh
    T9990 dut (
        .RESET_n(rst_n), .CLK(clk),
        .CLK_21M_EN(clk21_en), .CLK_14M_EN(clk14_en), .CLK_25M_EN(clk25_en),
        .CSR_n(csr_n), .CSW_n(csw_n), .MODE(mode), .CD_IN(cd_in), .CD_OUT(cd_out),
        .WAIT_n(wait_n), .INT0_n(int0_n), .INT1_n(int1_n), .DREQ_n(dreq_n), .VMREQ_n(vmreq_n),
        .RAM_REQ(ram_req), .RAM_ACK_n(ram_ack_n),
        .RAM_OE_n(ram_oe_n), .RAM_WE_n(ram_we_n), .RAM_RFSH_n(ram_rfsh_n),
        .RAM_ADDR(ram_addr), .RAM_DIN(ram_din), .RAM_DIN_SIZE(ram_din_size), .RAM_DOUT(ram_dout),
        .HS(hs), .VS(vs), .R(r), .G(g), .B(b), .Ys(ys), .DCLK_EN(dclk_en),
        .RESO(reso), .HSCN(hscn), .IL(il), .EO(eo));
    assign pal = 1'b0;
`endif

    // DE como lo usa el selector (HD && VD registrado en DCLK_EN): alineado con R/G/B/HS/VS
`ifdef B6OUT
    // ------------------------------------------------------------------
    // V9990B6 (+define+B6OUT): la salida de video como en la placa, con la salida A (HSCN_SALIDA = 0):
    // Video como en cartridge_v9990.sv, VIDEO_UPSCAN a 27 MHz (CLK / 4) y BOARD_REV1_TMDS_OUT. Captura un
    // cuadro de DE en o6px (lo que entra al DVI_TX).
    // ------------------------------------------------------------------
    reg o_ff1 = 0, o_ff0 = 0;
    always @(posedge clk) begin o_ff1 <= dclk_en; o_ff0 <= o_ff1; end
    wire o_dclk = o_ff1 | o_ff0;
    VIDEO_IF OVideo();
    VIDEO_IF OVideoTmds();
    reg [7:0] o_r = 0, o_g = 0, o_b = 0; reg o_hs = 1, o_vs = 1, o_pal = 0;
    VIDEO::RESOLUTION_t o_reso;
    always @(posedge o_dclk) begin
        o_r <= {r, r[4:2]}; o_g <= {g, g[4:2]}; o_b <= {b, b[4:2]};
        o_hs <= !hs; o_vs <= !vs; o_pal <= pal;
        o_reso <= (reso == 3'd0) ? VIDEO::RESOLUTION_B1 : (reso == 3'd1) ? VIDEO::RESOLUTION_B2 :
                  (reso == 3'd2) ? VIDEO::RESOLUTION_B3 : (reso == 3'd3) ? VIDEO::RESOLUTION_B4 :
                  (reso == 3'd4) ? VIDEO::RESOLUTION_B5 : (reso == 3'd5) ? VIDEO::RESOLUTION_B6 : VIDEO::RESOLUTION_B1;
    end
    assign OVideo.R = o_r; assign OVideo.G = o_g; assign OVideo.B = o_b;
    assign OVideo.HS_n = o_hs; assign OVideo.VS_n = o_vs; assign OVideo.DCLK = o_dclk;
    assign OVideo.RESOLUTION = o_reso; assign OVideo.HSCAN = hscn; assign OVideo.INTERLACE = il;
    assign OVideo.FIELD = eo; assign OVideo.PAL = o_pal;
    reg [1:0] tdiv = 0;
    always @(posedge clk) tdiv <= tdiv + 1'd1;
    wire tclk = tdiv[1];
    VIDEO_UPSCAN #(.ENABLE_SCANLINE(0), .BLEND(1), .HSCN_SALIDA(0)) u_oup (.RESET_n(rst_n), .DCLK(tclk), .IN(OVideo), .OUT(OVideoTmds));
    wire o_tmds_cp, o_tmds_cn; wire [2:0] o_tmds_dp, o_tmds_dn;
    BOARD_REV1_TMDS_OUT #(.HSCN_SALIDA(0)) u_otmds (.RESET_n(rst_n), .IN(OVideoTmds), .TMDS_READY(rst_n), .CLK_S(clk), .CLK_P(tclk),
        .TMDS_CLKP(o_tmds_cp), .TMDS_CLKN(o_tmds_cn), .TMDS_DATAP(o_tmds_dp), .TMDS_DATAN(o_tmds_dn));
    wire       ov_vs = u_otmds.DVI_TX_Top_inst.I_rgb_vs;
    wire       ov_hs = u_otmds.DVI_TX_Top_inst.I_rgb_hs;
    wire       ov_de = u_otmds.DVI_TX_Top_inst.I_rgb_de;
    wire [23:0] ov_c = {u_otmds.DVI_TX_Top_inst.I_rgb_r, u_otmds.DVI_TX_Top_inst.I_rgb_g, u_otmds.DVI_TX_Top_inst.I_rgb_b};
    reg [23:0] o6px [0:479][0:719];
    reg o6_arm = 0, o6_on = 0, o6_done = 0, op_de = 0, op_vs = 0, op_hs = 0;
    integer o6l = -1, o6c = 0, o6_lines = 0, o6_h = 0, o6_hmax = 0;
    always @(posedge tclk) begin
        if (ov_vs && !op_vs) begin
            if (o6_on) begin o6_on = 0; o6_done = 1; end
            else if (o6_arm) begin o6_arm = 0; o6_on = 1; o6l = -1; o6_lines = 0; o6_hmax = 0; end
        end
        if (o6_on) begin
            if (ov_hs && !op_hs) begin if (o6_h > o6_hmax) o6_hmax = o6_h; o6_h = 0; o6_lines = o6_lines + 1; end
            o6_h = o6_h + 1;
            if (ov_de && !op_de) begin o6l = o6l + 1; o6c = 0; end
            if (ov_de) begin if (o6l >= 0 && o6l < 480 && o6c < 720) o6px[o6l][o6c] = ov_c; o6c = o6c + 1; end
        end
        op_de = ov_de; op_vs = ov_vs; op_hs = ov_hs;
    end
    // +B6DBG: traza del bufer de lineas del upscan (rojo) en la linea de entrada 40 y la de salida 42
    integer dbg_on = 0, dbg_inl = 0, dbg_outl = 0, dbg_nw = 0, dbg_nr = 0;
    reg dbg_ihs = 1, dbg_ivs = 1, dbg_ohs = 0, dbg_ovs = 0;
    initial if ($test$plusargs("B6DBG")) dbg_on = 1;
    always @(posedge o_dclk) if (dbg_on && o6_on) begin
        if (dbg_ivs && !o_vs) begin dbg_inl = 0; end else if (dbg_ihs && !o_hs) dbg_inl = dbg_inl + 1;
        dbg_ihs = o_hs; dbg_ivs = o_vs;
        if (dbg_inl == 40 && u_oup.u_buff_r.W_EN && dbg_nw < 16) begin
            $display("    [W] linea %0d: W_ADDR=%0d W_DATA=%02h in_count=%0d", dbg_inl, u_oup.u_buff_r.W_ADDR, u_oup.u_buff_r.W_DATA, u_oup.u_buff_r.in_count);
            dbg_nw = dbg_nw + 1;
        end
    end
    always @(posedge tclk) if (dbg_on && o6_on) begin
        if (ov_vs && !dbg_ovs) dbg_outl = 0; else if (ov_hs && !dbg_ohs) dbg_outl = dbg_outl + 1;
        dbg_ohs = ov_hs; dbg_ovs = ov_vs;
        if (dbg_outl == 42 && u_oup.u_buff_r.OUT_EN && u_oup.u_buff_r.out_count >= 36 && dbg_nr < 16) begin
            $display("    [R] linea %0d: out_count=%0d R_ADDR=%0d R_DATA=%02h OUT=%02h OUT_LINE=%0d", dbg_outl, u_oup.u_buff_r.out_count,
                     u_oup.u_buff_r.R_ADDR, u_oup.u_buff_r.R_DATA, u_oup.u_buff_r.OUT, u_oup.u_buff_r.OUT_LINE);
            dbg_nr = dbg_nr + 1;
        end
    end
`endif

    reg de = 0;
    always @(posedge clk) if (dclk_en) de <= dut.HD && dut.VD;
`ifdef SONDA_BANCO
    reg [1:0] sb_bcpu = 0; integer sb_n = 0, sb_v = 0, sb_r = 0;
    always @(posedge clk) begin
        if (dut.REG.PRO_BCPU != sb_bcpu) begin sb_bcpu = dut.REG.PRO_BCPU; $display("SONDA PRO_BCPU=%0d e21=%02h", sb_bcpu, dut.g_pro.u_pro.pro_e[21]); end
        if (sb_n < 2 && !dut.CPU_MEM.WE_n && dut.CPU_MEM.BANK != 0) begin sb_n++; $display("SONDA CPU_MEM WE banco %0d addr %05h", dut.CPU_MEM.BANK, dut.CPU_MEM.ADDR); end
        if (sb_v < 3 && !dut.VC_MEM.WE_n && dut.VC_MEM.BANK != 0) begin sb_v++; $display("SONDA VC_MEM WE banco %0d addr %05h", dut.VC_MEM.BANK, dut.VC_MEM.ADDR); end
        if (sb_r < 3 && !ram_we_n && ram_addr[20:19] != 0) begin sb_r++; $display("SONDA RAM WE %06h", ram_addr); end
    end
`endif
    // DA como lo usa el selector (!VR && !HR registrado en DCLK_EN): la imagen sin bordes
    reg da = 0;
    always @(posedge clk) if (dclk_en) da <= !dut.STATUS.VR && !dut.STATUS.HR;

    // ------------------------------------------------------------------
    // medidas (muestreo en posedge clk con dclk_en = 1, valores previos al flanco)
    // ------------------------------------------------------------------
    integer clk_cnt = 0;
    always @(posedge clk) clk_cnt <= clk_cnt + 1;

    reg  hs_p = 0, vs_p = 0, de_p = 0, pal_p = 0, eo_p = 0;
    integer dot = 0, line = 0;
    reg  line_valid = 0, frame_valid = 0, meas = 0;
    integer frames_done = 0;
    integer c21_line = 0, clk_line0 = 0, clk_frame0 = 0, hs_in_vs = 0;
    // por linea / cuadro
    integer l_dots_min, l_dots_max, l_clk_min, l_clk_max, l_c21_min, l_c21_max, hsw_min, hsw_max, hsw_cur;
    integer f_lines_min, f_lines_max, f_clk_min, f_clk_max, vsw_min, vsw_max;
    integer de_rise_min, de_rise_max, de_fall_min, de_fall_max, de_first_min, de_first_max, de_last_min, de_last_max;
    integer de_lines_min, de_lines_max, de_lines, de_first, de_last, de_in_line;
    // subidas de DE por cuadro: con R#16 a +8 el borde derecho acaba justo en el fin de linea y DE (que
    // aqui se mide un punto tarde respecto a HS) invade un punto la linea siguiente, que entonces cuenta
    // en de_lines; el numero de subidas no depende de eso
    integer de_nrise, de_nrise_min, de_nrise_max;
    integer vs_hs_coinc, vs_rises, pal_min, pal_max, pal_chg_bad, eo_min, eo_max, il_min, il_max;
    integer gap, gap_min, gap_max;
    integer tmp;
    // posicion del VS en coordenadas de la ventana del generador (h_cnt/v_cnt de T9990_TIMING)
    integer vs_wh_min, vs_wh_max, vs_wv_min, vs_wv_max;
    // inicio de la tanda de lineas con DE, en lineas desde VS, con vuelta (el borde puede cruzar el VS)
    reg     de_line [0:1023];
    integer de_run_min, de_run_max, de_runs_min, de_runs_max;
    // lo mismo con DA: bordes superior e inferior = distancia entre la tanda de DA y la de DE
    reg     da_line [0:1023];
    integer da_in_line, da_lines, da_lines_min, da_lines_max, da_run_min, da_run_max;
    integer btop_min, btop_max, bbot_min, bbot_max;
    // FIELD (EO): solo cambia con VS; con entrelazado cambia en cada cuadro y coincide con el EO de la
    // ventana (STATUS.EO, el que usa BG_Y) en todas las lineas con DE
    integer eo_chg_bad, eo_notoggle, eo_win_bad, eo_prev_frame;
    // cuadros de la ventana (h_cnt/v_cnt de T9990_TIMING): puntos entre dos v_rst (con R#16 cambiado en
    // marcha la irregularidad va aqui y no en el sincronismo); wf_ref = el del regimen estable
    integer wf_dots = 0, wf_min, wf_max, wf_irr, wf_n, wf_ref = -1;
    reg     wf_valid = 0;
    // posicion del VS en la ventana en la ultima subida de VS
    integer vs_wh_last = -1, vs_wv_last = -1;

    task stats_reset;
        begin
            l_dots_min = 1<<30; l_dots_max = -1; l_clk_min = 1<<30; l_clk_max = -1; l_c21_min = 1<<30; l_c21_max = -1;
            hsw_min = 1<<30; hsw_max = -1;
            f_lines_min = 1<<30; f_lines_max = -1; f_clk_min = 1<<30; f_clk_max = -1; vsw_min = 1<<30; vsw_max = -1;
            de_rise_min = 1<<30; de_rise_max = -1; de_fall_min = 1<<30; de_fall_max = -1;
            de_first_min = 1<<30; de_first_max = -1; de_last_min = 1<<30; de_last_max = -1; de_lines_min = 1<<30; de_lines_max = -1;
            de_nrise_min = 1<<30; de_nrise_max = -1;
            vs_hs_coinc = 0; vs_rises = 0; pal_min = 1<<30; pal_max = -1; pal_chg_bad = 0;
            eo_min = 1<<30; eo_max = -1; il_min = 1<<30; il_max = -1;
            gap_min = 1<<30; gap_max = -1;
            vs_wh_min = 1<<30; vs_wh_max = -1; vs_wv_min = 1<<30; vs_wv_max = -1;
            de_run_min = 1<<30; de_run_max = -1; de_runs_min = 1<<30; de_runs_max = -1;
            da_lines_min = 1<<30; da_lines_max = -1; da_run_min = 1<<30; da_run_max = -1;
            btop_min = 1<<30; btop_max = -1; bbot_min = 1<<30; bbot_max = -1;
            eo_chg_bad = 0; eo_notoggle = 0; eo_win_bad = 0; eo_prev_frame = -1;
            wf_min = 1<<30; wf_max = -1; wf_irr = 0; wf_n = 0; wf_valid = 0; wf_dots = 0;
            frames_done = 0;
        end
    endtask
    always @(posedge clk) if (dclk_en) begin
        if (meas) begin
            wf_dots = wf_dots + 1;
            if (dut.u_tg.v_rst) begin
                if (wf_valid) begin
                    if (wf_dots < wf_min) wf_min = wf_dots;
                    if (wf_dots > wf_max) wf_max = wf_dots;
                    if (wf_dots != wf_ref) wf_irr = wf_irr + 1;
                    wf_n = wf_n + 1;
                end
                wf_valid = 1; wf_dots = 0;
            end
        end
    end
    initial begin stats_reset; de_nrise = 0; de_lines = 0; de_first = -1; de_last = -1; de_in_line = 0; hsw_cur = -1; gap = 0; da_in_line = 0; da_lines = 0; end

    always @(posedge clk) begin
        if (clk21_en) c21_line = c21_line + 1;
        if (dclk_en && meas) begin
            if (gap > 0 && gap < gap_min) gap_min = gap;
            if (gap > gap_max) gap_max = gap;
        end
        gap = dclk_en ? 1 : gap + 1;
    end

    // captura de un cuadro (para +EOR): fb[linea desde VS][punto desde HS] = {G,R,B}
    reg [14:0] fb [0:539][0:1023];      // V9990B6: 540 lineas (B5/B6: 525)
    reg        fb_da [0:539][0:1023];      // DA (imagen sin bordes) de cada punto capturado
    reg cap_arm = 0, cap_on = 0, cap_done = 0;
    reg cap_eo = 0;                         // FIELD (EO) del cuadro capturado

    reg hs_rise, vs_rise, hs_fall, vs_fall, de_rise, de_fall;
    always @(posedge clk) if (dclk_en) begin
        hs_rise = hs && !hs_p; hs_fall = !hs && hs_p;
        vs_rise = vs && !vs_p; vs_fall = !vs && vs_p;
        de_rise = de && !de_p; de_fall = !de && de_p;
        // ---- fin de linea ----
        if (hs_rise) begin
            if (meas && line_valid) begin
                if (dot + 1 < l_dots_min) l_dots_min = dot + 1;
                if (dot + 1 > l_dots_max) l_dots_max = dot + 1;
                if (clk_cnt - clk_line0 < l_clk_min) l_clk_min = clk_cnt - clk_line0;
                if (clk_cnt - clk_line0 > l_clk_max) l_clk_max = clk_cnt - clk_line0;
                if (c21_line < l_c21_min) l_c21_min = c21_line;
                if (c21_line > l_c21_max) l_c21_max = c21_line;
                if (hsw_cur >= 0) begin if (hsw_cur < hsw_min) hsw_min = hsw_cur; if (hsw_cur > hsw_max) hsw_max = hsw_cur; end
                if (line < 1024) begin de_line[line] = de_in_line; da_line[line] = da_in_line; end
                if (da_in_line) da_lines = da_lines + 1;
                if (de_in_line) begin
                    de_lines = de_lines + 1;
                    if (de_first < 0) de_first = line;
                    de_last = line;
                end
            end
            line_valid = 1; clk_line0 = clk_cnt; c21_line = 0;
            if (vs) hs_in_vs = hs_in_vs + 1;
        end
        // ---- fin de cuadro ----
        if (vs_rise) begin
            if (meas && frame_valid) begin
                if (line + 1 < f_lines_min) f_lines_min = line + 1;
                if (line + 1 > f_lines_max) f_lines_max = line + 1;
                if (clk_cnt - clk_frame0 < f_clk_min) f_clk_min = clk_cnt - clk_frame0;
                if (clk_cnt - clk_frame0 > f_clk_max) f_clk_max = clk_cnt - clk_frame0;
                if (de_first < de_first_min) de_first_min = de_first;
                if (de_first > de_first_max) de_first_max = de_first;
                if (de_last < de_last_min) de_last_min = de_last;
                if (de_last > de_last_max) de_last_max = de_last;
                if (de_lines < de_lines_min) de_lines_min = de_lines;
                if (de_nrise < de_nrise_min) de_nrise_min = de_nrise;
                if (de_nrise > de_nrise_max) de_nrise_max = de_nrise;
                if (de_lines > de_lines_max) de_lines_max = de_lines;
                begin : de_run_scan
                    integer l, n, runs, st, sa, bt, bb;
                    n = line + 1; runs = 0; st = -1; sa = -1;
                    for (l = 0; l < n && l < 1024; l = l + 1) begin
                        if (de_line[l] && !de_line[(l + n - 1) % n]) begin runs = runs + 1; if (st < 0) st = l; end
                        if (da_line[l] && !da_line[(l + n - 1) % n] && sa < 0) sa = l;
                    end
                    if (st < de_run_min) de_run_min = st;
                    if (st > de_run_max) de_run_max = st;
                    if (runs < de_runs_min) de_runs_min = runs;
                    if (runs > de_runs_max) de_runs_max = runs;
                    if (sa < da_run_min) da_run_min = sa;
                    if (sa > da_run_max) da_run_max = sa;
                    if (da_lines < da_lines_min) da_lines_min = da_lines;
                    if (da_lines > da_lines_max) da_lines_max = da_lines;
                    // bordes (con vuelta): de st (DE) a sa (DA) y del fin de DA al fin de DE
                    bt = (sa >= 0 && st >= 0) ? ((sa - st + n) % n) : -1;
                    bb = (bt >= 0) ? (de_lines - da_lines - bt) : -1;
                    if (bt < btop_min) btop_min = bt;
                    if (bt > btop_max) btop_max = bt;
                    if (bb < bbot_min) bbot_min = bb;
                    if (bb > bbot_max) bbot_max = bb;
                end
                frames_done = frames_done + 1;
            end
            if (meas) begin
                tmp = dut.u_tg.h_cnt; if (tmp < vs_wh_min) vs_wh_min = tmp; if (tmp > vs_wh_max) vs_wh_max = tmp; vs_wh_last = tmp;
                tmp = dut.u_tg.v_cnt; if (tmp < vs_wv_min) vs_wv_min = tmp; if (tmp > vs_wv_max) vs_wv_max = tmp; vs_wv_last = tmp;
                tmp = eo; if (il && eo_prev_frame >= 0 && tmp == eo_prev_frame) eo_notoggle = eo_notoggle + 1;
                eo_prev_frame = tmp;
            end
            frame_valid = 1; clk_frame0 = clk_cnt;
            de_first = -1; de_last = -1; de_lines = 0; da_lines = 0; de_nrise = 0;
            if (meas) begin vs_rises = vs_rises + 1; if (hs_rise) vs_hs_coinc = vs_hs_coinc + 1; end
            hs_in_vs = hs_rise ? 1 : 0;     // la subida de HS que coincide con la de VS es la primera linea del VS
            if (cap_on) begin cap_on = 0; cap_done = 1; end
            else if (cap_arm) begin cap_arm = 0; cap_on = 1; cap_eo = eo; end
        end
        if (vs_fall && meas) begin
            if (hs_in_vs < vsw_min) vsw_min = hs_in_vs;
            if (hs_in_vs > vsw_max) vsw_max = hs_in_vs;
        end
        // PAL solo cambia en la subida de VS
        if (meas && (pal != pal_p) && !vs_rise) pal_chg_bad = pal_chg_bad + 1;
        if (meas && (eo != eo_p) && !vs_rise) eo_chg_bad = eo_chg_bad + 1;
        // lineas de imagen (sin bordes) del cuadro de sincronismo de su ventana: con R#16 de +5 a +8 lineas en
        // PAL con overscan (B2/B4, 290 lineas) las ultimas 3-4 lineas de la ventana caen despues del VS
        // siguiente (en el cuadro de sincronismo de despues: v_cnt muy por encima de las lineas desde VS) y
        // ahi FIELD ya es el del campo nuevo; no se cuentan. La muestra de la subida de VS es la linea 0 del
        // cuadro nuevo (line aun no se ha puesto a 0): con R#16 = x8h en B4 el VS sube con DE todavia alto en
        // la ultima linea de la ventana (borde derecho) y FIELD ya ha cambiado
        if (meas && de && dut.MUX_VDE && il && (eo != dut.STATUS.EO) && !(dut.u_tg.v_cnt > (vs_rise ? 0 : line) + 100)) eo_win_bad = eo_win_bad + 1;
        // ---- contadores ----
        if (vs_rise) line = 0; else if (hs_rise) line = line + 1;
        if (hs_rise) begin dot = 0; de_in_line = 0; da_in_line = 0; hsw_cur = -1; end else dot = dot + 1;
        if (meas && line_valid) begin
            if (hs_fall) hsw_cur = dot;
            if (de_rise) begin if (dot < de_rise_min) de_rise_min = dot; if (dot > de_rise_max) de_rise_max = dot; de_nrise = de_nrise + 1; end
            if (de_fall) begin if (dot < de_fall_min) de_fall_min = dot; if (dot > de_fall_max) de_fall_max = dot; end
            if (de) de_in_line = 1;
            if (da) da_in_line = 1;
            tmp = pal; if (tmp < pal_min) pal_min = tmp; if (tmp > pal_max) pal_max = tmp;
            tmp = eo;  if (tmp < eo_min) eo_min = tmp;   if (tmp > eo_max) eo_max = tmp;
            tmp = il;  if (tmp < il_min) il_min = tmp;   if (tmp > il_max) il_max = tmp;
        end
        if (cap_on && line < 540 && dot < 1024) begin fb[line][dot] = {g, r, b}; fb_da[line][dot] = da; end
        hs_p <= hs; vs_p <= vs; de_p <= de; pal_p <= pal; eo_p <= eo;
    end

`ifndef CORE_HITO1
    function integer lost_slots; lost_slots = dut.u_ram.lost_slots; endfunction
    // cursor: T9990_SPRITE compara la linea (CUR_VCNT = cur_line_q, registrada en t9990.sv) en los ACK
    // de sus lecturas de VRAM y en el ciclo siguiente (STATE_CUR_PAT_START). En esos ciclos la linea
    // registrada tiene que ser la combinacional (cur_line - 1, - 2 con entrelazado); si no, el registro
    // se veria (cur_race)
    integer cur_race = 0, cur_acks = 0;
    reg sp_ack_d = 0;
    always @(posedge clk) begin
        if (ENABLE_CURSOR_EOR != 0 && (dut.SP_MEM.ACK || sp_ack_d)) begin
            cur_acks = cur_acks + 1;
            if (dut.cur_line_q !== 9'(dut.cur_line - (dut.REG.ILM ? 9'd2 : 9'd1))) cur_race = cur_race + 1;
        end
        sp_ack_d <= dut.SP_MEM.ACK;
    end
`else
    integer cur_race = 0, cur_acks = 0;
    function integer lost_slots; lost_slots = 0; endfunction       // el core del hito 1 no tiene la asercion
`endif

    // +VIDDUMP=<fichero>: la salida de video del core muestreada en cada DCLK_EN durante la medida
    // (una palabra de 32 bits por punto: {12'b0, DE, EO, IL, VS, HS, R, G, B}). La prueba hito1 compara
    // byte a byte este fichero entre el core de trabajo y el del hito 1.
    integer vid_fh = 0, vid_n = 0;
    always @(posedge clk) if (dclk_en && meas && vid_fh != 0) begin
        $fwrite(vid_fh, "%u", {12'd0, de, eo, il, vs, hs, r, g, b});
        vid_n = vid_n + 1;
    end

    task print_json(input string tag);
        begin
            $display("%0s {\"frames\":%0d, \"dots_per_line\":[%0d,%0d], \"clk_per_line\":[%0d,%0d], \"clk21_en_per_line\":[%0d,%0d], \"hs_width_dots\":[%0d,%0d],",
                tag, frames_done, l_dots_min, l_dots_max, l_clk_min, l_clk_max, l_c21_min, l_c21_max, hsw_min, hsw_max);
            $display("  \"lines_per_frame\":[%0d,%0d], \"clk_per_frame\":[%0d,%0d], \"vs_width_lines\":[%0d,%0d], \"vs_rises\":%0d, \"vs_hs_coincident\":%0d,",
                f_lines_min, f_lines_max, f_clk_min, f_clk_max, vsw_min, vsw_max, vs_rises, vs_hs_coinc);
            $display("  \"de_rise_dot\":[%0d,%0d], \"de_fall_dot\":[%0d,%0d], \"de_first_line\":[%0d,%0d], \"de_last_line\":[%0d,%0d], \"de_lines\":[%0d,%0d],",
                de_rise_min, de_rise_max, de_fall_min, de_fall_max, de_first_min, de_first_max, de_last_min, de_last_max, de_lines_min, de_lines_max);
            $display("  \"de_run_start_line\":[%0d,%0d], \"de_runs\":[%0d,%0d], \"vs_at_window_dot\":[%0d,%0d], \"vs_at_window_line\":[%0d,%0d],",
                de_run_min, de_run_max, de_runs_min, de_runs_max, vs_wh_min, vs_wh_max, vs_wv_min, vs_wv_max);
            $display("  \"da_lines\":[%0d,%0d], \"da_run_start_line\":[%0d,%0d], \"border_top_lines\":[%0d,%0d], \"border_bottom_lines\":[%0d,%0d],",
                da_lines_min, da_lines_max, da_run_min, da_run_max, btop_min, btop_max, bbot_min, bbot_max);
            $display("  \"pal\":[%0d,%0d], \"pal_changes_off_vs\":%0d, \"eo\":[%0d,%0d], \"eo_changes_off_vs\":%0d, \"eo_not_toggled\":%0d, \"eo_vs_window_bad\":%0d, \"il\":[%0d,%0d], \"reso\":%0d, \"clk_gap_between_dclk\":[%0d,%0d],",
                pal_min, pal_max, pal_chg_bad, eo_min, eo_max, eo_chg_bad, eo_notoggle, eo_win_bad, il_min, il_max, reso, gap_min, gap_max);
            $display("  \"vram_ack_latency_clk\":[%0d,%0d], \"vram_latency_not_13\":%0d, \"vram_access_off_slot\":%0d, \"vram_reads\":%0d, \"vram_writes\":%0d, \"vram_rfsh\":%0d, \"ch0_reads\":%0d, \"lost_slots\":%0d }",
                u_vram.lat_min, u_vram.lat_max, u_vram.n_lat_odd, u_vram.n_acc_off, u_vram.n_rd, u_vram.n_wr, u_vram.n_rf, u_vram.ch0_reads, lost_slots());
        end
    endtask

    // espera n subidas de VS (muestreadas en DCLK_EN)
    task wait_vs(input integer n);
        integer k, w;
        begin
            for (k = 0; k < n; k = k + 1) begin
                w = 0;
                @(posedge clk); while (!(dclk_en && vs && !vs_p) && w < 8000000) begin @(posedge clk); w = w + 1; end
                if (w >= 8000000) begin $display("ERROR: no llega VS"); $finish; end
            end
        end
    endtask
    // mide n cuadros completos desde la siguiente subida de VS
    task measure(input integer n);
        begin
            wait_vs(1);
            @(negedge clk);     // despues del flanco de la subida de VS: el bloque de medida ya la ha procesado sin medir
            stats_reset; meas = 1;
            while (frames_done < n) @(posedge clk);
            meas = 0;
        end
    endtask

    // ------------------------------------------------------------------
    // puerto CPU (CSW_n/CSR_n de nivel con flanco de bajada, MODE = P#n)
    // ------------------------------------------------------------------
    task wr_port(input [3:0] p, input [7:0] d);
        begin
            @(posedge clk); mode <= p; cd_in <= d; csw_n <= 1'b0;
            repeat (3) @(posedge clk);
            while (!wait_n) @(posedge clk);
            csw_n <= 1'b1;
            repeat (3) @(posedge clk);
        end
    endtask
    // Cada llamada a una tarea con esperas se expande en la corrutina del initial (asi lo compila el simulador): las
    // secuencias de puertos van en bucles (una sola expansion de wr_port) para que esa funcion no crezca
    // a cientos de miles de lineas (la compilacion pasaba de 15 minutos).
    task wr_reg(input [5:0] n, input [7:0] d);
        integer s;
        begin for (s = 0; s < 2; s = s + 1) wr_port(s ? 4'd3 : 4'd4, s ? d : {2'b00, n}); end
    endtask
    task rd_port(input [3:0] p, output [7:0] d);
        begin
            @(posedge clk); mode <= p; csr_n <= 1'b0;
            repeat (3) @(posedge clk);
            while (!wait_n) @(posedge clk);
            @(posedge clk); d = cd_out;
            csr_n <= 1'b1;
            repeat (3) @(posedge clk);
        end
    endtask
    task pal_set(input [5:0] e, input [4:0] rr, input [4:0] gg, input [4:0] bb);
        integer s;
        begin
            wr_reg(6'd14, {e, 2'b00});
            for (s = 0; s < 3; s = s + 1) wr_port(4'd1, {3'b000, (s == 0) ? rr : ((s == 1) ? gg : bb)});
        end
    endtask

    integer nerr = 0, nln = 0;
    reg [7:0] rb;

    // ------------------------------------------------------------------
    // V9990B6, +B6T=1: B6 y B5 a 2 y 4 bpp (imagen de 1024 de ancho). La VRAM lleva un patron conocido en
    // las 480 (400) lineas de 640 puntos; se captura un cuadro y se compara punto a punto. Mientras, la CPU
    // escribe en la VRAM (P#0, fuera de la imagen) para que el bitmap comparta las ranuras con ella.
    // Geometria: 800 puntos por linea y 525 lineas en los dos (B5 con la temporizacion de B6); DA de 640 x
    // 480 en B6 y 640 x 400 en B5, 40 lineas por debajo de donde empieza en B6.
    // ------------------------------------------------------------------
    function integer b6idx(input integer bpp, input integer x, input integer y);
        // 8: V9990 Pro (256 colores, por la paleta de 64); 9: la Pro 0.5 con la paleta de 256 (E#60), 8 bpp, indices 1-255
        b6idx = (bpp == 9) ? (((x + 7 * y + (x >> 4)) % 255) + 1) :
                (bpp == 4 || bpp == 8) ? (((x + 7 * y + (x >> 4)) % 15) + 1) : (((x + y + (x >> 4)) % 3) + 1);
    endfunction
    reg b6_busy = 0, b6_run = 0;
    integer b6_wr = 0;
    task b6_case(input string what, input [7:0] r6, input [7:0] r7, input integer bpp, input integer lines, output integer e);
        integer x, y, li, di, dd, ll, nda, w, bb;
        reg [7:0] v;
        begin
            e = 0;
            bb = (bpp == 9) ? 8 : bpp;      // 9: 8 bpp con la paleta de 256
            for (y = 0; y < 512; y = y + 1) for (x = 0; x < 1024; x = x + (8 / bb)) begin
                if (bb == 8)       v = 8'(b6idx(bpp, x, y));
                else if (bpp == 4) v = {4'(b6idx(4, x, y)), 4'(b6idx(4, x + 1, y))};
                else               v = {2'(b6idx(2, x, y)), 2'(b6idx(2, x + 1, y)), 2'(b6idx(2, x + 2, y)), 2'(b6idx(2, x + 3, y))};
                if (x >= 640 || y >= lines) v = 8'h00;
                u_vram.mem[y * (bb == 8 ? 1024 : (bb == 4 ? 512 : 256)) + x / (8 / bb)] = v;
            end
            wr_reg(6'd6, r6); wr_reg(6'd7, r7);
            wait_vs(3);
            measure(2);
            $display("  B6T %0s: %0d..%0d puntos por linea, %0d..%0d lineas, %0d..%0d lineas con DA, RESO=%0d, gap DCLK %0d..%0d, lost_slots %0d",
                     what, l_dots_min, l_dots_max, f_lines_min, f_lines_max, da_lines_min, da_lines_max, reso, gap_min, gap_max, lost_slots());
            if (l_dots_min != 800 || l_dots_max != 800 || f_lines_min != 525 || f_lines_max != 525 ||
                da_lines_min != lines || da_lines_max != lines) begin
                $display("ERROR B6T %0s: geometria", what); e = e + 1;
            end
            b6_busy = 1; b6_wr = 0;
            capture_frame;
            b6_busy = 0;
            while (b6_run) @(posedge clk);      // que acabe su wr_port antes de tocar los puertos
            dd = -1; ll = -1;
            for (li = 0; li < 540 && ll < 0; li = li + 1)
                for (di = 0; di < 1024 && ll < 0; di = di + 1) if (fb_da[li][di]) begin dd = di; ll = li; end
            nda = 0;
            if (ll >= 0) for (di = dd; di < 1024 && fb_da[ll][di]; di = di + 1) nda = nda + 1;
            $display("  B6T %0s: imagen desde el punto %0d de la linea %0d, %0d puntos con DA; %0d escrituras de la CPU durante la captura",
                     what, dd, ll, nda, b6_wr);
            if (ll < 0 || nda != 640) begin $display("ERROR B6T %0s: ventana DA", what); e = e + 1; end
            else begin
                w = 0;
                for (y = 0; y < lines; y = y + 1) for (x = 0; x < 640; x = x + 1)
                    if (fb[ll + y][dd + x] !== palc[b6idx(bpp, x, y)]) begin
                        w = w + 1;
                        if (w <= 8) $display("    (%0d,%0d): sale %04h, esperado %04h (indice %0d)", x, y, fb[ll + y][dd + x],
                                             palc[b6idx(bpp, x, y)], b6idx(bpp, x, y));
                    end
                $display("  B6T %0s: %0d puntos distintos de %0d", what, w, 640 * lines);
                e = e + w;
            end
`ifdef B6OUT
            if (bpp == 4) begin : salida
                integer l, c, xx, yy, y0, bad;
                reg [23:0] ex;
                o6_done = 0; o6_arm = 1;
                while (!o6_done) @(posedge clk);
                y0 = (480 - lines) / 2; bad = 0;
                $display("  B6T %0s salida A: %0d lineas, linea mas larga %0d puntos, %0d lineas con DE", what, o6_lines, o6_hmax, o6l + 1);
                for (l = 0; l < 480; l = l + 1) for (c = 0; c < 720; c = c + 1) begin
                    xx = c - 40; yy = l - y0;
                    if (xx < 0 || xx >= 640) ex = 24'h0;
                    else if (yy < 0 || yy >= lines) ex = {palc[5][9:5], palc[5][9:7], palc[5][14:10], palc[5][14:12], palc[5][4:0], palc[5][4:2]};
                    else ex = {palc[b6idx(4, xx, yy)][9:5], palc[b6idx(4, xx, yy)][9:7], palc[b6idx(4, xx, yy)][14:10],
                               palc[b6idx(4, xx, yy)][14:12], palc[b6idx(4, xx, yy)][4:0], palc[b6idx(4, xx, yy)][4:2]};
                    if (o6px[l][c] !== ex) begin
                        bad = bad + 1;
                        if (bad <= 6) $display("    (linea %0d, punto %0d): sale %06h, esperado %06h", l, c, o6px[l][c], ex);
                    end
                end
                $display("  B6T %0s salida A: %0d puntos distintos de %0d", what, bad, 480 * 720);
                e = e + bad;
            end
`endif
        end
    endtask
    // la CPU escribe en la VRAM (desde 60000h, fuera de la imagen) mientras se captura
    initial begin
        forever begin
            @(posedge clk);
            if (b6_busy) begin
                b6_run = 1;
                wr_reg(6'd0, 8'h00); wr_reg(6'd1, 8'h00); wr_reg(6'd2, 8'h06);
                while (b6_busy) begin wr_port(4'd0, 8'hA5); b6_wr = b6_wr + 1; end
                b6_run = 0;
            end
        end
    end
    task b6_test;
        integer k, e1, e2, e3, e4;
        begin
            $display("---- B6T: B6 y B5 a 4 y 2 bpp ----");
            for (k = 0; k < 16; k = k + 1) begin
                palc[k] = {5'((k * 7 + 3) & 31), 5'((k * 11 + 5) & 31), 5'((k * 13 + 1) & 31)};   // {G, R, B}
                pal_set(k[5:0], palc[k][9:5], palc[k][14:10], palc[k][4:0]);
            end
            wr_reg(6'd13, 8'h00); wr_reg(6'd15, 8'h05); wr_reg(6'd16, 8'h00);
            wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
            wr_reg(6'd8, 8'hC0);
            b6_case("B6 4bpp", 8'h89, 8'h41, 4, 480, e1);
            b6_case("B6 2bpp", 8'h88, 8'h41, 2, 480, e2);
            b6_case("B5 4bpp", 8'h89, 8'h01, 4, 400, e3);
            b6_case("B5 2bpp", 8'h88, 8'h01, 2, 400, e4);
            if (e1 == 0 && e2 == 0 && e3 == 0 && e4 == 0 && lost_slots() == 0) $display("B6T_OK");
            else begin nerr = nerr + 1; $display("B6T_ERRORS %0d %0d %0d %0d (lost_slots %0d)", e1, e2, e3, e4, lost_slots()); end
        end
    endtask
    task chk(input [18:0] a, input [7:0] exp, input [8*12-1:0] what);
        begin
            if (u_vram.mem[a] !== exp) begin $display("ERROR %0s: vram[%05h] = %02h, esperado %02h", what, a, u_vram.mem[a], exp); nerr = nerr + 1; end
        end
    endtask
    task chk8(input [7:0] got, input [7:0] exp, input [8*12-1:0] what);
        begin
            if (got !== exp) begin $display("ERROR %0s: leido %02h, esperado %02h", what, got, exp); nerr = nerr + 1; end
        end
    endtask

    // ------------------------------------------------------------------
    // +BLIT=1: motor de comandos en B1 256x212 8 bpp (de tb_t9990_timing.sv)
    // ------------------------------------------------------------------
    task wr_cmd(input [15:0] sx, input [15:0] sy, input [15:0] dx, input [15:0] dy,
                input [15:0] nx, input [15:0] ny, input [7:0] arg, input [7:0] lop,
                input [15:0] wm, input [15:0] fc, input [15:0] bc, input [7:0] op);
        reg [7:0] v [0:20];
        integer s;
        begin
            v[ 0] = sx[7:0]; v[ 1] = sx[15:8]; v[ 2] = sy[7:0]; v[ 3] = sy[15:8];
            v[ 4] = dx[7:0]; v[ 5] = dx[15:8]; v[ 6] = dy[7:0]; v[ 7] = dy[15:8];
            v[ 8] = nx[7:0]; v[ 9] = nx[15:8]; v[10] = ny[7:0]; v[11] = ny[15:8];
            v[12] = arg;     v[13] = lop;      v[14] = wm[7:0]; v[15] = wm[15:8];
            v[16] = fc[7:0]; v[17] = fc[15:8]; v[18] = bc[7:0]; v[19] = bc[15:8];
            v[20] = op;
            for (s = 0; s < 21; s = s + 1) wr_reg(6'd32 + s[5:0], v[s]);     // R#32..R#52 (R#52 arranca)
            repeat (40) @(posedge clk);
        end
    endtask
    task wait_ce(input [8*8-1:0] what);
        integer w;
        begin
            w = 0; while (dut.STATUS.CE && w < 4000000) begin @(posedge clk); w = w + 1; end
            if (dut.STATUS.CE) begin $display("ERROR %0s: CE no baja", what); nerr = nerr + 1; end
            else $display("  %0s: CE bajo tras %0d ciclos", what, w);
        end
    endtask
    task wait_tr(input [8*8-1:0] what);
        integer w;
        begin
            w = 0; while (!dut.STATUS.TR && w < 400000) begin @(posedge clk); w = w + 1; end
            if (!dut.STATUS.TR) begin $display("ERROR %0s: TR no sube", what); nerr = nerr + 1; end
        end
    endtask
    task rd_p0(input [18:0] a, output [7:0] d);
        integer s;
        begin
            for (s = 0; s < 3; s = s + 1) wr_reg(6'd3 + s[5:0], (s == 0) ? a[7:0] : ((s == 1) ? a[15:8] : {5'd0, a[18:16]}));
            rd_port(4'd0, d);
        end
    endtask
    task wr_p0(input [18:0] a, input [7:0] d);
        integer s;
        begin
            for (s = 0; s < 3; s = s + 1) wr_reg(6'd0 + s[5:0], (s == 0) ? a[7:0] : ((s == 1) ? a[15:8] : {5'd0, a[18:16]}));
            wr_port(4'd0, d);
        end
    endtask
    // V9990B6: DX, DY, NY y SX tras PSET / ADVN
    task adv_chk(input integer ex, input integer ey, input integer eny, input string what);
        integer dx, dy, ny, sx;
        begin
            repeat (4) @(posedge clk);  // T9990_PORT los escribe 1 ciclo despues de bajar CE
            sx = {dut.u_port.vdp_reg[33][2:0], dut.u_port.vdp_reg[32]};
            dx = {dut.u_port.vdp_reg[37][2:0], dut.u_port.vdp_reg[36]};
            dy = {dut.u_port.vdp_reg[39][3:0], dut.u_port.vdp_reg[38]};
            ny = {dut.u_port.vdp_reg[43][3:0], dut.u_port.vdp_reg[42]};
            if (dx != ex || dy != ey || ny != eny || sx != 0) begin
                $display("ERROR %0s: DX=%0d DY=%0d NY=%0d SX=%0d, esperados %0d %0d %0d 0", what, dx, dy, ny, sx, ex, ey, eny); nerr = nerr + 1;
            end
            else $display("  %0s: DX=%0d DY=%0d NY=%0d SX=0", what, dx, dy, ny);
        end
    endtask
    // V9990B6: +P2PAL=1: en P2 los bytes pares del patron van con la paleta A (PLT[1:0]) y los impares con
    // la B (PLT[3:2]), como openMSX (V9990P2Converter) y rampa069; en P1 la capa A, siempre con la A.
    // La VRAM: bytes pares 11h e impares 22h; R#13 = 04h (A = 0, B = 1). Se mira la salida de u_pa.
    task p2pal_test;
        integer a, i, n1a, n1b, n2a, n2b, nok, md;
        begin
            for (a = 0; a < 524288; a = a + 1) u_vram.mem[a] = (a & 1) ? 8'h22 : 8'h11;
            for (md = 0; md < 4; md = md + 1) begin
                $display("---- P2PAL: %0s, R#13 = 04h, R#19 = %0d ----", md ? "P2 (R#6 = 50h)" : "P1 (R#6 = 00h)", (md == 2) ? 3 : ((md == 3) ? 5 : 0));
                wr_port(4'd7, 8'h00);
                wr_reg(6'd6, md ? 8'h50 : 8'h00); wr_reg(6'd7, 8'h00); wr_reg(6'd13, 8'h04); wr_reg(6'd8, 8'hC0);
                for (i = 17; i <= 24; i = i + 1) wr_reg(i[5:0], 8'h00);
                if (md >= 2) wr_reg(6'd19, (md == 2) ? 8'h03 : 8'h05);   // desplazamiento horizontal fino
                wait_vs(2);
                n1a = 0; n1b = 0; n2a = 0; n2b = 0; nok = 0;
                for (i = 0; i < 6840 * 262; i = i + 1) begin
                    @(posedge clk);
                    if (dut.DCLK_EN) begin
`ifdef TB_SIN_P1
                        case (6'h00)            // version Escritorio: sin P1/P2 (no hay u_pa)
`else
                        case (dut.u_pa.PA)
`endif
                            6'h01: n1a = n1a + 1;
                            6'h11: n1b = n1b + 1;
                            6'h02: n2a = n2a + 1;
                            6'h12: n2b = n2b + 1;
                            default: nok = nok + 1;
                        endcase
                    end
                end
                $display("  puntos: 1 con A %0d, 1 con B %0d, 2 con A %0d, 2 con B %0d, otros %0d", n1a, n1b, n2a, n2b, nok);
                if (md) begin
                    if (n1a == 0 || n2b == 0 || n1b != 0 || n2a != 0) begin $display("ERROR P2PAL P2: los pares (1) con A y los impares (2) con B"); nerr = nerr + 1; end
                end
                else begin
                    if (n1a == 0 || n1b != 0 || n2b != 0) begin $display("ERROR P2PAL P1: la capa A, siempre con la paleta A"); nerr = nerr + 1; end
                end
            end
            if (nerr == 0) $display("P2PAL_OK"); else $display("P2PAL_ERRORS %0d", nerr);
        end
    endtask
    task blit_test;
        integer x, y, nln0;
        begin
            $display("---- BLIT: B1 256x212 8bpp (R#6=82h), LOP=0Ch, scroll 0 ----");
            wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
            wr_cmd(0, 0, 0, 0, 256, 16, 0, 8'h0C, 16'hFFFF, 16'h0000, 0, 8'h20); wait_ce("LMMV0");
            chk(19'h0000, 8'h00, "fondo"); chk(19'h0777, 8'h00, "fondo"); chk(19'h0FFF, 8'h00, "fondo");
            wr_cmd(0, 0, 4, 1, 8, 2, 0, 8'h0C, 16'hFFFF, 16'h3333, 0, 8'h20); wait_ce("LMMV");
            for (x = 4; x < 12; x = x + 1) begin chk(19'h100 + x, 8'h33, "LMMV f1"); chk(19'h200 + x, 8'h33, "LMMV f2"); end
            chk(19'h103, 8'h00, "LMMV izq"); chk(19'h10C, 8'h00, "LMMV der"); chk(19'h304, 8'h00, "LMMV abajo"); chk(19'h004, 8'h00, "LMMV arriba");
            wr_cmd(4, 1, 100, 10, 8, 2, 0, 8'h0C, 16'hFFFF, 0, 0, 8'h40); wait_ce("LMMM");
            for (x = 100; x < 108; x = x + 1) begin chk(19'hA00 + x, 8'h33, "LMMM f1"); chk(19'hB00 + x, 8'h33, "LMMM f2"); end
            chk(19'hA63, 8'h00, "LMMM izq"); chk(19'hA6C, 8'h00, "LMMM der");
            wr_cmd(0, 0, 0, 12, 4, 1, 0, 8'h0C, 16'hFFFF, 0, 0, 8'h10);
            wait_tr("LMMC"); wr_port(4'd2, 8'hA1);
            wait_tr("LMMC"); wr_port(4'd2, 8'hA2);
            wait_tr("LMMC"); wr_port(4'd2, 8'hA3);
            wait_tr("LMMC"); wr_port(4'd2, 8'hA4);
            wait_ce("LMMC");
            chk(19'hC00, 8'hA1, "LMMC"); chk(19'hC01, 8'hA2, "LMMC"); chk(19'hC02, 8'hA3, "LMMC"); chk(19'hC03, 8'hA4, "LMMC"); chk(19'hC04, 8'h00, "LMMC der");
            wr_cmd(0, 0, 200, 14, 0, 0, 0, 8'h0C, 16'hFFFF, 16'h5555, 0, 8'hE0); wait_ce("PSET");
            chk(19'hEC8, 8'h55, "PSET"); chk(19'hEC7, 8'h00, "PSET izq"); chk(19'hEC9, 8'h00, "PSET der");
            wr_cmd(0, 0, 10, 3, 20, 5, 0, 8'h0C, 16'hFFFF, 16'h7777, 0, 8'hB0); wait_ce("LINE");
            nln = 0; for (y = 0; y < 16; y = y + 1) for (x = 0; x < 256; x = x + 1) if (u_vram.mem[y*256 + x] == 8'h77) nln = nln + 1;
            chk(19'h30A, 8'h77, "LINE ini");
            if (nln < 20 || nln > 21) begin $display("ERROR LINE: %0d puntos de color 77h, esperados 20", nln); nerr = nerr + 1; end
            else $display("  LINE: %0d puntos", nln);
            wr_cmd(5, 1, 0, 0, 0, 0, 0, 8'h0C, 16'hFFFF, 0, 0, 8'hD0);
            wait_tr("POINT"); rd_port(4'd2, rb); chk8(rb, 8'h33, "POINT"); wait_ce("POINT");
            wr_cmd(4, 1, 0, 0, 4, 1, 0, 8'h0C, 16'hFFFF, 0, 0, 8'h30);
            wait_tr("LMCM"); rd_port(4'd2, rb); chk8(rb, 8'h33, "LMCM 0");
            wait_tr("LMCM"); rd_port(4'd2, rb); chk8(rb, 8'h33, "LMCM 1");
            wait_tr("LMCM"); rd_port(4'd2, rb); chk8(rb, 8'h33, "LMCM 2");
            wait_tr("LMCM"); rd_port(4'd2, rb); chk8(rb, 8'h33, "LMCM 3");
            wait_ce("LMCM");
            // LMCM / POINT por carril (parche del MSXimus Z): 4 pixeles distintos
            wr_p0(19'h0D00, 8'h11); wr_p0(19'h0D01, 8'h22); wr_p0(19'h0D02, 8'h44); wr_p0(19'h0D03, 8'h88);
            wr_cmd(0, 13, 0, 0, 4, 1, 0, 8'h0C, 16'hFFFF, 0, 0, 8'h30);
            wait_tr("LMCMc"); rd_port(4'd2, rb); chk8(rb, 8'h11, "LMCM c0");
            wait_tr("LMCMc"); rd_port(4'd2, rb); chk8(rb, 8'h22, "LMCM c1");
            wait_tr("LMCMc"); rd_port(4'd2, rb); chk8(rb, 8'h44, "LMCM c2");
            wait_tr("LMCMc"); rd_port(4'd2, rb); chk8(rb, 8'h88, "LMCM c3");
            wait_ce("LMCMc");
            wr_cmd(2, 13, 0, 0, 0, 0, 0, 8'h0C, 16'hFFFF, 0, 0, 8'hD0);
            wait_tr("POINTc"); rd_port(4'd2, rb); chk8(rb, 8'h44, "POINT c2"); wait_ce("POINTc");
            rd_p0(19'h104, rb); chk8(rb, 8'h33, "P0 LMMV");
            rd_p0(19'hA64, rb); chk8(rb, 8'h33, "P0 LMMM");
            rd_p0(19'hC01, rb); chk8(rb, 8'hA2, "P0 LMMC");
            rd_p0(19'hEC8, rb); chk8(rb, 8'h55, "P0 PSET");
            wr_p0(19'hC06, 8'h99); repeat (40) @(posedge clk);
            chk(19'hC06, 8'h99, "P0 wr");
            wr_cmd(6, 12, 0, 0, 0, 0, 0, 8'h0C, 16'hFFFF, 0, 0, 8'hD0);
            wait_tr("POINT2"); rd_port(4'd2, rb); chk8(rb, 8'h99, "POINT P0"); wait_ce("POINT2");
            wr_cmd(0, 0, 4, 1, 8, 1, 0, 8'h00, 16'hFFFF, 16'h3333, 0, 8'h20); wait_ce("LMMV lop0");
            chk(19'h104, 8'h00, "LOP0"); chk(19'h204, 8'h33, "LOP0 f2");
            // V9990B6: final de PSET y ADVN (openMSX advancePointer): con AYE (R#52 bit 2) DY sube 1,
            // con AYM (bit 3) baja; DX se queda, SX = 0 y NY baja 1. Encadenados escribiendo solo R#52.
            wr_cmd(9, 0, 50, 20, 0, 7, 0, 8'h0C, 16'hFFFF, 16'h6666, 0, 8'hE4); wait_ce("PSET AYE");
            chk(19'h1432, 8'h66, "PSET AYE (50,20)"); adv_chk(50, 21, 6, "PSET AYE");
            wr_reg(6'd52, 8'hE4); repeat (40) @(posedge clk); wait_ce("PSET 2");
            chk(19'h1532, 8'h66, "PSET 2 (50,21)"); adv_chk(50, 22, 5, "PSET 2");
            wr_reg(6'd48, 8'h77); wr_reg(6'd49, 8'h77);
            wr_reg(6'd52, 8'hEC); repeat (40) @(posedge clk); wait_ce("PSET AYM");
            chk(19'h1632, 8'h77, "PSET AYM (50,22)"); adv_chk(50, 21, 4, "PSET AYM");
            wr_reg(6'd52, 8'hE0); repeat (40) @(posedge clk); wait_ce("PSET sin AYE");
            chk(19'h1532, 8'h77, "PSET sin AYE (50,21)"); adv_chk(50, 21, 3, "PSET sin AYE");
            nln0 = 0; for (y = 0; y < 212; y = y + 1) for (x = 0; x < 256; x = x + 1) if (u_vram.mem[y*256 + x] == 8'h99) nln0 = nln0 + 1;
            wr_reg(6'd48, 8'h99); wr_reg(6'd49, 8'h99);
            wr_reg(6'd52, 8'hF4); repeat (40) @(posedge clk); wait_ce("ADVN AYE");
            adv_chk(50, 22, 2, "ADVN AYE");
            chk(19'h1532, 8'h77, "ADVN no pinta (50,21)"); chk(19'h1632, 8'h77, "ADVN no pinta (50,22)");
            wr_reg(6'd52, 8'hFC); repeat (40) @(posedge clk); wait_ce("ADVN AYM");
            adv_chk(50, 21, 1, "ADVN AYM");
            wr_reg(6'd52, 8'hF0); repeat (40) @(posedge clk); wait_ce("ADVN");
            adv_chk(50, 21, 0, "ADVN");
            wr_reg(6'd52, 8'hF0); repeat (40) @(posedge clk); wait_ce("ADVN NY 0");
            adv_chk(50, 21, 12'hFFF, "ADVN NY 0 -> FFFh");
            nln = 0; for (y = 0; y < 212; y = y + 1) for (x = 0; x < 256; x = x + 1) if (u_vram.mem[y*256 + x] == 8'h99) nln = nln + 1;
            if (nln != nln0) begin $display("ERROR ADVN: %0d puntos de color 99h, antes %0d (ADVN no pinta)", nln, nln0); nerr = nerr + 1; end
            else $display("  ADVN no pinta: %0d puntos de 99h antes y despues (los del relleno)", nln);
            if (nerr == 0) $display("BLIT_OK"); else $display("BLIT_ERRORS %0d", nerr);
        end
    endtask

    // ------------------------------------------------------------------
    // +CMMC=1: CMMC (R#52 = 50h) en B, XIMM 512, a 2/4/8/16 bpp (R#6 = 84h..87h) contra un
    // modelo de la semantica del V9990 (manual de aplicacion y openMSX V9990CmdEngine::executeCMMC):
    // cada byte de P#2 son 8 pixeles, bit 7 primero; 1 -> FC (R#48/49), 0 -> BC (R#50/51). Los
    // bits siguen de una fila a la siguiente (NX no multiplo de 8) y los que sobran del ultimo
    // byte se tiran: la orden pide ceil(NX*NY/8) bytes. A 2/4/8 bpp el manual pide FC/BC repetidos
    // en todo el registro; a 16 bpp R#48/R#50 son el byte bajo del pixel (direccion par, VRAM0).
    // Con TP (LOP 1Ch) el pixel de color 0 no se escribe. Casos por modo: DX 144..147 con NX 8 y
    // 12 (NY 8), NX 5 x NY 3 (15 bits -> 2 bytes), NX 1 x NY 10 (2 bytes), NX 33 x NY 3 (99 bits ->
    // 13 bytes), 1 x 1 (sobran 7 bits) seguido de DX 155 (a 2 bpp, 11 pixeles dentro de la palabra),
    // DIX=1 y TP con BC = 0. Espera TR antes de cada
    // byte; CE tiene que bajar justo tras el ultimo, sin pedir ninguno de mas, y fuera del
    // rectangulo no se toca nada. Chase H.Q. (DiHalt) dibuja el marcador con CMMC 8x8 a 8 bpp.
    // ------------------------------------------------------------------
    integer cmmc_arg = 0, p2notr = 0;
    reg [7:0] cmmc_pat [0:15];
    function integer cmmc_px(input integer bpp, input integer x, input integer y);   // pixel (x,y), 512 px de ancho
        integer a;
        begin
            case (bpp)
                2:  begin a = y * 128 + x / 4; cmmc_px = (u_vram.mem[a] >> (6 - 2 * (x % 4))) & 3; end
                4:  begin a = y * 256 + x / 2; cmmc_px = (x & 1) ? (u_vram.mem[a] & 8'h0F) : (u_vram.mem[a] >> 4); end
                8:  cmmc_px = u_vram.mem[y * 512 + x];
                default: begin a = y * 1024 + 2 * x; cmmc_px = {u_vram.mem[a + 1], u_vram.mem[a]}; end
            endcase
        end
    endfunction
    task cmmc_wait_ce(input integer tmo, output integer ok);
        integer w;
        begin
            w = 0; while (dut.STATUS.CE && w < tmo) begin @(posedge clk); w = w + 1; end
            ok = !dut.STATUS.CE;
        end
    endtask
    // un caso: fondo bgr (LMMV 256x32), CMMC de NX x NY en (DX, 8); fail = 1 si algo no cuadra
    task cmmc_one(input integer bpp, input integer dx, input integer nx, input integer ny, input integer dix, input integer tp,
                  input [15:0] fcr, input [15:0] bcr, input [15:0] bgr, input integer fcp, input integer bcp, input integer bgp,
                  output integer fail);
        integer y, x, k, w, ok, nbytes, lost, extra, bad, outb, got, col, expv, lo, hi;
        begin
            nbytes = (nx * ny + 7) / 8;
            wr_cmd(0, 0, 0, 0, 256, 32, 0, 8'h0C, 16'hFFFF, bgr, 0, 8'h20); cmmc_wait_ce(4000000, ok);
            wr_cmd(0, 0, dx, 8, nx, ny, dix ? 8'h04 : 8'h00, tp ? 8'h1C : 8'h0C, 16'hFFFF, fcr, bcr, 8'h50);
            lost = 0;
            for (k = 0; k < nbytes; k = k + 1) begin
                if (p2notr) wr_port(4'd2, cmmc_pat[k]);     // +P2NOTR=1: sin mirar TR (SymbOS G9K); el puerto retiene
                else begin
                w = 0; while (!dut.STATUS.TR && dut.STATUS.CE && w < 400000) begin @(posedge clk); w = w + 1; end
                if (dut.STATUS.TR) wr_port(4'd2, cmmc_pat[k]);
                else lost = lost + 1;                       // CE bajo antes de tiempo o TR no sube
                end
            end
            cmmc_wait_ce(200000, ok);
            extra = 0;                                      // bytes que el motor pide de mas (se le dan ceros)
            while (!ok && extra < 40) begin
                w = 0; while (!dut.STATUS.TR && w < 200000) begin @(posedge clk); w = w + 1; end
                if (!dut.STATUS.TR) extra = 99;
                else begin wr_port(4'd2, 8'h00); extra = extra + 1; cmmc_wait_ce(20000, ok); end
            end
            if (!ok) begin wr_reg(6'd52, 8'h00); repeat (200) @(posedge clk); end      // STOP
            bad = 0;
            for (y = 0; y < ny; y = y + 1) for (x = 0; x < nx; x = x + 1) begin
                k = y * nx + x;
                col = cmmc_pat[k / 8][7 - (k % 8)] ? fcp : bcp;
                expv = (tp && col == 0) ? bgp : col;
                got = cmmc_px(bpp, dix ? dx - x : dx + x, 8 + y);
                if (got != expv) bad = bad + 1;
            end
            // alrededor del rectangulo (una columna y una fila a cada lado) sigue el fondo
            lo = dix ? dx - nx + 1 : dx; hi = dix ? dx : dx + nx - 1;
            outb = 0;
            for (y = 7; y <= 8 + ny; y = y + 1) for (x = lo - 1; x <= hi + 1; x = x + 1)
                if ((y == 7 || y == 8 + ny || x == lo - 1 || x == hi + 1) && cmmc_px(bpp, x, y) != bgp) outb = outb + 1;
            fail = (lost != 0 || extra != 0 || !ok || bad != 0 || outb != 0);
            $display("  %2d bpp DX=%0d NX=%0d NY=%0d DIX=%0d TP=%0d: %0d bytes, CE %0s; bytes de mas=%0d; sin TR=%0d; pixeles mal=%0d; fuera=%0d%0s",
                     bpp, dx, nx, ny, dix, tp, nbytes, ok ? "baja" : "NO baja", extra, lost, bad, outb, fail ? "  <-- MAL" : "");
            if (fail) for (y = 0; y < 2 && y < ny; y = y + 1) begin
                $write("     fila %0d (leido):  ", y);
                for (x = 0; x < nx; x = x + 1) $write(" %0h", cmmc_px(bpp, dix ? dx - x : dx + x, 8 + y));
                $write("\n     fila %0d (modelo): ", y);
                for (x = 0; x < nx; x = x + 1) begin
                    k = y * nx + x; col = cmmc_pat[k / 8][7 - (k % 8)] ? fcp : bcp;
                    $write(" %0h", (tp && col == 0) ? bgp : col);
                end
                $write("\n");
            end
        end
    endtask
    // ------------------------------------------------------------------
    // +PRO=1: V9990 Pro, fase 1 (C:\msx-v9990\docs\pro-fase1.md). Con CONFIG::ENABLE_PRO = 0 solo
    // comprueba que R#61-R#63 se leen FFh tambien tras la llave (un V9990 normal). Con la Pro:
    // bloqueada FFh; llave "PR" en R#63 (P#4 = BFh, WII); R#63 = 50h; E#0-E#2 = 50h 01h 01h; recorte
    // CX 117..140 x CY 9..17 sobre un LMMV/LMMM/LINE de 64 x 20 en (100,4) a 2/4/8/16 bpp (B, XIMM
    // 512): dentro del recorte y del rectangulo, pintado; el resto, el fondo. LMMV con DIX=DIY=1
    // desde (163,23). Recorte apagado: el rectangulo entero. Otra llave: bloqueada otra vez, R#63
    // FFh y el recorte sin efecto. Imprime PRO_OK.
    // ------------------------------------------------------------------
    integer pro_arg = 0;
    reg     pro_giro = 1;               // E#2 bit 6: lleva la copia escalada y girada
    task pro_sel(input [7:0] p4);       // P#4 directo (con WII/RII)
        begin wr_port(4'd4, p4); end
    endtask
    task pro_ext(input [7:0] idx, input [7:0] v);
        begin wr_reg(6'd62, idx); pro_sel(8'hBD); wr_port(4'd3, v); end
    endtask
    // cuenta los puntos de (96..167, 2..25) que no son lo esperado: dentro del rectangulo (100..163,
    // 4..23) y, si clip, del recorte (117..140, 9..17) -> fc; si no, bg
    function integer pro_bad(input integer bpp, input integer clip, input integer fc, input integer bg);
        integer x, y, e, ins;
        begin
            pro_bad = 0;
            for (y = 2; y <= 25; y = y + 1) for (x = 96; x <= 167; x = x + 1) begin
                ins = (x >= 100 && x <= 163 && y >= 4 && y <= 23);
                if (clip) ins = ins && (x >= 117 && x <= 140 && y >= 9 && y <= 17);
                e = ins ? fc : bg;
                if (cmmc_px(bpp, x, y) != e) pro_bad = pro_bad + 1;
            end
        end
    endfunction
    // V9990 Pro: barras fijas en B6 4 bpp. Fila y, punto x de la imagen: color 1 + ((y + x/64) % 15).
    // Scroll X = 8, Y = 50; barras: arriba 20 lineas, abajo desde la 400. Linea L de pantalla, punto x:
    // en las barras la fila L sin scroll; en medio, la fila L + 50 desde el punto x + 8.
    function integer bar_idx(input integer x, input integer y);
        bar_idx = 1 + ((y + x / 64) % 15);
    endfunction
    task pro_barras(output integer e);
        integer x, y, li, di, dd, ll, w, ex, ey;
        reg [7:0] v;
        begin
            e = 0;
            for (y = 0; y < 512; y = y + 1) for (x = 0; x < 1024; x = x + 2) begin
                v = {4'(bar_idx(x, y)), 4'(bar_idx(x + 1, y))};
                u_vram.mem[y * 512 + x / 2] = v;
            end
            for (x = 0; x < 16; x = x + 1) begin
                palc[x] = {5'((x * 7 + 3) & 31), 5'((x * 11 + 5) & 31), 5'((x * 13 + 1) & 31)};
                pal_set(x[5:0], palc[x][9:5], palc[x][14:10], palc[x][4:0]);
            end
            wr_reg(6'd13, 8'h00); wr_reg(6'd15, 8'h00); wr_reg(6'd16, 8'h00);
            wr_reg(6'd6, 8'h89); wr_reg(6'd7, 8'h41); wr_reg(6'd8, 8'hC0);
            wait_vs(1);
            wr_reg(6'd17, 8'd50); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'd0); wr_reg(6'd20, 8'd1);    // SCAY 50, SCAX 8 (R#19 bits 2:0 + R#20 x8)
            pro_ext(8'd16, 8'd20); pro_ext(8'd17, 8'd0); pro_ext(8'd18, 8'd144); pro_ext(8'd19, 8'd1);  // TOP 20, BOT 400
            pro_ext(8'd20, 8'h01);
            wait_vs(3);
            capture_frame;
            dd = -1; ll = -1;
            for (li = 0; li < 540 && ll < 0; li = li + 1)
                for (di = 0; di < 1024 && ll < 0; di = di + 1) if (fb_da[li][di]) begin dd = di; ll = li; end
            if (ll < 0) begin $display("ERROR barras: no hay imagen"); e = 1; end
            else begin
                w = 0;
                for (y = 0; y < 480; y = y + 1) for (x = 0; x < 640; x = x + 7) begin
                    if (y < 20 || y >= 400) begin ex = x; ey = y; end
                    else begin ex = x + 8; ey = y + 50; end
                    if (fb[ll + y][dd + x] !== palc[bar_idx(ex, ey)]) begin
                        w = w + 1;
                        if (w <= 6) $display("    barras (%0d,%0d): sale %04h, esperado %04h (fila %0d, punto %0d)", x, y, fb[ll + y][dd + x], palc[bar_idx(ex, ey)], ey, ex);
                    end
                end
                $display("  barras fijas (B6, scroll 8/50, arriba 20, abajo desde 400): %0d puntos mal de %0d", w, 480 * 92);
                e = w;
            end
            pro_ext(8'd20, 8'h00);
            wr_reg(6'd17, 8'd0); wr_reg(6'd19, 8'd0); wr_reg(6'd20, 8'd0);
            wr_reg(6'd7, 8'h00); wr_reg(6'd6, 8'h87);
        end
    endtask

    // ------------------------------------------------------------------
    // V9990 Pro Escritorio: ventanas por hardware (pro_ventanas.sv, E#13 bit 2). B6 a 4 bpp, el fondo en
    // el banco 0 y las imagenes de las ventanas en el banco 1. Cuatro entradas: tres que se solapan, una
    // que se sale por arriba y por la izquierda y otra por abajo y por la derecha. Se captura un cuadro y
    // cada punto tiene que ser el de la ventana mas alta que lo cubre o, si no, el del fondo.
    // ------------------------------------------------------------------
    integer ven_wx [0:3], ven_wy [0:3], ven_w [0:3], ven_h [0:3], ven_vx [0:3], ven_vy [0:3];
    integer ven_ord [0:3];
    // (a 2 bpp, colores 1-3)
    function integer ven_bg(input integer x, input integer y);
        ven_bg = (ven_bpp == 2) ? 1 + ((x / 16 + y / 16) % 3) : 1 + ((x / 16 + y / 16) % 15);
    endfunction
    function integer ven_img(input integer x, input integer y);
        ven_img = (ven_bpp == 2) ? 1 + ((x / 3 + y * 7) % 3) : 1 + ((x / 3 + y * 7) % 15);
    endfunction
    task ven_ent(input integer e, input integer wx, input integer wy, input integer w, input integer h,
                 input integer vx, input integer vy);
        reg [11:0] a, b;
        begin
            ven_wx[e] = wx; ven_wy[e] = wy; ven_w[e] = w; ven_h[e] = h; ven_vx[e] = vx; ven_vy[e] = vy;
            wr_reg(6'd62, 8'd80); pro_sel(8'hBD);
            wr_port(4'd3, 8'(e));
            a = wx; wr_port(4'd3, a[7:0]); wr_port(4'd3, {4'h0, a[11:8]});
            a = wy; wr_port(4'd3, a[7:0]); wr_port(4'd3, {4'h0, a[11:8]});
            a = w;  wr_port(4'd3, a[7:0]); wr_port(4'd3, {4'h0, a[11:8]});
            a = h;  wr_port(4'd3, a[7:0]); wr_port(4'd3, {4'h0, a[11:8]});
            b = vx; wr_port(4'd3, b[7:0]); wr_port(4'd3, {4'h0, b[11:8]});
            b = vy; wr_port(4'd3, b[7:0]); wr_port(4'd3, {4'h0, b[11:8]});
            wr_port(4'd3, 8'h01);                                   // banco 1
        end
    endtask
    function integer ven_esp(input integer x, input integer y);
        integer k, e, r;
        begin
            r = -1;
            for (k = 0; k < 4 && r < 0; k = k + 1) begin
                e = ven_ord[k];
                if (x >= ven_wx[e] && x < ven_wx[e] + ven_w[e] && y >= ven_wy[e] && y < ven_wy[e] + ven_h[e])
                    r = ven_img(ven_vx[e] + x - ven_wx[e], ven_vy[e] + y - ven_wy[e]);
            end
            ven_esp = (r < 0) ? ven_bg(x, y) : r;
        end
    endfunction
    // un punto a 1024 de ancho (XIMM 1024) a 2, 4 u 8 bpp
    task ven_px(input integer bpp, input integer bank, input integer x, input integer y, input integer v);
        integer a, sh;
        begin
            case (bpp)
                2: begin a = bank * 32'h80000 + y * 256 + x / 4; sh = 6 - 2 * (x % 4);
                         u_vram.mem[a] = (u_vram.mem[a] & ~(8'h03 << sh)) | ((v & 3) << sh); end
                4: begin a = bank * 32'h80000 + y * 512 + x / 2;
                         if (x & 1) u_vram.mem[a] = (u_vram.mem[a] & 8'hF0) | (v & 15);
                         else       u_vram.mem[a] = (u_vram.mem[a] & 8'h0F) | ((v & 15) << 4); end
                default: u_vram.mem[bank * 32'h80000 + y * 1024 + x] = v;
            endcase
        end
    endtask
    integer ven_bpp = 4;
    task pro_ventanas(input integer bpp, output integer e);
        integer x, y, li, di, dd, ll, w, ex, al;
        begin
            e = 0; ven_bpp = bpp;
            for (y = 0; y < ((bpp == 8) ? 480 : 512); y = y + 1) for (x = 0; x < 1024; x = x + 1) begin
                ven_px(bpp, 0, x, y, ven_bg(x, y));
                ven_px(bpp, 1, x, y, ven_img(x, y));
            end
            for (x = 0; x < 16; x = x + 1) begin
                palc[x] = {5'((x * 7 + 3) & 31), 5'((x * 11 + 5) & 31), 5'((x * 13 + 1) & 31)};
                pal_set(x[5:0], palc[x][9:5], palc[x][14:10], palc[x][4:0]);
            end
            wr_reg(6'd13, 8'h00); wr_reg(6'd15, 8'h00); wr_reg(6'd16, 8'h00);
            wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
            wr_reg(6'd6, (bpp == 2) ? 8'h88 : (bpp == 4) ? 8'h89 : 8'h8A); wr_reg(6'd7, 8'h41); wr_reg(6'd8, 8'hC0);
            // a 2 bpp, X y ancho en multiplos de 16
            al = (bpp == 2) ? 8 : 0;
            ven_ent(0,  40 + al,  30, 200 + al, 150,   0,   0);
            ven_ent(1, 160, 100, 320, 200, 256,   0);
            ven_ent(2, -24 - al, -10,  96 + 2 * al,  60,   0, 300);
            ven_ent(3, 600 - al, 440,  80,  80, 608, 300);
            ven_ord[0] = 2; ven_ord[1] = 1; ven_ord[2] = 0; ven_ord[3] = 3;    // de arriba abajo
            wr_reg(6'd62, 8'd95); pro_sel(8'hBD);
            wr_port(4'd3, 8'd4); wr_port(4'd3, 8'h21); wr_port(4'd3, 8'h03);
            pro_ext(8'd13, 8'h04);
            wait_vs(3);
            capture_frame;
            dd = -1; ll = -1;
            for (li = 0; li < 540 && ll < 0; li = li + 1)
                for (di = 0; di < 1024 && ll < 0; di = di + 1) if (fb_da[li][di]) begin dd = di; ll = li; end
            if (ll < 0) begin $display("ERROR ventanas: no hay imagen"); e = 1; end
            else begin
                w = 0;
                for (y = 0; y < 480; y = y + 1) for (x = 0; x < 640; x = x + 1) begin
                    ex = ven_esp(x, y);
                    if (fb[ll + y][dd + x] !== palc[ex]) begin
                        w = w + 1;
                        if (w <= 8) $display("    ventanas (%0d,%0d): sale %04h, esperado %04h (color %0d)", x, y, fb[ll + y][dd + x], palc[ex], ex);
                    end
                end
                $display("  ventanas por hardware (B6 %0d bpp, 4 entradas): %0d puntos mal de %0d; turnos perdidos %0d", bpp, w, 480 * 640, lost_slots());
                e = w + lost_slots();
            end
            // apagadas: el fondo otra vez
            pro_ext(8'd13, 8'h00);
            wr_reg(6'd7, 8'h00); wr_reg(6'd6, 8'h87);
        end
    endtask
    // ------------------------------------------------------------------
    // V9990 Pro, fase 4: copia escalada y girada (E#40-E#58). Un origen de 16 x 12 puntos en
    // (SX, SY) = (0, 120) y el destino en (200, 120), a 2/4/8/16 bpp (XIMM 512). Cada caso se compara
    // punto a punto con el mismo calculo en el banco de pruebas (u, v en 1/256 de punto).
    // ------------------------------------------------------------------
    integer rot_src [0:15][0:11];
    function integer rot_mask(input integer bpp);
        rot_mask = (bpp == 16) ? 32'hFFFF : ((1 << bpp) - 1);
    endfunction
    task px_set(input integer bpp, input integer bank, input integer x, input integer y, input integer val);
        integer a, sh;
        begin
            case (bpp)
                2:  begin a = bank * 32'h80000 + y * 128 + x / 4; sh = 6 - 2 * (x % 4);
                          u_vram.mem[a] = (u_vram.mem[a] & ~(8'h03 << sh)) | ((val & 3) << sh); end
                4:  begin a = bank * 32'h80000 + y * 256 + x / 2;
                          if (x & 1) u_vram.mem[a] = (u_vram.mem[a] & 8'hF0) | (val & 15);
                          else       u_vram.mem[a] = (u_vram.mem[a] & 8'h0F) | ((val & 15) << 4); end
                8:  u_vram.mem[bank * 32'h80000 + y * 512 + x] = val;
                default: begin a = bank * 32'h80000 + y * 1024 + 2 * x; u_vram.mem[a] = val & 8'hFF; u_vram.mem[a + 1] = (val >> 8) & 8'hFF; end
            endcase
        end
    endtask
    function integer px_get(input integer bpp, input integer bank, input integer x, input integer y);
        integer a;
        begin
            case (bpp)
                2:  begin a = bank * 32'h80000 + y * 128 + x / 4; px_get = (u_vram.mem[a] >> (6 - 2 * (x % 4))) & 3; end
                4:  begin a = bank * 32'h80000 + y * 256 + x / 2; px_get = (x & 1) ? (u_vram.mem[a] & 8'h0F) : (u_vram.mem[a] >> 4); end
                8:  px_get = u_vram.mem[bank * 32'h80000 + y * 512 + x];
                default: begin a = bank * 32'h80000 + y * 1024 + 2 * x; px_get = {u_vram.mem[a + 1], u_vram.mem[a]}; end
            endcase
        end
    endfunction
    function integer lop_px(input integer lo, input integer sv, input integer dv, input integer bpp);
        integer b, r, sb, db;
        begin
            r = 0;
            for (b = 0; b < bpp; b = b + 1) begin
                sb = (sv >> b) & 1; db = (dv >> b) & 1;
                if ((lo >> (sb * 2 + db)) & 1) r = r | (1 << b);
            end
            lop_px = r;
        end
    endfunction
    // un caso: rellena el origen (banco sb) y el destino (banco db, 96 x 48 desde (196, 116)) a mano,
    // lanza la copia (cola: con un LMMV delante, para que entre en la cola) y cuenta los puntos mal
    task rot_case(input string what, input integer bpp, input integer sbk, input integer dbk,
                  input integer u0, input integer v0, input integer dux, input integer dvx, input integer duy, input integer dvy,
                  input integer nx, input integer ny, input integer lo, input integer tp, input integer clip, input integer cola,
                  output integer bad);
        integer x, y, c, r, uu, vv, ui, vi, e, sv, bg, ok2, w, ins, shown;
        reg [7:0] st;
        reg [23:0] u24, v24;
        reg [15:0] d16;
        begin
            bg = 32'h5A5A & rot_mask(bpp);
            for (y = 0; y < 12; y = y + 1) for (x = 0; x < 16; x = x + 1) begin
                rot_src[x][y] = ((x * 7 + y * 13 + 1) * 37) & rot_mask(bpp);
                if ((x + y) % 5 == 0) rot_src[x][y] = 0;                // algunos 0, para TP
                px_set(bpp, sbk, x, 120 + y, rot_src[x][y]);
            end
            for (y = 116; y < 164; y = y + 1) for (x = 196; x < 292; x = x + 1) px_set(bpp, dbk, x, y, bg);
            pro_ext(8'd22, 8'(sbk)); pro_ext(8'd23, 8'(dbk));
            // recorte (si clip): 210..240 x 125..150
            wr_reg(6'd62, 8'h04); pro_sel(8'hBD);
            wr_port(4'd3, 8'd210); wr_port(4'd3, 8'h00); wr_port(4'd3, 8'd125); wr_port(4'd3, 8'h00);
            wr_port(4'd3, 8'd240); wr_port(4'd3, 8'h00); wr_port(4'd3, 8'd150); wr_port(4'd3, 8'h00);
            wr_port(4'd3, clip ? 8'h01 : 8'h00);
            // E#40-E#57
            u24 = u0; v24 = v0;
            wr_reg(6'd62, 8'd40); pro_sel(8'hBD);
            wr_port(4'd3, u24[7:0]); wr_port(4'd3, u24[15:8]); wr_port(4'd3, u24[23:16]);
            wr_port(4'd3, v24[7:0]); wr_port(4'd3, v24[15:8]); wr_port(4'd3, v24[23:16]);
            d16 = dux; wr_port(4'd3, d16[7:0]); wr_port(4'd3, d16[15:8]);
            d16 = dvx; wr_port(4'd3, d16[7:0]); wr_port(4'd3, d16[15:8]);
            d16 = duy; wr_port(4'd3, d16[7:0]); wr_port(4'd3, d16[15:8]);
            d16 = dvy; wr_port(4'd3, d16[7:0]); wr_port(4'd3, d16[15:8]);
            wr_port(4'd3, 8'd16); wr_port(4'd3, 8'd0); wr_port(4'd3, 8'd12); wr_port(4'd3, 8'd0);
            // SX, SY, DX, DY, NX, NY y LOP (R#45, con TP en el bit 4)
            wr_reg(6'd32, 8'd0); wr_reg(6'd33, 8'd0); wr_reg(6'd34, 8'd120); wr_reg(6'd35, 8'd0);
            wr_reg(6'd36, 8'd200); wr_reg(6'd37, 8'd0); wr_reg(6'd38, 8'd120); wr_reg(6'd39, 8'd0);
            wr_reg(6'd40, 8'(nx)); wr_reg(6'd41, 8'd0); wr_reg(6'd42, 8'(ny)); wr_reg(6'd43, 8'd0);
            wr_reg(6'd45, 8'((tp ? 8'h10 : 8'h00) | lo));
            if (cola == 2) begin
                // sin la cola: la copia y, mientras trabaja, un LMMV grande (filas 200-215, 256 puntos) con sus
                // registros (el coprocesador tomo los suyos al arrancar y tiene su propia entrada a la memoria)
                for (y = 200; y < 216; y = y + 1) for (x = 0; x < 256; x = x + 1) px_set(bpp, dbk, x, y, 8'h77);
                bad = 0;
            end
            else if (cola) begin
                // un LMMV pequeno en otro sitio (filas 200-203, banco de destino), y la copia detras: va a la cola
                pro_ext(8'd13, 8'h01);
                wr_cmd(0, 0, 0, 200, 64, 4, 0, 8'h0C, 16'hFFFF, 16'h0000, 0, 8'h20);
                wr_reg(6'd36, 8'd200); wr_reg(6'd37, 8'd0); wr_reg(6'd38, 8'd120); wr_reg(6'd39, 8'd0);
                wr_reg(6'd40, 8'(nx)); wr_reg(6'd41, 8'd0); wr_reg(6'd42, 8'(ny)); wr_reg(6'd43, 8'd0);
                wr_reg(6'd45, 8'((tp ? 8'h10 : 8'h00) | lo));
                wr_reg(6'd32, 8'd0); wr_reg(6'd33, 8'd0); wr_reg(6'd34, 8'd120); wr_reg(6'd35, 8'd0);
            end
            wr_reg(6'd62, 8'd58); pro_sel(8'hBD); wr_port(4'd3, 8'h00);
            if (cola == 2) begin
                repeat (20) @(posedge clk);
                wr_cmd(0, 0, 0, 200, 256, 16, 0, 8'h0C, 16'hFFFF, 16'h0000, 0, 8'h20);
                if (!dut.PRO_BUS.CE_EXT) begin $display("    (la copia ya habia acabado: no se prueba a la vez)"); bad = bad + 1; end
                if (!dut.STATUS.CE) begin $display("    (el LMMV no esta en marcha)"); bad = bad + 1; end
                w = 0; do begin rd_port(4'd5, st); w = w + 1; end while (st[0] && w < 400000);
                cmmc_wait_ce(8000000, ok2);
            end
            else if (cola) begin
                w = 0; do begin rd_port(4'd5, st); w = w + 1; end while (st[0] && w < 400000);
                pro_ext(8'd13, 8'h00);
            end
            else begin
                // sin la cola: P#5 (el coprocesador no sube STATUS.CE del blitter)
                w = 0; do begin rd_port(4'd5, st); w = w + 1; end while (st[0] && w < 400000);
            end
            // modelo
            if (cola != 2) bad = 0;
            shown = 0;
            for (y = 116; y < 164; y = y + 1) for (x = 196; x < 292; x = x + 1) begin
                e = bg;
                c = x - 200; r = y - 120;
                if (c >= 0 && c < nx && r >= 0 && r < ny) begin
                    uu = u0 + c * dux + r * duy; vv = v0 + c * dvx + r * dvy;
                    ui = uu >>> 8; vi = vv >>> 8;
                    ins = (ui >= 0 && ui < 16 && vi >= 0 && vi < 12);
                    if (clip) ins = ins && (x >= 210 && x <= 240 && y >= 125 && y <= 150);
                    if (ins) begin
                        sv = rot_src[ui][vi];
                        if (!(tp && sv == 0)) e = lop_px(lo, sv, bg, bpp);
                    end
                end
                if (px_get(bpp, dbk, x, y) != e) begin
                    bad = bad + 1;
                    if (shown < 5) begin shown = shown + 1; $display("    %0s (%0d,%0d): sale %0h, esperado %0h", what, x, y, px_get(bpp, dbk, x, y), e); end
                end
            end
            if (cola == 2) for (y = 200; y < 216; y = y + 1) for (x = 0; x < 256; x = x + 1)
                if (px_get(bpp, dbk, x, y) != 0) bad = bad + 1;            // el LMMV, entero
            // el origen no se toca (si esta en el mismo banco)
            for (y = 0; y < 12; y = y + 1) for (x = 0; x < 16; x = x + 1)
                if (px_get(bpp, sbk, x, 120 + y) != rot_src[x][y]) bad = bad + 1;
            $display("  %0s, %0d bpp: %0d puntos mal", what, bpp, bad);
            pro_ext(8'd12, 8'h00); pro_ext(8'd22, 8'h00); pro_ext(8'd23, 8'h00);
        end
    endtask
    task rot_test(output integer nb);
        integer c, bpp, b;
        begin
            nb = 0;
            wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
            for (c = 0; c < 4; c = c + 1) begin
                bpp = (c == 0) ? 2 : (c == 1) ? 4 : (c == 2) ? 8 : 16;
                wr_reg(6'd6, 8'h84 | c[7:0]);
                // al doble (cada punto, 2 x 2)
                rot_case("x2", bpp, 0, 0, 0, 0, 128, 0, 0, 128, 32, 24, 4'hC, 0, 0, 0, b); nb = nb + b;
                // girada 30 grados (cos 222, sen 128), empezando fuera del origen: lo de fuera no se pinta
                rot_case("30 grados", bpp, 0, 0, -1024, 512, 222, 128, -128, 222, 40, 30, 4'hC, 0, 0, 0, b); nb = nb + b;
                // a la mitad y al reves en X, con transparencia (TP: el 0 no se pinta)
                rot_case("mitad, espejo, TP", bpp, 0, 0, 15 * 256 + 128, 0, -512, 0, 0, 512, 8, 6, 4'hC, 1, 0, 0, b); nb = nb + b;
                // XOR con el destino y el recorte encendido
                rot_case("XOR y recorte", bpp, 0, 0, 0, 0, 96, 40, -40, 96, 64, 40, 4'h6, 0, 1, 0, b); nb = nb + b;
            end
            // 8 bpp: origen en el banco 1, destino en el 2, y por la cola (detras de un LMMV)
            wr_reg(6'd6, 8'h86);
            rot_case("bancos 1 -> 2 y cola", 8, 1, 2, 256, 0, 200, 60, -60, 200, 48, 36, 4'hC, 0, 0, 1, b); nb = nb + b;
            rot_case("a la vez que un LMMV", 8, 0, 0, 0, 0, 160, 20, -20, 160, 64, 40, 4'hC, 0, 0, 2, b); nb = nb + b;
            wr_reg(6'd6, 8'h87);
        end
    endtask
    // ------------------------------------------------------------------
    // V9990 Pro: ordenes rapidas (pro_rapido.sv, E#13 bit 1). Cada caso se hace dos veces sobre la misma
    // VRAM de partida (filas 96-170 de los bancos 0 y 1, un dibujo conocido): con el blitter (E#13 bit 1 a 0,
    // la referencia) y con las ordenes rapidas; la VRAM de las dos zonas tiene que salir igual byte a byte.
    // Tambien se mira quien lo hizo (el coprocesador sube P#6 CE: CE_EXT) y los ciclos.
    // ------------------------------------------------------------------
    localparam integer RAP_N = 171 * 1024;
    reg [7:0] rap_ref [0:2*RAP_N-1];
    integer rap_subidas = 0;            // veces que sube P#6 CE del coprocesador (CE_EXT)
    reg     rap_ce_ant = 0;
    always @(posedge clk) begin
        if (dut.PRO_BUS.CE_EXT && !rap_ce_ant) rap_subidas = rap_subidas + 1;
        rap_ce_ant = dut.PRO_BUS.CE_EXT;
    end
    task rap_init(input integer bpp);
        integer x, y, b;
        begin
            for (b = 0; b < 2; b = b + 1)
                for (y = 96; y <= 170; y = y + 1) for (x = 0; x < 512; x = x + 1)
                    px_set(bpp, b, x, y, ((x * 5 + y * 11 + 3 + b * 7) * 29) & rot_mask(bpp));
        end
    endtask
    // un caso; cola: un LMMV grande antes, para que este vaya por la cola
    task rap_run(input integer hs, input integer cola, input integer sbk, input integer dbk, input integer clip,
                 input integer sx, input integer sy, input integer dx, input integer dy, input integer nx, input integer ny,
                 input integer fc, input [7:0] op, output integer ciclos, output integer rapidas);
        integer w;
        begin
            pro_ext(8'd22, 8'(sbk)); pro_ext(8'd23, 8'(dbk));
            wr_reg(6'd62, 8'h04); pro_sel(8'hBD);                   // recorte 117..300 x 102..140
            wr_port(4'd3, 8'd117); wr_port(4'd3, 8'h00); wr_port(4'd3, 8'd102); wr_port(4'd3, 8'h00);
            wr_port(4'd3, 8'd44);  wr_port(4'd3, 8'h01); wr_port(4'd3, 8'd140); wr_port(4'd3, 8'h00);
            wr_port(4'd3, clip ? 8'h01 : 8'h00);
            pro_ext(8'd13, 8'((hs ? 2 : 0) | (cola ? 1 : 0)));
            rap_subidas = 0;
            if (cola) wr_cmd(0, 0, 3, 160, 300, 8, 0, 8'h0C, 16'hFFFF, 16'h9C9C, 0, 8'h20);
            wr_cmd(sx, sy, dx, dy, nx, ny, 0, 8'h0C, 16'hFFFF, fc, 0, op);
            w = 0;
            while ((dut.STATUS.CE || dut.PRO_BUS.BUSY) && w < 8000000) begin @(posedge clk); w = w + 1; end
            ciclos = w + 40;                                        // (wr_cmd espera 40 ciclos tras R#52)
            rapidas = rap_subidas;
            if (w >= 8000000) begin $display("ERROR rapidas: no acaba"); nerr = nerr + 1; end
            pro_ext(8'd13, 8'h00);
            pro_ext(8'd12, 8'h00);
            pro_ext(8'd22, 8'h00); pro_ext(8'd23, 8'h00);
        end
    endtask
    task rap_case(input string what, input integer bpp, input integer cola, input integer sbk, input integer dbk, input integer clip,
                  input integer sx, input integer sy, input integer dx, input integer dy, input integer nx, input integer ny,
                  input [7:0] op, input integer espera, output integer bad);
        integer i, c0, c1, r0, r1, fc, shown;
        begin
            fc = (bpp == 16) ? 16'hA53C : (bpp == 8) ? 16'h3CA5 : (bpp == 4) ? 16'h6D6D : 16'hE4E4;
            rap_init(bpp);
            rap_run(0, cola, sbk, dbk, clip, sx, sy, dx, dy, nx, ny, fc, op, c0, r0);
            for (i = 0; i < RAP_N; i = i + 1) begin rap_ref[i] = u_vram.mem[i]; rap_ref[RAP_N + i] = u_vram.mem[32'h80000 + i]; end
            rap_init(bpp);
            rap_run(1, cola, sbk, dbk, clip, sx, sy, dx, dy, nx, ny, fc, op, c1, r1);
            bad = 0; shown = 0;
            for (i = 0; i < 2 * RAP_N; i = i + 1)
                if (u_vram.mem[(i < RAP_N) ? i : (32'h80000 + i - RAP_N)] !== rap_ref[i]) begin
                    bad = bad + 1;
                    if (shown < 4) begin
                        shown = shown + 1;
                        $display("    %0s: byte %0d:%05h = %02h, el blitter da %02h", what, i / RAP_N, i % RAP_N,
                                 u_vram.mem[(i < RAP_N) ? i : (32'h80000 + i - RAP_N)], rap_ref[i]);
                    end
                end
            if (r0 != 0) begin $display("    %0s: sin ordenes rapidas, el coprocesador trabajo", what); bad = bad + 1; end
            if (r1 != espera) begin $display("    %0s: el coprocesador trabajo %0d veces, se esperaban %0d", what, r1, espera); bad = bad + 1; end
            $display("  rapidas %2d bpp %-20s: %0d bytes mal; blitter %0d ciclos, ahora %0d", bpp, what, bad, c0, c1);
        end
    endtask
    task rap_test(output integer nb);
        integer c, bpp, b, pw;
        begin
            nb = 0;
            wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
            for (c = 0; c < 4; c = c + 1) begin
                bpp = (c == 0) ? 2 : (c == 1) ? 4 : (c == 2) ? 8 : 16;
                pw  = 32 / bpp;                                     // puntos por palabra
                wr_reg(6'd6, 8'h84 | c[7:0]);
                rap_case("LMMV",               bpp, 0, 0, 0, 0,   0,   0, 13, 100, 150, 10, 8'h20, 1, b); nb = nb + b;
                rap_case("LMMV estrecho",      bpp, 0, 0, 0, 0,   0,   0, pw + 1, 104, 2, 3, 8'h20, 1, b); nb = nb + b;
                rap_case("LMMV banco 1",       bpp, 0, 0, 1, 0,   0,   0, 7, 98, 300, 4, 8'h20, 1, b); nb = nb + b;
                rap_case("LMMV recorte",       bpp, 0, 0, 0, 1,   0,   0, 100, 100, 64, 10, 8'h20, 1, b); nb = nb + b;
                rap_case("LMMV fuera recorte", bpp, 0, 0, 0, 1,   0,   0, 10, 100, 50, 10, 8'h20, 1, b); nb = nb + b;
                rap_case("LMMM",               bpp, 0, 0, 0, 0,  21, 130, 21 + 5 * pw, 100, 97, 12, 8'h40, 1, b); nb = nb + b;
                rap_case("LMMM banco 1 -> 0",  bpp, 0, 1, 0, 0,   3, 120, 3 + pw, 97, 200, 9, 8'h40, 1, b); nb = nb + b;
                rap_case("LMMM sube solapado", bpp, 0, 0, 0, 0,  40, 110, 40 + pw, 104, 80, 20, 8'h40, 1, b); nb = nb + b;
                rap_case("LMMM izq. solapado", bpp, 0, 0, 0, 0,  60, 120, 60 - pw, 120, 90, 6, 8'h40, 1, b); nb = nb + b;
                rap_case("LMMM recorte",       bpp, 0, 0, 0, 1,  90, 130, 90 + 2 * pw, 98, 80, 30, 8'h40, 1, b); nb = nb + b;
                rap_case("LMMM sin alinear",   bpp, 0, 0, 0, 0,  22, 130, 21, 100, 60, 8, 8'h40, 0, b); nb = nb + b;
                rap_case("LMMM baja solapado", bpp, 0, 0, 0, 0,  40, 104, 40, 110, 60, 20, 8'h40, 0, b); nb = nb + b;
                rap_case("LMMM der. solapado", bpp, 0, 0, 0, 0,  60, 120, 60 + pw, 120, 90, 6, 8'h40, 0, b); nb = nb + b;
                rap_case("cola: LMMV y LMMM",  bpp, 1, 0, 0, 0,  21, 130, 21 + 5 * pw, 100, 97, 12, 8'h40, 2, b); nb = nb + b;
            end
            wr_reg(6'd6, 8'h87);
        end
    endtask
    // V9990 Pro, fase 5: lo que sale por PRO_CAPA (las escrituras de la capa transparente)
    integer capa_n = 0;
    reg [13:0] capa_a [0:7];
    reg [7:0]  capa_d [0:7];
    always @(posedge clk) if (dut.PRO_CAPA[22]) begin
        if (capa_n < 8) begin capa_a[capa_n] = dut.PRO_CAPA[21:8]; capa_d[capa_n] = dut.PRO_CAPA[7:0]; end
        capa_n = capa_n + 1;
    end
    task capa_test(output integer nb);
        reg [7:0] r;
        begin
            nb = 0;
            capa_n = 0;
            wr_reg(6'd62, 8'd64); pro_sel(8'hBD); wr_port(4'd3, 8'hFE); wr_port(4'd3, 8'h2F);   // direccion 2FFEh
            wr_reg(6'd62, 8'd66); pro_sel(8'hBD);
            wr_port(4'd3, 8'h11); wr_port(4'd3, 8'h22); wr_port(4'd3, 8'h33);                    // 2FFEh, 2FFFh, 3000h
            repeat (20) @(posedge clk);
            if (capa_n != 3 || capa_a[0] != 14'h2FFE || capa_a[1] != 14'h2FFF || capa_a[2] != 14'h3000 ||
                capa_d[0] != 8'h11 || capa_d[1] != 8'h22 || capa_d[2] != 8'h33) begin
                $display("ERROR capa: %0d escrituras, %04h=%02h %04h=%02h %04h=%02h", capa_n, capa_a[0], capa_d[0], capa_a[1], capa_d[1], capa_a[2], capa_d[2]);
                nb = nb + 1;
            end
            wr_reg(6'd62, 8'd64); pro_sel(8'hFD); rd_port(4'd3, r); chk8(r, 8'h01, "E64 avanza");
            rd_port(4'd3, r); chk8(r, 8'h30, "E65");
            pro_ext(8'd67, 8'h01); pro_ext(8'd68, 8'd5);
            repeat (5) @(posedge clk);
            if (dut.PRO_CAPA[30:23] != 8'h01 || dut.PRO_CAPA[35:31] != 5'd5) begin
                $display("ERROR capa: control %02h, fila de arriba %0d", dut.PRO_CAPA[30:23], dut.PRO_CAPA[35:31]); nb = nb + 1;
            end
            $display("  capa: %0d escrituras pasadas, control %02h, arriba %0d", capa_n, dut.PRO_CAPA[30:23], dut.PRO_CAPA[35:31]);
        end
    endtask
    // ------------------------------------------------------------------
    // +PROTEST=1 (con +PRO=1): lo mismo que hace PROTEST.COM en el MSX (msx/protest.asm), escritura a
    // escritura y con el tiempo de un OUT del Z80 entre una y otra: la pantalla 5 (letras por hardware)
    // y la 9b (la lista con el blitter en las filas 0-63 y con las ordenes rapidas en las 128-191).
    // En la placa (24-11) las letras no movian la pluma y las rapidas dejaban mal el ultimo byte.
    // ------------------------------------------------------------------
    integer protest_arg = 0;
    integer zgap = 330;                 // un OUT del Z80 a 3,58 MHz, en ciclos de 108 MHz
    reg [7:0] zc [0:20];                // los 21 registros de una orden (R#32-R#52)
    reg [7:0] zfila [0:511];
    task zout(input [3:0] p, input [7:0] d);
        begin wr_port(p, d); repeat (zgap) @(posedge clk); end
    endtask
    task zce;                           // espera_ce: P#5 bit 0
        reg [7:0] st;
        integer w;
        begin
            w = 0;
            do begin rd_port(4'd5, st); repeat (zgap) @(posedge clk); w = w + 1; end while (st[0] && w < 200000);
            if (st[0]) $display("ERROR protest: CE no baja");
        end
    endtask
    task zwreg(input [7:0] a, input [7:0] e);
        integer s;
        begin for (s = 0; s < 2; s = s + 1) zout(s ? 4'd3 : 4'd4, s ? e : a); end
    endtask
    task zext(input [7:0] a, input [7:0] e);
        integer s;
        begin for (s = 0; s < 2; s = s + 1) zwreg(s ? 8'd61 : 8'd62, s ? e : a); end
    endtask
    task zorden;                        // orden: P#4 = 32 y 21 OUT a P#3 (R#52 arranca)
        integer s;
        begin zout(4'd4, 8'd32); for (s = 0; s < 21; s = s + 1) zout(4'd3, zc[s]); end
    endtask
    task zpon(input [15:0] sx, input [15:0] sy, input [15:0] dx, input [15:0] dy, input [15:0] nx, input [15:0] ny,
              input [7:0] lop, input [15:0] fc, input [7:0] op);
        begin
            zc[ 0] = sx[7:0]; zc[ 1] = sx[15:8]; zc[ 2] = sy[7:0]; zc[ 3] = sy[15:8];
            zc[ 4] = dx[7:0]; zc[ 5] = dx[15:8]; zc[ 6] = dy[7:0]; zc[ 7] = dy[15:8];
            zc[ 8] = nx[7:0]; zc[ 9] = nx[15:8]; zc[10] = ny[7:0]; zc[11] = ny[15:8];
            zc[12] = 8'h00;   zc[13] = lop;      zc[14] = 8'hFF;   zc[15] = 8'hFF;
            zc[16] = fc[7:0]; zc[17] = fc[15:8]; zc[18] = 8'h00;   zc[19] = 8'h00;
            zc[20] = op;
        end
    endtask
    // la lista de la comprobacion (comp_lista de protest.asm): 0 = orden, 1 = recorte
    integer ct [0:13], cs [0:13][0:7];
    initial begin
        ct[ 0]=0; cs[ 0][0]=0; cs[ 0][1]=0;  cs[ 0][2]=0;   cs[ 0][3]=0;  cs[ 0][4]=256; cs[ 0][5]=64; cs[ 0][6]=16'h9D27; cs[ 0][7]=8'h20;
        ct[ 1]=0; cs[ 1][0]=0; cs[ 1][1]=0;  cs[ 1][2]=3;   cs[ 1][3]=2;  cs[ 1][4]=61;  cs[ 1][5]=20; cs[ 1][6]=16'h5A36; cs[ 1][7]=8'h20;
        ct[ 2]=0; cs[ 2][0]=0; cs[ 2][1]=0;  cs[ 2][2]=10;  cs[ 2][3]=8;  cs[ 2][4]=7;   cs[ 2][5]=5;  cs[ 2][6]=16'hC3E1; cs[ 2][7]=8'h20;
        ct[ 3]=0; cs[ 3][0]=0; cs[ 3][1]=0;  cs[ 3][2]=37;  cs[ 3][3]=30; cs[ 3][4]=101; cs[ 3][5]=9;  cs[ 3][6]=16'h7F18; cs[ 3][7]=8'h20;
        ct[ 4]=0; cs[ 4][0]=0; cs[ 4][1]=0;  cs[ 4][2]=141; cs[ 4][3]=3;  cs[ 4][4]=2;   cs[ 4][5]=50; cs[ 4][6]=16'h0F0F; cs[ 4][7]=8'h20;
        ct[ 5]=0; cs[ 5][0]=3; cs[ 5][1]=2;  cs[ 5][2]=163; cs[ 5][3]=40; cs[ 5][4]=61;  cs[ 5][5]=20; cs[ 5][6]=0;        cs[ 5][7]=8'h40;
        ct[ 6]=0; cs[ 6][0]=0; cs[ 6][1]=10; cs[ 6][2]=16;  cs[ 6][3]=5;  cs[ 6][4]=120; cs[ 6][5]=20; cs[ 6][6]=0;        cs[ 6][7]=8'h40;
        ct[ 7]=0; cs[ 7][0]=40;cs[ 7][1]=44; cs[ 7][2]=24;  cs[ 7][3]=44; cs[ 7][4]=100; cs[ 7][5]=6;  cs[ 7][6]=0;        cs[ 7][7]=8'h40;
        ct[ 8]=0; cs[ 8][0]=5; cs[ 8][1]=2;  cs[ 8][2]=200; cs[ 8][3]=10; cs[ 8][4]=30;  cs[ 8][5]=10; cs[ 8][6]=0;        cs[ 8][7]=8'h40;
        ct[ 9]=1; cs[ 9][0]=50;cs[ 9][1]=45; cs[ 9][2]=180; cs[ 9][3]=60; cs[ 9][4]=1;
        ct[10]=0; cs[10][0]=0; cs[10][1]=0;  cs[10][2]=0;   cs[10][3]=40; cs[10][4]=256; cs[10][5]=24; cs[10][6]=16'h3399; cs[10][7]=8'h20;
        ct[11]=1; cs[11][0]=100;cs[11][1]=0; cs[11][2]=200; cs[11][3]=20; cs[11][4]=1;
        ct[12]=0; cs[12][0]=3; cs[12][1]=2;  cs[12][2]=131; cs[12][3]=1;  cs[12][4]=61;  cs[12][5]=20; cs[12][6]=0;        cs[12][7]=8'h40;
        ct[13]=1; cs[13][0]=0; cs[13][1]=0;  cs[13][2]=0;   cs[13][3]=0;  cs[13][4]=0;
    end
    task zzona(input integer y, input [7:0] e);     // dibuja_zona
        integer i, s;
        reg [7:0] v [0:8];
        begin
            zext(8'd13, e);
            for (i = 0; i < 14; i = i + 1) begin
                if (ct[i] == 0) begin
                    zpon(cs[i][0], cs[i][1] + y, cs[i][2], cs[i][3] + y, cs[i][4], cs[i][5], 8'h0C, cs[i][6], cs[i][7]);
                    zorden; zce;
                end else begin
                    v[0] = cs[i][0]; v[1] = 0; v[2] = cs[i][1] + y; v[3] = 0;
                    v[4] = cs[i][2]; v[5] = 0; v[6] = cs[i][3] + y; v[7] = 0; v[8] = cs[i][4];
                    zwreg(8'd62, 8'd4); zout(4'd4, 8'hBD);
                    for (s = 0; s < 9; s = s + 1) zout(4'd3, v[s]);
                end
            end
            zext(8'd13, 8'h00);
        end
    endtask
    task protest_test(output integer nb);
        integer c, k, i, sh, n, d, pl;
        reg [7:0] r, a, b;
        reg [8*32-1:0] frase;
        begin
            nb = 0;
            if (!$value$plusargs("ZGAP=%d", zgap)) zgap = 330;
            $display("---- PROTEST (pantallas 5 y 9b, con %0d ciclos entre OUT) ----", zgap);
            zwreg(8'd17, 0); zwreg(8'd18, 0); zwreg(8'd19, 0); zwreg(8'd20, 0);
            // ---- 5: letras por hardware ----
            zwreg(8'd6, 8'h82); zwreg(8'd7, 8'h00); zwreg(8'd13, 8'h40);
            zpon(0, 0, 0, 0, 256, 212, 8'h0C, 16'h0000, 8'h20); zorden; zce;       // fondo negro
            for (c = 8'h20; c < 8'h60; c = c + 1) for (k = 0; k < 8; k = k + 1)
                u_vram.mem[21'h10000 + c * 8 + k] = 8'((c * 29 + k * 13) | 8'h81);   // la letra (como carga_letra)
            zwreg(8'd62, 8'd24); zout(4'd4, 8'hBD);                                  // ext_bloque E#24-E#29
            zout(4'd3, 8'h00); zout(4'd3, 8'h00); zout(4'd3, 8'h01); zout(4'd3, 8'd8); zout(4'd3, 8'd3); zout(4'd3, 8'd0);
            zext(8'd30, 8'h20);
            zout(4'd4, 8'hBD);
            for (i = 0; i < 64; i = i + 1) zout(4'd3, 8'd8);
            zext(8'd13, 8'h01);                                                      // cola encendida
            zout(4'd4, 8'd38);                                                       // regs_bloque R#38-R#51
            zout(4'd3, 8'd100); zout(4'd3, 0); zout(4'd3, 0); zout(4'd3, 0); zout(4'd3, 0); zout(4'd3, 0);
            zout(4'd3, 8'h00); zout(4'd3, 8'h1C); zout(4'd3, 8'hFF); zout(4'd3, 8'hFF); zout(4'd3, 8'hFF); zout(4'd3, 8'hFF);
            zout(4'd3, 8'h00); zout(4'd3, 8'h00);
            zext(8'd32, 8'd16); zext(8'd33, 8'd0);
            zwreg(8'd62, 8'd36);
            frase = "HOLA MSX: LETRAS DE LA V9990 PRO";
            for (i = 0; i < 32; i = i + 1) begin
                zout(4'd4, 8'hBD); zout(4'd3, frase[8 * (31 - i) +: 8]);
                if ((i & 15) == 15) begin zce; zwreg(8'd62, 8'd36); end
            end
            zce;
            zext(8'd13, 8'h00);
            zwreg(8'd62, 8'd33); zout(4'd4, 8'hFD); rd_port(4'd3, r); pl = 256 * r;
            zwreg(8'd62, 8'd32); zout(4'd4, 8'hFD); rd_port(4'd3, r); pl = pl + r;
            zwreg(8'd62, 8'd15); zout(4'd4, 8'hFD); rd_port(4'd3, r);
            n = 0;
            for (i = 0; i < 256 * 8; i = i + 1) if (u_vram.mem[100 * 256 + (i / 256) * 256 + (i % 256)] != 0) n = n + 1;
            $display("  letras: pluma %04h (esperado 0110h), E#15 %02h, %0d puntos pintados en las filas 100-107", pl, r, n);
            if (pl != 16'h0110 || n == 0) nb = nb + 1;
            // ---- 9b: la comprobacion, a 2, 4, 8 y 16 bpp ----
            for (c = 0; c < 4; c = c + 1) begin
                sh = 6 + c;
                for (i = 0; i < 256 * (1 << sh); i = i + 1) u_vram.mem[i] = 8'($urandom);
                zwreg(8'd6, 8'h80 | c[7:0]); zwreg(8'd13, (c == 2) ? 8'h40 : 8'h00);
                zzona(0, 8'h00);
                zzona(128, 8'h02);
                n = 0;
                for (i = 0; i < 64 * (1 << sh); i = i + 1) begin
                    a = u_vram.mem[i]; b = u_vram.mem[i + 128 * (1 << sh)];
                    if (a != b) begin
                        if (n < 4) $display("    %0d bpp: fila %0d byte %0d: blitter %02h, rapidas %02h", 2 << c, i >> sh,
                                            i & ((1 << sh) - 1), a, b);
                        n = n + 1;
                    end
                end
                $display("  comprobacion %0d bpp: %0d bytes distintos", 2 << c, n);
                nb = nb + n;
                // y como lo lee el MSX (compara de protest.asm): R#3-R#5 y la fila por P#0
                n = 0;
                for (k = 0; k < 64; k = k + 1) begin
                    for (d = 0; d < 2; d = d + 1) begin
                        i = (k + 128 * d) << sh;
                        zout(4'd4, 8'd3); zout(4'd3, i[7:0]); zout(4'd3, i[15:8]); zout(4'd3, {5'd0, i[18:16]});
                        for (pl = 0; pl < (1 << sh); pl = pl + 1) begin
                            rd_port(4'd0, r); repeat (zgap) @(posedge clk);
                            if (d == 0) zfila[pl] = r;
                            else if (zfila[pl] != r) begin
                                if (n < 4) $display("    leido por P#0, %0d bpp: fila %0d byte %0d: blitter %02h, rapidas %02h (en la VRAM %02h y %02h)",
                                                    2 << c, k, pl, zfila[pl], r, u_vram.mem[(k << sh) + pl], u_vram.mem[((k + 128) << sh) + pl]);
                                n = n + 1;
                            end
                        end
                    end
                end
                $display("  comprobacion %0d bpp leyendo por P#0: %0d bytes distintos", 2 << c, n);
                nb = nb + n;
            end
            zwreg(8'd6, 8'h82);
        end
    endtask
    task pro_test;
        integer c, bpp, fcp, bgp, c2p, ok, b, nb, nin, nout, x, y;
        reg [15:0] fcr, bgr, c2r;
        reg [7:0] r;
        begin
            $display("---- PRO: V9990 Pro fase 1 (ENABLE_PRO = %0d) ----", CONFIG::ENABLE_PRO);
            nb = 0;
            // bloqueada
            pro_sel(8'hFF); rd_port(4'd3, r); chk8(r, 8'hFF, "R63 bloq");
            pro_sel(8'hFE); rd_port(4'd3, r); chk8(r, 8'hFF, "R62 bloq");
            pro_sel(8'hFD); rd_port(4'd3, r); chk8(r, 8'hFF, "R61 bloq");
            // llave "PR"
            pro_sel(8'hBF); wr_port(4'd3, 8'h50); wr_port(4'd3, 8'h52);
            pro_sel(8'hFF); rd_port(4'd3, r);
            if (CONFIG::ENABLE_PRO == 0) begin
                chk8(r, 8'hFF, "R63 sin Pro");
                if (nerr == 0) $display("PRO_OK (sin Pro: un V9990 normal)"); else $display("PRO_ERRORS %0d", nerr);
            end
            else begin
                chk8(r, 8'h50, "R63 desbloq");
                wr_reg(6'd62, 8'h00); pro_sel(8'hFD);
                rd_port(4'd3, r); chk8(r, 8'h50, "E0 ID");
                rd_port(4'd3, r); chk8(r, 8'h03, "E1 VER");
                rd_port(4'd3, r); pro_giro = r[6];
                if ((r & 8'hBF) !== ((CONFIG::ENABLE_PRO_CAPA != 0) ? 8'hBF : 8'h3F)) chk8(r, 8'h7F, "E2 FUN");
                $display("  E#2 = %02h (copia escalada y girada: %0s)", r, pro_giro ? "si" : "no, la Escritorio");
                rd_port(4'd3, r); chk8(r, 8'h04, "E3 bancos");
                pro_sel(8'hFE); rd_port(4'd3, r); chk8(r, 8'h04, "R62 avanza");
                if (protest_arg) begin : pt
                    integer ep;
                    protest_test(ep);
                    if (ep == 0 && nerr == 0) $display("PROTEST_OK"); else $display("PROTEST_ERRORS %0d", ep);
                    $finish;
                end
                // recorte 117..140 x 9..17, apagado
                wr_reg(6'd62, 8'h04); pro_sel(8'hBD);
                wr_port(4'd3, 8'd117); wr_port(4'd3, 8'h00); wr_port(4'd3, 8'd9);  wr_port(4'd3, 8'h00);
                wr_port(4'd3, 8'd140); wr_port(4'd3, 8'h00); wr_port(4'd3, 8'd17); wr_port(4'd3, 8'h00);
                wr_port(4'd3, 8'h00);
                wr_reg(6'd62, 8'h04); pro_sel(8'hFD); rd_port(4'd3, r); chk8(r, 8'd117, "E4 CX0");
                wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
                for (c = 0; c < 4; c = c + 1) begin
                    case (c)
                        0: begin bpp = 2;  fcr = 16'hAAAA; bgr = 16'h5555; c2r = 16'hFFFF; fcp = 2;       bgp = 1;       c2p = 3; end
                        1: begin bpp = 4;  fcr = 16'hDDDD; bgr = 16'h2222; c2r = 16'h7777; fcp = 4'hD;    bgp = 2;       c2p = 7; end
                        2: begin bpp = 8;  fcr = 16'h2F2F; bgr = 16'h2020; c2r = 16'h5A5A; fcp = 8'h2F;   bgp = 8'h20;   c2p = 8'h5A; end
                        default: begin bpp = 16; fcr = 16'hABCD; bgr = 16'h1234; c2r = 16'h5AC3; fcp = 16'hABCD; bgp = 16'h1234; c2p = 16'h5AC3; end
                    endcase
                    wr_reg(6'd6, 8'h84 | c[7:0]);
                    // fondo (recorte apagado) y la fuente del LMMM en las filas 40-59
                    pro_ext(8'd12, 8'h00);
                    wr_cmd(0, 0, 0, 0, 256, 32, 0, 8'h0C, 16'hFFFF, bgr, 0, 8'h20); cmmc_wait_ce(4000000, ok);
                    wr_cmd(0, 0, 100, 40, 64, 20, 0, 8'h0C, 16'hFFFF, c2r, 0, 8'h20); cmmc_wait_ce(4000000, ok);
                    // LMMV con recorte
                    pro_ext(8'd12, 8'h01);
                    wr_cmd(0, 0, 100, 4, 64, 20, 0, 8'h0C, 16'hFFFF, fcr, 0, 8'h20); cmmc_wait_ce(4000000, ok);
                    b = pro_bad(bpp, 1, fcp, bgp); $display("  %2d bpp LMMV recortado: %0d puntos mal", bpp, b); nb = nb + b;
                    // LMMV al reves (DIX = DIY = 1) desde (163,23), sobre el fondo de nuevo
                    pro_ext(8'd12, 8'h00);
                    wr_cmd(0, 0, 0, 0, 256, 32, 0, 8'h0C, 16'hFFFF, bgr, 0, 8'h20); cmmc_wait_ce(4000000, ok);
                    pro_ext(8'd12, 8'h01);
                    wr_cmd(0, 0, 163, 23, 64, 20, 8'h0C, 8'h0C, 16'hFFFF, fcr, 0, 8'h20); cmmc_wait_ce(4000000, ok);
                    b = pro_bad(bpp, 1, fcp, bgp); $display("  %2d bpp LMMV al reves recortado: %0d puntos mal", bpp, b); nb = nb + b;
                    // LMMM de la fuente (filas 40-59) al rectangulo
                    pro_ext(8'd12, 8'h00);
                    wr_cmd(0, 0, 0, 0, 256, 32, 0, 8'h0C, 16'hFFFF, bgr, 0, 8'h20); cmmc_wait_ce(4000000, ok);
                    pro_ext(8'd12, 8'h01);
                    wr_cmd(100, 40, 100, 4, 64, 20, 0, 8'h0C, 16'hFFFF, 0, 0, 8'h40); cmmc_wait_ce(4000000, ok);
                    b = pro_bad(bpp, 1, c2p, bgp); $display("  %2d bpp LMMM recortado: %0d puntos mal", bpp, b); nb = nb + b;
                    // LINE de (100,4), 64 de largo y 20 de bajada: ningun punto fuera del recorte, alguno dentro
                    pro_ext(8'd12, 8'h00);
                    wr_cmd(0, 0, 0, 0, 256, 32, 0, 8'h0C, 16'hFFFF, bgr, 0, 8'h20); cmmc_wait_ce(4000000, ok);
                    pro_ext(8'd12, 8'h01);
                    wr_cmd(0, 0, 100, 4, 64, 20, 0, 8'h0C, 16'hFFFF, fcr, 0, 8'hB0); cmmc_wait_ce(4000000, ok);
                    nin = 0; nout = 0;
                    for (y = 0; y < 32; y = y + 1) for (x = 0; x < 256; x = x + 1)
                        if (cmmc_px(bpp, x, y) != bgp) begin
                            if (x >= 117 && x <= 140 && y >= 9 && y <= 17) nin = nin + 1; else nout = nout + 1;
                        end
                    $display("  %2d bpp LINE recortada: %0d puntos dentro, %0d fuera", bpp, nin, nout);
                    if (nout != 0 || nin < 20) nb = nb + 1;
                    // recorte apagado: el rectangulo entero
                    pro_ext(8'd12, 8'h00);
                    wr_cmd(0, 0, 0, 0, 256, 32, 0, 8'h0C, 16'hFFFF, bgr, 0, 8'h20); cmmc_wait_ce(4000000, ok);
                    wr_cmd(0, 0, 100, 4, 64, 20, 0, 8'h0C, 16'hFFFF, fcr, 0, 8'h20); cmmc_wait_ce(4000000, ok);
                    b = pro_bad(bpp, 0, fcp, bgp); $display("  %2d bpp LMMV sin recorte: %0d puntos mal", bpp, b); nb = nb + b;
                end
                // ---- cola de ordenes (E#13 bit 0), a 8 bpp ----
                begin : cola
                    integer w, busy_seen, x, y, bad8, ok2;
                    reg [7:0] st, libres;
                    wr_reg(6'd6, 8'h86);
                    pro_ext(8'd12, 8'h00);
                    wr_cmd(0, 0, 0, 0, 256, 32, 0, 8'h0C, 16'hFFFF, 16'h1111, 0, 8'h20); cmmc_wait_ce(4000000, ok2);
                    pro_ext(8'd13, 8'h01);
                    // tres LMMV seguidos sin esperar: A (10,2) 60x20 color 22h, B (40,6) 60x20 33h, C (70,10) 60x20 44h
                    wr_cmd(0, 0, 10, 2, 60, 20, 0, 8'h0C, 16'hFFFF, 16'h2222, 0, 8'h20);
                    wr_cmd(0, 0, 40, 6, 60, 20, 0, 8'h0C, 16'hFFFF, 16'h3333, 0, 8'h20);
                    wr_cmd(0, 0, 70, 10, 60, 20, 0, 8'h0C, 16'hFFFF, 16'h4444, 0, 8'h20);
                    wr_reg(6'd62, 8'd14); pro_sel(8'hFD); rd_port(4'd3, libres);
                    rd_port(4'd3, st);
                    $display("  cola: tras encolar, E#14 = %0d libres, E#15 = %02h", libres, st);
                    if (libres == 8'd255 || st[0] != 1'b1) begin $display("ERROR cola: no se ve ocupada"); nb = nb + 1; end
                    // esperar a P#5 CE = 0
                    w = 0; busy_seen = 0;
                    do begin rd_port(4'd5, st); if (st[0]) busy_seen = 1; w = w + 1; end while (st[0] && w < 200000);
                    $display("  cola: P#5 CE a 0 tras %0d lecturas", w);
                    if (st[0]) begin $display("ERROR cola: CE no baja"); nb = nb + 1; end
                    bad8 = 0;
                    for (y = 0; y < 32; y = y + 1) for (x = 0; x < 160; x = x + 1) begin
                        reg [7:0] e;
                        e = 8'h11;
                        if (x >= 10 && x < 70  && y >= 2  && y < 22) e = 8'h22;
                        if (x >= 40 && x < 100 && y >= 6  && y < 26) e = 8'h33;
                        if (x >= 70 && x < 130 && y >= 10 && y < 30) e = 8'h44;
                        if (cmmc_px(8, x, y) != e) bad8 = bad8 + 1;
                    end
                    $display("  cola: tres LMMV seguidos: %0d puntos mal", bad8);
                    nb = nb + bad8;
                    wr_reg(6'd62, 8'd14); pro_sel(8'hFD); rd_port(4'd3, libres); rd_port(4'd3, st);
                    if (libres != 8'd255 || st[0]) begin $display("ERROR cola: no queda vacia (E#14 %0d, E#15 %02h)", libres, st); nb = nb + 1; end
                    // STOP con ordenes en la cola: un LMMV grande en marcha, dos encolados, STOP
                    wr_cmd(0, 0, 0, 0, 256, 32, 0, 8'h0C, 16'hFFFF, 16'h1111, 0, 8'h20);
                    wr_cmd(0, 0, 0, 40, 32, 4, 0, 8'h0C, 16'hFFFF, 16'h5555, 0, 8'h20);
                    wr_cmd(0, 0, 0, 44, 32, 4, 0, 8'h0C, 16'hFFFF, 16'h6666, 0, 8'h20);
                    wr_reg(6'd52, 8'h00);
                    w = 0; do begin rd_port(4'd5, st); w = w + 1; end while (st[0] && w < 200000);
                    repeat (2000) @(posedge clk);
                    bad8 = 0;
                    for (y = 40; y < 48; y = y + 1) for (x = 0; x < 32; x = x + 1)
                        if (cmmc_px(8, x, y) == 8'h55 || cmmc_px(8, x, y) == 8'h66) bad8 = bad8 + 1;
                    $display("  cola: STOP con dos encoladas: %0d puntos pintados de las encoladas (0 = bien)", bad8);
                    nb = nb + bad8;
                    pro_ext(8'd13, 8'h00);
                    wr_reg(6'd6, 8'h87);         // otra vez 16 bpp (el ultimo modo del bucle), para lo de abajo
                end
                // ---- bancos de VRAM (E#21 CPU, E#22 origen, E#23 destino), a 8 bpp, 512 de ancho ----
                begin : bancos
                    integer x, y, bad8, ok2;
                    reg [7:0] rv;
                    wr_reg(6'd6, 8'h86);
                    pro_ext(8'd12, 8'h00); pro_ext(8'd13, 8'h00);
                    // fondo del banco 0 (11h) en las filas 96-111
                    wr_cmd(0, 0, 0, 96, 256, 16, 0, 8'h0C, 16'hFFFF, 16'h1111, 0, 8'h20); cmmc_wait_ce(4000000, ok2);
                    // CPU: 5Ch en 00100h del banco 0, luego A1h en 00100h del banco 1
                    wr_p0(19'h00100, 8'h5C); repeat (40) @(posedge clk);
                    pro_ext(8'd21, 8'h01);
                    wr_p0(19'h00100, 8'hA1); repeat (40) @(posedge clk);
                    chk(19'h00100, 8'h5C, "P0 banco0");
                    if (u_vram.mem[21'h080100] !== 8'hA1) begin $display("ERROR bancos: P#0 en el banco 1: mem[080100h] = %02h", u_vram.mem[21'h080100]); nb = nb + 1; end
                    rd_p0(19'h00100, rv); chk8(rv, 8'hA1, "P0 lee b1");
                    pro_ext(8'd21, 8'h00);
                    rd_p0(19'h00100, rv); chk8(rv, 8'h5C, "P0 lee b0");
                    // blitter: LMMV de 77h en el banco 1 (0,100) 32x4; LMMM del banco 1 (0,100) al banco 2 (64,100)
                    pro_ext(8'd23, 8'h01);
                    wr_cmd(0, 0, 0, 100, 32, 4, 0, 8'h0C, 16'hFFFF, 16'h7777, 0, 8'h20); cmmc_wait_ce(4000000, ok2);
                    pro_ext(8'd22, 8'h01); pro_ext(8'd23, 8'h02);
                    wr_cmd(0, 100, 64, 100, 32, 4, 0, 8'h0C, 16'hFFFF, 0, 0, 8'h40); cmmc_wait_ce(4000000, ok2);
                    pro_ext(8'd22, 8'h00); pro_ext(8'd23, 8'h00);
                    bad8 = 0;
                    for (y = 100; y < 104; y = y + 1) for (x = 0; x < 32; x = x + 1) begin
                        if (u_vram.mem[21'h080000 + y * 512 + x] !== 8'h77) bad8 = bad8 + 1;        // banco 1: el LMMV
                        if (u_vram.mem[21'h100000 + y * 512 + 64 + x] !== 8'h77) bad8 = bad8 + 1;   // banco 2: la copia
                    end
                    for (y = 96; y < 112; y = y + 1) for (x = 0; x < 256; x = x + 1)
                        if (u_vram.mem[y * 512 + x] !== 8'h11) bad8 = bad8 + 1;                     // banco 0: sin tocar
                    $display("  bancos: P#0 en el banco 1 y LMMV/LMMM entre los bancos 1 y 2: %0d bytes mal", bad8);
                    nb = nb + bad8;
                    wr_reg(6'd6, 8'h87);
                end
                // ---- letras por hardware (fase 2): A B C D de 5, 7, 0 y 12 puntos, 8 de alto, espacio 1 ----
                begin : letras
                    integer c, k, x, y, i, j, w, px, bad8, ok2, wl [0:3], xl [0:3];
                    reg [7:0] st, g;
                    wr_reg(6'd6, 8'h86);
                    pro_ext(8'd12, 8'h00); pro_ext(8'd13, 8'h01);
                    // dibujos en 70000h (16 bytes por letra: PASO = 4), por la puerta de atras
                    for (c = 8'h41; c <= 8'h44; c = c + 1) for (k = 0; k < 16; k = k + 1)
                        u_vram.mem[21'h70000 + c * 16 + k] = 8'((c * 31 + k * 17) & 8'hFF);
                    // fondo 55h en (0..127, 40..71)
                    wr_cmd(0, 0, 0, 40, 128, 32, 0, 8'h0C, 16'hFFFF, 16'h5555, 0, 8'h20);
                    w = 0; do begin rd_port(4'd5, st); w = w + 1; end while (st[0] && w < 200000);
                    pro_ext(8'd24, 8'h00); pro_ext(8'd25, 8'h00); pro_ext(8'd26, 8'h07);   // BASE 70000h
                    pro_ext(8'd27, 8'd8);  pro_ext(8'd28, 8'd4);  pro_ext(8'd29, 8'd1);    // ALTO 8, PASO 4, ESPACIO 1
                    wr_reg(6'd62, 8'd30); pro_sel(8'hBD);
                    wr_port(4'd3, 8'h41);                                                 // ANCHO_N = 41h (y pasa a E#31)
                    wr_port(4'd3, 8'd5); wr_port(4'd3, 8'd7); wr_port(4'd3, 8'd0); wr_port(4'd3, 8'd12);
                    wr_reg(6'd62, 8'd32); pro_sel(8'hBD); wr_port(4'd3, 8'd20); wr_port(4'd3, 8'd0);   // pluma X = 20
                    // DY = 50, ARG 0, LOP 0Ch (sin TP), WM FFFFh, FC EEh, BC 11h
                    wr_reg(6'd38, 8'd50); wr_reg(6'd39, 8'd0); wr_reg(6'd44, 8'h00); wr_reg(6'd45, 8'h0C);
                    wr_reg(6'd46, 8'hFF); wr_reg(6'd47, 8'hFF);
                    wr_reg(6'd48, 8'hEE); wr_reg(6'd49, 8'hEE); wr_reg(6'd50, 8'h11); wr_reg(6'd51, 8'h11);
                    // las cuatro letras seguidas
                    wr_reg(6'd62, 8'd36); pro_sel(8'hBD);
                    // entre letra y letra, 200 ciclos (un OUT del Z80 a 3,58 MHz son 11 T: unos 330 ciclos de 108 MHz)
                    for (c = 8'h41; c <= 8'h44; c = c + 1) begin wr_port(4'd3, 8'(c)); repeat (200) @(posedge clk); end
                    w = 0; do begin rd_port(4'd5, st); w = w + 1; end while (st[0] && w < 200000);
                    wl[0] = 5; wl[1] = 7; wl[2] = 0; wl[3] = 12;
                    xl[0] = 20; xl[1] = 26; xl[2] = 34; xl[3] = 35;
                    bad8 = 0;
                    for (y = 40; y < 72; y = y + 1) for (x = 0; x < 128; x = x + 1) begin
                        reg [7:0] e;
                        e = 8'h55;
                        for (c = 0; c < 4; c = c + 1)
                            if (wl[c] != 0 && x >= xl[c] && x < xl[c] + wl[c] && y >= 50 && y < 58) begin
                                i = x - xl[c]; j = y - 50; k = j * wl[c] + i;
                                g = 8'(((8'h41 + c) * 31 + (k / 8) * 17) & 8'hFF);
                                e = g[7 - (k % 8)] ? 8'hEE : 8'h11;
                            end
                        if (cmmc_px(8, x, y) != e) begin
                            bad8 = bad8 + 1;
                            if (bad8 <= 6) $display("    letras (%0d,%0d): sale %02h, esperado %02h", x, y, cmmc_px(8, x, y), e);
                        end
                    end
                    wr_reg(6'd62, 8'd32); pro_sel(8'hFD); rd_port(4'd3, st); px = st; rd_port(4'd3, st); px = px + 256 * st;
                    $display("  letras: A B C D seguidas: %0d puntos mal; la pluma acaba en %0d (esperado 48)", bad8, px);
                    nb = nb + bad8 + (px != 48);
                    pro_ext(8'd13, 8'h00);
                    wr_reg(6'd6, 8'h87);
                end
                // ---- fase 4: copia escalada y girada ----
                if (pro_giro) begin : rot
                    integer er;
                    rot_test(er);
                    $display("  copia escalada y girada: %0d puntos mal en total", er);
                    nb = nb + er;
                end
                // ---- ordenes rapidas (pro_rapido.sv) ----
                begin : rap
                    integer erp;
                    rap_test(erp);
                    $display("  ordenes rapidas: %0d fallos en total", erp);
                    nb = nb + erp;
                end
                // ---- fase 5: la capa transparente (lo que sale hacia la salida HDMI) ----
                if (CONFIG::ENABLE_PRO_CAPA != 0) begin : capa
                    integer ec;
                    capa_test(ec); nb = nb + ec;
                end
                // ---- fase 3: B6 y B5 a 256 colores (8 bpp, lecturas de 64 bits), por la paleta ----
                begin : b6_256
                    integer k, e8a, e8b;
                    for (k = 0; k < 16; k = k + 1) begin
                        palc[k] = {5'((k * 7 + 3) & 31), 5'((k * 11 + 5) & 31), 5'((k * 13 + 1) & 31)};
                        pal_set(k[5:0], palc[k][9:5], palc[k][14:10], palc[k][4:0]);
                    end
                    wr_reg(6'd13, 8'h00); wr_reg(6'd15, 8'h05); wr_reg(6'd16, 8'h00);
                    wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
                    wr_reg(6'd8, 8'hC0);
                    pro_ext(8'd21, 8'h01);      // la CPU escribe en el banco 1 durante la captura (la imagen de 8 bpp llega a 78000h)
                    b6_case("B6 8bpp (Pro)", 8'h8A, 8'h41, 8, 480, e8a);
                    b6_case("B5 8bpp (Pro)", 8'h8A, 8'h01, 8, 400, e8b);
                    pro_ext(8'd21, 8'h00);
                    wr_reg(6'd7, 8'h00); wr_reg(6'd6, 8'h87);
                    $display("  B6/B5 a 256 colores: %0d y %0d fallos; turnos perdidos %0d", e8a, e8b, lost_slots());
                    nb = nb + e8a + e8b + lost_slots();
                end
                // ---- 0.5: la paleta de 256 (E#60): b0 encendida, b7-b6 el grupo de 64 de R#14/P#1 ----
                begin : p256
                    integer k, e9, ep;
                    reg [7:0] rr;
                    ep = 0;
                    wr_reg(6'd62, 8'd59); pro_sel(8'hFD); rd_port(4'd3, rr); chk8(rr, 8'h07, "E59 FUN");
                    rd_port(4'd3, rr); chk8(rr, 8'h00, "E60 tras el reset");
                    // los 256 colores, por grupos (el grupo en E#60 b7-b6, con la paleta de 256 aun apagada);
                    // distintos en k y k + 64, para que se vea si se pierden los bits altos
                    for (k = 0; k < 256; k = k + 1) begin
                        if ((k & 63) == 0) pro_ext(8'd60, {k[7:6], 6'b000000});
                        palc[k] = {5'((k * 7 + 3 + (k >> 6) * 9) & 31), 5'((k * 11 + 5 + (k >> 6) * 5) & 31), 5'((k * 13 + 1 + (k >> 6) * 3) & 31)};
                        pal_set(k[5:0], palc[k][9:5], palc[k][14:10], palc[k][4:0]);
                    end
                    // leer por P#1 la entrada 130 (grupo 2, entrada 2): el rojo
                    pro_ext(8'd60, 8'h80); wr_reg(6'd14, 8'h08); rd_port(4'd1, rr);
                    if (rr !== {3'b000, palc[130][9:5]}) begin $display("ERROR P256: P#1 de la entrada 130 = %02h, esperado %02h", rr, {3'b000, palc[130][9:5]}); ep = ep + 1; end
                    wr_reg(6'd62, 8'd60); pro_sel(8'hFD); rd_port(4'd3, rr); chk8(rr, 8'h80, "E60 leido");
                    pro_ext(8'd60, 8'h01);      // encendida, grupo 0
                    wr_reg(6'd13, 8'h00); wr_reg(6'd15, 8'h05); wr_reg(6'd8, 8'hC0);
                    pro_ext(8'd21, 8'h01);
                    b6_case("B6 8bpp, paleta de 256", 8'h8A, 8'h41, 9, 480, e9);
                    pro_ext(8'd21, 8'h00);
                    pro_ext(8'd60, 8'h00);      // apagada: lo que sigue, con la paleta de 64
                    wr_reg(6'd7, 8'h00); wr_reg(6'd6, 8'h87);
                    $display("  paleta de 256: %0d fallos en la imagen, %0d en P#1; turnos perdidos %0d", e9, ep, lost_slots());
                    nb = nb + e9 + ep + lost_slots();
                end
                begin : barras
                    integer eb;
                    pro_barras(eb); nb = nb + eb;
                end
                begin : ventanas
                    integer ev;
                    pro_ext(8'd21, 8'h00);
                    pro_ventanas(4, ev); nb = nb + ev;
                    pro_ventanas(2, ev); nb = nb + ev;
                    pro_ventanas(8, ev); nb = nb + ev;
                end
                // otra llave: bloqueada; el recorte (encendido) ya no actua
                pro_ext(8'd12, 8'h01);
                pro_sel(8'hBF); wr_port(4'd3, 8'h00);
                pro_sel(8'hFF); rd_port(4'd3, r); chk8(r, 8'hFF, "R63 rebloq");
                if (CONFIG::ENABLE_PRO_CAPA != 0 && dut.PRO_CAPA[30:23] != 8'h00) begin $display("ERROR capa: sigue encendida bloqueada"); nb = nb + 1; end
                wr_cmd(0, 0, 0, 0, 256, 32, 0, 8'h0C, 16'hFFFF, bgr, 0, 8'h20); cmmc_wait_ce(4000000, ok);
                wr_cmd(0, 0, 100, 4, 64, 20, 0, 8'h0C, 16'hFFFF, fcr, 0, 8'h20); cmmc_wait_ce(4000000, ok);
                b = pro_bad(bpp, 0, fcp, bgp); $display("  bloqueada otra vez: %0d puntos mal", b); nb = nb + b;
                if (nb != 0) begin $display("ERROR PRO: %0d fallos en el recorte", nb); nerr = nerr + 1; end
                if (nerr == 0) $display("PRO_OK"); else $display("PRO_ERRORS %0d", nerr);
            end
        end
    endtask
    task cmmc_test;
        integer c, bpp, d, n, f, nfail, ncase, fcp, bcp, tbg;
        reg [15:0] fcr, bcr, tbgr;
        begin
            cmmc_pat[0] = 8'hF0; cmmc_pat[1] = 8'h0F; cmmc_pat[2] = 8'hAA; cmmc_pat[3] = 8'h55;
            cmmc_pat[4] = 8'hFF; cmmc_pat[5] = 8'h00; cmmc_pat[6] = 8'h81; cmmc_pat[7] = 8'h7E;
            cmmc_pat[8] = 8'hC3; cmmc_pat[9] = 8'h3C; cmmc_pat[10] = 8'h96; cmmc_pat[11] = 8'h69;
            cmmc_pat[12] = 8'h12; cmmc_pat[13] = 8'h34; cmmc_pat[14] = 8'h56; cmmc_pat[15] = 8'h78;
            wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
            nfail = 0; ncase = 0;
            for (c = 0; c < 4; c = c + 1) begin
                case (c)
                    0: begin bpp = 2;  fcr = 16'hAAAA; bcr = 16'h5555; fcp = 2;       bcp = 1;       tbgr = 16'hFFFF; tbg = 3; end
                    1: begin bpp = 4;  fcr = 16'hDDDD; bcr = 16'h2222; fcp = 4'hD;    bcp = 2;       tbgr = 16'h7777; tbg = 7; end
                    2: begin bpp = 8;  fcr = 16'h2F2F; bcr = 16'h2020; fcp = 8'h2F;   bcp = 8'h20;   tbgr = 16'h5A5A; tbg = 8'h5A; end
                    default: begin bpp = 16; fcr = 16'hABCD; bcr = 16'h1234; fcp = 16'hABCD; bcp = 16'h1234; tbgr = 16'h5AC3; tbg = 16'h5AC3; end
                endcase
                wr_reg(6'd6, 8'h84 | c[7:0]);              // B, XIMM 512, CLRM = c
                $display("---- CMMC %0d bpp (R#6=%02h) ----", bpp, 8'h84 | c[7:0]);
                for (n = 8; n <= 12; n = n + 4)
                    for (d = 144; d <= 147; d = d + 1) begin
                        cmmc_one(bpp, d, n, 8, 0, 0, fcr, bcr, 16'h0000, fcp, bcp, 0, f); nfail = nfail + f; ncase = ncase + 1;
                    end
                cmmc_one(bpp, 145, 5, 3, 0, 0, fcr, bcr, 16'h0000, fcp, bcp, 0, f); nfail = nfail + f; ncase = ncase + 1;
                cmmc_one(bpp, 147, 1, 10, 0, 0, fcr, bcr, 16'h0000, fcp, bcp, 0, f); nfail = nfail + f; ncase = ncase + 1;
                cmmc_one(bpp, 141, 33, 3, 0, 0, fcr, bcr, 16'h0000, fcp, bcp, 0, f); nfail = nfail + f; ncase = ncase + 1;
                cmmc_one(bpp, 150, 1, 1, 0, 0, fcr, bcr, 16'h0000, fcp, bcp, 0, f); nfail = nfail + f; ncase = ncase + 1;
                cmmc_one(bpp, 155, 12, 8, 0, 0, fcr, bcr, 16'h0000, fcp, bcp, 0, f); nfail = nfail + f; ncase = ncase + 1;
                cmmc_one(bpp, 150, 12, 8, 1, 0, fcr, bcr, 16'h0000, fcp, bcp, 0, f); nfail = nfail + f; ncase = ncase + 1;
                cmmc_one(bpp, 146, 12, 8, 0, 1, fcr, 16'h0000, tbgr, fcp, 0, tbg, f); nfail = nfail + f; ncase = ncase + 1;
            end
            $display("CMMC: %0d casos, %0d mal", ncase, nfail);
            if (nfail == 0) $display("CMMC_OK"); else $display("CMMC_FAIL %0d", nfail);
        end
    endtask
    // ------------------------------------------------------------------
    // +P2NOTR=1 (con +CMMC=1): rampa069/v9990 a3ee809. SymbOS G9K manda los bytes del CMMC/LMMC sin
    // mirar TR y escribe R#6 justo antes de lanzar un comando. (1) El CMMC de arriba sin sondear TR y un
    // LMMC 16x2 a 8 bpp de 32 bytes seguidos: el puerto tiene que retener (WAIT_n) el P#2 hasta que el
    // motor lo pueda tomar, sin perder ni pisar bytes. (2) R#6 -> comando / P#0 enseguida: el mapeo de
    // VRAM y el modo del motor siguen a R#6 al instante (P1 <-> bitmap, con desfases distintos respecto
    // a la linea de pantalla). Imprime P2NOTR_OK.
    // ------------------------------------------------------------------
    task p2notr_extra;
        integer i, j, x, y, k, bad, ok, ph, bad_lmmc, bad_map, bad_cmd;
        reg [18:0] a;
        begin
            bad_lmmc = 0; bad_map = 0; bad_cmd = 0;
            wr_reg(6'd6, 8'h86);                           // B, XIMM 512, 8 bpp
            wr_cmd(0, 0, 100, 100, 16, 2, 0, 8'h0C, 16'hFFFF, 0, 0, 8'h10);   // LMMC 16x2
            for (k = 0; k < 32; k = k + 1) wr_port(4'd2, 8'h40 + k[7:0]);     // sin mirar TR
            cmmc_wait_ce(200000, ok);
            if (!ok) begin wr_reg(6'd52, 8'h00); repeat (200) @(posedge clk); end      // STOP: que no contagie al resto
            for (y = 0; y < 2; y = y + 1) for (x = 0; x < 16; x = x + 1)
                if (u_vram.mem[(100 + y) * 512 + 100 + x] !== (8'h40 + y * 16 + x)) bad_lmmc = bad_lmmc + 1;
            $display("  LMMC 16x2 sin TR: CE %0s, pixeles mal=%0d%0s", ok ? "baja" : "NO baja", bad_lmmc, (bad_lmmc != 0 || !ok) ? "  <-- MAL" : "");
            for (i = 0; i < 24; i = i + 1) begin
                repeat (i * 137) @(posedge clk);
                a = 19'h01000 + i * 19'h111;
                wr_reg(6'd6, 8'h00);                       // P1
                wr_reg(6'd0, a[7:0]); wr_reg(6'd1, a[15:8]); wr_reg(6'd2, {5'd0, a[18:16]});
                wr_port(4'd0, 8'hA0 + i[7:0]); repeat (60) @(posedge clk);
                ph = (a & 19'h3FFFF) * 2 + a[18];          // mapa P1 de t9990_ram.sv
                if (u_vram.mem[ph] !== 8'hA0 + i[7:0]) bad_map = bad_map + 1;
                wr_reg(6'd6, 8'h86);                       // bitmap, y el comando enseguida
                wr_cmd(0, 0, i * 8, 40 + i, 8, 1, 0, 8'h0C, 16'hFFFF, 16'h5A5A, 0, 8'h20); cmmc_wait_ce(200000, ok);
                for (j = 0; j < 8; j = j + 1) if (u_vram.mem[(40 + i) * 512 + i * 8 + j] !== 8'h5A) bad_cmd = bad_cmd + 1;
                wr_reg(6'd0, a[7:0]); wr_reg(6'd1, a[15:8]); wr_reg(6'd2, {5'd0, a[18:16]});
                wr_port(4'd0, 8'hC0 + i[7:0]); repeat (60) @(posedge clk);
                if (u_vram.mem[a] !== 8'hC0 + i[7:0]) bad_map = bad_map + 1;
            end
            $display("  R#6 inmediato: mapeo P#0 mal=%0d, comando mal=%0d", bad_map, bad_cmd);
            if (bad_lmmc == 0 && bad_map == 0 && bad_cmd == 0 && ok) $display("P2NOTR_OK"); else $display("P2NOTR_FAIL");
        end
    endtask
    // ------------------------------------------------------------------
    // +CMMM=1: CMMM (R#52 = 70h) en B, XIMM 512, a 2/4/8/16 bpp (R#6 = 84h..87h) contra un modelo de
    // la semantica del V9990 (manual de aplicacion y openMSX V9990CmdEngine::executeCMMM): igual que el
    // CMMC, pero los bytes salen de la VRAM lineal desde SA (R#32, R#34, R#35[2:0]; R#33 no cuenta), uno
    // detras de otro: 8 pixeles por byte, bit 7 primero, los bits siguen de una fila a la siguiente y
    // los que sobran del ultimo byte se tiran. La fuente (80 bytes en 60000h) se escribe por P#0 una
    // sola vez. Casos por modo: NX 8 x NY 7 (el marcador de Chase H.Q.) y NX 12 x NY 5 con SA en las
    // 4 posiciones dentro de la palabra de 32 bits y DX 144..147, 5x3, 1x10, 33x3, 32x12 (el retrato),
    // 1x1, DIX=1 y TP con BC = 0. Ademas de los pixeles y del borde, cuenta las lecturas del motor en
    // 60000h-6FFFFh: tienen que ser justo las palabras que cubren los ceil(NX*NY/8) bytes.
    // ------------------------------------------------------------------
    integer cmmm_arg = 0, cmmm_rd = 0;
    reg     cmmm_mon = 0, cm_oe_q = 1;
    reg [7:0] cmmm_src [0:79];
    localparam [18:0] CMMM_BASE = 19'h60000;
    always @(posedge clk) begin
        cm_oe_q <= dut.CMD_MEM.OE_n;
        if (cmmm_mon && cm_oe_q && !dut.CMD_MEM.OE_n && dut.CMD_MEM.ADDR[18:16] == 3'd6) cmmm_rd = cmmm_rd + 1;
    end
    task cmmm_one(input integer bpp, input integer sa, input integer dx, input integer nx, input integer ny, input integer dix,
                  input integer tp, input [15:0] fcr, input [15:0] bcr, input [15:0] bgr, input integer fcp, input integer bcp,
                  input integer bgp, output integer fail);
        integer y, x, k, ok, nbytes, nwords, bad, outb, got, col, expv, lo, hi, a0;
        begin
            nbytes = (nx * ny + 7) / 8;
            a0 = sa - CMMM_BASE;
            nwords = ((sa + nbytes - 1) >> 2) - (sa >> 2) + 1;
            wr_cmd(0, 0, 0, 0, 256, 32, 0, 8'h0C, 16'hFFFF, bgr, 0, 8'h20); cmmc_wait_ce(4000000, ok);
            cmmm_rd = 0; cmmm_mon = 1;
            // SX alto (R#33) = 5: el CMMM no lo usa
            wr_cmd({8'h05, sa[7:0]}, {5'd0, sa[18:8]}, dx, 8, nx, ny, dix ? 8'h04 : 8'h00, tp ? 8'h1C : 8'h0C, 16'hFFFF, fcr, bcr, 8'h70);
            cmmc_wait_ce(400000, ok);
            cmmm_mon = 0;
            if (!ok) begin wr_reg(6'd52, 8'h00); repeat (200) @(posedge clk); end      // STOP
            bad = 0;
            for (y = 0; y < ny; y = y + 1) for (x = 0; x < nx; x = x + 1) begin
                k = y * nx + x;
                col = cmmm_src[a0 + k / 8][7 - (k % 8)] ? fcp : bcp;
                expv = (tp && col == 0) ? bgp : col;
                got = cmmc_px(bpp, dix ? dx - x : dx + x, 8 + y);
                if (got != expv) bad = bad + 1;
            end
            lo = dix ? dx - nx + 1 : dx; hi = dix ? dx : dx + nx - 1;
            outb = 0;
            for (y = 7; y <= 8 + ny; y = y + 1) for (x = lo - 1; x <= hi + 1; x = x + 1)
                if ((y == 7 || y == 8 + ny || x == lo - 1 || x == hi + 1) && cmmc_px(bpp, x, y) != bgp) outb = outb + 1;
            fail = (!ok || bad != 0 || outb != 0 || cmmm_rd != nwords);
            $display("  %2d bpp SA=%05h DX=%0d NX=%0d NY=%0d DIX=%0d TP=%0d: %0d bytes, CE %0s; lecturas=%0d (esperadas %0d); pixeles mal=%0d; fuera=%0d%0s",
                     bpp, sa, dx, nx, ny, dix, tp, nbytes, ok ? "baja" : "NO baja", cmmm_rd, nwords, bad, outb, fail ? "  <-- MAL" : "");
            if (fail) for (y = 0; y < 2 && y < ny; y = y + 1) begin
                $write("     fila %0d (leido):  ", y);
                for (x = 0; x < nx; x = x + 1) $write(" %0h", cmmc_px(bpp, dix ? dx - x : dx + x, 8 + y));
                $write("\n     fila %0d (modelo): ", y);
                for (x = 0; x < nx; x = x + 1) begin
                    k = y * nx + x; col = cmmm_src[a0 + k / 8][7 - (k % 8)] ? fcp : bcp;
                    $write(" %0h", (tp && col == 0) ? bgp : col);
                end
                $write("\n");
            end
        end
    endtask
    task cmmm_test;
        integer c, bpp, d, n, f, nfail, ncase, fcp, bcp, tbg, j;
        reg [15:0] fcr, bcr, tbgr;
        begin
            for (j = 0; j < 80; j = j + 1) cmmm_src[j] = ((j * 73) ^ (j >> 1) ^ 8'hA5) & 8'hFF;
            cmmm_src[5] = 8'h00; cmmm_src[6] = 8'hFF; cmmm_src[21] = 8'h80; cmmm_src[22] = 8'h01;
            wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
            wr_reg(6'd0, CMMM_BASE[7:0]); wr_reg(6'd1, CMMM_BASE[15:8]); wr_reg(6'd2, {5'd0, CMMM_BASE[18:16]});
            for (j = 0; j < 80; j = j + 1) wr_port(4'd0, cmmm_src[j]);
            nfail = 0; ncase = 0;
            for (c = 0; c < 4; c = c + 1) begin
                case (c)
                    0: begin bpp = 2;  fcr = 16'hAAAA; bcr = 16'h5555; fcp = 2;       bcp = 1;       tbgr = 16'hFFFF; tbg = 3; end
                    1: begin bpp = 4;  fcr = 16'hDDDD; bcr = 16'h2222; fcp = 4'hD;    bcp = 2;       tbgr = 16'h7777; tbg = 7; end
                    2: begin bpp = 8;  fcr = 16'h2323; bcr = 16'h2121; fcp = 8'h23;   bcp = 8'h21;   tbgr = 16'h5A5A; tbg = 8'h5A; end
                    default: begin bpp = 16; fcr = 16'hABCD; bcr = 16'h1234; fcp = 16'hABCD; bcp = 16'h1234; tbgr = 16'h5AC3; tbg = 16'h5AC3; end
                endcase
                wr_reg(6'd6, 8'h84 | c[7:0]);              // B, XIMM 512, CLRM = c
                $display("---- CMMM %0d bpp (R#6=%02h) ----", bpp, 8'h84 | c[7:0]);
                for (n = 8; n <= 12; n = n + 4)
                    for (d = 0; d < 4; d = d + 1) begin       // SA % 4 = 0, 1, 2, 3 (d*5) con DX 144..147
                        cmmm_one(bpp, CMMM_BASE + d * 5 + (n == 12 ? 20 : 0), 144 + d, n, n == 8 ? 7 : 5, 0, 0, fcr, bcr, 16'h0000, fcp, bcp, 0, f);
                        nfail = nfail + f; ncase = ncase + 1;
                    end
                cmmm_one(bpp, CMMM_BASE + 3,  145, 5, 3, 0, 0, fcr, bcr, 16'h0000, fcp, bcp, 0, f); nfail = nfail + f; ncase = ncase + 1;
                cmmm_one(bpp, CMMM_BASE + 2,  147, 1, 10, 0, 0, fcr, bcr, 16'h0000, fcp, bcp, 0, f); nfail = nfail + f; ncase = ncase + 1;
                cmmm_one(bpp, CMMM_BASE + 9,  141, 33, 3, 0, 0, fcr, bcr, 16'h0000, fcp, bcp, 0, f); nfail = nfail + f; ncase = ncase + 1;
                cmmm_one(bpp, CMMM_BASE + 28, 176, 32, 12, 0, 0, fcr, bcr, 16'h0000, fcp, bcp, 0, f); nfail = nfail + f; ncase = ncase + 1;
                cmmm_one(bpp, CMMM_BASE + 7,  150, 1, 1, 0, 0, fcr, bcr, 16'h0000, fcp, bcp, 0, f); nfail = nfail + f; ncase = ncase + 1;
                cmmm_one(bpp, CMMM_BASE + 6,  150, 12, 8, 1, 0, fcr, bcr, 16'h0000, fcp, bcp, 0, f); nfail = nfail + f; ncase = ncase + 1;
                cmmm_one(bpp, CMMM_BASE + 1,  146, 12, 8, 0, 1, fcr, 16'h0000, tbgr, fcp, 0, tbg, f); nfail = nfail + f; ncase = ncase + 1;
            end
            $display("CMMM: %0d casos, %0d mal", ncase, nfail);
            if (nfail == 0) $display("CMMM_OK"); else $display("CMMM_FAIL %0d", nfail);
        end
    endtask

    // ------------------------------------------------------------------
    // +ORDEN=1 (R#6 = 87h y 86h): orden de los bytes del color contra el manual y openMSX
    // (V9990CmdEngine Bpp16::psetColor, executeLMMC/LMCM): a 16 bpp R#48 es el byte bajo del pixel y va a
    // la direccion par (VRAM0), igual que lee la pantalla BD16. LMMV con fondo asimetrico (5AC3h) y WM
    // 00FFh, LMMC (1er byte = bajo), PSET, LINE, LMCM (byte bajo primero), SRCH (encuentra 1234h y no
    // 3412h) y CMMC. A 8 bpp: CMMM con SA = 7FFFEh (los bytes siguen en 00000h, vuelta de 512 KB) y NX*NY
    // = 40, y un diagnostico de CMMC con R#48 != R#49 (el manual pide repetirlos; no cuenta como error).
    // ------------------------------------------------------------------
    integer orden_arg = 0;
    task orden_px16(input integer x, input integer y, input [15:0] exp, input [8*12-1:0] what);
        begin
            if (cmmc_px(16, x, y) != exp) begin
                $display("ERROR %0s: (%0d,%0d) = %04h (par %02h, impar %02h), esperado %04h", what, x, y,
                         cmmc_px(16, x, y), u_vram.mem[y * 1024 + 2 * x], u_vram.mem[y * 1024 + 2 * x + 1], exp);
                nerr = nerr + 1;
            end
        end
    endtask
    task orden_test;
        integer x, y, k, ok, bad, n0;
        reg [7:0] b0, b1;
        reg [7:0] osrc [0:4];
        begin
            wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
            wr_reg(6'd6, 8'h87);
            $display("---- ORDEN 16 bpp (R#6=87h): R#48 = byte bajo = direccion par ----");
            wr_cmd(0, 0, 0, 40, 64, 8, 0, 8'h0C, 16'hFFFF, 16'h5AC3, 0, 8'h20); wait_ce("LMMV bg");
            n0 = nerr;
            bad = 0;
            for (y = 40; y < 48; y = y + 1) for (x = 0; x < 64; x = x + 1) if (cmmc_px(16, x, y) != 16'h5AC3) bad = bad + 1;
            if (bad) begin $display("ERROR LMMV fondo 64x8 FC=5AC3h: %0d pixeles mal", bad); nerr = nerr + 1; end
            chk(19'd40960, 8'hC3, "LMMV par"); chk(19'd40961, 8'h5A, "LMMV impar");
            // WM = 00FFh: solo el byte bajo (direccion par)
            wr_cmd(0, 0, 4, 41, 3, 1, 0, 8'h0C, 16'h00FF, 16'h1234, 0, 8'h20); wait_ce("LMMV wm");
            for (x = 4; x < 7; x = x + 1) orden_px16(x, 41, 16'h5A34, "LMMV wm");
            orden_px16(3, 41, 16'h5AC3, "LMMV wm izq"); orden_px16(7, 41, 16'h5AC3, "LMMV wm der");
            // LMMC 2x1: 34 12 78 56 -> 1234h 5678h
            wr_cmd(0, 0, 8, 42, 2, 1, 0, 8'h0C, 16'hFFFF, 0, 0, 8'h10);
            wait_tr("LMMC16"); wr_port(4'd2, 8'h34); wait_tr("LMMC16"); wr_port(4'd2, 8'h12);
            wait_tr("LMMC16"); wr_port(4'd2, 8'h78); wait_tr("LMMC16"); wr_port(4'd2, 8'h56);
            wait_ce("LMMC16");
            orden_px16(8, 42, 16'h1234, "LMMC16"); orden_px16(9, 42, 16'h5678, "LMMC16");
            orden_px16(7, 42, 16'h5AC3, "LMMC16 izq"); orden_px16(10, 42, 16'h5AC3, "LMMC16 der");
            // PSET
            wr_cmd(0, 0, 20, 43, 0, 0, 0, 8'h0C, 16'hFFFF, 16'hABCD, 0, 8'hE0); wait_ce("PSET16");
            orden_px16(20, 43, 16'hABCD, "PSET16"); orden_px16(21, 43, 16'h5AC3, "PSET16 der");
            // LINE horizontal desde (24,44), NX = 4
            wr_cmd(0, 0, 24, 44, 4, 0, 0, 8'h0C, 16'hFFFF, 16'hBEEF, 0, 8'hB0); wait_ce("LINE16");
            for (x = 24; x < 28; x = x + 1) orden_px16(x, 44, 16'hBEEF, "LINE16");
            // LMCM 1 pixel desde (8,42) = 1234h: P#2 da 34h y luego 12h
            wr_cmd(8, 42, 0, 0, 1, 1, 0, 8'h0C, 16'hFFFF, 0, 0, 8'h30);
            wait_tr("LMCM16"); rd_port(4'd2, b0); wait_tr("LMCM16"); rd_port(4'd2, b1); wait_ce("LMCM16");
            chk8(b0, 8'h34, "LMCM16 1o"); chk8(b1, 8'h12, "LMCM16 2o");
            // SRCH desde (30,45) a la derecha: 1234h esta en (40,45); 3412h no esta
            wr_p0(19'd46160, 8'h34); wr_p0(19'd46161, 8'h12);     // (40,45) = 1234h por P#0, sin pasar por el motor
            wr_cmd(30, 45, 0, 0, 0, 0, 8'h00, 8'h0C, 16'hFFFF, 16'h1234, 0, 8'hC0); wait_ce("SRCH16");
            if (!dut.STATUS.BD || dut.STATUS.BX != 11'd40) begin
                $display("ERROR SRCH16 1234h: BD=%0d BX=%0d, esperado BD=1 BX=40", dut.STATUS.BD, dut.STATUS.BX); nerr = nerr + 1;
            end
            wr_cmd(30, 45, 0, 0, 0, 0, 8'h00, 8'h0C, 16'hFFFF, 16'h3412, 0, 8'hC0); wait_ce("SRCH16x");
            if (dut.STATUS.BD) begin
                $display("ERROR SRCH16 3412h: BD=1 BX=%0d (bytes cruzados)", dut.STATUS.BX); nerr = nerr + 1;
            end
            // CMMC 8x1 con un byte A5h: FC = ABCDh, BC = 1357h
            wr_cmd(0, 0, 32, 46, 8, 1, 0, 8'h0C, 16'hFFFF, 16'hABCD, 16'h1357, 8'h50);
            wait_tr("CMMC16"); wr_port(4'd2, 8'hA5); wait_ce("CMMC16");
            for (x = 0; x < 8; x = x + 1) orden_px16(32 + x, 46, (8'hA5 >> (7 - x)) & 1 ? 16'hABCD : 16'h1357, "CMMC16");
            orden_px16(31, 46, 16'h5AC3, "CMMC16 izq"); orden_px16(40, 46, 16'h5AC3, "CMMC16 der");

            wr_reg(6'd6, 8'h86);
            $display("---- ORDEN 8 bpp (R#6=86h): CMMM con SA = 7FFFEh ----");
            osrc[0] = 8'hAA; osrc[1] = 8'h55; osrc[2] = 8'hF0; osrc[3] = 8'h0F; osrc[4] = 8'h3C;
            wr_p0(19'h7FFFE, osrc[0]); wr_p0(19'h7FFFF, osrc[1]);
            wr_p0(19'h00000, osrc[2]); wr_p0(19'h00001, osrc[3]); wr_p0(19'h00002, osrc[4]);
            wr_cmd(0, 0, 190, 50, 40, 10, 0, 8'h0C, 16'hFFFF, 16'h5A5A, 0, 8'h20); wait_ce("LMMV bg8");
            wr_cmd({8'h00, 8'hFE}, 16'h07FF, 200, 52, 8, 5, 0, 8'h0C, 16'hFFFF, 16'h2323, 16'h2121, 8'h70);
            cmmc_wait_ce(400000, ok);
            if (!ok) begin $display("ERROR CMMM 7FFFEh: CE no baja"); nerr = nerr + 1; wr_reg(6'd52, 8'h00); repeat (200) @(posedge clk); end
            bad = 0;
            for (y = 0; y < 5; y = y + 1) for (x = 0; x < 8; x = x + 1)
                if (cmmc_px(8, 200 + x, 52 + y) != (osrc[y][7 - x] ? 8'h23 : 8'h21)) bad = bad + 1;
            for (x = 198; x < 210; x = x + 1) begin
                if (cmmc_px(8, x, 51) != 8'h5A) bad = bad + 1;
                if (cmmc_px(8, x, 57) != 8'h5A) bad = bad + 1;
            end
            for (y = 52; y < 57; y = y + 1) begin
                if (cmmc_px(8, 199, y) != 8'h5A) bad = bad + 1;
                if (cmmc_px(8, 208, y) != 8'h5A) bad = bad + 1;
            end
            $display("  CMMM SA=7FFFEh 8x5 (40 bits por la vuelta de 512 KB): CE %0s, pixeles mal %0d", ok ? "baja" : "NO baja", bad);
            if (bad) nerr = nerr + 1;
            // diagnostico (no cuenta): CMMC FC = 1234h, BC = 0, DX = 0, NX = 5, NY = 2, bytes FFh FFh.
            // openMSX elige el byte por la paridad de la direccion (X par -> R#48 = 34h)
            wr_cmd(0, 0, 0, 60, 5, 2, 0, 8'h0C, 16'hFFFF, 16'h1234, 0, 8'h50);
            wait_tr("CMMC8d"); wr_port(4'd2, 8'hFF); wait_tr("CMMC8d"); wr_port(4'd2, 8'hFF); wait_ce("CMMC8d");
            for (y = 0; y < 2; y = y + 1) begin
                $write("  INFO CMMC 8 bpp FC=1234h fila %0d:", y);
                for (x = 0; x < 5; x = x + 1) $write(" %02h", cmmc_px(8, x, 60 + y));
                $write("   (openMSX: 34 12 34 12 34)\n");
            end
            if (nerr == 0) $display("ORDEN_OK"); else $display("ORDEN_FAIL %0d", nerr);
        end
    endtask

    // ------------------------------------------------------------------
    // +PORTS=1: puertos sin uso (openMSX V9990.cc peekIO)
    // ------------------------------------------------------------------
    task ports_test;
        integer p, perr;
        reg [7:0] st;
        begin
            perr = 0;
            $display("---- PORTS: P#4, P#7 (solo escritura), P#8-P#11 (ROM kanji), P#12-P#15 ----");
            for (p = 4; p < 16; p = p + 1) if (p == 4 || p == 7 || p >= 8) begin
                rd_port(4'd5, st);      // P#5 (estado) deja en CD_OUT un valor que no es FFh
                rd_port(p[3:0], rb);
                $display("  P#%0d -> %02h (P#5 antes = %02h)", p, rb, st);
                if (rb !== 8'hFF) perr = perr + 1;
            end
            if (perr == 0) $display("PORTS_OK"); else begin $display("PORTS_ERRORS %0d", perr); nerr = nerr + perr; end
        end
    endtask

    // ------------------------------------------------------------------
    // +EOR=1: cursores sobre un fondo conocido. Semantica de openMSX
    // (V9990BitmapConverter.cc, CursorInfo y convertLine; V9990SDLRasterizer.cc
    // drawBxMode; V9990.hh getCursorYOffset): cursorLine = (cursorY - (Y + 1))
    // & 511 (Y + 2 con entrelazado, en lineas del cuadro), atributo bit 4 =
    // oculto, (CC,EOR) = (0,0) invisible, CC = 0 con EOR -> fondo ^ 7FFFh,
    // CC != 0 -> paleta[R#28*4 + CC] (^ 7FFFh con EOR), el cursor 0 tapa al 1.
    // ------------------------------------------------------------------
    localparam [18:0] CUR_ATR0 = 19'h7FE00, CUR_ATR1 = 19'h7FE08, CUR_PAT0 = 19'h7FF00, CUR_PAT1 = 19'h7FF80;
    reg [14:0] palc [0:255];        // V9990 Pro 0.5: 256 (paleta de 256, E#60)
    integer cx [0:1], cy [0:1], ca [0:1];
    reg [31:0] cpat [0:1][0:31];
    function [14:0] bgc(input integer x, input integer y); bgc = {y[6:0], x[7:0]}; endfunction
    // BP4 (+EOR, caso de paleta): indice 1..15 del punto (x, y) del bitmap (sin el 0, que es transparente)
    integer e_bp = 0;
    function integer bpidx(input integer x, input integer y); bpidx = ((x + 5 * y) % 15) + 1; endfunction
    function [14:0] bgcol(input integer x, input integer y); bgcol = e_bp ? palc[bpidx(x, y)] : bgc(x, y); endfunction
    task cur_load;
        integer c, rr;
        reg [18:0] a, pa;
        begin
            for (c = 0; c < 2; c = c + 1) begin
                a = c ? CUR_ATR1 : CUR_ATR0; pa = c ? CUR_PAT1 : CUR_PAT0;
                u_vram.mem[a + 0] = cy[c] & 8'hFF; u_vram.mem[a + 2] = (cy[c] >> 8) & 1;
                u_vram.mem[a + 4] = cx[c] & 8'hFF; u_vram.mem[a + 6] = ca[c] | ((cx[c] >> 8) & 3);
                for (rr = 0; rr < 32; rr = rr + 1) begin
                    u_vram.mem[pa + 4*rr + 0] = cpat[c][rr][31:24]; u_vram.mem[pa + 4*rr + 1] = cpat[c][rr][23:16];
                    u_vram.mem[pa + 4*rr + 2] = cpat[c][rr][15: 8]; u_vram.mem[pa + 4*rr + 3] = cpat[c][rr][ 7: 0];
                end
            end
        end
    endtask
    // pixel esperado (openMSX) en (x, y) del display con un desfase vertical voff y horizontal hoff del
    // cursor; el fondo es el pixel x + boff del bitmap (boff: lo que el tiny9990 adelanta el bitmap
    // respecto a la ventana de la imagen, medido en calibrate; en openMSX es 0)
    //   e_w x e_h: imagen (256 x 212 en B1, 384 x 240 en B2); e_il: entrelazado con EO (R#7 = 06h), el
    //   campo e_f (FIELD/EO del cuadro capturado) muestra las lineas 2y + e_f del bitmap; e_ofs: en
    //   overscan (B2/B4) la Y del cursor cuenta desde la linea e_ofs de la imagen (openMSX V9990.hh
    //   getCursorYOffset: 14 en NTSC, 41 en PAL); voff: el +1 (+2 con entrelazado) del atributo (openMSX
    //   CursorInfo). La linea del cursor es (Yb - e_ofs - (Y + voff)) & 511, como cursorLine en openMSX
    //   (V9990SDLRasterizer.cc drawBxMode: cursorY = displayY - getCursorYOffset(), de 2 en 2 con EO)
    integer boff = 0;
    integer e_w = 256, e_h = 212, e_il = 0, e_f = 0, e_ofs = 0, e_adj = 1;
    // e_hx: X del cursor frente a la imagen (DA). 0 en los modos de color directo (openMSX); -1 en
    // BP2/BP4/BP6, donde la capa de paleta (bitmap y cursor juntos) sale un punto adelantada en el
    // tiny9990 (T9990_PALETTE) y el cursor va con el bitmap (boff = 1); por ese mismo adelanto el
    // ultimo punto de la imagen sale en BP con el color de fondo (R#15 = 0: palc[0]), ya en el hito 1
    integer e_hx = 0;
    function integer bline(input integer y); bline = e_il ? (2 * y + e_f) : y; endfunction
    function [14:0] exp_px(input integer x, input integer y, input integer voff, input integer hoff);
        integer c, cl, cxx, yb;
        reg [14:0] v;
        reg done;
        begin
            yb = bline(y);
            v = bgcol(x + boff, yb); done = 0;
            for (c = 0; c < 2; c = c + 1) if (!done) begin
                cl = (yb - e_ofs - (cy[c] + voff)) & 511; cxx = x - (cx[c] + hoff);
                if (cl >= 0 && cl < 32 && cxx >= 0 && cxx < 32 && !(ca[c] & 8'h10) && (ca[c] & 8'hE0) != 0 && cpat[c][cl][31 - cxx]) begin
                    done = 1;
                    if ((ca[c] & 8'hE0) == 8'h20) v = bgcol(x + boff, yb) ^ 15'h7FFF;
                    else begin v = palc[(dut.REG.CSP << 2) + (ca[c] >> 6)]; if (ca[c] & 8'h20) v = v ^ 15'h7FFF; end
                end
            end
            exp_px = v;
        end
    endfunction
    integer d0, l0;
    task capture_frame;
        begin
            cap_done = 0; cap_arm = 1;
            while (!cap_done) @(posedge clk);
        end
    endtask
    // origen de la imagen en el cuadro capturado: primer punto con DA de la primera linea con DA (el
    // (0,0) del display de openMSX), y que pixel del bitmap sale ahi (boff; los cursores de las pruebas
    // no tocan los 16 primeros puntos de la linea 0)
    task calibrate(output integer dd, output integer ll);
        integer li, di, x, ok, o;
        begin
            dd = -1; ll = -1; boff = -1;
            for (li = 0; li < 320 && ll < 0; li = li + 1)
                for (di = 0; di < 1024 && ll < 0; di = di + 1) if (fb_da[li][di]) begin dd = di; ll = li; end
            if (ll >= 0) for (o = 0; o < 16 && boff < 0; o = o + 1) begin
                ok = 1;
                for (x = 0; x < 16; x = x + 1) if (fb[ll][dd + x] !== bgcol(x + o, bline(0))) ok = 0;
                if (ok) boff = o;
            end
            // 0.3beta: el primer punto de la imagen tiene que ser el X = 0 del bitmap (alineacion del MSXimus Z)
            if (boff != 0) ll = -1;
        end
    endtask
    // compara el cuadro capturado con el modelo; devuelve los pixeles malos
    function integer frame_errs(input integer voff, input integer hoff, input integer verbose);
        integer x, y, e;
        begin
            e = 0;
            for (y = 0; y < e_h; y = y + 1) for (x = 0; x < e_w; x = x + 1)
                if (fb[l0 + y][d0 + x] !== exp_px(x, y, voff, hoff)) begin
                    e = e + 1;
                    if (verbose && e <= 10) $display("    (%0d,%0d): sale %04h, esperado %04h (fondo %04h; cursor 0 en (%0d,%0d), 1 en (%0d,%0d))", x, y,
                                                     fb[l0 + y][d0 + x], exp_px(x, y, voff, hoff), bgcol(x + boff, bline(y)),
                                                     x - (cx[0] + hoff), ((bline(y) - e_ofs - (cy[0] + voff)) & 511),
                                                     x - (cx[1] + hoff), ((bline(y) - e_ofs - (cy[1] + voff)) & 511));
                end
            frame_errs = e;
        end
    endfunction
    // want_f: campo que se quiere comparar (0/1) o -1 (el que salga)
    task eor_case(input string what, input integer want_f);
        integer vo, ho, e, t, best, bvo, bho;
        begin
            cur_load;
            wait_vs(2);
            capture_frame;
            if (want_f >= 0 && cap_eo != want_f) begin wait_vs(1); capture_frame; end
            e_f = cap_eo;
            calibrate(d0, l0);
            if (l0 < 0) begin
                $display("ERROR EOR %0s: no encuentro el bitmap en el cuadro; lineas 28..36, puntos 56..71:", what);
                for (vo = 28; vo < 37; vo = vo + 1)
                    $display("    l%0d: %04h %04h %04h %04h %04h %04h %04h %04h %04h %04h %04h %04h %04h %04h %04h %04h", vo,
                             fb[vo][56], fb[vo][57], fb[vo][58], fb[vo][59], fb[vo][60], fb[vo][61], fb[vo][62], fb[vo][63],
                             fb[vo][64], fb[vo][65], fb[vo][66], fb[vo][67], fb[vo][68], fb[vo][69], fb[vo][70], fb[vo][71]);
                nerr = nerr + 1;
            end
            else begin
                // la referencia es openMSX (cursor e_adj lineas por debajo de su Y, X igual); el mejor ajuste
                // entre Y+0..Y+3 y X-4..X+4 solo se da como diagnostico
                e = frame_errs(e_adj, e_hx, 0);
                best = 1 << 30; bvo = 0; bho = 0;
                for (vo = 0; vo <= 3; vo = vo + 1) for (ho = -4; ho <= 4; ho = ho + 1) begin
                    t = frame_errs(vo, ho, 0);
                    if (t < best) begin best = t; bvo = vo; bho = ho; end
                end
                $display("  EOR %0s: campo %0d, imagen %0dx%0d desde el punto %0d linea %0d (primer punto = X %0d del bitmap); con el cursor en Y+%0d X%0s%0d: %0d pixeles distintos; mejor ajuste Y+%0d X%0s%0d: %0d",
                         what, e_f, e_w, e_h, d0, l0, boff, e_adj, e_hx < 0 ? "" : "+", e_hx, e, bvo, bho < 0 ? "" : "+", bho, best);
                if (e != 0) begin
                    $display("ERROR EOR %0s: no coincide con openMSX (cursor en Y+%0d, X%0s%0d); primeros pixeles distintos:", what, e_adj, e_hx < 0 ? "" : "+", e_hx);
                    e = frame_errs(e_adj, e_hx, 1);
                    if (best != e) begin
                        $display("    con el mejor ajuste (Y+%0d X%0s%0d):", bvo, bho < 0 ? "" : "+", bho);
                        e = frame_errs(bvo, bho, 1);
                    end
                    nerr = nerr + 1;
                end
            end
        end
    endtask
    // BD16 de fondo conocido: el punto (x, y) del bitmap vale bgc(x, y); bpl bytes por linea
    task bg_fill(input integer w, input integer lines, input integer bpl);
        integer x, y;
        begin
            for (y = 0; y < lines; y = y + 1) for (x = 0; x < w; x = x + 1) begin
                u_vram.mem[y*bpl + 2*x]     = bgc(x, y) & 8'hFF;
                u_vram.mem[y*bpl + 2*x + 1] = (bgc(x, y) >> 8) & 8'h7F;
            end
        end
    endtask
    // BP4 de fondo conocido (256 puntos, 128 bytes por linea): indice bpidx(x, y), nibble alto = punto par
    task bp_fill(input integer w, input integer lines);
        integer x, y;
        begin
            for (y = 0; y < lines; y = y + 1) for (x = 0; x < w; x = x + 2)
                u_vram.mem[y*(w/2) + x/2] = {4'(bpidx(x, y)), 4'(bpidx(x + 1, y))};
        end
    endtask
    task eor_test;
        integer k, rr;
        begin
            $display("---- EOR: B1 256x212 BD16 (R#6=83h) con cursores ----");
            bg_fill(256, 512, 512);
            // paleta: 0 = fondo de borde, 1..3 colores de cursor, 4..7 con R#28 = 1
            for (k = 0; k < 16; k = k + 1) begin
                palc[k] = {5'((k * 7 + 3) & 31), 5'((k * 11 + 5) & 31), 5'((k * 13 + 1) & 31)};   // {G, R, B}
                pal_set(k[5:0], palc[k][9:5], palc[k][14:10], palc[k][4:0]);
            end
            wr_reg(6'd13, 8'h00);
            wr_reg(6'd15, 8'h00); wr_reg(6'd28, 8'h00);
            wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
            wr_reg(6'd6, 8'h83); wr_reg(6'd7, 8'h00); wr_reg(6'd8, 8'h80);      // B1 16 bpp, DISP, cursores activos
            e_w = 256; e_h = 212; e_il = 0; e_ofs = 0; e_adj = 1;
            for (rr = 0; rr < 32; rr = rr + 1) begin
                cpat[0][rr] = {8'hF0 ^ rr[7:0], 8'h0F, 8'hAA, 8'h81 ^ (rr[7:0] * 8'd3)};
                cpat[1][rr] = 32'hFFFF_FFFF ^ (32'h1 << rr);
            end
            // 1) cursor 0: CC = 0 y EOR (fondo invertido); cursor 1: CC = 1, sin EOR
            cx[0] = 40;  cy[0] = 50; ca[0] = 8'h20;
            cx[1] = 120; cy[1] = 60; ca[1] = 8'h40;
            eor_case("CC0+EOR / CC1", -1);
            // 2) cursor 0: CC = 2 con EOR (color de paleta invertido)
            ca[0] = 8'hA0;
            eor_case("CC2+EOR / CC1", -1);
            // 3) solapados: cursor 0 (CC = 0, EOR) encima del cursor 1 (CC = 3)
            cx[0] = 100; cy[0] = 80; ca[0] = 8'h20;
            cx[1] = 110; cy[1] = 85; ca[1] = 8'hC0;
            eor_case("solape CC0+EOR sobre CC3", -1);
            // 4) cursor 0 oculto (bit 4) encima del cursor 1: se ve el 1 entero
            cx[0] = 100; cy[0] = 80; ca[0] = 8'h50;
            cx[1] = 100; cy[1] = 80; ca[1] = 8'h80;
            eor_case("cursor 0 oculto", -1);
            // 5) cursor 0 invisible (CC = 0, sin EOR) encima del cursor 1
            ca[0] = 8'h00; ca[1] = 8'hE0;
            eor_case("cursor 0 invisible / CC3+EOR", -1);
            // 6) R#28 = 1: paleta 4..7
            wr_reg(6'd28, 8'h01);
            cx[0] = 200; cy[0] = 150; ca[0] = 8'h60;   // CC = 1, EOR
            cx[1] = 10;  cy[1] = 170; ca[1] = 8'h80;   // CC = 2
            eor_case("R#28 = 1", -1);
            wr_reg(6'd28, 8'h00);
            // 7) X por encima de 255 y por debajo de la pantalla: no se ven
            cx[0] = 300; cy[0] = 20; ca[0] = 8'h20;
            cx[1] = 50;  cy[1] = 230; ca[1] = 8'h40;
            eor_case("fuera de pantalla", -1);
            // 8) Y cerca de 511: el cursor entra por arriba (cursorLine & 511)
            cx[0] = 60;  cy[0] = 500; ca[0] = 8'h20;
            cx[1] = 150; cy[1] = 0;   ca[1] = 8'h40;
            eor_case("Y = 500 y Y = 0", -1);
            // 9) entrelazado con EO (R#7 = 06h, 424 lineas): la Y del cursor va en lineas del cuadro y sale
            //    dos lineas por debajo (Y+2); cada campo muestra las lineas pares o impares de los dos
            wr_reg(6'd7, 8'h06);
            e_il = 1; e_adj = 2;
            cx[0] = 40;  cy[0] = 101; ca[0] = 8'h20;
            cx[1] = 120; cy[1] = 220; ca[1] = 8'h40;
            eor_case("entrelazado campo 0", 0);
            eor_case("entrelazado campo 1", 1);
            wr_reg(6'd7, 8'h00);
            e_il = 0; e_adj = 1;
            // 10) BP4 (R#6 = 81h, paleta): el cursor va en la misma capa que el bitmap; CC = 0 con EOR
            //     invierte el color de paleta del bitmap, CC != 0 con EOR el del cursor
            $display("---- EOR: B1 256x212 BP4 (R#6=81h) ----");
            bp_fill(256, 212);
            wr_reg(6'd6, 8'h81);
            e_bp = 1; e_hx = 0;
            cx[0] = 40;  cy[0] = 50; ca[0] = 8'h20;
            cx[1] = 120; cy[1] = 60; ca[1] = 8'hE0;
            eor_case("BP4 CC0+EOR / CC3+EOR", -1);
            cx[0] = 100; cy[0] = 80; ca[0] = 8'h40;
            cx[1] = 110; cy[1] = 85; ca[1] = 8'h20;
            eor_case("BP4 solape CC1 sobre CC0+EOR", -1);
            e_bp = 0; e_hx = 0;
            wr_reg(6'd6, 8'h83);
            // 11) overscan B2 384x240 (P#7 = 01h): la Y del cursor cuenta desde la linea 14 de la imagen
            //     (41 en PAL), openMSX getCursorYOffset. Se usa BP4 (R#6 = 95h, 512 puntos de imagen): en
            //     B2 a 16 bpp el tiny9990 repite cada pareja de puntos (lo mismo sale en la prueba +HPOS;
            //     ya era asi antes de este hito y no es del cursor)
            $display("---- EOR: B2 384x240 BP4 (R#6=95h, MCS=1) ----");
            bp_fill(512, 300);
            wr_port(4'd7, 8'h01); wr_reg(6'd6, 8'h95);
            e_bp = 1; e_hx = 0;
            e_w = 384; e_h = 240; e_ofs = 14;
            cx[0] = 40;  cy[0] = 20;  ca[0] = 8'h20;
            cx[1] = 330; cy[1] = 500; ca[1] = 8'h40;    // -12: entra por arriba (lineas 3..34)
            eor_case("B2", -1);
            if (ENABLE_PAL != 0) begin
                wr_reg(6'd7, 8'h08);
                e_h = 290; e_ofs = 41;
                cx[0] = 40;  cy[0] = 20;  ca[0] = 8'h20;
                cx[1] = 300; cy[1] = 230; ca[1] = 8'hA0;
                eor_case("B2 PAL", -1);
            end
            wr_reg(6'd7, 8'h00); wr_port(4'd7, 8'h00); wr_reg(6'd6, 8'h83);
            e_bp = 0; e_hx = 0;
            e_w = 256; e_h = 212; e_ofs = 0;
            // 12) la linea registrada del cursor (cur_line_q) frente a la combinacional en cada ACK del
            //     sprite, tambien en los modos que no se comparan punto a punto (B3, B4, PAL, entrelazado)
            cx[0] = 40;  cy[0] = 20;  ca[0] = 8'h20;
            cx[1] = 120; cy[1] = 200; ca[1] = 8'h40;
            cur_load;
            for (k = 0; k < 6; k = k + 1) begin
                wr_port(4'd7, (k >= 3) ? 8'h01 : 8'h00);
                wr_reg(6'd6, (k == 0) ? 8'h97 : ((k == 1) ? 8'h95 : ((k == 2) ? 8'h83 : ((k == 3) ? 8'hA9 : ((k == 4) ? 8'hAB : 8'h97)))));
                wr_reg(6'd7, (k == 2 || k == 5) ? 8'h06 : ((k == 4 && ENABLE_PAL != 0) ? 8'h0E : 8'h00));
                wait_vs(3);
            end
            wr_reg(6'd7, 8'h00); wr_port(4'd7, 8'h00); wr_reg(6'd6, 8'h83);
            $display("  cursor: %0d ACK del sprite (y ciclos siguientes) en todos los casos; cur_line_q distinta de la linea combinacional en %0d", cur_acks, cur_race);
            if (ENABLE_CURSOR_EOR != 0 && (cur_race != 0 || cur_acks == 0)) nerr = nerr + 1;
            if (nerr == 0) $display("EOR_OK"); else $display("EOR_ERRORS %0d", nerr);
        end
    endtask

    // ------------------------------------------------------------------
    // +MAN=1 (V9990B6, 25-11-2026): los arreglos de la revision contra el manual de Yamaha
    // (C:\msx-v9990\docs\estudio-v9990\revision-manual-resumen.md, lista A). Imprime MAN_OK.
    //  blitter: LMCM/POINT sin DX (A14), TP con WM (A12), BMLL hacia - (A13), BMXL/BMLX a 2/4/8/16 bpp (A15)
    //  puertos: P#6 CE = fin (A11), IEHM (A10), SRS (A16)
    //  imagen:  color 0 de BP6 y YAE con PLTM = 0 (A1, A3), BD8 0 negro (A2), R256 (A5),
    //           P1: R#27 (A7) y sprites en Y + 1 (A9) (sin TB_SIN_P1)
    // ------------------------------------------------------------------
    integer man_e = 0;
    integer man_hi = 0;
    reg     man_hi_on = 0, man_hi_q = 0;
    always @(posedge clk) begin
        man_hi_q <= dut.STATUS.HI;
        if (man_hi_on && dut.STATUS.HI && !man_hi_q) man_hi = man_hi + 1;
    end
    task man_chk(input [8*24-1:0] what, input integer got, input integer exp);
        begin
            if (got !== exp) begin $display("ERROR MAN %0s: sale %0h, esperado %0h", what, got, exp); man_e = man_e + 1; end
        end
    endtask
    // B1 (256 de ancho): bytes por linea y punto (x, y) en la VRAM
    function integer man_lb(input integer bpp); man_lb = 256 * bpp / 8; endfunction
    function integer man_get(input integer bpp, input integer x, input integer y);
        integer a, b;
        begin
            if (bpp == 16) begin a = y * 512 + x * 2; man_get = u_vram.mem[a] | (u_vram.mem[a + 1] << 8); end
            else begin
                a = y * man_lb(bpp) + x * bpp / 8; b = u_vram.mem[a];
                man_get = (b >> (8 - bpp - (x % (8 / bpp)) * bpp)) & ((1 << bpp) - 1);
            end
        end
    endfunction
    // la n-esima palabra de puntos seguidos que empieza en la direccion lineal a
    function integer man_lin(input integer bpp, input integer a, input integer n);
        integer b;
        begin
            if (bpp == 16) man_lin = u_vram.mem[a + 2 * n] | (u_vram.mem[a + 2 * n + 1] << 8);
            else begin
                b = u_vram.mem[a + n * bpp / 8];
                man_lin = (b >> (8 - bpp - (n % (8 / bpp)) * bpp)) & ((1 << bpp) - 1);
            end
        end
    endfunction
    function integer man_val(input integer bpp, input integer n);
        man_val = (bpp == 16) ? ((n * 16'h0123 + 16'h0101) & 16'h7FFF) : (((n * 5 + 1) % ((1 << bpp) - 1)) + 1);
    endfunction
    task man_bmx(input integer bpp, input [7:0] r6);
        integer i, j, n, ok, ppb, nb;
        reg [7:0] b;
        begin
            wr_reg(6'd6, r6);
            // BMXL: 15 puntos (5 x 3) seguidos desde 40000h al rectangulo (3, 40)
            for (n = 0; n < 64; n = n + 1) u_vram.mem[19'h40000 + n] = 8'h00;
            for (n = 0; n < 15; n = n + 1) begin
                if (bpp == 16) begin u_vram.mem[19'h40000 + 2*n] = man_val(16, n) & 8'hFF; u_vram.mem[19'h40000 + 2*n + 1] = man_val(16, n) >> 8; end
                else begin
                    i = 19'h40000 + n * bpp / 8;
                    u_vram.mem[i] = u_vram.mem[i] | (man_val(bpp, n) << (8 - bpp - (n % (8 / bpp)) * bpp));
                end
            end
            for (j = 39; j < 44; j = j + 1) for (i = 0; i < man_lb(bpp); i = i + 1) u_vram.mem[j * man_lb(bpp) + i] = 8'h00;
            wr_cmd(16'h0000, 16'h0400, 3, 40, 5, 3, 8'h00, 8'h0C, 16'hFFFF, 0, 0, 8'h80);
            wait_ce("BMXL");
            ok = 0;
            for (j = 0; j < 3; j = j + 1) for (i = 0; i < 5; i = i + 1)
                if (man_get(bpp, 3 + i, 40 + j) !== man_val(bpp, j * 5 + i)) begin
                    ok = ok + 1;
                    if (ok <= 4) $display("    BMXL %0d bpp (%0d,%0d): %0h, esperado %0h", bpp, 3 + i, 40 + j, man_get(bpp, 3 + i, 40 + j), man_val(bpp, j * 5 + i));
                end
            if (man_get(bpp, 2, 40) !== 0 || man_get(bpp, 8, 40) !== 0 || man_get(bpp, 3, 43) !== 0) ok = ok + 1;
            $display("  BMXL %0d bpp: %0d puntos mal", bpp, ok); man_e = man_e + ok;
            // BMLX: el mismo rectangulo a 50000h; lo que sobra del ultimo byte no se toca
            for (n = 0; n < 64; n = n + 1) u_vram.mem[19'h50000 + n] = 8'hBB;
            wr_cmd(3, 40, 16'h0000, 16'h0500, 5, 3, 8'h00, 8'h0C, 16'hFFFF, 0, 0, 8'h90);
            wait_ce("BMLX");
            ok = 0;
            for (n = 0; n < 15; n = n + 1) if (man_lin(bpp, 19'h50000, n) !== man_val(bpp, n)) begin
                ok = ok + 1;
                if (ok <= 4) $display("    BMLX %0d bpp punto %0d: %0h, esperado %0h", bpp, n, man_lin(bpp, 19'h50000, n), man_val(bpp, n));
            end
            nb = (bpp == 16) ? 30 : (15 * bpp + 7) / 8;
            if (u_vram.mem[19'h50000 + nb] !== 8'hBB) begin ok = ok + 1; $display("    BMLX %0d bpp: escribe de mas", bpp); end
            if (bpp < 8 && (15 % (8 / bpp)) != 0) begin
                b = u_vram.mem[19'h50000 + nb - 1];
                if ((b & ((1 << (8 - (15 % (8 / bpp)) * bpp)) - 1)) !== (8'hBB & ((1 << (8 - (15 % (8 / bpp)) * bpp)) - 1))) begin
                    ok = ok + 1; $display("    BMLX %0d bpp: toca el resto del ultimo byte (%02h)", bpp, b);
                end
            end
            $display("  BMLX %0d bpp: %0d fallos", bpp, ok); man_e = man_e + ok;
        end
    endtask
    task man_blit;
        integer i, n;
        reg [7:0] r;
        begin
            // LMCM y POINT a 4 bpp con DX = 3 (no cuenta): puntos 2..5 de la linea 20 = 3, 4, 5, 6
            wr_reg(6'd6, 8'h81);
            for (i = 0; i < 128; i = i + 1) u_vram.mem[20 * 128 + i] = {4'((2*i + 1) & 15), 4'((2*i + 2) & 15)};
            wr_cmd(2, 20, 3, 0, 4, 1, 8'h00, 8'h0C, 16'hFFFF, 0, 0, 8'h30);
            wait_tr("LMCM4"); rd_port(4'd2, r); man_chk("LMCM 4bpp 0", r, 8'h34);
            wait_tr("LMCM4"); rd_port(4'd2, r); man_chk("LMCM 4bpp 1", r, 8'h56);
            wait_ce("LMCM4");
            wr_cmd(5, 20, 3, 0, 1, 1, 8'h00, 8'h0C, 16'hFFFF, 0, 0, 8'hD0);
            wait_tr("POINT4"); rd_port(4'd2, r); man_chk("POINT 4bpp CD7-4", r & 8'hF0, 8'h60);
            wait_ce("POINT4");
            // y a 2 bpp con DX = 1: puntos 1..4 de la linea 20 (64 bytes por linea)
            wr_reg(6'd6, 8'h80);
            for (i = 0; i < 64; i = i + 1) u_vram.mem[20 * 64 + i] = 8'b00_01_10_11;   // 0,1,2,3,0,1,2,3...
            wr_cmd(1, 20, 1, 0, 4, 1, 8'h00, 8'h0C, 16'hFFFF, 0, 0, 8'h30);
            wait_tr("LMCM2"); rd_port(4'd2, r); man_chk("LMCM 2bpp", r, 8'b01_10_11_00);
            wait_ce("LMCM2");
            // TP con WM parcial (8 bpp): destino 55h, LMMV FC = F0h, WM = 0F0Fh, TP + copia -> 50h
            wr_reg(6'd6, 8'h82);
            for (i = 0; i < 8; i = i + 1) u_vram.mem[30 * 256 + i] = 8'h55;
            wr_cmd(0, 0, 0, 30, 8, 1, 8'h00, 8'h1C, 16'h0F0F, 16'hF0F0, 0, 8'h20);
            wait_ce("TPWM");
            for (i = 0; i < 8; i = i + 1) man_chk("TP con WM", u_vram.mem[30 * 256 + i], 8'h50);
            // BMLL hacia - (DIX = DIY = 1): 1007h..1000h -> 2007h..2000h
            for (i = 0; i < 8; i = i + 1) begin u_vram.mem[19'h1000 + i] = 8'hA0 + i; u_vram.mem[19'h2000 + i] = 8'h00; end
            u_vram.mem[19'h1FFF] = 8'h77; u_vram.mem[19'h2008] = 8'h77;
            wr_cmd(16'h0007, 16'h0010, 16'h0007, 16'h0020, 8, 0, 8'h0C, 8'h0C, 16'hFFFF, 0, 0, 8'hA0);
            wait_ce("BMLL-");
            for (i = 0; i < 8; i = i + 1) man_chk("BMLL hacia -", u_vram.mem[19'h2000 + i], 8'hA0 + i);
            man_chk("BMLL antes", u_vram.mem[19'h1FFF], 8'h77);
            man_chk("BMLL despues", u_vram.mem[19'h2008], 8'h77);
            man_bmx(2, 8'h80); man_bmx(4, 8'h81); man_bmx(8, 8'h82); man_bmx(16, 8'h83);
            $display("  blitter: %0d fallos", man_e);
        end
    endtask
    task man_ports;
        integer e0;
        reg [7:0] r;
        begin
            e0 = man_e;
            // P#6 b2 = fin de orden: 0 mientras la orden esta en marcha
            wr_reg(6'd6, 8'h82);
            wr_port(4'd6, 8'h07);
            wr_cmd(0, 0, 0, 100, 256, 100, 8'h00, 8'h0C, 16'hFFFF, 16'h1111, 0, 8'h20);
            if (!dut.STATUS.CE) begin $display("ERROR MAN: la orden ya ha acabado"); man_e = man_e + 1; end
            rd_port(4'd6, r); man_chk("P#6 CE en marcha", r & 8'h04, 8'h00);
            wait_ce("P6CE");
            rd_port(4'd6, r); man_chk("P#6 CE al acabar", r & 8'h04, 8'h04);
            wr_port(4'd6, 8'h04);
            rd_port(4'd6, r); man_chk("P#6 CE borrada", r & 8'h04, 8'h00);
            // IEHM: HI en todas las lineas
            wr_reg(6'd11, 8'h80); wr_reg(6'd12, 8'h00);
            wait_vs(1); man_hi = 0; man_hi_on = 1; wait_vs(1); man_hi_on = 0;
            $display("  IEHM: %0d HI en un cuadro", man_hi);
            if (man_hi < 200) begin $display("ERROR MAN IEHM: %0d HI", man_hi); man_e = man_e + 1; end
            wr_reg(6'd11, 8'h00);
            wait_vs(1); man_hi = 0; man_hi_on = 1; wait_vs(1); man_hi_on = 0;
            if (man_hi != 1) begin $display("ERROR MAN IEHM = 0: %0d HI (una por cuadro)", man_hi); man_e = man_e + 1; end
            wr_port(4'd6, 8'h07);
            // SRS: P#7 no se borra (MCS sigue) y el reset dura hasta SRS = 0
            wr_port(4'd7, 8'h01);
            wr_port(4'd7, 8'h03);
            repeat (200) @(posedge clk);
            man_chk("SRS mantiene el reset", dut.rst_flag, 0);
            wr_port(4'd7, 8'h01);
            repeat (20) @(posedge clk);
            man_chk("SRS = 0 suelta", dut.rst_flag, 1);
            rd_port(4'd5, r); man_chk("MCS tras SRS", r & 8'h04, 8'h04);
            wr_port(4'd7, 8'h00);
            $display("  puertos: %0d fallos", man_e - e0);
        end
    endtask
    // primer punto con DA del cuadro capturado
    task man_origen(output integer dd, output integer ll);
        integer li, di;
        begin
            dd = -1; ll = -1;
            for (li = 0; li < 540 && ll < 0; li = li + 1)
                for (di = 0; di < 1024 && ll < 0; di = di + 1) if (fb_da[li][di]) begin dd = di; ll = li; end
        end
    endtask
    task man_imagen;
        integer k, x, y, dd, ll, w, e0, fl;
        begin
            e0 = man_e;
            for (k = 0; k < 64; k = k + 1) begin
                palc[k] = {5'((k * 7 + 3) & 31), 5'((k * 11 + 5) & 31), 5'((k * 13 + 1) & 31)};
                pal_set(k[5:0], palc[k][9:5], palc[k][14:10], palc[k][4:0]);
            end
            wr_reg(6'd15, 8'h05); wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
            wr_reg(6'd7, 8'h00); wr_reg(6'd8, 8'hC2);
            // BP6 con YAE = 1 (R#13 = 20h): YAE no cuenta; el 0 es la entrada 0
            for (y = 0; y < 212; y = y + 1) for (x = 0; x < 256; x = x + 1) u_vram.mem[y * 256 + x] = (x + y) & 8'h3F;
            wr_reg(6'd13, 8'h20); wr_reg(6'd6, 8'h82);
            wait_vs(2); capture_frame; man_origen(dd, ll);
            w = 0;
            for (y = 0; y < 212; y = y + 1) for (x = 0; x < 256; x = x + 1) if (fb[ll + y][dd + x] !== palc[(x + y) & 63]) begin
                w = w + 1; if (w <= 4) $display("    BP6 (%0d,%0d): %04h, esperado %04h", x, y, fb[ll + y][dd + x], palc[(x + y) & 63]);
            end
            $display("  BP6 con YAE, color 0 = entrada 0: %0d puntos mal", w); man_e = man_e + w;
            // BD8: el byte 0 negro (R#15 = 5 no es negro)
            for (y = 0; y < 212; y = y + 1) for (x = 0; x < 256; x = x + 1) u_vram.mem[y * 256 + x] = 8'h00;
            wr_reg(6'd13, 8'h40);
            wait_vs(2); capture_frame; man_origen(dd, ll);
            w = 0;
            for (y = 0; y < 212; y = y + 1) for (x = 0; x < 256; x = x + 1) if (fb[ll + y][dd + x] !== 15'h0) w = w + 1;
            $display("  BD8 con el byte 0: %0d puntos no negros", w); man_e = man_e + w;
            wr_reg(6'd13, 8'h00);
            // R256: SCAY = 256 con R256 -> se ve la pagina 1 (lineas 256..), no la 0
            for (y = 0; y < 512; y = y + 1) for (x = 0; x < 128; x = x + 1) u_vram.mem[y * 128 + x] = (y < 256) ? 8'h22 : 8'h33;
            wr_reg(6'd6, 8'h81);
            wait_vs(1); wr_reg(6'd18, 8'h41); wr_reg(6'd17, 8'h00);
            wait_vs(2); capture_frame; man_origen(dd, ll);
            w = 0;
            for (y = 0; y < 212; y = y + 1) for (x = 0; x < 256; x = x + 1) if (fb[ll + y][dd + x] !== palc[3]) w = w + 1;
            $display("  R256 con SCAY = 256: %0d puntos que no son de la pagina 1", w); man_e = man_e + w;
            wr_reg(6'd18, 8'h00); wr_reg(6'd17, 8'h00);
            $display("  imagen: %0d fallos", man_e - e0);
        end
    endtask
`ifndef TB_SIN_P1
    // P1: capa A = patron 0 de color 1, capa B = patron 0 de color 2 (las tablas de nombres a 0); sprite 0
    // (patron 0, color 1, paleta 1 = entrada 17)
    task man_p1_caso(input [8*16-1:0] what, input [7:0] r27, input integer px0, input integer py0);
        integer x, y, dd, ll, w, b;
        begin
            wr_reg(6'd27, r27);
            wait_vs(2); capture_frame; man_origen(dd, ll);
            w = 0;
            for (y = 0; y < 212; y = y + 1) for (x = 0; x < 256; x = x + 1) begin
                b = (px0 != 0 && x >= px0) || (py0 != 0 && y >= py0);
                if (fb[ll + y][dd + x] !== (b ? palc[2] : palc[1])) begin
                    w = w + 1; if (w <= 4) $display("    P1 %0s (%0d,%0d): %04h, esperado %0s", what, x, y, fb[ll + y][dd + x], b ? "B" : "A");
                end
            end
            $display("  P1 R#27 = %02h (%0s): %0d puntos mal", r27, what, w); man_e = man_e + w;
        end
    endtask
    task man_p1;
        integer k, x, y, dd, ll, fy, e0;
        begin
            e0 = man_e;
            palc[17] = 15'h7FFF; pal_set(6'd17, 5'h1F, 5'h1F, 5'h1F);
            wr_reg(6'd6, 8'h05); wr_reg(6'd7, 8'h00); wr_reg(6'd8, 8'hC2); wr_reg(6'd13, 8'h00);
            for (k = 17; k <= 24; k = k + 1) wr_reg(k[5:0], 8'h00);
            wr_reg(6'd25, 8'h00); wr_reg(6'd27, 8'h00);
            // tablas de nombres (7C000h-7FFFFh) a 0, por P#0
            wr_reg(6'd0, 8'h00); wr_reg(6'd1, 8'hC0); wr_reg(6'd2, 8'h07);
            for (k = 0; k < 16384; k = k + 1) wr_port(4'd0, 8'h00);
            // patron 0 de A (16 x 16, tambien el del sprite) a 1 y de B a 2
            wr_cmd(0, 0, 0, 0, 16, 16, 8'h00, 8'h0C, 16'hFFFF, 16'h1111, 0, 8'h20); wait_ce("P1A");
            wr_cmd(0, 0, 512, 0, 8, 8, 8'h00, 8'h0C, 16'hFFFF, 16'h2222, 0, 8'h20); wait_ce("P1B");
            // sprites: todos ocultos (PR0)
            wr_reg(6'd0, 8'h00); wr_reg(6'd1, 8'hFE); wr_reg(6'd2, 8'h03);
            for (k = 0; k < 125; k = k + 1) begin wr_port(4'd0, 8'h00); wr_port(4'd0, 8'h00); wr_port(4'd0, 8'h00); wr_port(4'd0, 8'h10); end
            man_p1_caso("sin zonas", 8'h00, 0, 0);
            man_p1_caso("PRX = 2", 8'h02, 128, 0);
            man_p1_caso("PRY = 2", 8'h08, 0, 128);
            man_p1_caso("PRX = PRY = 1", 8'h05, 64, 64);
            // sprite 0 en Y = 10, X = 20, paleta 1, delante: se ve desde la linea 11
            wr_reg(6'd27, 8'h00);
            wr_reg(6'd0, 8'h00); wr_reg(6'd1, 8'hFE); wr_reg(6'd2, 8'h03);
            wr_port(4'd0, 8'd10); wr_port(4'd0, 8'h00); wr_port(4'd0, 8'd20); wr_port(4'd0, 8'h40);
            wr_reg(6'd8, 8'h82);
            wait_vs(2); capture_frame; man_origen(dd, ll);
            fy = -1; for (y = 0; y < 40 && fy < 0; y = y + 1) if (fb[ll + y][dd + 25] === palc[17]) fy = y;
            $display("  sprite con Y = 10: primera linea %0d (manual: Y + 1 = 11)", fy);
            if (fy != 11) man_e = man_e + 1;
            if (fb[ll + 11][dd + 19] !== palc[1] || fb[ll + 11][dd + 20] !== palc[17] || fb[ll + 11][dd + 35] !== palc[17] || fb[ll + 11][dd + 36] !== palc[1]) begin
                $display("ERROR MAN sprite: X mal (19..36: %04h %04h %04h %04h)", fb[ll + 11][dd + 19], fb[ll + 11][dd + 20], fb[ll + 11][dd + 35], fb[ll + 11][dd + 36]);
                man_e = man_e + 1;
            end
            wr_reg(6'd8, 8'hC2);
            $display("  P1: %0d fallos", man_e - e0);
        end
    endtask
`endif
    // ------------------------------------------------------------------
    // +BARB1=1 (27-11-2026): la pantalla 4 de PROTEST en la placa (barras fijas en B1, R256, scroll Y que
    // sube) saca una raya corta a la izquierda en el borde de arriba y en el de abajo de la zona que se
    // mueve. B1 BP6 (XIMM 256), fila y punto x de la imagen: (y + x / 16) & 63. Barras: arriba 32, abajo
    // desde la 180; SCAY = 50 con R256. Se miran todos los puntos y se cuentan los mal por linea.
    // ------------------------------------------------------------------
    integer barb1_arg = 0;
    task barb1_test;
        integer k, x, y, dd, ll, w, ex, ey, wl, s;
        reg [7:0] r;
        begin
            $display("---- BARB1: barras fijas en B1 con R256 (pantalla 4 de PROTEST) ----");
            pro_sel(8'hBF); wr_port(4'd3, 8'h50); wr_port(4'd3, 8'h52);
            for (k = 0; k < 64; k = k + 1) begin
                palc[k] = {5'((k * 7 + 3) & 31), 5'((k * 11 + 5) & 31), 5'((k * 13 + 1) & 31)};
                pal_set(k[5:0], palc[k][9:5], palc[k][14:10], palc[k][4:0]);
            end
            for (y = 0; y < 256; y = y + 1) for (x = 0; x < 256; x = x + 1) u_vram.mem[y * 256 + x] = (y + x / 16) & 8'h3F;
            wr_reg(6'd13, 8'h00); wr_reg(6'd15, 8'h00); wr_reg(6'd7, 8'h00); wr_reg(6'd8, 8'hC0);
            wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00); wr_reg(6'd6, 8'h82);
            pro_ext(8'd16, 8'd32); pro_ext(8'd17, 8'd0); pro_ext(8'd18, 8'd180); pro_ext(8'd19, 8'd0);
            pro_ext(8'd20, 8'h01);
            wr_reg(6'd18, 8'h40);
            for (s = 0; s < 2; s = s + 1) begin
                wait_vs(1); wr_reg(6'd17, s ? 8'd50 : 8'd0);
                wait_vs(2); capture_frame; man_origen(dd, ll);
                w = 0;
                for (y = 0; y < 212; y = y + 1) begin
                    wl = 0;
                    for (x = 0; x < 256; x = x + 1) begin
                        ex = x; ey = (y < 32 || y >= 180) ? y : ((y + (s ? 50 : 0)) & 255);
                        if (fb[ll + y][dd + x] !== palc[(ey + ex / 16) & 63]) begin
                            wl = wl + 1;
                            if (wl <= 3) $display("    scroll %0d (%0d,%0d): sale %04h, esperado %04h (fila %0d)", s ? 50 : 0, x, y, fb[ll + y][dd + x], palc[(ey + ex / 16) & 63], ey);
                        end
                    end
                    if (wl) $display("  scroll %0d, linea %0d: %0d puntos mal", s ? 50 : 0, y, wl);
                    w = w + wl;
                end
                $display("  barras B1, scroll %0d: %0d puntos mal", s ? 50 : 0, w);
                if (w) nerr = nerr + 1;
            end
            pro_ext(8'd20, 8'h00); wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00);
            if (nerr == 0) $display("BARB1_OK");
        end
    endtask

    // ------------------------------------------------------------------
    // +V9T1=1 (27-11-2026): la primera pantalla de V9TEST (B1 256x212 4 bpp, R#15 = 0, la paleta de 16 por
    // R#14/P#1, fondo del color 1 y 16 barras). En la placa (sola 0.6) la barra 0 y el borde salian azules.
    // ------------------------------------------------------------------
    integer v9t1_arg = 0;
    reg [7:0] v9t_pal [0:47];
    task v9t1_test;
        integer k, x, y, dd, ll;
        begin
            $display("---- V9T1: primera pantalla de V9TEST ----");
            v9t_pal = '{0,0,0, 0,0,16, 0,16,0, 0,16,16, 16,0,0, 16,0,16, 16,8,0, 24,24,24,
                        12,12,12, 0,0,31, 0,31,0, 0,31,31, 31,0,0, 31,0,31, 31,31,0, 31,31,31};
            wr_port(4'd7, 8'h00);
            wr_reg(6'd8, 8'h42); wr_reg(6'd15, 8'h00); wr_reg(6'd16, 8'h00);
            for (k = 17; k <= 24; k = k + 1) wr_reg(k[5:0], 8'h00);
            wr_reg(6'd6, 8'h81); wr_reg(6'd7, 8'h00); wr_reg(6'd13, 8'h00);
            wr_reg(6'd14, 8'h00);
            for (k = 0; k < 48; k = k + 1) wr_port(4'd1, v9t_pal[k]);
            for (y = 0; y < 212; y = y + 1) for (x = 0; x < 128; x = x + 1)
                u_vram.mem[y * 128 + x] = (y >= 26 && y < 80) ? {4'(x / 8), 4'(x / 8)} : 8'h11;
            wr_reg(6'd8, 8'hC2);
            wait_vs(3); capture_frame; man_origen(dd, ll);
            $display("  imagen desde (%0d,%0d)", dd, ll);
            for (k = 0; k < 16; k = k + 1) $display("  barra %0d: %04h", k, fb[ll + 40][dd + k * 16 + 8]);
            $display("  fondo (color 1): %04h", fb[ll + 100][dd + 100]);
            $display("  borde: %04h (izquierda) %04h (arriba)", fb[ll + 100][dd - 4], fb[ll - 4][dd + 100]);
        end
    endtask

    // +V9T2=1 (27-11-2026): V9PAL2 en la placa: tras el reset por P#7 del final de V9TEST (SRS = 1 y 0), la
    // primera paleta deja en la entrada 0 el azul de la 1; las siguientes salen bien. Con el tiempo de un OUT
    // del Z80 (zout). Caso A tres veces: tras el reset, otra vez y otra vez.
    integer v9t2_arg = 0;
    task v9t2_test;
        integer k, c;
        reg [7:0] r;
        begin
            $display("---- V9T2: la paleta tras el reset por P#7 ----");
            v9t_pal = '{0,0,0, 0,0,16, 0,16,0, 0,16,16, 16,0,0, 16,0,16, 16,8,0, 24,24,24,
                        12,12,12, 0,0,31, 0,31,0, 0,31,31, 31,0,0, 31,0,31, 31,31,0, 31,31,31};
            zout(4'd7, 8'h02); zout(4'd7, 8'h00);
            for (c = 0; c < 3; c = c + 1) begin
                zout(4'd4, 8'd14); zout(4'd3, 8'h00);
                for (k = 0; k < 12; k = k + 1) zout(4'd1, 8'h1F);
                zout(4'd4, 8'd14); zout(4'd3, 8'h00);
                for (k = 0; k < 48; k = k + 1) zout(4'd1, v9t_pal[k]);
                zout(4'd4, 8'd14); zout(4'd3, 8'h00);
                $write("  caso %0d:", c);
                for (k = 0; k < 12; k = k + 1) begin rd_port(4'd1, r); repeat (zgap) @(posedge clk); $write(" %02h", r & 8'h1F); end
                $write("\n");
            end
        end
    endtask

    // +V9T3=1 (27-11-2026): V9PAL3 caso G con el ciclo de E/S del Z80 de verdad: la direccion y el dato
    // 20 ciclos antes, CSW_n abajo 45 ciclos (400 ns a 3,58 MHz) o hasta que suelte WAIT, 300 ciclos entre
    // uno y otro. Reset por P#7 (02h, 00h), blanco, 01 02 03 / 04 05 06 y lectura de las entradas 0-3.
    integer v9t3_arg = 0;
    task zwr(input [3:0] p, input [7:0] d);
        integer k;
        begin
            @(posedge clk); mode <= p; cd_in <= d;
            repeat (20) @(posedge clk);
            csw_n <= 1'b0;
            k = 0;
            while (k < 45 || !wait_n) begin @(posedge clk); k = k + 1; end
            csw_n <= 1'b1;
            repeat (300) @(posedge clk);
        end
    endtask
    task zrd(input [3:0] p, output [7:0] d);
        integer k;
        begin
            @(posedge clk); mode <= p;
            repeat (20) @(posedge clk);
            csr_n <= 1'b0;
            k = 0;
            while (k < 45 || !wait_n) begin @(posedge clk); k = k + 1; end
            d = cd_out;
            csr_n <= 1'b1;
            repeat (300) @(posedge clk);
        end
    endtask
    task v9t3_test;
        integer k, c;
        reg [7:0] r;
        begin
            $display("---- V9T3: caso G de V9PAL3 con el ciclo del Z80 ----");
            for (c = 0; c < 3; c = c + 1) begin
                if (c < 2) begin zwr(4'd7, 8'h02); zwr(4'd7, 8'h00); end
                zwr(4'd4, 8'd14); zwr(4'd3, 8'h00);
                for (k = 0; k < 12; k = k + 1) zwr(4'd1, 8'h1F);
                zwr(4'd4, 8'd14); zwr(4'd3, 8'h00);
                for (k = 1; k <= 6; k = k + 1) zwr(4'd1, k[7:0]);
                zwr(4'd4, 8'd14); zwr(4'd3, 8'h00);
                $write("  vuelta %0d (%0s):", c, c < 2 ? "con reset" : "sin reset");
                for (k = 0; k < 12; k = k + 1) begin zrd(4'd1, r); $write(" %02h", r & 8'h1F); end
                $write("\n");
            end
        end
    endtask

    task man_test;
        begin
            $display("---- MAN: arreglos de la revision contra el manual de Yamaha ----");
            man_e = 0;
            man_blit;
            man_imagen;
`ifndef TB_SIN_P1
            man_p1;
`endif
            man_ports;      // el ultimo: el SRS deja los registros como tras el reset
            if (man_e == 0) $display("MAN_OK"); else begin nerr = nerr + 1; $display("MAN_ERRORS %0d", man_e); end
        end
    endtask

    // ------------------------------------------------------------------
    // +BDBP=1: los puntos transparentes de un modo de paleta despues de un modo
    // de color directo. En BP4 el indice 0 es transparente (T9990_BITMAP: PRI) y
    // el selector saca ahi la salida de T9990_COLOR_DECODE si su bit 15 es 0, si
    // no la de la paleta (el fondo). Fuera de BD8/BD16/YJK/YUV la salida de
    // T9990_COLOR_DECODE se quedaba como estaba (OUT <= OUT): tras un BD16 (bit 15
    // a 0) los puntos de indice 0 salian con un color fijo de basura hasta el
    // siguiente reset (revision del area). Desde el reset (OUT = 8000h) salen con
    // el color de fondo, R#15. Se mide el cuadro de BP4 desde el reset y despues
    // de unos cuadros de BD16: los dos tienen que dar el color de fondo.
    // ------------------------------------------------------------------
    function integer bdbp_errs(input integer bdc, input integer verbose);
        integer x, y, e;
        begin
            e = 0;
            for (y = 20; y < 200; y = y + 1) for (x = 8; x < 248; x = x + 1)
                if (fb[l0 + y][d0 + x] !== palc[bdc]) begin
                    e = e + 1;
                    if (verbose && e <= 4) $display("    (%0d,%0d): sale %04h, fondo (paleta %0d) %04h", x, y, fb[l0 + y][d0 + x], bdc, palc[bdc]);
                end
            bdbp_errs = e;
        end
    endfunction
    task bdbp_frame(input string what, output integer e);
        begin
            wait_vs(2);
            capture_frame;
            e_f = cap_eo;
            calibrate(d0, l0);
            if (l0 < 0) begin $display("ERROR BDBP %0s: no encuentro el bitmap", what); e = -1; end
            else begin
                e = bdbp_errs(0, 1);   // 25-11-2026: el color 0 es la entrada 0 (manual p. 17), no R#15
                $display("  BDBP %0s: imagen desde el punto %0d linea %0d; %0d puntos de indice 0 (de 43200) distintos de la entrada 0 (%04h; R#15 = 5)",
                         what, d0, l0, e, palc[0]);
            end
        end
    endtask
    task bdbp_test;
        integer k, x, y, e1, e2;
        begin
            $display("---- BDBP: B1 BP4 (R#6=81h) desde el reset y despues de B1 BD16 (R#6=83h) ----");
            for (k = 0; k < 16; k = k + 1) begin
                palc[k] = {5'((k * 7 + 3) & 31), 5'((k * 11 + 5) & 31), 5'((k * 13 + 1) & 31)};   // {G, R, B}
                pal_set(k[5:0], palc[k][9:5], palc[k][14:10], palc[k][4:0]);
            end
            // BP4: lineas 0..15 con indices 1..15 (para calibrate), el resto indice 0 (transparente). En
            // BD16 se leen 512 bytes por linea: mas alla de estos 32 KB queda el patron de partida de la
            // VRAM, que da colores distintos de 0
            for (y = 0; y < 256; y = y + 1) for (x = 0; x < 256; x = x + 2)
                u_vram.mem[y*128 + x/2] = (y < 16) ? {4'(bpidx(x, y)), 4'(bpidx(x + 1, y))} : 8'h00;
            wr_reg(6'd13, 8'h00); wr_reg(6'd15, 8'h05); wr_reg(6'd28, 8'h00);
            wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
            e_bp = 1; e_il = 0; e_ofs = 0; e_w = 256; e_h = 212;
            wr_reg(6'd7, 8'h00); wr_reg(6'd8, 8'hC0);
            wr_reg(6'd6, 8'h81);
            bdbp_frame("desde el reset   ", e1);
            wr_reg(6'd6, 8'h83);
            wait_vs(3);
            wr_reg(6'd6, 8'h81);
            bdbp_frame("despues de BD16  ", e2);
            e_bp = 0;
            if (e1 == 0 && e2 == 0) $display("BDBP_OK"); else begin nerr = nerr + 1; $display("BDBP_ERRORS %0d %0d", e1, e2); end
        end
    endtask

    // ------------------------------------------------------------------
    // +HPOS=1: que pixel del bitmap sale en el primer y el ultimo punto de la
    // imagen (DA) con el scroll a 0. BD16: el color de 15 bits lleva la X;
    // BP4: la paleta 0..15 lleva el indice (X mod 16). Diagnostico, no falla.
    // ------------------------------------------------------------------
    // indice de paleta (0..15) cuyo color es c, o -1
    function integer pal_idx(input [14:0] c);
        integer k;
        begin pal_idx = -1; for (k = 15; k >= 0; k = k - 1) if (palc[k] === c) pal_idx = k; end
    endfunction
    integer hpos_bad = 0;
    task hpos_case(input string what, input [7:0] r6, input integer bd16, input integer w);
        integer x, y, li, di, d_first, d_last, l_first, nda, nbad, v [0:3];
        begin
            for (y = 0; y < 4; y = y + 1) for (x = 0; x < w; x = x + 1) begin
                if (bd16) begin
                    u_vram.mem[y*w*2 + 2*x] = x & 8'hFF; u_vram.mem[y*w*2 + 2*x + 1] = ((x >> 8) & 3) | (y << 2);
                end else if (x % 2 == 0)
                    u_vram.mem[y*w/2 + x/2] = {x[3:0], 4'(x + 1)};
            end
            wr_reg(6'd6, r6); wr_reg(6'd7, 8'h00); wr_reg(6'd8, 8'hC0);
            wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
            wait_vs(2);
            for (li = 0; li < 320; li = li + 1) for (di = 0; di < 1024; di = di + 1) begin fb[li][di] = 15'h0; fb_da[li][di] = 1'b0; end
            capture_frame;
            l_first = -1;
            for (li = 0; li < 320 && l_first < 0; li = li + 1) for (di = 0; di < 1024; di = di + 1) if (fb_da[li][di] && l_first < 0) l_first = li;
            d_first = -1; d_last = -1; nda = 0;
            for (di = 0; di < 1024; di = di + 1) if (fb_da[l_first][di]) begin if (d_first < 0) d_first = di; d_last = di; nda = nda + 1; end
            for (x = 0; x < 4; x = x + 1) v[x] = bd16 ? (fb[l_first][d_first + x] & 10'h3FF) : pal_idx(fb[l_first][d_first + x]);
            $display("  HPOS %0s: imagen desde el punto %0d (%0d puntos) linea %0d; los cuatro primeros puntos son %0s %0d %0d %0d %0d, el ultimo %0d",
                     what, d_first, nda, l_first, bd16 ? "X" : "el indice (X mod 16)", v[0], v[1], v[2], v[3],
                     bd16 ? (fb[l_first][d_last] & 10'h3FF) : pal_idx(fb[l_first][d_last]));
            // (25-11-2026) en BD16, todos los puntos de las 4 lineas del bitmap: el punto i de la imagen tiene
            // que ser el X = i (lo que dejaba ver el fallo de B2 a 16 bpp en toda la linea, no solo al principio)
            if (bd16) begin
                nbad = 0;
                for (y = 0; y < 4; y = y + 1) for (x = 0; x < nda; x = x + 1)
                    if ((fb[l_first + y][d_first + x] & 10'h3FF) !== x) nbad = nbad + 1;
                $display("  HPOS %0s: %0d puntos distintos de su X en las 4 lineas (%0d puntos)", what, nbad, 4 * nda);
                if (nbad != 0) hpos_bad = hpos_bad + 1;
            end
        end
    endtask
    task hpos_test;
        integer k;
        begin
            $display("---- HPOS: alineacion del bitmap con la imagen (scroll 0) ----");
            for (k = 0; k < 16; k = k + 1) begin
                palc[k] = {5'((k * 7 + 3) & 31), 5'((k * 11 + 5) & 31), 5'((k * 13 + 1) & 31)};
                pal_set(k[5:0], palc[k][9:5], palc[k][14:10], palc[k][4:0]);
            end
            wr_reg(6'd13, 8'h00); wr_reg(6'd15, 8'h00);
            hpos_case("B1 BD16", 8'h83, 1, 256);
            hpos_case("B3 BD16", 8'h97, 1, 512);
            hpos_case("B1 BP4 ", 8'h81, 0, 256);
            hpos_case("B3 BP4 ", 8'h95, 0, 512);
            wr_port(4'd7, 8'h01);
            hpos_case("B2 BP4 ", 8'h95, 0, 512);
            hpos_case("B2 BD16", 8'h97, 1, 512);
            hpos_case("B4 BP4 ", 8'hA9, 0, 1024);
            wr_port(4'd7, 8'h00);
            if (hpos_bad == 0) $display("HPOS_BD16_OK"); else $display("HPOS_BD16_ERRORS %0d", hpos_bad);
            $display("HPOS_DONE");
        end
    endtask

    // ------------------------------------------------------------------
    // +R16T=1: R#16 (ajuste de posicion). Mueve el sincronismo frente a la
    // ventana del generador. Se mide de tres maneras independientes:
    //   - VS en la ventana: h_cnt/v_cnt de T9990_TIMING en la subida de VS
    //     (exacto: posicion lineal = -(dv * puntos + dh) modulo el cuadro);
    //   - DE frente a HS: punto de subida de DE contado desde la subida de HS;
    //   - DE frente a VS: linea de inicio de la tanda de DE contada desde VS
    //     (con vuelta: con +5..+8 lineas el borde inferior cruza el VS).
    // Desplazamiento esperado: k = (n ^ 7) - 7 pasos (0 = estandar, 1..7 arriba /
    // izquierda, Fh..8 abajo / derecha), como openMSX (getLeftBorder/getTopBorder
    // menos su valor con R#16 = 00h) y la tabla de R#16 del manual (pag. 84); paso
    // horizontal del manual: 1 punto en P1/B1, 2 en P2/B2/B3, 4 en B4.
    // ------------------------------------------------------------------
    function integer exp_dh(input integer md, input integer t);    // md: 0=B1/P1 1=B3/P2 2=B2 3=B4
        begin
            case (md)
                0: exp_dh = t - 7;
                1, 2: exp_dh = 2 * (t - 7);
                default: exp_dh = 4 * (t - 7);
            endcase
        end
    endfunction
    integer base_rise, base_run, base_lines, base_dots, base_delines;
    task r16_mode(input string what, input integer md, input [7:0] r6, input mcs, input [7:0] r7);
        integer i, t, dh, dv, ok, lin, exp_lin, exp_wh, exp_wv, n_tot;
        reg [7:0] v;
        reg [7:0] vals [0:9];
        begin
            vals = '{8'h00, 8'h0F, 8'h08, 8'h07, 8'h01, 8'hF0, 8'h80, 8'h70, 8'h87, 8'h78};
            wr_port(4'd7, {7'd0, mcs});
            wr_reg(6'd6, r6); wr_reg(6'd7, r7); wr_reg(6'd8, 8'hC0);
            for (i = 0; i < 10; i = i + 1) begin
                v = vals[i];
                wr_reg(6'd16, v);
                wait_vs(2);
                measure(r7[1] ? 2 : 1);    // con entrelazado, dos campos
                if (i == 0) begin base_rise = de_rise_min; base_run = de_run_min; base_lines = f_lines_min; base_dots = l_dots_min; base_delines = de_nrise_min; end
                t = v[3:0] ^ 4'd7; dh = (ENABLE_R16 != 0) ? exp_dh(md, t) : 0;
                t = v[7:4] ^ 4'd7; dv = (ENABLE_R16 != 0) ? (t - 7) : 0;
                // VS en la ventana: el cuadro de sincronismo empieza dv lineas y dh puntos antes que la ventana
                n_tot = base_lines * base_dots;
                exp_lin = ((-(dv * base_dots + dh)) % n_tot + n_tot) % n_tot;
                exp_wh = exp_lin % base_dots; exp_wv = exp_lin / base_dots;
                ok = (vs_wh_min == exp_wh) && (vs_wh_max == exp_wh) && (vs_wv_min == exp_wv) && (vs_wv_max == exp_wv) &&
                     (de_rise_min == de_rise_max) && (de_rise_min == base_rise + dh) &&
                     (de_run_min == de_run_max) && (de_run_min == (base_run + dv + base_lines) % base_lines) && (de_runs_max == 1) &&
                     (de_nrise_min == base_delines) && (de_nrise_max == base_delines) &&
                     (f_lines_min == base_lines) && (f_lines_max == base_lines) && (l_dots_min == base_dots) && (l_dots_max == base_dots) &&
                     (vs_hs_coinc == vs_rises) && (vsw_min == 3) && (vsw_max == 3) && (pal_chg_bad == 0) && (eo_chg_bad == 0) &&
                     (eo_notoggle == 0) && (eo_win_bad == 0) && (lost_slots() == 0);
                $display("  %0s R#16=%02h: VS en la ventana (%0d,%0d) [esperado (%0d,%0d)], DE sube en el punto %0d (%0d; esperado %0d), DE empieza en la linea %0d (%0d; esperado %0d), %0d lineas x %0d puntos, VS %0d lineas, EO fuera de VS %0d / sin alternar %0d / distinto de la ventana %0d -> %0s",
                         what, v, vs_wh_min, vs_wv_min, exp_wh, exp_wv, de_rise_min, de_rise_min - base_rise, dh,
                         de_run_min, de_run_min - base_run, dv, f_lines_min, l_dots_min, vsw_min, eo_chg_bad, eo_notoggle, eo_win_bad, ok ? "ok" : "MAL");
                if (!ok) begin nerr = nerr + 1; print_json("RESULT_R16"); end
            end
            wr_reg(6'd16, 8'h00);
        end
    endtask
    task r16_test;
        begin
            $display("---- R16: ajuste de posicion (manual pag. 84; openMSX getLeftBorder/getTopBorder) ----");
            r16_mode("B1     ", 0, 8'h82, 1'b0, 8'h00);
            r16_mode("P1     ", 0, 8'h00, 1'b0, 8'h00);
            r16_mode("B3     ", 1, 8'h96, 1'b0, 8'h00);
            r16_mode("P2     ", 1, 8'h50, 1'b0, 8'h00);
            r16_mode("B2     ", 2, 8'h96, 1'b1, 8'h00);
            r16_mode("B4     ", 3, 8'hAA, 1'b1, 8'h00);
            r16_mode("B1 IL  ", 0, 8'h82, 1'b0, 8'h06);  // entrelazado (IL + EO): FIELD alineado con VS
            if (ENABLE_PAL) r16_mode("B1 PAL ", 0, 8'h82, 1'b0, 8'h08);
            if (ENABLE_PAL) r16_mode("B4 PAL ", 3, 8'hAA, 1'b1, 8'h0E);  // PAL entrelazado
            wr_port(4'd7, 8'h00);
            wr_reg(6'd7, 8'h00);
            if (nerr == 0) $display("R16_OK"); else $display("R16_ERRORS %0d", nerr);
        end
    endtask

    // ------------------------------------------------------------------
    // +R16CHG=1: R#16 cambiado en marcha, en sitios distintos del cuadro, con
    // cambios que cruzan el limite del cuadro de sincronismo (F0h -> 10h, 10h ->
    // 80h, 80h -> 70h, 0Fh -> 01h, 08h -> 07h, 88h -> 77h...). Como en openMSX
    // (V9990.cc frameStart: el VSYNC cada getUCTicksPerFrame, el principio de la
    // imagen en getTopBorder) el SINCRONISMO no cambia nunca: todos los cuadros
    // de VS a VS y todas las lineas de HS a HS iguales al regimen con R#16 = 00h,
    // el HS siempre del mismo ancho, el VS siempre del ancho del modo y con la
    // subida de HS, FIELD alterna en cada VS (entrelazado) y solo cambia con el.
    // La irregularidad de cada cambio va a la VENTANA de T9990_TIMING (el cuadro
    // de imagen: puntos entre dos v_rst): como mucho 2 cuadros irregulares por
    // cambio y de +- (15 lineas + 60 puntos). Tres VS despues de cada cambio, el
    // VS cae en el sitio de la ventana que toca al valor nuevo (el de la prueba
    // r16). Al volver a 00h, VS en el (0,0) de la ventana. (Con el reajuste del
    // sincronismo de antes, cada cambio sacaba un cuadro de VS a VS de +- 16
    // lineas y una linea de HS a HS de +- 60 puntos: revision del area.)
    // ------------------------------------------------------------------
    task r16chg_case(input string what, input integer md, input [7:0] r6, input mcs, input [7:0] r7, input integer vsw);
        integer i, ok, tot, dots, fclk, hsw, t, edh, edv, n_tot, exp_lin, posbad, wmar;
        reg [7:0] vals [0:12];
        begin
            vals = '{8'h00, 8'hF0, 8'h10, 8'h80, 8'h70, 8'h80, 8'h0F, 8'h01, 8'h08, 8'h07, 8'h88, 8'h77, 8'h00};
            wr_port(4'd7, {7'd0, mcs});
            wr_reg(6'd6, r6); wr_reg(6'd7, r7); wr_reg(6'd8, 8'hC0); wr_reg(6'd16, 8'h00);
            wait_vs(2);
            measure(1);                         // regimen estable con R#16 = 00h
            tot = f_lines_min; dots = l_dots_min; fclk = f_clk_min; hsw = hsw_min;
            n_tot = tot * dots; wf_ref = n_tot;
            wait_vs(1);
            @(negedge clk); stats_reset; meas = 1; posbad = 0;
            for (i = 1; i < 13; i = i + 1) begin
                repeat (fclk / 3 + i * 7919) @(posedge clk);    // cada escritura en otro sitio del cuadro
                wr_reg(6'd16, vals[i]);
                wait_vs(3);                                     // la ventana se reajusta en menos de 1 cuadro + 31 lineas
                @(negedge clk);
                t = vals[i][3:0] ^ 4'd7; edh = (ENABLE_R16 != 0) ? exp_dh(md, t) : 0;
                t = vals[i][7:4] ^ 4'd7; edv = (ENABLE_R16 != 0) ? (t - 7) : 0;
                exp_lin = ((-(edv * dots + edh)) % n_tot + n_tot) % n_tot;
                if (vs_wh_last != exp_lin % dots || vs_wv_last != exp_lin / dots) begin
                    posbad = posbad + 1;
                    $display("    R#16=%02h: VS en la ventana (%0d,%0d), esperado (%0d,%0d)", vals[i], vs_wh_last, vs_wv_last, exp_lin % dots, exp_lin / dots);
                end
            end
            meas = 0;
            wmar = (ENABLE_R16 != 0) ? (15 * dots + 60) : 0;
            ok = (frames_done >= 36) && (f_lines_min == tot) && (f_lines_max == tot) && (f_clk_min == fclk) && (f_clk_max == fclk) &&
                 (l_dots_min == dots) && (l_dots_max == dots) && (hsw_min == hsw) && (hsw_max == hsw) &&
                 (vsw_min == vsw) && (vsw_max == vsw) && (vs_hs_coinc == vs_rises) &&
                 (eo_chg_bad == 0) && (eo_notoggle == 0) && (eo_win_bad == 0) && (pal_chg_bad == 0) && (posbad == 0) &&
                 (wf_n >= 30) && (wf_min >= n_tot - wmar) && (wf_max <= n_tot + wmar) && (wf_irr <= 24) && (lost_slots() == 0);
            $display("  %0s: %0d cuadros con 12 cambios de R#16: sincronismo %0d..%0d lineas (estable %0d), %0d..%0d puntos por linea (estable %0d), HS %0d..%0d puntos, VS %0d..%0d lineas, VS con HS %0d de %0d, EO fuera de VS %0d / sin alternar %0d / distinto de la ventana %0d; ventana: %0d cuadros, %0d irregulares, de %0d a %0d puntos (estable %0d, margen %0d); VS fuera de su sitio tras el cambio %0d -> %0s",
                     what, frames_done, f_lines_min, f_lines_max, tot, l_dots_min, l_dots_max, dots, hsw_min, hsw_max,
                     vsw_min, vsw_max, vs_hs_coinc, vs_rises, eo_chg_bad, eo_notoggle, eo_win_bad,
                     wf_n, wf_irr, wf_min, wf_max, n_tot, wmar, posbad, ok ? "ok" : "MAL");
            if (!ok) begin nerr = nerr + 1; print_json("RESULT_R16CHG"); end
            // de vuelta en 00h: regimen estable exacto, VS en el (0,0) de la ventana y ventana regular
            measure(2);
            ok = (f_lines_min == tot) && (f_lines_max == tot) && (l_dots_min == dots) && (l_dots_max == dots) &&
                 (vs_wh_min == 0) && (vs_wh_max == 0) && (vs_wv_min == 0) && (vs_wv_max == 0) && (eo_notoggle == 0) &&
                 (wf_irr == 0) && (wf_n >= 1) && (lost_slots() == 0);
            $display("  %0s: R#16 = 00h otra vez: %0d lineas x %0d puntos, VS en la ventana (%0d,%0d), cuadros de la ventana irregulares %0d de %0d -> %0s",
                     what, f_lines_min, l_dots_min, vs_wh_min, vs_wv_min, wf_irr, wf_n, ok ? "ok" : "MAL");
            if (!ok) begin nerr = nerr + 1; print_json("RESULT_R16CHG_FIN"); end
            wf_ref = -1;
        end
    endtask
    task r16chg_test;
        begin
            $display("---- R16CHG: cambios de R#16 en marcha ----");
            r16chg_case("B1 IL     ", 0, 8'h82, 1'b0, 8'h06, 3);
            if (ENABLE_PAL) r16chg_case("B4 PAL IL ", 3, 8'hAA, 1'b1, 8'h0E, 3);
            else            r16chg_case("B4 IL     ", 3, 8'hAA, 1'b1, 8'h06, 3);
            // B5 (HSCN; V9990B6: con la temporizacion de B6, 525 lineas con VS de 2; antes 440 con VS de 8): con el reajuste del sincronismo de antes, el de la
            // linea 12 caia dentro del VS con adj_v <= -5 (revision del area)
            r16chg_case("B5        ", 3, 8'hA6, 1'b0, 8'h01, 2);
            wr_port(4'd7, 8'h00);
            wr_reg(6'd7, 8'h00);
            if (nerr == 0) $display("R16CHG_OK"); else $display("R16CHG_ERRORS %0d", nerr);
        end
    endtask

    // ------------------------------------------------------------------
    // +PALT=1: cuadro PAL de 313 lineas
    // ------------------------------------------------------------------
    // lines: lineas por cuadro; de/da: lineas con DE (con bordes) y con DA (imagen); bt/bb: bordes
    // superior e inferior en lineas; vsw: lineas de VS; lclk: ciclos de CLK por linea (-1 = no se mira)
    task pal_case(input string what, input [7:0] r6, input mcs, input [7:0] r7, input integer lines, input integer delines,
                  input integer dalines, input integer bt, input integer bb, input integer p, input integer vsw, input integer lclk);
        integer ok;
        begin
            wr_port(4'd7, {7'd0, mcs});
            wr_reg(6'd6, r6); wr_reg(6'd7, r7); wr_reg(6'd8, 8'hC0);
            wait_vs(2);
            measure(2);
            ok = (f_lines_min == lines) && (f_lines_max == lines) && (de_lines_min == delines) && (de_lines_max == delines) &&
                 (da_lines_min == dalines) && (da_lines_max == dalines) && (btop_min == bt) && (btop_max == bt) &&
                 (bbot_min == bb) && (bbot_max == bb) &&
                 (pal_min == p) && (pal_max == p) && (pal_chg_bad == 0) && (vsw_min == vsw) && (vsw_max == vsw) && (vs_hs_coinc == vs_rises) &&
                 (lost_slots() == 0) &&
                 (lclk < 0 || (l_clk_min == lclk && l_clk_max == lclk && f_clk_min == lines * lclk && f_clk_max == lines * lclk &&
                               l_c21_min == lclk / 5 && l_c21_max == lclk / 5));
            $display("  %0s: %0d lineas, %0d ciclos/linea, %0d ciclos/cuadro, DE %0d lineas desde la %0d, imagen %0d lineas, bordes %0d/%0d, PAL=%0d, VS %0d lineas -> %0s", what,
                     f_lines_min, l_clk_min, f_clk_min, de_lines_min, de_run_min, da_lines_min, btop_min, bbot_min, pal_min, vsw_min, ok ? "ok" : "MAL");
            print_json("RESULT_PAL");
            if (!ok) nerr = nerr + 1;
        end
    endtask
    task palt_test;
        integer pl, pd;
        begin
            $display("---- PALT: cuadro PAL (R#7 bit 3; openMSX displayPAL_MCLK/XTAL) ----");
            pl = (ENABLE_PAL != 0);
            //       modo       R#6    MCS   R#7    lineas         DE              imagen  bordes                      PAL VS  ciclos/linea
            pal_case("B1 NTSC", 8'h82, 1'b0, 8'h00, 262,           240,            212,    14,           14,           0,  3,  6840);
            pal_case("B1 PAL ", 8'h82, 1'b0, 8'h08, pl ? 313 : 262, pl ? 290 : 240, 212,    pl ? 41 : 14, pl ? 37 : 14, pl, 3,  6840);
            pal_case("B3 PAL ", 8'h96, 1'b0, 8'h08, pl ? 313 : 262, pl ? 290 : 240, 212,    pl ? 41 : 14, pl ? 37 : 14, pl, 3,  6840);
            pal_case("B2 PAL ", 8'h96, 1'b1, 8'h08, pl ? 313 : 262, pl ? 290 : 240, pl ? 290 : 240, 0,  0,            pl, 3,  6840);
            pal_case("B2 NTSC", 8'h96, 1'b1, 8'h00, 262,           240,            240,    0,            0,            0,  3,  6840);
            pal_case("B4 PAL ", 8'hAA, 1'b1, 8'h08, pl ? 313 : 262, pl ? 290 : 240, pl ? 290 : 240, 0,  0,            pl, 3,  6840);
            pal_case("P1 PAL ", 8'h00, 1'b0, 8'h08, pl ? 313 : 262, pl ? 290 : 240, 212,    pl ? 41 : 14, pl ? 37 : 14, pl, 3,  6840);
            pal_case("P2 PAL ", 8'h50, 1'b0, 8'h08, pl ? 313 : 262, pl ? 290 : 240, 212,    pl ? 41 : 14, pl ? 37 : 14, pl, 3,  6840);
            pal_case("B1 PAL IL", 8'h82, 1'b0, 8'h0E, pl ? 313 : 262, pl ? 290 : 240, 212, pl ? 41 : 14, pl ? 37 : 14, pl, 3,  6840);
            // HSCN + PAL: el manual (R#7, pag. 81) dice que PAL no vale en B5/B6; las 440/525 lineas no cambian
            // V9990B6: B5 con la temporizacion de B6 (525 lineas, 400 de imagen y 40 de borde arriba y abajo, VS de 2;
            // 800 puntos de 25,2 MHz: 3428 o 3429 ciclos por linea, sin comprobar). PAL no cuenta en HSCN.
            pal_case("B5 PAL ", 8'hA6, 1'b0, 8'h09, 525,           480,            400,   40,           40,            0,  2,    -1);
            // V9990B6: B6 (C25M + HSCN) con v_cnt de 10 bits: 525 lineas, 480 de imagen, VS de 2 (antes no habia VS)
            pal_case("B6 PAL ", 8'hA6, 1'b0, 8'h49, 525,           480,            480,    0,            0,            0,  2,    -1);
            pal_case("B1 NTSC", 8'h82, 1'b0, 8'h00, 262,           240,            212,    14,           14,           0,  3,  6840);
            wr_port(4'd7, 8'h00);
            if (nerr == 0) $display("PALT_OK"); else $display("PALT_ERRORS %0d", nerr);
        end
    endtask

    // ------------------------------------------------------------------
    // +REPLAY=<fichero>: traza de E/S de openMSX (mk_replay.py: "W pp vv ms" /
    // "R pp 00 ms"). Antes de tocar la VRAM por P#0 o R#0-5/R#32-52 espera CE=0
    // y antes de P#2 espera TR=1 (sin los tiempos del Z80 el replay va mas
    // deprisa que un comando).
    // ------------------------------------------------------------------
    integer rp_fh, rp_n, rp_sel = 0, rp_inc = 1, rp_w, rp_cmds = 0, rp_ms;
    string  rp_line, rp_file, vram_out;
    reg [7:0] rp_d;
    task replay_run(input string fname);
        integer port, val, rc;
        begin
            rp_fh = $fopen(fname, "r");
            if (rp_fh == 0) begin $display("ERROR: no puedo abrir el replay %s", fname); $finish; end
            rp_n = 0;
            while (!$feof(rp_fh)) begin
                rc = $fgets(rp_line, rp_fh);
                if (rc > 0) begin
                    rc = $sscanf(rp_line, "W %h %h %d", port, val, rp_ms);
                    if (rc >= 2) begin
                        rp_n = rp_n + 1;
                        if (port == 8'h64) begin rp_sel = val & 63; rp_inc = !(val & 8'h80); end
                        if (port == 8'h60 || (port == 8'h63 && (rp_sel <= 5 || (rp_sel >= 32 && rp_sel <= 52)))) begin
                            rp_w = 0; while (dut.STATUS.CE && rp_w < 40000000) begin @(posedge clk); rp_w = rp_w + 1; end
                            if (dut.STATUS.CE) $display("AVISO: CE no baja antes de R#%0d (evento %0d)", rp_sel, rp_n);
                            if (port == 8'h63 && rp_sel == 52) rp_cmds = rp_cmds + 1;
                        end
                        if (port == 8'h62) begin
                            rp_w = 0; while (!dut.STATUS.TR && rp_w < 4000000) begin @(posedge clk); rp_w = rp_w + 1; end
                            if (!dut.STATUS.TR) $display("AVISO: TR no sube antes de P#2 (evento %0d)", rp_n);
                        end
                        wr_port(port[3:0], val[7:0]);
                        if (port == 8'h63 && rp_inc) rp_sel = (rp_sel + 1) & 63;
                    end else begin
                        rc = $sscanf(rp_line, "R %h %h %d", port, val, rp_ms);
                        if (rc >= 1) begin
                            rp_n = rp_n + 1;
                            if (port == 8'h62) begin
                                rp_w = 0; while (!dut.STATUS.TR && rp_w < 4000000) begin @(posedge clk); rp_w = rp_w + 1; end
                            end
                            rd_port(port[3:0], rp_d);
                        end
                    end
                end
            end
            $fclose(rp_fh);
            rp_w = 0; while (dut.STATUS.CE && rp_w < 40000000) begin @(posedge clk); rp_w = rp_w + 1; end
            repeat (2000) @(posedge clk);
            $display("replay: %0d eventos, %0d comandos", rp_n, rp_cmds);
        end
    endtask
    task vram_dump(input string fname);
        integer fh, a, nz;
        reg [31:0] w32;
        begin
            fh = $fopen(fname, "wb");
            nz = 0;
            for (a = 0; a < 524288; a = a + 4) begin
                w32 = {u_vram.mem[a+3], u_vram.mem[a+2], u_vram.mem[a+1], u_vram.mem[a]};
                if (w32 != 32'd0) nz = nz + 1;
                $fwrite(fh, "%u", w32);          // 4 bytes, little-endian
            end
            $fclose(fh);
            $display("VRAM volcada en %0s: %0d palabras no nulas", fname, nz);
        end
    endtask


    // ------------------------------------------------------------------
    // +YCC=1 (tnCart #31): YJK y YUV: color de los bitmaps YJK / YUV en B1
    // (256 px, 8 bpp, R#6 = 82h; PLTM = R#13[7:6]) contra el modelo de openMSX V9990BitmapConverter
    // (draw_YJK_YUV_PAL): cada grupo de 4 bytes comparte K/V = {byte1[2:0], byte0[2:0]} (pixeles 0,1) y
    // J/U = {byte3[2:0], byte2[2:0]} (pixeles 2,3), con signo de 6 bits; Y = byte[7:3]. YUV: R = Y+U,
    // G = (5Y-2U-V)/4, B = Y+V; YJK = lo mismo con G y B cambiados. Se captura la salida RGB en DE
    // (4 lineas del cuadro, columnas 40..229) y se compara con la VRAM. El desfase (dx, dy) entre la
    // salida (con bordes) y la VRAM se calibra con BD8 (modelo de t9990_color_decode.sv, sin grupos de 4);
    // YJK y YUV tienen que dar 0 pixeles mal con ese mismo desfase. Imprime YCC_OK / YCC_FAIL.
    // ------------------------------------------------------------------
    integer ycc_arg = 0;       // 1 = YJK, 2 = YUV, 3 = BD8: el test los corre los tres (BD8 calibra el desfase)
    localparam YCC_W = 320, YCC_H = 48;
    reg [14:0] ycc_cap [0:YCC_W*YCC_H-1];
    reg        ycc_en = 0;
    integer    ycc_y = -1, ycc_x = 0;
    always @(posedge clk) if (dclk_en && ycc_en) begin
        if (vs && !vs_p) ycc_y = -1;
        if (de && !de_p) begin ycc_y = ycc_y + 1; ycc_x = 0; end
        else if (de) ycc_x = ycc_x + 1;
        if (de && ycc_y >= 0 && ycc_y < YCC_H && ycc_x < YCC_W) ycc_cap[ycc_y * YCC_W + ycc_x] = {g, r, b};
    end
    function integer ycc_clamp(input integer v);
        begin ycc_clamp = (v < 0) ? 0 : ((v > 31) ? 31 : v); end
    endfunction
    function [14:0] ycc_model(input integer kind, input integer a);   // a = direccion del pixel en B1
        integer gb, i, u, v, y, rr, gg, bb;
        reg [7:0] d0, d1, d2, d3, dd;
        begin
            gb = a & ~3; i = a & 3;
            d0 = u_vram.mem[gb]; d1 = u_vram.mem[gb + 1]; d2 = u_vram.mem[gb + 2]; d3 = u_vram.mem[gb + 3]; dd = u_vram.mem[a];
            u = (d2 & 7) + ((d3 & 3) << 3) - ((d3 & 4) << 3);
            v = (d0 & 7) + ((d1 & 3) << 3) - ((d1 & 4) << 3);
            y = (dd & 8'hF8) >> 3;
            rr = ycc_clamp(y + u); gg = ycc_clamp((5 * y - 2 * u - v) / 4); bb = ycc_clamp(y + v);
            if (kind == 1) begin i = gg; gg = bb; bb = i; end            // YJK: G y B cambiados
            if (kind == 3) begin                                         // BD8 como t9990_color_decode.sv
                gg = {dd[7], dd[6], dd[5], dd[7], dd[6]}; rr = {dd[4], dd[3], dd[2], dd[4], dd[3]};
                bb = {dd[1], dd[0], dd[1], dd[0], dd[1] | dd[0]};
            end
            ycc_model = {gg[4:0], rr[4:0], bb[4:0]};
        end
    endfunction
    // pixeles malos de 4 lineas (cy0..cy0+3) x columnas 40..229 de la captura contra el modelo desplazado (dx, dy)
    function integer ycc_bad(input integer kind, input integer cy0, input integer dx, input integer dy);
        integer cy, cx, n;
        begin
            n = 0;
            for (cy = cy0; cy < cy0 + 4; cy = cy + 1) for (cx = 40; cx < 230; cx = cx + 1)
                if (!(kind == 3 && u_vram.mem[(cy + dy) * 256 + cx + dx] == 8'h00) && ycc_cap[cy * YCC_W + cx] !== ycc_model(kind, (cy + dy) * 256 + cx + dx)) n = n + 1;   // BD8: el color 0 es transparente
            ycc_bad = n;
        end
    endfunction
    task ycc_one(input integer kind, input integer calib, inout integer cdx, inout integer cdy, output integer nbad);
        integer dx, dy, best, bdx, bdy, nb0, cx;
        begin
            @(posedge clk); while (!(dclk_en && vs && !vs_p)) @(posedge clk);
            ycc_y = -1; ycc_en = 1;
            @(posedge clk); while (!(dclk_en && vs && !vs_p)) @(posedge clk);       // un cuadro completo
            @(posedge clk); ycc_en = 0;
            best = 1 << 30; bdx = 0; bdy = 0;
            if (calib) begin
                for (dy = -30; dy <= 0; dy = dy + 1) for (dx = -40; dx <= 8; dx = dx + 1) begin
                    nb0 = ycc_bad(kind, 24, dx, dy);
                    if (nb0 < best) begin best = nb0; bdx = dx; bdy = dy; end
                end
                cdx = bdx; cdy = bdy;
            end
            else begin
                nbad = ycc_bad(kind, 24, cdx, cdy);
                // y su mejor desfase propio (cerca del de calibracion), solo informativo
                for (dy = cdy - 1; dy <= cdy + 1; dy = dy + 1) for (dx = cdx - 6; dx <= cdx + 6; dx = dx + 1) begin
                    nb0 = ycc_bad(kind, 24, dx, dy);
                    if (nb0 < best) begin best = nb0; bdx = dx; bdy = dy; end
                end
            end
            if (calib) nbad = best;
            $display("  %0s: desfase de calibracion dx=%0d dy=%0d -> pixeles mal=%0d de %0d (mejor propio dx=%0d dy=%0d: %0d)",
                     (kind == 1) ? "YJK" : ((kind == 2) ? "YUV" : "BD8"), cdx, cdy, nbad, 4 * 190, bdx, bdy, best);
            if (nbad != 0) for (cx = 40; cx < 52; cx = cx + 1)
                $display("     cx=%0d vram=%02h leido GRB=%04h modelo=%04h", cx, u_vram.mem[(24 + cdy) * 256 + cx + cdx], ycc_cap[24 * YCC_W + cx], ycc_model(kind, (24 + cdy) * 256 + cx + cdx));
        end
    endtask
    task ycc_test;
        integer kk, h, cdx, cdy, nb, tot;
        begin
            for (kk = 0; kk < 64 * 256 + 16; kk = kk + 1) begin
                h = kk * 32'h9E3779B1; h = h ^ (h >>> 15); h = h * 32'h85EBCA6B; h = h ^ (h >>> 13);
                u_vram.mem[kk] = h[23:16];
            end
            wr_reg(6'd17, 8'h00); wr_reg(6'd18, 8'h00); wr_reg(6'd19, 8'h00); wr_reg(6'd20, 8'h00);
            tot = 0; cdx = 0; cdy = 0;
            wr_reg(6'd13, 8'h40); ycc_one(3, 1, cdx, cdy, nb); tot = tot + nb;      // PLTM = RGB 256 (BD8): calibra
            wr_reg(6'd13, 8'h80); ycc_one(1, 0, cdx, cdy, nb); tot = tot + nb;      // PLTM = YJK
            wr_reg(6'd13, 8'hC0); ycc_one(2, 0, cdx, cdy, nb); tot = tot + nb;      // PLTM = YUV
            if (tot == 0) $display("YCC_OK"); else $display("YCC_FAIL %0d", tot);
        end
    endtask

    // ------------------------------------------------------------------
    // secuencia
    // ------------------------------------------------------------------
    integer r6 = 0, r7 = 0, r16 = 0, mcs_arg = 0, nframes = 3, k, wd, gdh, gdv, gtot, glin;
    integer p2pal_arg = 0;
    integer blit_arg = 0, ports_arg = 0, eor_arg = 0, r16t_arg = 0, palt_arg = 0, replay_arg = 0, ch0_arg = 0, slots, hpos_arg = 0, r16chg_arg = 0, bdbp_arg = 0, b6t_arg = 0, man_arg = 0;
    string  vid_name;
    initial begin
        $timeformat(-9, 1, " ns", 0);      // el instante de la asercion de t9990_ram.sv sale en ns
        if (!$value$plusargs("R6=%d", r6)) r6 = 0;
        if (!$value$plusargs("R7=%d", r7)) r7 = 0;
        if (!$value$plusargs("R16=%h", r16)) r16 = 0;
        if (!$value$plusargs("MCS=%d", mcs_arg)) mcs_arg = 0;
        if (!$value$plusargs("FRAMES=%d", nframes)) nframes = 3;
        if (!$value$plusargs("BLIT=%d", blit_arg)) blit_arg = 0;
        if (!$value$plusargs("PORTS=%d", ports_arg)) ports_arg = 0;
        if (!$value$plusargs("EOR=%d", eor_arg)) eor_arg = 0;
        if (!$value$plusargs("R16T=%d", r16t_arg)) r16t_arg = 0;
        if (!$value$plusargs("R16CHG=%d", r16chg_arg)) r16chg_arg = 0;
        if (!$value$plusargs("PALT=%d", palt_arg)) palt_arg = 0;
        if (!$value$plusargs("HPOS=%d", hpos_arg)) hpos_arg = 0;
        if (!$value$plusargs("BDBP=%d", bdbp_arg)) bdbp_arg = 0;
        if (!$value$plusargs("MAN=%d", man_arg)) man_arg = 0;      // 25-11-2026: revision contra el manual
        if (!$value$plusargs("BARB1=%d", barb1_arg)) barb1_arg = 0;    // 27-11-2026: pantalla 4 de PROTEST
        if (!$value$plusargs("V9T1=%d", v9t1_arg)) v9t1_arg = 0;      // 27-11-2026: V9TEST pantalla 1
        if (!$value$plusargs("V9T2=%d", v9t2_arg)) v9t2_arg = 0;      // 27-11-2026: la paleta tras SRS
        if (!$value$plusargs("V9T3=%d", v9t3_arg)) v9t3_arg = 0;      // 27-11-2026: V9PAL3 caso G con el bus del Z80
        if (!$value$plusargs("B6T=%d", b6t_arg)) b6t_arg = 0;      // V9990B6
        if (!$value$plusargs("CMMC=%d", cmmc_arg)) cmmc_arg = 0;
        if (!$value$plusargs("CMMM=%d", cmmm_arg)) cmmm_arg = 0;
        if (!$value$plusargs("PRO=%d", pro_arg)) pro_arg = 0;
        if (!$value$plusargs("PROTEST=%d", protest_arg)) protest_arg = 0;
        if (!$value$plusargs("ORDEN=%d", orden_arg)) orden_arg = 0;
        if (!$value$plusargs("P2NOTR=%d", p2notr)) p2notr = 0;      // 1 = P#2 sin sondear TR (con +CMMC=1)
        if (!$value$plusargs("YCC=%d", ycc_arg)) ycc_arg = 0;        // 1 = YJK, 2 = YUV, 3 = BD8 (calibracion) en B1
        if (!$value$plusargs("P2PAL=%d", p2pal_arg)) p2pal_arg = 0;  // V9990B6: P2 con dos paletas
        if (!$value$plusargs("CH0=%d", ch0_arg)) ch0_arg = 0;
        if (!$value$plusargs("ACKDLY=%d", ackdly)) ackdly = 0;
        if ($value$plusargs("REPLAY=%s", rp_file)) replay_arg = 1;
        if (!$value$plusargs("VRAMOUT=%s", vram_out)) vram_out = "";
        ch0 = (ch0_arg != 0);
        if (blit_arg) r6 = 130;
        if (ycc_arg) r6 = 130;
        if (cmmc_arg || cmmm_arg || orden_arg || pro_arg) r6 = 132;   // 84h: B, XIMM 512, 2 bpp (el test cambia CLRM)
        // VRAM de partida: patron (como el banco de la Zynq) salvo en el replay (openMSX arranca a 0)
        if (!replay_arg && !eor_arg && !hpos_arg) for (k = 0; k < 524288; k = k + 1) u_vram.mem[k] = (k * 7 + (k >> 8) * 13 + 5) & 8'hFF;
        $display("tb_t9990_core: ENABLE_PAL=%0d ENABLE_CURSOR_EOR=%0d ENABLE_R16=%0d R#6=%02h R#7=%02h R#16=%02h MCS=%0d frames=%0d ch0=%0d ackdly=%0d",
                 ENABLE_PAL, ENABLE_CURSOR_EOR, ENABLE_R16, r6[7:0], r7[7:0], r16[7:0], mcs_arg, nframes, ch0, ackdly);
        repeat (8) @(posedge clk); rst_n <= 1; repeat (80) @(posedge clk);
        wr_reg(6'd13, 8'h00);
        wr_reg(6'd14, 8'h00);
        for (k = 0; k < 16; k = k + 1) begin
            wr_port(4'd1, (k * 2) & 8'h1F);
            wr_port(4'd1, (31 - k * 2) & 8'h1F);
            wr_port(4'd1, k & 8'h1F);
        end
        if (mcs_arg) wr_port(4'd7, 8'h01);
        wr_reg(6'd6, r6[7:0]);
        wr_reg(6'd7, r7[7:0]);
        wr_reg(6'd16, r16[7:0]);
        wr_reg(6'd25, 8'h06);
        wr_reg(6'd8, 8'hC0);
        wd = 0; while (!dut.u_clk.TG_EN && wd < 100000) begin @(posedge clk); wd = wd + 1; end
        if (!dut.u_clk.TG_EN) begin $display("ERROR: TG_EN nunca sube"); $finish; end
        $display("TG_EN alto tras %0d ciclos; RESO=%0d", wd, reso);
        if (blit_arg)  blit_test;
        if (ports_arg) ports_test;
        if (eor_arg)   eor_test;
        if (r16t_arg)  r16_test;
        if (r16chg_arg) r16chg_test;
        if (palt_arg)  palt_test;
        if (hpos_arg)  hpos_test;
        if (bdbp_arg)  bdbp_test;
        if (man_arg)   man_test;
        if (barb1_arg) barb1_test;
        if (v9t1_arg)  v9t1_test;
        if (v9t2_arg)  v9t2_test;
        if (v9t3_arg)  v9t3_test;
        if (b6t_arg)   b6_test;
        if (cmmc_arg)  begin cmmc_test; if (p2notr) p2notr_extra; end
        if (pro_arg)   pro_test;
        if (cmmm_arg)  cmmm_test;
        if (orden_arg) orden_test;
        if (ycc_arg)   ycc_test;
        if (p2pal_arg) p2pal_test;
        if (replay_arg) begin
            replay_run(rp_file);
            $display("registros tras el replay: R#6=%02h R#7=%02h R#8=%02h R#13=%02h RESO=%0d", dut.u_port.vdp_reg[6], dut.u_port.vdp_reg[7], dut.u_port.vdp_reg[8], dut.u_port.vdp_reg[13], reso);
            if (vram_out != "") vram_dump(vram_out);
        end
        if (!blit_arg && !ports_arg && !eor_arg && !r16t_arg && !r16chg_arg && !palt_arg && !replay_arg && !hpos_arg && !bdbp_arg && !b6t_arg && !man_arg && !barb1_arg && !v9t1_arg && !v9t2_arg && !v9t3_arg
            && !cmmc_arg && !cmmm_arg && !orden_arg && !ycc_arg && !p2pal_arg) begin
            if ($value$plusargs("VIDDUMP=%s", vid_name)) begin
                vid_fh = $fopen(vid_name, "wb");
                if (vid_fh == 0) begin $display("ERROR: no puedo crear %0s", vid_name); $finish; end
            end
            measure(nframes);
            if (vid_fh != 0) begin $fclose(vid_fh); vid_fh = 0; $display("VIDDUMP %0s: %0d puntos", vid_name, vid_n); end
            print_json("RESULT");
            // geometria: 1368 ciclos del maestro de 21 MHz (6840 de CLK) por linea, 262 lineas (313 con PAL)
            k = ((r7 & 8'h09) == 8'h08 && ENABLE_PAL != 0) ? 313 : 262;
            // VS en la ventana del generador con R#16 (paso horizontal del manual: x1 / x2 / x4 segun DCKM)
            gdh = (ENABLE_R16 != 0) ? (((r16 & 15) ^ 7) - 7) * (((r6 >> 4) & 3) == 0 ? 1 : (((r6 >> 4) & 3) == 1 ? 2 : 4)) : 0;
            gdv = (ENABLE_R16 != 0) ? ((((r16 >> 4) & 15) ^ 7) - 7) : 0;
            gtot = k * l_dots_min;
            glin = ((-(gdv * l_dots_min + gdh)) % gtot + gtot) % gtot;
            if ((r7 & 8'h01) == 0 &&
                l_clk_min == 6840 && l_clk_max == 6840 && l_c21_min == 1368 && l_c21_max == 1368 &&
                f_lines_min == k && f_lines_max == k && f_clk_min == k * 6840 && f_clk_max == k * 6840 &&
                vsw_min == 3 && vsw_max == 3 && vs_hs_coinc == vs_rises && l_dots_min == l_dots_max && pal_chg_bad == 0 &&
                pal_min == ((k == 313) ? 1 : 0) && pal_max == pal_min && eo_chg_bad == 0 && de_runs_max == 1 &&
                vs_wh_min == glin % l_dots_min && vs_wh_max == vs_wh_min && vs_wv_min == glin / l_dots_min && vs_wv_max == vs_wv_min &&
                u_vram.n_lat_odd == 0 && u_vram.n_acc_off == 0 && u_vram.lat_max <= 13 &&
                lost_slots() == 0)
                $display("GEOM_OK 1368 x %0d", k);
            else begin $display("GEOM_FAIL"); nerr = nerr + 1; end
        end
        slots = lost_slots();
        $display("LOST_SLOTS=%0d (latencia de la VRAM hasta el ACK: %0d..%0d ciclos de CLK desde TIMING)", slots, u_vram.lat_min, u_vram.lat_max);
        if (ackdly > 0) begin
            if (slots > 0) $display("ASSERT_SELFTEST_OK: con el ACK %0d ciclos tarde la asercion salta %0d veces", ackdly, slots);
            else           $display("ASSERT_SELFTEST_FAIL: con el ACK %0d ciclos tarde la asercion no salta", ackdly);
        end
        $display("TB_DONE errores=%0d", nerr);
        $finish;
    end
    initial begin #4000000000; #4000000000; #4000000000; #4000000000; #4000000000; $display("TB_TIMEOUT"); $finish; end
endmodule
