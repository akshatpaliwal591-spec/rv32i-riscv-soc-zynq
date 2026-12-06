`timescale 1ns / 1ps

// =============================================================
// top_soc.v  –  CPU + AXI-Lite bus + peripherals
// =============================================================
// Phase 6 (FPGA readiness):
//   * UART_CLKS_PER_BIT parameter (was hard-coded to 10)
//   * IMEM_INIT_FILE parameter + IMEM load port (from the PS)
//   * Mailbox slave at 0x0003_0000 (tohost / tohost_valid)
//   * Default DECERR slave inside the interconnect
//   * dbg_pc output
// Default parameters are the FPGA values; the simulation
// testbench overrides them.
// =============================================================

module top_soc #(
    parameter UART_CLKS_PER_BIT = 868,   // 100 MHz / 115200 baud
    parameter IMEM_INIT_FILE    = ""     // "" on FPGA: program loaded over AXI
)(
    input clk,
    input reset,
    
    // Physical IOs for the SoC
    output uart_tx_pin,
    output [7:0] gpio_out,
    input  [7:0] gpio_in,
    
    // Phase 5: External interrupt request line (tied to 0 in testbench)
    input         ext_irq,

    // Phase 6: program loading + debug / completion
    input         imem_we,
    input  [9:0]  imem_waddr,       // word address into IMEM
    input  [31:0] imem_wdata,
    output [31:0] dbg_pc,
    output [31:0] tohost,
    output        tohost_valid
);

    // -------------------------------------------------------------------------
    // 1. CPU Core (Master)
    // -------------------------------------------------------------------------
    wire [31:0] mem_addr;
    wire [31:0] mem_wr_data;
    wire        mem_sw;
    wire        mem_lb;
    wire [3:0]  mem_wstrb;         // byte-enable width for AXI wstrb
    wire [31:0] mem_rd_data;
    wire        mem_stall;

    top_riscv #(
        .IMEM_INIT_FILE(IMEM_INIT_FILE)
    ) cpu (
        .clk(clk),
        .reset(reset),
        .mem_addr(mem_addr),
        .mem_wr_data(mem_wr_data),
        .mem_sw(mem_sw),
        .mem_lb(mem_lb),
        .mem_wstrb(mem_wstrb),
        .mem_rd_data(mem_rd_data),
        .mem_stall(mem_stall),
        .ext_irq(ext_irq),        // Phase 5: external interrupt
        .imem_we(imem_we),
        .imem_waddr(imem_waddr),
        .imem_wdata(imem_wdata),
        .dbg_pc(dbg_pc)
    );

    // -------------------------------------------------------------------------
    // 2. AXI-Lite Master Interface
    // -------------------------------------------------------------------------
    wire [31:0] s_awaddr; wire s_awvalid; wire s_awready;
    wire [31:0] s_wdata; wire [3:0] s_wstrb; wire s_wvalid; wire s_wready;
    wire [1:0] s_bresp; wire s_bvalid; wire s_bready;
    wire [31:0] s_araddr; wire s_arvalid; wire s_arready;
    wire [31:0] s_rdata; wire [1:0] s_rresp; wire s_rvalid; wire s_rready;

    axi_lite_master axi_master (
        .clk(clk),
        .rst(reset),
        
        // CPU Interface
        .mem_addr(mem_addr),
        .mem_wr_data(mem_wr_data),
        .mem_sw(mem_sw),
        .mem_lb(mem_lb),
        .mem_wstrb(mem_wstrb),
        .mem_rd_data(mem_rd_data),
        .mem_stall(mem_stall),
        
        // AXI Interface
        .awaddr(s_awaddr), .awvalid(s_awvalid), .awready(s_awready),
        .wdata(s_wdata), .wstrb(s_wstrb), .wvalid(s_wvalid), .wready(s_wready),
        .bresp(s_bresp), .bvalid(s_bvalid), .bready(s_bready),
        .araddr(s_araddr), .arvalid(s_arvalid), .arready(s_arready),
        .rdata(s_rdata), .rresp(s_rresp), .rvalid(s_rvalid), .rready(s_rready)
    );

    // -------------------------------------------------------------------------
    // 3. AXI-Lite Interconnect
    // -------------------------------------------------------------------------
    wire [31:0] m0_awaddr; wire m0_awvalid; wire m0_awready;
    wire [31:0] m0_wdata; wire [3:0] m0_wstrb; wire m0_wvalid; wire m0_wready;
    wire [1:0] m0_bresp; wire m0_bvalid; wire m0_bready;
    wire [31:0] m0_araddr; wire m0_arvalid; wire m0_arready;
    wire [31:0] m0_rdata; wire [1:0] m0_rresp; wire m0_rvalid; wire m0_rready;

    wire [31:0] m1_awaddr; wire m1_awvalid; wire m1_awready;
    wire [31:0] m1_wdata; wire [3:0] m1_wstrb; wire m1_wvalid; wire m1_wready;
    wire [1:0] m1_bresp; wire m1_bvalid; wire m1_bready;
    wire [31:0] m1_araddr; wire m1_arvalid; wire m1_arready;
    wire [31:0] m1_rdata; wire [1:0] m1_rresp; wire m1_rvalid; wire m1_rready;

    wire [31:0] m2_awaddr; wire m2_awvalid; wire m2_awready;
    wire [31:0] m2_wdata; wire [3:0] m2_wstrb; wire m2_wvalid; wire m2_wready;
    wire [1:0] m2_bresp; wire m2_bvalid; wire m2_bready;
    wire [31:0] m2_araddr; wire m2_arvalid; wire m2_arready;
    wire [31:0] m2_rdata; wire [1:0] m2_rresp; wire m2_rvalid; wire m2_rready;

    wire [31:0] m3_awaddr; wire m3_awvalid; wire m3_awready;
    wire [31:0] m3_wdata; wire [3:0] m3_wstrb; wire m3_wvalid; wire m3_wready;
    wire [1:0] m3_bresp; wire m3_bvalid; wire m3_bready;
    wire [31:0] m3_araddr; wire m3_arvalid; wire m3_arready;
    wire [31:0] m3_rdata; wire [1:0] m3_rresp; wire m3_rvalid; wire m3_rready;

    axi_lite_interconnect interconnect (
        .clk(clk),
        .rst(reset),
        
        // Master side (from CPU)
        .s_awaddr(s_awaddr), .s_awvalid(s_awvalid), .s_awready(s_awready),
        .s_wdata(s_wdata), .s_wstrb(s_wstrb), .s_wvalid(s_wvalid), .s_wready(s_wready),
        .s_bresp(s_bresp), .s_bvalid(s_bvalid), .s_bready(s_bready),
        .s_araddr(s_araddr), .s_arvalid(s_arvalid), .s_arready(s_arready),
        .s_rdata(s_rdata), .s_rresp(s_rresp), .s_rvalid(s_rvalid), .s_rready(s_rready),
        
        // Slave 0: SRAM
        .m0_awaddr(m0_awaddr), .m0_awvalid(m0_awvalid), .m0_awready(m0_awready),
        .m0_wdata(m0_wdata), .m0_wstrb(m0_wstrb), .m0_wvalid(m0_wvalid), .m0_wready(m0_wready),
        .m0_bresp(m0_bresp), .m0_bvalid(m0_bvalid), .m0_bready(m0_bready),
        .m0_araddr(m0_araddr), .m0_arvalid(m0_arvalid), .m0_arready(m0_arready),
        .m0_rdata(m0_rdata), .m0_rresp(m0_rresp), .m0_rvalid(m0_rvalid), .m0_rready(m0_rready),
        
        // Slave 1: UART
        .m1_awaddr(m1_awaddr), .m1_awvalid(m1_awvalid), .m1_awready(m1_awready),
        .m1_wdata(m1_wdata), .m1_wstrb(m1_wstrb), .m1_wvalid(m1_wvalid), .m1_wready(m1_wready),
        .m1_bresp(m1_bresp), .m1_bvalid(m1_bvalid), .m1_bready(m1_bready),
        .m1_araddr(m1_araddr), .m1_arvalid(m1_arvalid), .m1_arready(m1_arready),
        .m1_rdata(m1_rdata), .m1_rresp(m1_rresp), .m1_rvalid(m1_rvalid), .m1_rready(m1_rready),
        
        // Slave 2: GPIO
        .m2_awaddr(m2_awaddr), .m2_awvalid(m2_awvalid), .m2_awready(m2_awready),
        .m2_wdata(m2_wdata), .m2_wstrb(m2_wstrb), .m2_wvalid(m2_wvalid), .m2_wready(m2_wready),
        .m2_bresp(m2_bresp), .m2_bvalid(m2_bvalid), .m2_bready(m2_bready),
        .m2_araddr(m2_araddr), .m2_arvalid(m2_arvalid), .m2_arready(m2_arready),
        .m2_rdata(m2_rdata), .m2_rresp(m2_rresp), .m2_rvalid(m2_rvalid), .m2_rready(m2_rready),

        // Slave 3: Mailbox
        .m3_awaddr(m3_awaddr), .m3_awvalid(m3_awvalid), .m3_awready(m3_awready),
        .m3_wdata(m3_wdata), .m3_wstrb(m3_wstrb), .m3_wvalid(m3_wvalid), .m3_wready(m3_wready),
        .m3_bresp(m3_bresp), .m3_bvalid(m3_bvalid), .m3_bready(m3_bready),
        .m3_araddr(m3_araddr), .m3_arvalid(m3_arvalid), .m3_arready(m3_arready),
        .m3_rdata(m3_rdata), .m3_rresp(m3_rresp), .m3_rvalid(m3_rvalid), .m3_rready(m3_rready)
    );

    // -------------------------------------------------------------------------
    // 4. Peripherals (Slaves)
    // -------------------------------------------------------------------------
    
    // SRAM Data Memory
    axi_lite_sram sram (
        .clk(clk), .rst(reset),
        .s_awaddr(m0_awaddr), .s_awvalid(m0_awvalid), .s_awready(m0_awready),
        .s_wdata(m0_wdata), .s_wstrb(m0_wstrb), .s_wvalid(m0_wvalid), .s_wready(m0_wready),
        .s_bresp(m0_bresp), .s_bvalid(m0_bvalid), .s_bready(m0_bready),
        .s_araddr(m0_araddr), .s_arvalid(m0_arvalid), .s_arready(m0_arready),
        .s_rdata(m0_rdata), .s_rresp(m0_rresp), .s_rvalid(m0_rvalid), .s_rready(m0_rready)
    );
    
    // UART Transmitter
    uart_tx #(
        .CLKS_PER_BIT(UART_CLKS_PER_BIT)
    ) uart (
        .clk(clk), .rst(reset),
        .tx_pin(uart_tx_pin),
        .s_awaddr(m1_awaddr), .s_awvalid(m1_awvalid), .s_awready(m1_awready),
        .s_wdata(m1_wdata), .s_wstrb(m1_wstrb), .s_wvalid(m1_wvalid), .s_wready(m1_wready),
        .s_bresp(m1_bresp), .s_bvalid(m1_bvalid), .s_bready(m1_bready),
        .s_araddr(m1_araddr), .s_arvalid(m1_arvalid), .s_arready(m1_arready),
        .s_rdata(m1_rdata), .s_rresp(m1_rresp), .s_rvalid(m1_rvalid), .s_rready(m1_rready)
    );
    
    // GPIO
    gpio gpio_inst (
        .clk(clk), .rst(reset),
        .gpio_out(gpio_out), .gpio_in(gpio_in),
        .s_awaddr(m2_awaddr), .s_awvalid(m2_awvalid), .s_awready(m2_awready),
        .s_wdata(m2_wdata), .s_wstrb(m2_wstrb), .s_wvalid(m2_wvalid), .s_wready(m2_wready),
        .s_bresp(m2_bresp), .s_bvalid(m2_bvalid), .s_bready(m2_bready),
        .s_araddr(m2_araddr), .s_arvalid(m2_arvalid), .s_arready(m2_arready),
        .s_rdata(m2_rdata), .s_rresp(m2_rresp), .s_rvalid(m2_rvalid), .s_rready(m2_rready)
    );

    // Mailbox (TOHOST) – program completion / result for the Zynq PS
    mailbox mbox (
        .clk(clk), .rst(reset),
        .tohost(tohost), .tohost_valid(tohost_valid),
        .s_awaddr(m3_awaddr), .s_awvalid(m3_awvalid), .s_awready(m3_awready),
        .s_wdata(m3_wdata), .s_wstrb(m3_wstrb), .s_wvalid(m3_wvalid), .s_wready(m3_wready),
        .s_bresp(m3_bresp), .s_bvalid(m3_bvalid), .s_bready(m3_bready),
        .s_araddr(m3_araddr), .s_arvalid(m3_arvalid), .s_arready(m3_arready),
        .s_rdata(m3_rdata), .s_rresp(m3_rresp), .s_rvalid(m3_rvalid), .s_rready(m3_rready)
    );

endmodule
