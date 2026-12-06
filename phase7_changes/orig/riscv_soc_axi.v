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
//   0x0004 STATUS   RO  bit0 RUNNING, bit1 DONE (program wrote TOHOST)
//   0x0008 DBG_PC   RO  current fetch PC
//   0x000C CYCLES   RO  cycles since HOLD released (freezes at DONE)
//   0x0010 GPIO_OUT RO  gpio_out[7:0]
//   0x0014 TOHOST   RO  last value written by the RISC-V to 0x0003_0000
//   0x0018 ID       RO  0x52563332 ("RV32")
//   0x1000-0x1FFF IMEM WO  word i of the program at 0x1000 + 4*i
//
// Rules: write IMEM only while HOLD = 1. Single clock domain
// (aclk drives both the PS port and the CPU).
// =============================================================

module riscv_soc_axi #(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 14,           // 16 KB window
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
    output wire [7:0]                     gpio_out,
    input  wire [7:0]                     gpio_in,
    (* X_INTERFACE_INFO = "xilinx.com:signal:interrupt:1.0 done_irq INTERRUPT" *)
    (* X_INTERFACE_PARAMETER = "SENSITIVITY LEVEL_HIGH" *)
    output wire                           done_irq
);

    localparam [13:0] REG_CTRL   = 14'h0000;
    localparam [13:0] REG_STATUS = 14'h0004;
    localparam [13:0] REG_PC     = 14'h0008;
    localparam [13:0] REG_CYCLES = 14'h000C;
    localparam [13:0] REG_GPIO   = 14'h0010;
    localparam [13:0] REG_TOHOST = 14'h0014;
    localparam [13:0] REG_ID     = 14'h0018;
    localparam [31:0] IP_ID      = 32'h5256_3332;          // "RV32"

    assign s_axi_bresp = 2'b00;    // OKAY
    assign s_axi_rresp = 2'b00;    // OKAY

    // ---------------- control state ----------------
    reg         hold;              // 1 = RISC-V in reset
    reg         done;
    reg  [31:0] cycles;
    reg  [31:0] tohost_r;
    reg         imem_we;
    reg  [9:0]  imem_waddr;
    reg  [31:0] imem_wdata;

    // The core uses a synchronous ACTIVE-HIGH reset
    wire        cpu_reset = ~aresetn | hold;

    wire [31:0] dbg_pc;
    wire [31:0] tohost;
    wire        tohost_valid;

    assign done_irq = done;

    // Only the 14-bit window is decoded
    wire [13:0] awaddr = s_axi_awaddr[13:0];
    wire [13:0] araddr = s_axi_araddr[13:0];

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
            imem_we       <= 1'b0;
            imem_waddr    <= 10'd0;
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
                if (awaddr[13:12] == 2'b01) begin           // 0x1000-0x1FFF : IMEM
                    imem_we    <= 1'b1;
                    imem_waddr <= awaddr[11:2];
                    imem_wdata <= s_axi_wdata;
                end else if (awaddr == REG_CTRL && s_axi_wstrb[0]) begin
                    hold <= s_axi_wdata[0];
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
                    REG_CTRL:   s_axi_rdata <= {31'd0, hold};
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
    top_soc #(
        .UART_CLKS_PER_BIT(UART_CLKS_PER_BIT),
        .IMEM_INIT_FILE("")
    ) soc (
        .clk(aclk),
        .reset(cpu_reset),
        .uart_tx_pin(uart_tx),
        .gpio_out(gpio_out),
        .gpio_in(gpio_in),
        .ext_irq(1'b0),
        .imem_we(imem_we),
        .imem_waddr(imem_waddr),
        .imem_wdata(imem_wdata),
        .dbg_pc(dbg_pc),
        .tohost(tohost),
        .tohost_valid(tohost_valid)
    );

endmodule
