//
// cartridge_mapper.sv -- V9990B6: mapper de memoria (RAM mapeada MSX2) en la SDRAM
//
// Sustituye a la MegaRAM en la subranura 3 del cartucho (ExpBus[BUS_RAM]). Es la RAM
// mapeada estandar de MSX2: cuatro paginas de 16 KB (0000h-FFFFh) y un registro de
// segmento por pagina en los puertos de E/S
//     FCh pagina 0, FDh pagina 1, FEh pagina 2, FFh pagina 3
// Al /RESET: FCh = 3, FDh = 2, FEh = 1, FFh = 0 (los valores de la BIOS).
//
// Tamano: 2^SEG_BITS segmentos de 16 KB (SEG_BITS = 8: 256 segmentos, 4 MB) desde
// RAM_ADDR en la SDRAM. Los bits altos del registro que sobran no cuentan (el
// segmento se repite), como en un mapper real.
//
// Las lecturas de FCh-FFh (IN) devuelven el segmento de esa pagina, con BUSDIR, como el
// mapper del WonderTANG original (su top.v pone busdir_n con las lecturas de E/S del
// mmapper). V9990B6 0.3c: la 0.3b no contestaba (para no chocar con el mapper interno del
// MSX), y en un NMS 8245 COMMAND 2.44 daba dos veces "*** Not enough memory" al arrancar,
// que con el original no sale: lee los puertos para saber los segmentos, y recibia los del
// mapper interno de 128 KB. Con BUSDIR el MSX toma el dato del cartucho.
//
// Lo que NO hace, a proposito:
//  - FFFFh no es suya: es el registro de la ranura expandida (EXPANSION_SLOT). Ni se
//    lee ni se escribe en la SDRAM.
//
// El acceso a la SDRAM es el de MEGAROM_CONTROLLER (USE_FF = 1) con su /WAIT de
// lectura (ENABLE_MEM_WAIT): lecturas con /WAIT hasta el ACK del UMA, escrituras sin
// /WAIT, refrescos fuera. Mismo contrato con el pre-WAIT del bus y con el UMA que la
// MegaRAM (docs/notas/megaram.md), y la misma limitacion: probado en simulacion a
// 3,58 MHz; a 5,37 MHz o mas el /WAIT de memoria no llega a tiempo.
//
// V9990B6. BSD 3-Clause, como el resto del proyecto.
//
`default_nettype none

module CARTRIDGE_MAPPER #(
    parameter [23:0]    RAM_ADDR = 24'h00_0000,
    parameter int       SEG_BITS = 8,               // 8 = 4 MB; 5 = 512 KB
    parameter           ENABLE_MEM_WAIT = CONFIG::ENABLE_MEM_WAIT   // 0 = lecturas sin /WAIT
) (
    input   wire            RESET_n,
    input   wire            CLK,
    BUS_IF.CARTRIDGE        Bus,
    RAM_IF.HOST             Ram
);

    /***************************************************************
     * registros de segmento (OUT FCh-FFh)
     ***************************************************************/
    wire io_wr_n = Bus.IORQ_n || Bus.WR_n || !Bus.M1_n || (Bus.ADDR[7:2] != 6'b1111_11);
    logic prev_io_wr_n;
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n)          prev_io_wr_n <= 1;
        else if(!Bus.RESET_n) prev_io_wr_n <= 1;
        else                  prev_io_wr_n <= io_wr_n;
    end
    wire det_io_wr = prev_io_wr_n && !io_wr_n;

    logic [SEG_BITS-1:0] seg [0:3];
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n || !Bus.RESET_n) begin
            seg[0] <= SEG_BITS'(3);
            seg[1] <= SEG_BITS'(2);
            seg[2] <= SEG_BITS'(1);
            seg[3] <= SEG_BITS'(0);
        end
        else if(det_io_wr) begin
            seg[Bus.ADDR[1:0]] <= Bus.DIN[SEG_BITS-1:0];
        end
    end

    /***************************************************************
     * lectura de FCh-FFh (IN): una vez por pulso de /RD, con el rearme
     * de 3 muestras de cartridge_v9990.sv (un rebote de /RD o de IORQ
     * del bus multiplexado no suelta el dato a mitad de la lectura)
     ***************************************************************/
    wire io_rd    = !Bus.IORQ_n && !Bus.RD_n && Bus.M1_n && (Bus.ADDR[7:2] == 6'b1111_11);
    wire rw_idle  = Bus.RD_n && Bus.WR_n;
    logic       io_served;
    logic [1:0] io_idle;
    logic [1:0] io_page;
    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            io_served <= 0; io_idle <= 0; io_page <= 0;
        end
        else if(!Bus.RESET_n) begin
            io_served <= 0; io_idle <= 0;
        end
        else begin
            if(io_rd && !io_served) begin
                io_served <= 1;
                io_page   <= Bus.ADDR[1:0];
            end
            if(!rw_idle)              io_idle <= 0;
            else if(io_idle != 2'd3)  io_idle <= io_idle + 2'd1;
            if(rw_idle && io_idle >= 2'd2) io_served <= 0;
        end
    end

    /***************************************************************
     * lectura y escritura de memoria (sin FFFFh ni refrescos)
     ***************************************************************/
    wire not_ffff = (Bus.ADDR != 16'hFFFF);
    wire rd_mem_n = Bus.SLTSL_n || Bus.MERQ_n || Bus.RD_n || !Bus.RFSH_n || !not_ffff;
    wire wr_mem_n = Bus.SLTSL_n || Bus.MERQ_n || Bus.WR_n || !not_ffff;

    wire [SEG_BITS-1:0] cur_seg = seg[Bus.ADDR[15:14]];
    wire [23:0] addr = RAM_ADDR + 24'({ cur_seg, Bus.ADDR[13:0] });

    /***************************************************************
     * /WAIT en las lecturas (la maquina de MEGAROM_CONTROLLER)
     ***************************************************************/
    typedef enum logic [1:0] {
        MW_IDLE,
        MW_ACK_LOW,
        MW_ACK_HIGH,
        MW_READY
    } mem_wait_state_t;
    mem_wait_state_t mw_state;
    logic prev_rd_mem_n;

    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            prev_rd_mem_n <= 1;
            mw_state <= MW_IDLE;
        end
        else if(!Bus.RESET_n) begin
            prev_rd_mem_n <= 1;
            mw_state <= MW_IDLE;
        end
        else begin
            prev_rd_mem_n <= rd_mem_n;
            if(rd_mem_n) mw_state <= MW_IDLE;
            else case (mw_state)
                MW_IDLE:        if(prev_rd_mem_n) mw_state <= MW_ACK_LOW;
                MW_ACK_LOW:     if(!Ram.ACK_n)    mw_state <= MW_ACK_HIGH;
                MW_ACK_HIGH:    if(Ram.ACK_n)     mw_state <= MW_READY;
                default:        ;
            endcase
        end
    end

    wire mem_wait_req = ENABLE_MEM_WAIT && !rd_mem_n && (
                            (mw_state == MW_IDLE && prev_rd_mem_n) ||
                            (mw_state == MW_ACK_LOW) ||
                            (mw_state == MW_ACK_HIGH && !Ram.ACK_n) );

    always_ff @(posedge CLK or negedge RESET_n) begin
        if(!RESET_n) begin
            Bus.WAIT_n <= 1;
            Ram.ADDR <= 0;
            Ram.WE_n <= 1;
            Ram.DIN <= 0;
            Ram.DIN_SIZE <= RAM::DIN_SIZE_8;
            Ram.OE_n <= 1;
            Bus.BUSDIR_n <= 1;
            Bus.DOUT <= 0;
            Ram.RFSH_n <= 1;
        end
        else if(!Bus.RESET_n) begin
            Bus.WAIT_n <= 1;
            Ram.ADDR <= 0;
            Ram.WE_n <= 1;
            Ram.DIN <= 0;
            Ram.DIN_SIZE <= RAM::DIN_SIZE_8;
            Ram.OE_n <= 1;
            Bus.BUSDIR_n <= 1;
            Bus.DOUT <= 0;
            Ram.RFSH_n <= Bus.RFSH_n;
        end
        else begin
            Bus.WAIT_n <= !mem_wait_req;
            Ram.ADDR <= (rd_mem_n && wr_mem_n) ? 24'd0 : addr[$bits(Ram.ADDR)-1:0];
            Ram.WE_n <= wr_mem_n;
            Ram.DIN <= wr_mem_n ? 32'd0 : { 24'd0, Bus.DIN };
            Ram.DIN_SIZE <= RAM::DIN_SIZE_8;
            Ram.OE_n <= rd_mem_n;
            Bus.BUSDIR_n <= rd_mem_n && !io_served;
            Bus.DOUT <= io_served ? 8'(seg[io_page]) : rd_mem_n ? 8'h00 : Ram.DOUT[7:0];
            Ram.RFSH_n <= Bus.RFSH_n;
        end
    end

    assign Bus.INT_n = 1;

`ifndef SYNTHESIS
    // synthesis translate_off
    initial begin
        if(CONFIG::RAM_IF_EXPANSION_USES_FF)
            $error("CARTRIDGE_MAPPER: el /WAIT de memoria pide RAM_IF_EXPANSION_USES_FF = 0");
    end
    // synthesis translate_on
`endif

endmodule

`default_nettype wire
