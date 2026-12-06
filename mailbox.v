`timescale 1ns / 1ps

// =============================================================
// mailbox.v  –  Phase 6: "tohost" register (AXI-Lite slave)
// =============================================================
// Base address 0x0003_0000.
//   offset 0x00 TOHOST (RW): a RISC-V program writes its result
//                       here when it finishes (riscv-tests style:
//                       1 = PASS, (n << 1) | 1 = FAIL at test n).
// Every write produces a one-cycle tohost_valid pulse, which the
// riscv_soc_axi wrapper uses to set its DONE flag so the Zynq PS
// can see that the program has finished.
// =============================================================

module mailbox (
    input clk,
    input rst,

    output reg [31:0] tohost,
    output reg        tohost_valid,

    // AXI-Lite Write Address Channel
    input [31:0]  s_awaddr,
    input         s_awvalid,
    output reg    s_awready,

    // AXI-Lite Write Data Channel
    input [31:0]  s_wdata,
    input [3:0]   s_wstrb,
    input         s_wvalid,
    output reg    s_wready,

    // AXI-Lite Write Response Channel
    output reg [1:0] s_bresp,
    output reg       s_bvalid,
    input            s_bready,

    // AXI-Lite Read Address Channel
    input [31:0]  s_araddr,
    input         s_arvalid,
    output reg    s_arready,

    // AXI-Lite Read Data Channel
    output reg [31:0] s_rdata,
    output reg [1:0]  s_rresp,
    output reg        s_rvalid,
    input             s_rready
);

    reg [31:0] awaddr_reg;
    reg aw_en;

    // -------------------------------------------------------------------------
    // WRITE LOGIC (same handshake style as gpio.v)
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            s_awready    <= 1'b0;
            s_wready     <= 1'b0;
            s_bvalid     <= 1'b0;
            s_bresp      <= 2'b00;
            aw_en        <= 1'b1;
            awaddr_reg   <= 32'b0;
            tohost       <= 32'b0;
            tohost_valid <= 1'b0;
        end else begin
            tohost_valid <= 1'b0;

            if (~s_awready && s_awvalid && s_wvalid && aw_en) begin
                s_awready  <= 1'b1;
                s_wready   <= 1'b1;
                awaddr_reg <= s_awaddr;
                aw_en      <= 1'b0;
            end else begin
                s_awready <= 1'b0;
                s_wready  <= 1'b0;
            end

            if (s_awready && s_awvalid && s_wready && s_wvalid) begin
                s_bvalid <= 1'b1;
                s_bresp  <= 2'b00;
                if (awaddr_reg[7:0] == 8'h00) begin
                    tohost       <= s_wdata;
                    tohost_valid <= 1'b1;
                end
            end else if (s_bvalid && s_bready) begin
                s_bvalid <= 1'b0;
                aw_en    <= 1'b1;
            end
        end
    end

    // -------------------------------------------------------------------------
    // READ LOGIC
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            s_arready <= 1'b0;
            s_rvalid  <= 1'b0;
            s_rresp   <= 2'b00;
            s_rdata   <= 32'b0;
        end else begin
            if (~s_arready && s_arvalid && ~s_rvalid) begin
                s_arready <= 1'b1;
                s_rdata   <= (s_araddr[7:0] == 8'h00) ? tohost : 32'b0;
            end else begin
                s_arready <= 1'b0;
            end

            if (s_arready && s_arvalid && ~s_rvalid) begin
                s_rvalid <= 1'b1;
                s_rresp  <= 2'b00;
            end else if (s_rvalid && s_rready) begin
                s_rvalid <= 1'b0;
            end
        end
    end

endmodule
