`timescale 1ns / 1ps

// =============================================================
// top_soc.v  –  CPU + AXI-Lite crossbar + peripherals
// =============================================================
// Phase 6: UART_CLKS_PER_BIT / IMEM_INIT_FILE parameters, IMEM load
//          port, mailbox, DECERR default slave, dbg_pc.
// Phase 7: parameterised crossbar (axi_lite_xbar), 16 KB SRAM,
//          UART TX+RX, GPIO with IRQ, timer, PWM, SPI, I2C,
//          CLINT (MSI/MTI) and PLIC (MEI).
//
//  Address map                          PLIC source
//  0x0000_0000  SRAM 16 KB               -
//  0x0001_0000  UART                     1
//  0x0002_0000  GPIO                     2
//  0x0003_0000  Mailbox (TOHOST)         -
//  0x0004_0000  Timer                    3
//  0x0005_0000  PWM                      -
//  0x0006_0000  SPI master               4
//  0x0007_0000  I2C master               5
//  0x0200_0000  CLINT                    (mip.MSIP / mip.MTIP)
//  0x0800_0000  IMEM data port (Phase 8)  -  code + .rodata for C
//  0x0C00_0000  PLIC                     (mip.MEIP)
//  ext_irq pin                           6
//  anything else: DECERR, reads 0xDEADBEEF
// =============================================================

module top_soc #(
    parameter UART_CLKS_PER_BIT = 868,   // 100 MHz / 115200 baud
    parameter IMEM_INIT_FILE    = "",    // "" on FPGA: program loaded over AXI
    parameter CLINT_TICK_DIV    = 1,     // mtime increments every N clocks
    parameter IMEM_AW           = 12     // Phase 8: IMEM = 2^IMEM_AW words (16 KB)
)(
    input         clk,
    input         reset,

    // UART
    output        uart_tx_pin,
    input         uart_rx_pin,
    // GPIO
    output [7:0]  gpio_out,
    input  [7:0]  gpio_in,
    // PWM
    output [3:0]  pwm_out,
    // SPI
    output        spi_sck,
    output        spi_mosi,
    input         spi_miso,
    output        spi_cs_n,
    // I2C (open drain: *_oe = 1 pulls the line low)
    input         i2c_scl_i,
    output        i2c_scl_oe,
    input         i2c_sda_i,
    output        i2c_sda_oe,

    // external interrupt request (PLIC source 6)
    input         ext_irq,

    // Phase 6: program loading + debug / completion
    input         imem_we,
    input  [IMEM_AW-1:0] imem_waddr, // word address into IMEM
    input  [31:0] imem_wdata,
    output [31:0] dbg_pc,
    output [31:0] tohost,
    output        tohost_valid
);

    // -------------------------------------------------------------------------
    // 1. CPU core
    // -------------------------------------------------------------------------
    wire [31:0] mem_addr, mem_wr_data, mem_rd_data;
    wire        mem_sw, mem_lb, mem_stall;
    wire [3:0]  mem_wstrb;
    wire        irq_msip, irq_mtip, irq_meip;

    wire [IMEM_AW-1:0] imem_d_addr;
    wire [31:0]        imem_d_rdata, imem_d_wdata;
    wire               imem_d_we;

    top_riscv #(
        .IMEM_INIT_FILE(IMEM_INIT_FILE),
        .IMEM_AW(IMEM_AW)
    ) cpu (
        .clk(clk), .reset(reset),
        .mem_addr(mem_addr), .mem_wr_data(mem_wr_data),
        .mem_sw(mem_sw), .mem_lb(mem_lb), .mem_wstrb(mem_wstrb),
        .mem_rd_data(mem_rd_data), .mem_stall(mem_stall),
        .irq_msip(irq_msip), .irq_mtip(irq_mtip), .irq_meip(irq_meip),
        .imem_we(imem_we), .imem_waddr(imem_waddr), .imem_wdata(imem_wdata),
        .imem_d_addr(imem_d_addr), .imem_d_rdata(imem_d_rdata),
        .imem_d_we(imem_d_we), .imem_d_wdata(imem_d_wdata),
        .dbg_pc(dbg_pc)
    );

    // -------------------------------------------------------------------------
    // 2. AXI-Lite master
    // -------------------------------------------------------------------------
    wire [31:0] s_awaddr; wire s_awvalid; wire s_awready;
    wire [31:0] s_wdata;  wire [3:0] s_wstrb; wire s_wvalid; wire s_wready;
    wire [1:0]  s_bresp;  wire s_bvalid; wire s_bready;
    wire [31:0] s_araddr; wire s_arvalid; wire s_arready;
    wire [31:0] s_rdata;  wire [1:0] s_rresp; wire s_rvalid; wire s_rready;

    axi_lite_master axi_master (
        .clk(clk), .rst(reset),
        .mem_addr(mem_addr), .mem_wr_data(mem_wr_data),
        .mem_sw(mem_sw), .mem_lb(mem_lb), .mem_wstrb(mem_wstrb),
        .mem_rd_data(mem_rd_data), .mem_stall(mem_stall),
        .awaddr(s_awaddr), .awvalid(s_awvalid), .awready(s_awready),
        .wdata(s_wdata), .wstrb(s_wstrb), .wvalid(s_wvalid), .wready(s_wready),
        .bresp(s_bresp), .bvalid(s_bvalid), .bready(s_bready),
        .araddr(s_araddr), .arvalid(s_arvalid), .arready(s_arready),
        .rdata(s_rdata), .rresp(s_rresp), .rvalid(s_rvalid), .rready(s_rready)
    );

    // -------------------------------------------------------------------------
    // 3. Crossbar: 11 slaves
    // -------------------------------------------------------------------------
    localparam N = 11;
    localparam [N*32-1:0] BASES = {
        32'h0800_0000,   // 10 IMEM data port (Phase 8)
        32'h0C00_0000,   // 9 PLIC
        32'h0200_0000,   // 8 CLINT
        32'h0007_0000,   // 7 I2C
        32'h0006_0000,   // 6 SPI
        32'h0005_0000,   // 5 PWM
        32'h0004_0000,   // 4 TIMER
        32'h0003_0000,   // 3 MAILBOX
        32'h0002_0000,   // 2 GPIO
        32'h0001_0000,   // 1 UART
        32'h0000_0000    // 0 SRAM
    };
    localparam [N*32-1:0] MASKS = {
        32'hFFFF_0000,   // IMEM port: 64 KB window
        32'hFC00_0000,   // PLIC: 64 MB
        {9{32'hFFFF_0000}}
    };

    wire [31:0]    m_awaddr, m_wdata, m_araddr;
    wire [3:0]     m_wstrb;
    wire [N-1:0]   m_awvalid, m_awready, m_wvalid, m_wready;
    wire [N-1:0]   m_bvalid, m_bready, m_arvalid, m_arready, m_rvalid, m_rready;
    wire [N*2-1:0] m_bresp, m_rresp;
    wire [N*32-1:0] m_rdata;

    axi_lite_xbar #(.N(N), .BASES(BASES), .MASKS(MASKS)) xbar (
        .clk(clk), .rst(reset),
        .s_awaddr(s_awaddr), .s_awvalid(s_awvalid), .s_awready(s_awready),
        .s_wdata(s_wdata), .s_wstrb(s_wstrb), .s_wvalid(s_wvalid), .s_wready(s_wready),
        .s_bresp(s_bresp), .s_bvalid(s_bvalid), .s_bready(s_bready),
        .s_araddr(s_araddr), .s_arvalid(s_arvalid), .s_arready(s_arready),
        .s_rdata(s_rdata), .s_rresp(s_rresp), .s_rvalid(s_rvalid), .s_rready(s_rready),
        .m_awaddr(m_awaddr), .m_wdata(m_wdata), .m_wstrb(m_wstrb), .m_araddr(m_araddr),
        .m_awvalid(m_awvalid), .m_awready(m_awready),
        .m_wvalid(m_wvalid), .m_wready(m_wready),
        .m_bvalid(m_bvalid), .m_bresp(m_bresp), .m_bready(m_bready),
        .m_arvalid(m_arvalid), .m_arready(m_arready),
        .m_rvalid(m_rvalid), .m_rdata(m_rdata), .m_rresp(m_rresp), .m_rready(m_rready)
    );

    // Short-hand for the per-slave AXI connections (slave index k)
`define AXI_SLAVE(k) \
        .s_awaddr(m_awaddr), .s_awvalid(m_awvalid[k]), .s_awready(m_awready[k]), \
        .s_wdata(m_wdata), .s_wstrb(m_wstrb), .s_wvalid(m_wvalid[k]), .s_wready(m_wready[k]), \
        .s_bresp(m_bresp[2*k+1:2*k]), .s_bvalid(m_bvalid[k]), .s_bready(m_bready[k]), \
        .s_araddr(m_araddr), .s_arvalid(m_arvalid[k]), .s_arready(m_arready[k]), \
        .s_rdata(m_rdata[32*k+31:32*k]), .s_rresp(m_rresp[2*k+1:2*k]), .s_rvalid(m_rvalid[k]), .s_rready(m_rready[k])

    // -------------------------------------------------------------------------
    // 4. Peripherals
    // -------------------------------------------------------------------------
    wire irq_uart, irq_gpio, irq_timer, irq_spi, irq_i2c;

    axi_lite_sram #(.AW(12)) sram (
        .clk(clk), .rst(reset), `AXI_SLAVE(0)
    );

    uart #(.CLKS_PER_BIT(UART_CLKS_PER_BIT)) uart (
        .clk(clk), .rst(reset),
        .tx_pin(uart_tx_pin), .rx_pin(uart_rx_pin), .irq(irq_uart),
        `AXI_SLAVE(1)
    );

    gpio gpio_inst (
        .clk(clk), .rst(reset),
        .gpio_out(gpio_out), .gpio_in(gpio_in), .irq(irq_gpio),
        `AXI_SLAVE(2)
    );

    mailbox mbox (
        .clk(clk), .rst(reset),
        .tohost(tohost), .tohost_valid(tohost_valid),
        `AXI_SLAVE(3)
    );

    timer timer_inst (
        .clk(clk), .rst(reset), .irq(irq_timer),
        `AXI_SLAVE(4)
    );

    pwm #(.NCH(4)) pwm_inst (
        .clk(clk), .rst(reset), .pwm_out(pwm_out),
        `AXI_SLAVE(5)
    );

    spi_master spi (
        .clk(clk), .rst(reset),
        .sck(spi_sck), .mosi(spi_mosi), .miso(spi_miso), .cs_n(spi_cs_n), .irq(irq_spi),
        `AXI_SLAVE(6)
    );

    i2c_master i2c (
        .clk(clk), .rst(reset),
        .scl_i(i2c_scl_i), .scl_oe(i2c_scl_oe), .sda_i(i2c_sda_i), .sda_oe(i2c_sda_oe),
        .irq(irq_i2c),
        `AXI_SLAVE(7)
    );

    clint #(.TICK_DIV(CLINT_TICK_DIV)) clint_inst (
        .clk(clk), .rst(reset), .msip(irq_msip), .mtip(irq_mtip),
        `AXI_SLAVE(8)
    );

    plic #(.NSRC(6)) plic_inst (
        .clk(clk), .rst(reset),
        .src({ext_irq, irq_i2c, irq_spi, irq_timer, irq_gpio, irq_uart}),
        .meip(irq_meip),
        `AXI_SLAVE(9)
    );

    imem_bridge #(.AW(IMEM_AW)) imem_port (
        .clk(clk), .rst(reset),
        .imem_addr(imem_d_addr), .imem_rdata(imem_d_rdata),
        .imem_we(imem_d_we), .imem_wdata(imem_d_wdata),
        `AXI_SLAVE(10)
    );

`undef AXI_SLAVE

endmodule
