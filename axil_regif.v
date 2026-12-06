`timescale 1ns / 1ps

// =============================================================
// axil_regif.v  –  Phase 7: AXI4-Lite slave -> simple register bus
// =============================================================
// Every Phase 7 peripheral sits behind one of these, so each
// peripheral only describes its registers:
//
//   write:  wr_en is a 1-cycle pulse with wr_addr / wr_data / wr_strb
//   read :  rd_en is a 1-cycle pulse; rd_addr is valid in that cycle
//           and the peripheral must drive rd_data COMBINATIONALLY from
//           rd_addr. rd_en can be used for read side effects (FIFO pop,
//           PLIC claim) because the data is captured in the same cycle.
//
// One transaction at a time; responses are always OKAY. VALID
// responses are raised the cycle after the handshake (AXI rule).
// =============================================================

module axil_regif #(
    parameter AW = 16                       // local address bits decoded
)(
    input             clk,
    input             rst,

    // AXI4-Lite slave
    input  [31:0]     s_awaddr,
    input             s_awvalid,
    output reg        s_awready,
    input  [31:0]     s_wdata,
    input  [3:0]      s_wstrb,
    input             s_wvalid,
    output reg        s_wready,
    output [1:0]      s_bresp,
    output reg        s_bvalid,
    input             s_bready,
    input  [31:0]     s_araddr,
    input             s_arvalid,
    output reg        s_arready,
    output reg [31:0] s_rdata,
    output [1:0]      s_rresp,
    output reg        s_rvalid,
    input             s_rready,

    // Register bus
    output reg          wr_en,
    output reg [AW-1:0] wr_addr,
    output reg [31:0]   wr_data,
    output reg [3:0]    wr_strb,
    output              rd_en,
    output   [AW-1:0]   rd_addr,
    input    [31:0]     rd_data
);

    assign s_bresp = 2'b00;
    assign s_rresp = 2'b00;

    // ---------------- write ----------------
    wire wr_hs = s_awready & s_awvalid & s_wready & s_wvalid;

    always @(posedge clk) begin
        if (rst) begin
            s_awready <= 1'b0;
            s_wready  <= 1'b0;
            s_bvalid  <= 1'b0;
            wr_en     <= 1'b0;
            wr_addr   <= {AW{1'b0}};
            wr_data   <= 32'b0;
            wr_strb   <= 4'b0;
        end else begin
            wr_en <= 1'b0;

            if (!s_awready && s_awvalid && s_wvalid && !s_bvalid) begin
                s_awready <= 1'b1;
                s_wready  <= 1'b1;
            end else begin
                s_awready <= 1'b0;
                s_wready  <= 1'b0;
            end

            if (wr_hs) begin
                wr_en    <= 1'b1;
                wr_addr  <= s_awaddr[AW-1:0];
                wr_data  <= s_wdata;
                wr_strb  <= s_wstrb;
                s_bvalid <= 1'b1;
            end else if (s_bvalid && s_bready) begin
                s_bvalid <= 1'b0;
            end
        end
    end

    // ---------------- read ----------------
    assign rd_en   = s_arready & s_arvalid;
    assign rd_addr = s_araddr[AW-1:0];

    always @(posedge clk) begin
        if (rst) begin
            s_arready <= 1'b0;
            s_rvalid  <= 1'b0;
            s_rdata   <= 32'b0;
        end else begin
            s_arready <= s_arvalid && !s_arready && !s_rvalid;
            if (rd_en) begin
                s_rvalid <= 1'b1;
                s_rdata  <= rd_data;
            end else if (s_rvalid && s_rready) begin
                s_rvalid <= 1'b0;
            end
        end
    end

endmodule
