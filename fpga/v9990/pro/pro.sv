//
// pro.sv -- V9990 Pro: las funciones de la Pro, fuera del nucleo del V9990 (docs/pro-*.md en C:\msx-v9990\docs)
//
// Copyright (c) 2026 Angel Rodriguez Prada. Licencia MIT.
//
// El nucleo (v9990/tiny9990) solo tiene los enchufes:
//  - T9990_PRO_BUS_IF (t9990_port.sv): las escrituras y lecturas de R#61-R#63 que hace la CPU, y lo que
//    la Pro le devuelve (lo que se lee en R#61-R#63, las escrituras de la cola en R#32-R#52, el arranque
//    de las ordenes, ocupada y la interrupcion de fin de orden del coprocesador);
//  - los campos PRO_* de T9990_REGISTER_IF (modport PRO): recorte, barras fijas, bancos y 256 colores,
//    que usan el blitter, la memoria y la imagen;
//  - una tercera entrada en el reparto de la memoria (T9990_URB_RAM_VC: EXT_MEM), para el coprocesador.
//
// Aqui:
//  T9990_PRO         el desbloqueo y los registros extendidos (E#n), la cola de ordenes y lo que va a la
//                    capa transparente (aparcada: CONFIG::ENABLE_PRO_CAPA)
//  T9990_PRO_LETRAS  las letras por hardware: cada letra, diez escrituras en la cola (un CMMM)
//  T9990_GIRO_IF     lo que T9990_PRO le pasa al coprocesador de la copia escalada y girada (pro_giro.sv)
//  (las ordenes rapidas, en pro_rapido.sv: T9990_RAP_IF; aqui se desvian el LMMV y el LMMM)
//

`default_nettype none

/***************************************************************
 * T9990_PRO -> coprocesador de la copia escalada y girada
 ***************************************************************/
interface T9990_GIRO_IF;
    logic           START;          // un ciclo: arrancar (con los registros de ahora)
    logic           STOP;           // un ciclo: parar (STOP del blitter, R#52 = 0)
    logic [23:0]    U0, V0;         // E#40-E#45
    logic [15:0]    DUX, DVX, DUY, DVY;     // E#46-E#53
    logic [11:0]    SNX, SNY;       // E#54-E#57
    logic           BUSY;           // en marcha
    logic           FIN;            // un ciclo: ha acabado (interrupcion de fin de orden)
    modport PRO  ( output START, STOP, U0, V0, DUX, DVX, DUY, DVY, SNX, SNY, input  BUSY, FIN );
    modport GIRO ( input  START, STOP, U0, V0, DUX, DVX, DUY, DVY, SNX, SNY, output BUSY, FIN );
endinterface

/***************************************************************
 * T9990_PRO -> ordenes rapidas
 ***************************************************************/
interface T9990_RAP_IF;
    logic           START;          // un ciclo: arrancar (con los registros de ahora)
    logic           MMM;            // con START: 0 relleno (LMMV), 1 copia (LMMM)
    logic           STOP;           // un ciclo: parar (STOP del blitter, R#52 = 0)
    logic           BUSY;           // en marcha
    logic           FIN;            // un ciclo: ha acabado (interrupcion de fin de orden)
    logic           LISTO_MMV;      // un LMMV con los registros de ahora se puede hacer deprisa
    logic           LISTO_MMM;      // un LMMM, igual
    modport PRO ( output START, MMM, STOP, input  BUSY, FIN, LISTO_MMV, LISTO_MMM );
    modport RAP ( input  START, MMM, STOP, output BUSY, FIN, LISTO_MMV, LISTO_MMM );
endinterface

/***************************************************************
 * Registros extendidos y cola de ordenes
 ***************************************************************/
module T9990_PRO #(
    parameter bit           CON_GIRO = 1    // con la copia escalada y girada (la Escritorio no la lleva: t9990.sv)
) (
    input wire              RESET_n,
    input wire              CLK,
    T9990_PRO_BUS_IF.PRO    BUS,
    T9990_REGISTER_IF.PRO   REG,
    T9990_GIRO_IF.PRO       GIRO,
    T9990_RAP_IF.PRO        RAP,            // las ordenes rapidas (pro_rapido.sv)
    output logic            HS,             // ordenes rapidas encendidas (E#13 bit 1)
    T9990_PRO_VEN_IF.PRO    VEN,            // ventanas por hardware (pro_ventanas.sv)
    output logic [39:0]     PRO_CAPA        // la capa transparente (pro_capa.sv; aparcada): [7:0] dato, [21:8] direccion,
                                            // [22] escribir, [30:23] control (E#67), [35:31] fila de arriba (E#68)
);
    /***************************************************************
     * Desbloqueo y registros extendidos (docs/pro-fase1.md)
     *  R#63: llave (50h y 52h seguidos desbloquean; otro valor bloquea);
     *        lectura 50h desbloqueada, FFh bloqueada
     *  R#62: numero de registro extendido (E#n); R#61: su dato, y R#62 avanza
     *  Bloqueada es un V9990 normal: R#61-R#63 se leen FFh y lo que se
     *  escribe se pierde. El reset del V9990 (P#7 SRS) y el del sistema la
     *  bloquean y borran los registros.
     ***************************************************************/
    logic       pro_unlocked, pro_key1;
    logic [7:0] pro_idx;
    logic [7:0] pro_e [4:57];       // E#4-E#12 recorte, E#13 cola, E#16-E#20 barras, E#21-E#23 bancos, E#24-E#29 letras (E#14, E#15: solo lectura),
                                    // E#40-E#57 copia escalada y girada (E#30-E#39 no se guardan aqui)
    // la escritura por P#3 se registra y se aplica en el ciclo siguiente (el decodificador de R#61 y E#n
    // no cabia en un ciclo junto con MODE y el numero de registro); la CPU tarda microsegundos en volver
    // E#60 (0.5): paleta de 256. b0 encendida; b7-b6, el grupo de 64 de R#14/P#1
    logic [7:0] pro_pal;
    logic       pro_wr;
    logic [5:0] pro_wreg;
    logic [7:0] pro_wdat;
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin pro_wr <= 0; pro_wreg <= 0; pro_wdat <= 0; end
        else begin
            pro_wr   <= BUS.WR;
            pro_wreg <= BUS.REGNUM;
            pro_wdat <= BUS.DIN;
        end
    end
    wire  e_wr = pro_wr && pro_unlocked && pro_wreg == 6'd61;    // escritura de E#pro_idx (pro_wdat)
    // (tiempos) pro_idx decodificado un ciclo antes: cambia como mucho una vez por acceso del Z80
    logic idx_guarda, idx_avanza, idx_58, idx_15, idx_60;
    always_ff @(posedge CLK) begin
        idx_guarda <= (pro_idx >= 8'd4 && pro_idx <= 8'd29) || (CON_GIRO && pro_idx >= 8'd40 && pro_idx <= 8'd57);
        idx_avanza <= pro_idx != 8'd31 && pro_idx != 8'd36 && pro_idx != 8'd58 && pro_idx != 8'd66;
        idx_58     <= pro_idx == 8'd58;
        idx_15     <= pro_idx == 8'd15;
        idx_60     <= pro_idx == 8'd60;
    end
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            pro_unlocked <= 0; pro_key1 <= 0; pro_idx <= 0; pro_pal <= 0;
            for(int i = 4; i <= 57; i++) pro_e[i] <= 0;
        end
        else if(BUS.SRS) begin
            pro_unlocked <= 0; pro_key1 <= 0; pro_idx <= 0; pro_pal <= 0;
            for(int i = 4; i <= 57; i++) pro_e[i] <= 0;
        end
        else if(pro_wr && pro_wreg == 6'd63) begin
            pro_key1     <= (pro_wdat == 8'h50);
            pro_unlocked <= pro_key1 && (pro_wdat == 8'h52);
        end
        else if(pro_wr && pro_unlocked && pro_wreg == 6'd62) begin
            pro_idx <= pro_wdat;
        end
        else if(e_wr) begin
            if(idx_guarda) pro_e[pro_idx[5:0]] <= pro_wdat;
            if(idx_60)     pro_pal <= pro_wdat & 8'hC1;
            // E#31 (tabla de anchos), E#36 (letra), E#58 (copia girada) y E#66 (capa) no avanzan: se escriben muchas veces seguidas
            if(idx_avanza) pro_idx <= pro_idx + 8'd1;
        end
        else if(BUS.RD61 && pro_unlocked) begin
            pro_idx <= pro_idx + 8'd1;
        end
    end

    // lo que se lee en R#61-R#63
    logic [7:0] pro_rd;
    // El valor del E#n elegido se registra: en un ciclo no cabian MODE -> numero de registro -> el selector de
    // los E#n -> CD_OUT. La CPU tarda microsegundos entre elegir el registro y leerlo.
    logic [7:0] pro_rd_q;
    always_ff @(posedge CLK) pro_rd_q <= pro_rd;
    assign BUS.R63 = pro_unlocked ? 8'h50 : 8'hFF;
    assign BUS.R62 = pro_unlocked ? pro_idx : 8'hFF;
    assign BUS.R61 = pro_unlocked ? pro_rd_q : 8'hFF;

    logic [8:0]  q_count;
    logic        q_overflow, q_busy;
    logic        l_busy, l_ovf;
    logic [7:0]  l_ancho_n;
    logic [10:0] l_pluma;
    logic [13:0] c_dir;
    logic [7:0]  c_ctl;
    logic [4:0]  c_arriba;
    always_comb begin
        case(pro_idx)
            8'd0:    pro_rd = 8'h50;        // ID "P"
            8'd1:    pro_rd = 8'h03;        // version (2: con las ordenes rapidas, E#59; 3: con la paleta de 256, E#60)
            8'd2:    pro_rd = {CONFIG::ENABLE_PRO_CAPA != 0, CON_GIRO, 6'h3F};
                                            // funciones: bit 0 recorte, bit 1 cola, bit 2 bancos, bit 3 barras, bit 4 letras, bit 5 B6 a 256 colores,
                                            // bit 6 copia escalada y girada, bit 7 la capa transparente (si la lleva esta version)
            8'd3:    pro_rd = 8'h04;        // VRAM: 4 bancos de 512 KB (2 MB)
            8'd4, 8'd5, 8'd6, 8'd7, 8'd8, 8'd9, 8'd10, 8'd11, 8'd12, 8'd13,
            8'd16, 8'd17, 8'd18, 8'd19, 8'd20, 8'd21, 8'd22, 8'd23, 8'd24, 8'd25, 8'd26, 8'd27, 8'd28, 8'd29:
                     pro_rd = pro_e[pro_idx[5:0]];
            8'd40, 8'd41, 8'd42, 8'd43, 8'd44, 8'd45, 8'd46, 8'd47, 8'd48, 8'd49, 8'd50, 8'd51, 8'd52, 8'd53,
            8'd54, 8'd55, 8'd56, 8'd57:
                     pro_rd = pro_e[pro_idx[5:0]];
            8'd14:   pro_rd = (q_count == 9'd0) ? 8'd255 : 8'(9'd256 - q_count);   // sitios libres en la cola (255 = 255 o mas)
            8'd15:   pro_rd = { q_overflow | l_ovf, 6'b0, q_busy | l_busy };      // bit 7 se perdio algo, bit 0 ocupada
            8'd30:   pro_rd = l_ancho_n;
            8'd32:   pro_rd = l_pluma[7:0];
            8'd33:   pro_rd = {5'b0, l_pluma[10:8]};
            8'd64:   pro_rd = c_dir[7:0];
            8'd65:   pro_rd = {2'b00, c_dir[13:8]};
            8'd67:   pro_rd = c_ctl;
            8'd68:   pro_rd = {3'b000, c_arriba};
            8'd59:   pro_rd = 8'h07;        // mas funciones: bit 0 ordenes rapidas (E#13 bit 1), bit 1 ventanas (E#13 bit 2), bit 2 paleta de 256 (E#60)
            8'd60:   pro_rd = pro_pal;
            default: pro_rd = 8'hFF;
        endcase
    end

    // los enchufes del nucleo
    assign REG.PRO_CLIP = pro_unlocked && pro_e[12][0];
    assign REG.PRO_CX0  = {pro_e[5][2:0], pro_e[4]};
    assign REG.PRO_CY0  = {pro_e[7][3:0], pro_e[6]};
    assign REG.PRO_CX1  = {pro_e[9][2:0], pro_e[8]};
    assign REG.PRO_CY1  = {pro_e[11][3:0], pro_e[10]};
    assign REG.PRO_BARS = pro_unlocked && pro_e[20][0];
    assign REG.PRO_TOP  = {pro_e[17][1:0], pro_e[16]};
    assign REG.PRO_BOT  = {pro_e[19][1:0], pro_e[18]};
    assign REG.PRO_BCPU = pro_unlocked ? pro_e[21][1:0] : 2'b00;
    assign REG.PRO_BSRC = pro_unlocked ? pro_e[22][1:0] : 2'b00;
    assign REG.PRO_BDST = pro_unlocked ? pro_e[23][1:0] : 2'b00;
    assign REG.PRO_B8   = pro_unlocked && REG.HSCN && (REG.CLRM == T9990_REG::CLRM_8BPP);
    assign REG.PRO_P256 = pro_unlocked && pro_pal[0];
    assign REG.PRO_PGRP = pro_unlocked ? pro_pal[7:6] : 2'b00;

    // al coprocesador (fase 4, docs/pro-fase4.md)
    assign GIRO.U0  = {pro_e[42], pro_e[41], pro_e[40]};
    assign GIRO.V0  = {pro_e[45], pro_e[44], pro_e[43]};
    assign GIRO.DUX = {pro_e[47], pro_e[46]};
    assign GIRO.DVX = {pro_e[49], pro_e[48]};
    assign GIRO.DUY = {pro_e[51], pro_e[50]};
    assign GIRO.DVY = {pro_e[53], pro_e[52]};
    assign GIRO.SNX = {pro_e[55][3:0], pro_e[54]};
    assign GIRO.SNY = {pro_e[57][3:0], pro_e[56]};

    /***************************************************************
     * Cola de ordenes (E#13 bit 0). Mientras el blitter o el coprocesador
     * trabajan o la cola tiene algo, lo que la CPU escribe en R#32-R#52
     * (los parametros y la orden) entra en la cola en vez de en el
     * registro. Libres los dos, la cola los aplica de uno en uno; al
     * aplicar R#52, arranca esa orden y espera a que CE suba y vuelva a
     * bajar. Un STOP (R#52 con la orden 0) no se encola: vacia la cola y
     * para el blitter y el coprocesador. P#5 da CE = 1 mientras quede
     * algo. 256 sitios (cada uno, un registro); llena, lo que llega se
     * pierde y se marca en E#15 bit 7 (se borra escribiendo E#15). Las
     * ordenes que piden datos a la CPU por P#2 (LMMC, CMMC, LMCM, POINT,
     * SRCH) no deben encolarse: el programa espera a que este vacia.
     * La entrada 21 (no es un registro) arranca la copia girada (E#58).
     ***************************************************************/
    wire  ce_any = BUS.CE || GIRO.BUSY || RAP.BUSY;  // el blitter, la copia girada o las ordenes rapidas trabajan
    assign HS = pro_unlocked && pro_e[13][1];
    wire  q_on = pro_unlocked && pro_e[13][0];
    logic [12:0] q_mem [0:255];
    logic [12:0] q_dout;
    logic [7:0]  q_wr, q_rd;
    logic        q_wait_ce, q_leyendo;
    logic [7:0]  q_wait_cnt;
    logic        drain_rot;
    // ordenes rapidas (pro_rapido.sv): un LMMV o un LMMM que se puede hacer deprisa no va al blitter.
    //  - sin la cola (o con ella vacia): la escritura de R#52 se desvia (DIVERT: ni se guarda ni arranca el
    //    blitter) y arranca el coprocesador. hs_arma va registrado (lo que no se puede tener ocupado).
    //  - con la cola: R#52 se escribe (DRAIN_WE) sin arrancar; unos ciclos despues (los registros recien
    //    aplicados ya se ven en LISTO_*) arranca el coprocesador o, si no se puede, el blitter (DRAIN_START).
    logic        hs_arma, h_pend, h_mmm;
    logic [2:0]  h_cnt;
    logic        h_go_q, h_mmm_q;
    // (BUS.WR, BUS.WR_COLA, BUS.STOP, BUS.REGNUM y BUS.DIN ya vienen decodificados y registrados del puerto:
    // w3 en t9990_port.sv)
    wire  q_stop = BUS.STOP;
    // (tiempos) "la cola recoge las escrituras" va registrado: el camino escritura del Z80 -> DIVERT ->
    // la habilitacion de todos los registros del puerto no cabia a 108 MHz. Con un ciclo de retraso solo
    // puede pasar que una escritura que llega justo al acabar todo entre en la cola, que la aplica en
    // seguida (la CPU tarda cientos de ciclos entre dos escrituras)
    logic q_captura;
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) q_captura <= 0;
        else         q_captura <= q_on && (ce_any || q_count != 0 || q_wait_ce || q_leyendo);
    end
    wire  q_divert = q_captura && BUS.WR_COLA;
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) hs_arma <= 0;
        else         hs_arma <= !ce_any && q_count == 9'd0 && !q_wait_ce && !q_leyendo && !h_pend && !h_go_q;
    end
    wire  h_dir = hs_arma && BUS.WR_COLA && BUS.REGNUM == 6'd52 &&
                  ((BUS.DIN == 8'h20 && RAP.LISTO_MMV) || (BUS.DIN == 8'h40 && RAP.LISTO_MMM));
    assign BUS.DIVERT = q_divert || h_dir;
    wire  q_push_cpu = q_divert && q_count != 9'd256;
    logic l_push;                   // el motor de letras mete una escritura (combinacional; nunca a la vez que la CPU)
    logic [4:0] l_idx;
    logic [7:0] l_data;
    // E#58 arranca la copia girada; con la cola ocupada entra en ella como la entrada 21. Llega un ciclo
    // despues de la escritura (pro_wr): nunca a la vez que q_push_cpu, y las letras esperan (l_libre)
    wire  r_go      = CON_GIRO && e_wr && idx_58;
    wire  r_ocup    = q_on && (ce_any || q_count != 0 || q_wait_ce || q_leyendo);
    wire  r_push    = r_go && r_ocup && q_count != 9'd256;
    wire  r_directo = r_go && !r_ocup && !RAP.BUSY;    // (con una orden rapida en marcha, se pierde: el programa espera CE)
    wire  q_push = q_push_cpu || l_push || r_push;
    wire  q_pop  = q_leyendo;
    logic h_cola;                   // la cola arranca una orden rapida (un ciclo)
    assign q_busy = q_on && (q_count != 0 || q_wait_ce || q_leyendo || h_pend);
    wire  q_clr_ovf = e_wr && idx_15;
    always_ff @(posedge CLK) begin
        if(q_push) q_mem[q_wr] <= q_push_cpu ? {BUS.REGNUM[4:0], BUS.DIN}    // R#32-R#52: el numero menos 32 son los 5 bits bajos
                                : r_push     ? {5'd21, 8'h00}               // copia girada
                                             : {l_idx, l_data};
        q_dout <= q_mem[q_rd];
    end
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            q_wr <= 0; q_rd <= 0; q_count <= 0; q_overflow <= 0; q_wait_ce <= 0; q_wait_cnt <= 0; q_leyendo <= 0;
            BUS.DRAIN_WE <= 0; BUS.DRAIN_START <= 0; BUS.DRAIN_IDX <= 0; BUS.DRAIN_DATA <= 0; drain_rot <= 0;
            h_pend <= 0; h_cnt <= 0; h_mmm <= 0; h_cola <= 0;
        end
        else if(BUS.SRS || !q_on || q_stop) begin
            q_wr <= 0; q_rd <= 0; q_count <= 0; q_wait_ce <= 0; q_wait_cnt <= 0; q_leyendo <= 0;
            BUS.DRAIN_WE <= 0; BUS.DRAIN_START <= 0; drain_rot <= 0;
            h_pend <= 0; h_cola <= 0;
            if(BUS.SRS || !q_on) q_overflow <= 0;
        end
        else begin
            BUS.DRAIN_WE <= 0; BUS.DRAIN_START <= 0; drain_rot <= 0; h_cola <= 0;
            if(q_push) q_wr <= q_wr + 8'd1;
            if((q_divert || (r_go && r_ocup)) && q_count == 9'd256) q_overflow <= 1;
            else if(q_clr_ovf) q_overflow <= 0;
            q_count <= q_count + (q_push ? 9'd1 : 9'd0) - (q_pop ? 9'd1 : 9'd0);
            // CE de la orden arrancada: se espera a que suba (o 255 ciclos, si la orden no lo sube)
            if(q_wait_ce) begin
                q_wait_cnt <= q_wait_cnt + 8'd1;
                if(ce_any || q_wait_cnt == 8'd255) q_wait_ce <= 0;
            end
            // aplicar: un ciclo para leer q_mem[q_rd] (q_dout) y otro para escribirlo
            if(q_leyendo) begin
                q_leyendo         <= 0;
                q_rd              <= q_rd + 8'd1;
                BUS.DRAIN_WE      <= (q_dout[12:8] != 5'd21);
                BUS.DRAIN_IDX     <= q_dout[12:8];
                BUS.DRAIN_DATA    <= q_dout[7:0];
                drain_rot         <= (q_dout[12:8] == 5'd21);
                if(q_dout[12:8] == 5'd20 && HS && (q_dout[7:0] == 8'h20 || q_dout[7:0] == 8'h40)) begin
                    h_pend <= 1; h_cnt <= 0; h_mmm <= q_dout[6];       // rapida? se mira en unos ciclos
                end
                else begin
                    BUS.DRAIN_START <= (q_dout[12:8] == 5'd20);
                    if(q_dout[12:8] == 5'd20 || q_dout[12:8] == 5'd21) begin q_wait_ce <= 1; q_wait_cnt <= 0; end
                end
            end
            else if(h_pend) begin
                h_cnt <= h_cnt + 3'd1;
                if(h_cnt == 3'd5) begin
                    h_pend <= 0;
                    if(h_mmm ? RAP.LISTO_MMM : RAP.LISTO_MMV) h_cola <= 1;   // el coprocesador
                    else BUS.DRAIN_START <= 1;                             // el blitter, como siempre
                    q_wait_ce <= 1; q_wait_cnt <= 0;
                end
            end
            else if(!ce_any && !q_wait_ce && !BUS.DRAIN_START && !drain_rot && q_count != 0) begin
                q_leyendo <= 1;
            end
        end
    end

    // el coprocesador: arranque (directo o desde la cola) y STOP
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin GIRO.START <= 0; GIRO.STOP <= 0; RAP.START <= 0; RAP.MMM <= 0; RAP.STOP <= 0; h_go_q <= 0; end
        else begin
            GIRO.START <= r_directo || drain_rot;
            GIRO.STOP  <= q_stop || BUS.SRS;
            // las ordenes rapidas: directa (h_dir) o desde la cola (h_cola)
            h_go_q     <= h_dir;
            RAP.START  <= h_dir || h_cola;
            RAP.MMM    <= h_dir ? BUS.DIN[6] : h_mmm;
            RAP.STOP   <= q_stop || BUS.SRS;
        end
    end
    assign BUS.BUSY    = q_busy | GIRO.BUSY | RAP.BUSY;     // P#5 CE
    assign BUS.CE_EXT  = GIRO.BUSY | RAP.BUSY;              // P#6 CE
    assign BUS.CE_INTR = GIRO.FIN | RAP.FIN;                // interrupcion de fin de orden

    /***************************************************************
     * Ventanas por hardware (docs/pro-ventanas.md): en B5/B6 con E#13 bit 2
     ***************************************************************/
    T9990_PRO_VENTANAS u_ventanas (
        .RESET_n, .CLK,
        .SRS        (BUS.SRS),
        .ON         (pro_unlocked && pro_e[13][2] && REG.HSCN),
        .E_WR       (e_wr),
        .E_IDX      (pro_idx),
        .E_DAT      (pro_wdat),
        .CLRM       (REG.CLRM),
        .VEN
    );

    /***************************************************************
     * Letras por hardware (docs/pro-fase2.md)
     ***************************************************************/
    T9990_PRO_LETRAS u_letras (
        .RESET_n, .CLK,
        .SRS        (BUS.SRS),
        .Q_ON       (q_on),
        .Q_STOP     (q_stop),
        .Q_LIBRE    (!q_push_cpu && !r_push && (q_count != 9'd256)),
        .Q_CLR_OVF  (q_clr_ovf),
        .E_WR       (e_wr),
        .E_IDX      (pro_idx),
        .E_DAT      (pro_wdat),
        .BASE       ({pro_e[26][2:0], pro_e[25], pro_e[24]}),
        .ALTO       (pro_e[27]),
        .PASO       (pro_e[28][2:0]),
        .ESPACIO    (pro_e[29]),
        .PUSH       (l_push),
        .PUSH_IDX   (l_idx),
        .PUSH_DATA  (l_data),
        .BUSY       (l_busy),
        .OVF        (l_ovf),
        .ANCHO_N    (l_ancho_n),
        .PLUMA      (l_pluma)
    );

    /***************************************************************
     * La capa transparente (fase 5, docs/pro-fase5.md; aparcada: solo
     * con CONFIG::ENABLE_PRO_CAPA). Se dibuja en la salida HDMI
     * (pro_capa.sv) con su propia memoria; aqui solo se pasan las
     * escrituras: E#64-E#65 la direccion (14 bits), E#66 un byte en esa
     * direccion (y la direccion avanza; E#66 no), E#67 el control (bit 0
     * encendida), E#68 la fila del texto que sale arriba. Bloqueada, la
     * capa se apaga.
     ***************************************************************/
    generate if(CONFIG::ENABLE_PRO_CAPA != 0) begin : g_capa
        logic [13:0] c_wa;
        logic [7:0]  c_dat;
        logic        c_we;
        always_ff @(posedge CLK or negedge RESET_n) begin
            if(!RESET_n) begin
                c_dir <= 0; c_wa <= 0; c_ctl <= 0; c_dat <= 0; c_arriba <= 0; c_we <= 0;
            end
            else if(BUS.SRS) begin
                c_dir <= 0; c_ctl <= 0; c_arriba <= 0; c_we <= 0;
            end
            else begin
                c_we <= 0;
                if(e_wr && pro_idx == 8'd64) c_dir[7:0]  <= pro_wdat;
                if(e_wr && pro_idx == 8'd65) c_dir[13:8] <= pro_wdat[5:0];
                if(e_wr && pro_idx == 8'd66) begin c_we <= 1; c_wa <= c_dir; c_dat <= pro_wdat; c_dir <= c_dir + 14'd1; end
                if(e_wr && pro_idx == 8'd67) c_ctl <= pro_wdat;
                if(e_wr && pro_idx == 8'd68) c_arriba <= pro_wdat[4:0];
            end
        end
        assign PRO_CAPA = {4'b0000, c_arriba, (pro_unlocked ? c_ctl : 8'h00), c_we, c_wa, c_dat};
    end
    else begin : g_sin_capa
        assign c_dir = 14'h3FFF;
        assign c_ctl = 8'hFF;
        assign c_arriba = 5'h1F;
        assign PRO_CAPA = 40'd0;
    end
    endgenerate
endmodule

/***************************************************************
 * Letras por hardware (docs/pro-fase2.md). Escribir un codigo en
 * E#36 encola un CMMM que pinta esa letra en (pluma, DY): SA = BASE +
 * codigo << PASO, NX = su ancho (tabla de E#30/E#31), NY = ALTO, y
 * avanza la pluma ancho + ESPACIO. Diez escrituras en la cola (R#32,
 * R#34, R#35, R#36, R#37, R#40, R#41, R#42, R#43, R#52), una por ciclo
 * libre: la CPU tiene prioridad (PUSH nunca coincide con una escritura
 * de la CPU en la cola: Q_LIBRE). Con la cola apagada no hace nada.
 ***************************************************************/
module T9990_PRO_LETRAS (
    input  wire             RESET_n,
    input  wire             CLK,
    input  wire             SRS,            // reset del V9990
    input  wire             Q_ON,           // la cola, encendida
    input  wire             Q_STOP,         // STOP: la cola se vacia en este ciclo
    input  wire             Q_LIBRE,        // en este ciclo se puede meter una escritura en la cola
    input  wire             Q_CLR_OVF,      // escritura de E#15 (borra la marca de perdida)
    input  wire             E_WR,           // escritura de E#E_IDX = E_DAT
    input  wire [7:0]       E_IDX,
    input  wire [7:0]       E_DAT,
    input  wire [18:0]      BASE,           // E#24-E#26
    input  wire [7:0]       ALTO,           // E#27
    input  wire [2:0]       PASO,           // E#28
    input  wire [7:0]       ESPACIO,        // E#29
    output logic            PUSH,           // meter {PUSH_IDX, PUSH_DATA} en la cola (combinacional)
    output logic [4:0]      PUSH_IDX,
    output logic [7:0]      PUSH_DATA,
    output logic            BUSY,
    output logic            OVF,            // llego una letra con la anterior sin encolar
    output logic [7:0]      ANCHO_N,        // E#30
    output logic [10:0]     PLUMA           // E#32-E#33
);
    logic [5:0]  l_anchos [0:255];
    logic [7:0]  l_code;
    logic [5:0]  l_w;
    logic [18:0] l_sa;
    logic [3:0]  l_paso;
    wire  l_go   = E_WR && E_IDX == 8'd36;
    always_ff @(posedge CLK) begin
        if(E_WR && E_IDX == 8'd31) l_anchos[ANCHO_N] <= E_DAT[5:0];
        l_w <= l_anchos[l_code];
    end
    // (tiempos): el STOP registrado para las letras; en el ciclo del STOP no encolan (la cola se vacia
    // en ese ciclo y lo que metieran se quedaria a medias)
    logic q_stop_d;
    always_ff @(posedge CLK) q_stop_d <= Q_STOP;
    // (tiempos) sin Q_STOP: una escritura metida en el ciclo del STOP se pierde con la cola, que se vacia en
    // ese flanco, y en el siguiente q_stop_d para la letra
    assign PUSH = BUSY && l_paso != 4'd0 && l_w != 6'd0 && Q_LIBRE && !q_stop_d;
    always_comb begin
        case(l_paso)
            4'd1:    begin PUSH_IDX = 5'd0;  PUSH_DATA = l_sa[7:0];             end   // R#32 SA
            4'd2:    begin PUSH_IDX = 5'd2;  PUSH_DATA = l_sa[15:8];            end   // R#34
            4'd3:    begin PUSH_IDX = 5'd3;  PUSH_DATA = {5'b0, l_sa[18:16]};   end   // R#35
            4'd4:    begin PUSH_IDX = 5'd4;  PUSH_DATA = PLUMA[7:0];            end   // R#36 DX
            4'd5:    begin PUSH_IDX = 5'd5;  PUSH_DATA = {5'b0, PLUMA[10:8]};   end   // R#37
            4'd6:    begin PUSH_IDX = 5'd8;  PUSH_DATA = {2'b0, l_w};           end   // R#40 NX
            4'd7:    begin PUSH_IDX = 5'd9;  PUSH_DATA = 8'h00;                 end   // R#41
            4'd8:    begin PUSH_IDX = 5'd10; PUSH_DATA = ALTO;                  end   // R#42 NY
            4'd9:    begin PUSH_IDX = 5'd11; PUSH_DATA = 8'h00;                 end   // R#43
            default: begin PUSH_IDX = 5'd20; PUSH_DATA = 8'h70;                 end   // R#52 CMMM
        endcase
    end
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            ANCHO_N <= 0; PLUMA <= 0; l_code <= 0; l_sa <= 0; l_paso <= 0; BUSY <= 0; OVF <= 0;
        end
        else if(SRS || !Q_ON || q_stop_d) begin         // registrado (tiempos): el STOP llega un ciclo despues
            BUSY <= 0; l_paso <= 0;
            if(SRS || !Q_ON) OVF <= 0;
            if(SRS) begin ANCHO_N <= 0; PLUMA <= 0; end
            else begin
                // 24-11 (en la placa): la tabla de anchos y la pluma se guardan tambien con la cola apagada
                // (PROTEST escribia los anchos antes de encenderla y todas las letras quedaban con ancho 0)
                if(E_WR && E_IDX == 8'd30) ANCHO_N <= E_DAT;
                else if(E_WR && E_IDX == 8'd31) ANCHO_N <= ANCHO_N + 8'd1;
                if(E_WR && E_IDX == 8'd32) PLUMA[7:0]  <= E_DAT;
                if(E_WR && E_IDX == 8'd33) PLUMA[10:8] <= E_DAT[2:0];
            end
        end
        else begin
            if(E_WR && E_IDX == 8'd30) ANCHO_N <= E_DAT;
            else if(E_WR && E_IDX == 8'd31) ANCHO_N <= ANCHO_N + 8'd1;
            if(Q_CLR_OVF) OVF <= 0;
            else if(l_go && BUSY) OVF <= 1;             // llega una letra con la anterior sin encolar
            if(!BUSY) begin
                if(E_WR && E_IDX == 8'd32) PLUMA[7:0]  <= E_DAT;
                if(E_WR && E_IDX == 8'd33) PLUMA[10:8] <= E_DAT[2:0];
                if(l_go) begin
                    BUSY <= 1; l_paso <= 0; l_code <= E_DAT;
                    l_sa <= BASE + (19'(E_DAT) << PASO);
                end
            end
            else if(l_paso == 4'd0) begin
                l_paso <= 4'd1;                             // un ciclo para leer el ancho (l_w)
            end
            else if(l_w == 6'd0) begin
                PLUMA <= PLUMA + {3'b000, ESPACIO};         // ancho 0: solo el espacio, sin pintar
                BUSY  <= 0;
            end
            else if(PUSH) begin
                l_paso <= l_paso + 4'd1;
                if(l_paso == 4'd10) begin
                    PLUMA <= PLUMA + {5'b0, l_w} + {3'b000, ESPACIO};
                    BUSY  <= 0;
                end
            end
        end
    end
endmodule

`default_nettype wire
