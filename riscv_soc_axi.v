`timescale 1ns / 1ps

// =============================================================
// riscv_soc_axi.v  –  Phase 6: top level of the packaged IP core
// =============================================================
// Wraps top_soc with an AXI4-Lite SLAVE port (S_AXI) so the Zynq
// UltraScale+ PS (Cortex-A53) can load programs, start/stop the
// RISC-V and read status. Signal names follow Xilinx conventions
// so Vivado's IP Packager infers S_AXI / aclk / aresetn itself.
//
// Register map (byte offsets from the IP base address):
//   0x0000 CTRL     RW  bit0 HOLD: 1 = RISC-V held in reset (reset value 1)
//                       bit1 EXT_IRQ: drives PLIC source 6 (Phase 7)
//   0x0004 STATUS   RO  bit0 RUNNING, bit1 DONE (program wrote TOHOST)
//   0x0008 DBG_PC   RO  current fetch PC
//   0x000C CYCLES   RO  cycles since HOLD released (freezes at DONE)
//   0x0010 GPIO_OUT RO  gpio_out[7:0]
//   0x0014 TOHOST   RO  last value written by the RISC-V to 0x0003_0000
//   0x0018 ID       RO  0x52563332 ("RV32")
//   0x1000-0x1FFF IMEM WO  legacy window: first 4 KB, word i at 0x1000 + 4*i
//   0x8000-0xBFFF IMEM WO  Phase 8: full 16 KB IMEM, word i at 0x8000 + 4*i
//
// Rules: write IMEM only while HOLD = 1. Single clock domain
// (aclk drives both the PS port and the CPU).
//
// Phase 7 pins: UART RX, 4 x PWM, SPI master, I2C master. The I2C
// pins use the Xilinx *_i / *_o / *_t convention (t = 1: tri-state),
// so Vivado can connect them to an IIC interface or IOBUFs.
// =============================================================

module riscv_soc_axi #(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 16,           // 64 KB window (Phase 8)
    parameter integer UART_CLKS_PER_BIT  = 868           // aclk / baud
)(
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF S_AXI, ASSOCIATED_RESET aresetn" *)
    input  wire                           aclk,
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire                           aresetn,

    // ---------------- S_AXI (AXI4-Lite slave) ----------------
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]  s_axi_awaddr,
    input  wire [2:0]                     s_axi_awprot,
    input  wire                           s_axi_awvalid,
    output reg                            s_axi_awready,
    input  wire [C_S_AXI_DATA_WIDTH-1:0]  s_axi_wdata,
    input  wire [3:0]                     s_axi_wstrb,
    input  wire                           s_axi_wvalid,
    output reg                            s_axi_wready,
    output wire [1:0]                     s_axi_bresp,
    output reg                            s_axi_bvalid,
    input  wire                           s_axi_bready,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]  s_axi_araddr,
    input  wire [2:0]                     s_axi_arprot,
    input  wire                           s_axi_arvalid,
    output reg                            s_axi_arready,
    output reg  [C_S_AXI_DATA_WIDTH-1:0]  s_axi_rdata,
    output wire [1:0]                     s_axi_rresp,
    output reg                            s_axi_rvalid,
    input  wire                           s_axi_rready,

    // ---------------- SoC pins ----------------
    output wire                           uart_tx,
    input  wire                           uart_rx,
    output wire [7:0]                     gpio_out,
    input  wire [7:0]                     gpio_in,
    output wire [3:0]                     pwm_out,
    output wire                           spi_sck,
    output wire                           spi_mosi,
    input  wire                           spi_miso,
    output wire                           spi_cs_n,
    input  wire                           i2c_scl_i,
    output wire                           i2c_scl_o,
    output wire                           i2c_scl_t,
    input  wire                           i2c_sda_i,
    output wire                           i2c_sda_o,
    output wire                           i2c_sda_t,
    (* X_INTERFACE_INFO = "xilinx.com:signal:interrupt:1.0 done_irq INTERRUPT" *)
    (* X_INTERFACE_PARAMETER = "SENSITIVITY LEVEL_HIGH" *)
    output wire                           done_irq
);

    localparam [15:0] REG_CTRL   = 16'h0000;
    localparam [15:0] REG_STATUS = 16'h0004;
    localparam [15:0] REG_PC     = 16'h0008;
    localparam [15:0] REG_CYCLES = 16'h000C;
    localparam [15:0] REG_GPIO   = 16'h0010;
    localparam [15:0] REG_TOHOST = 16'h0014;
    localparam [15:0] REG_ID     = 16'h0018;
    localparam [31:0] IP_ID      = 32'h5256_3332;          // "RV32"

    assign s_axi_bresp = 2'b00;    // OKAY
    assign s_axi_rresp = 2'b00;    // OKAY

    // ---------------- control state ----------------
    reg         hold;              // 1 = RISC-V in reset
    reg         ext_irq;           // Phase 7: PS -> PLIC source 6
    reg         done;
    reg  [31:0] cycles;
    reg  [31:0] tohost_r;
    reg         imem_we;
    reg  [11:0] imem_waddr;
    reg  [31:0] imem_wdata;

    // The core uses a synchronous ACTIVE-HIGH reset
    wire        cpu_reset = ~aresetn | hold;

    wire [31:0] dbg_pc;
    wire [31:0] tohost;
    wire        tohost_valid;

    assign done_irq = done;

    // Only the 16-bit window is decoded
    wire [15:0] awaddr = s_axi_awaddr[15:0];
    wire [15:0] araddr = s_axi_araddr[15:0];

    // ---------------- write channel ----------------
    // AW and W are accepted together, one transaction at a time.
    // BVALID is raised the cycle after the handshake (AXI rule).
    wire wr_hs = s_axi_awready & s_axi_awvalid & s_axi_wready & s_axi_wvalid;

    always @(posedge aclk) begin
        if (!aresetn) begin
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
            s_axi_bvalid  <= 1'b0;
            hold          <= 1'b1;
            ext_irq       <= 1'b0;
            imem_we       <= 1'b0;
            imem_waddr    <= 12'd0;
            imem_wdata    <= 32'd0;
        end else begin
            imem_we <= 1'b0;

            if (!s_axi_awready && s_axi_awvalid && s_axi_wvalid && !s_axi_bvalid) begin
                s_axi_awready <= 1'b1;
                s_axi_wready  <= 1'b1;
            end else begin
                s_axi_awready <= 1'b0;
                s_axi_wready  <= 1'b0;
            end

            if (wr_hs) begin
                s_axi_bvalid <= 1'b1;
                if (awaddr[15:14] == 2'b10) begin           // 0x8000-0xBFFF : IMEM 16 KB
                    imem_we    <= 1'b1;
                    imem_waddr <= awaddr[13:2];
                    imem_wdata <= s_axi_wdata;
                end else if (awaddr[15:12] == 4'h1) begin   // 0x1000-0x1FFF : first 4 KB
                    imem_we    <= 1'b1;
                    imem_waddr <= {2'b00, awaddr[11:2]};
                    imem_wdata <= s_axi_wdata;
                end else if (awaddr == REG_CTRL && s_axi_wstrb[0]) begin
                    hold    <= s_axi_wdata[0];
                    ext_irq <= s_axi_wdata[1];
                end
                // writes to read-only / unmapped offsets are ignored
            end else if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end
        end
    end

    // ---------------- status / counters ----------------
    always @(posedge aclk) begin
        if (cpu_reset) begin
            done     <= 1'b0;
            cycles   <= 32'd0;
            tohost_r <= 32'd0;
        end else begin
            if (!done)
                cycles <= cycles + 32'd1;
            if (tohost_valid) begin
                tohost_r <= tohost;
                done     <= 1'b1;
            end
        end
    end

    // ---------------- read channel ----------------
    // RVALID is raised the cycle after the AR handshake (AXI rule).
    always @(posedge aclk) begin
        if (!aresetn) begin
            s_axi_arready <= 1'b0;
            s_axi_rvalid  <= 1'b0;
            s_axi_rdata   <= 32'd0;
        end else begin
            s_axi_arready <= s_axi_arvalid && !s_axi_arready && !s_axi_rvalid;

            if (s_axi_arvalid && s_axi_arready) begin
                s_axi_rvalid <= 1'b1;
                case (araddr)
                    REG_CTRL:   s_axi_rdata <= {30'd0, ext_irq, hold};
                    REG_STATUS: s_axi_rdata <= {30'd0, done, ~cpu_reset};
                    REG_PC:     s_axi_rdata <= dbg_pc;
                    REG_CYCLES: s_axi_rdata <= cycles;
                    REG_GPIO:   s_axi_rdata <= {24'd0, gpio_out};
                    REG_TOHOST: s_axi_rdata <= tohost_r;
                    REG_ID:     s_axi_rdata <= IP_ID;
                    default:    s_axi_rdata <= 32'hDEAD_BEEF;
                endcase
            end else if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid <= 1'b0;
            end
        end
    end

    // ---------------- the RISC-V SoC ----------------
    wire scl_oe, sda_oe;
    assign i2c_scl_o = 1'b0;           // open drain: only ever drive low
    assign i2c_scl_t = ~scl_oe;
    assign i2c_sda_o = 1'b0;
    assign i2c_sda_t = ~sda_oe;

    top_soc #(
        .UART_CLKS_PER_BIT(UART_CLKS_PER_BIT),
        .IMEM_INIT_FILE("")
    ) soc (
        .clk(aclk),
        .reset(cpu_reset),
        .uart_tx_pin(uart_tx),
        .uart_rx_pin(uart_rx),
        .gpio_out(gpio_out),
        .gpio_in(gpio_in),
        .pwm_out(pwm_out),
        .spi_sck(spi_sck), .spi_mosi(spi_mosi), .spi_miso(spi_miso), .spi_cs_n(spi_cs_n),
        .i2c_scl_i(i2c_scl_i), .i2c_scl_oe(scl_oe),
        .i2c_sda_i(i2c_sda_i), .i2c_sda_oe(sda_oe),
        .ext_irq(ext_irq),
        .imem_we(imem_we),
        .imem_waddr(imem_waddr),
        .imem_wdata(imem_wdata),
        .dbg_pc(dbg_pc),
        .tohost(tohost),
        .tohost_valid(tohost_valid)
    );

endmodule
