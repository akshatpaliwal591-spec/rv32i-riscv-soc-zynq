`timescale 1ns / 1ps

// =============================================================
// axi_lite_interconnect.v  –  1 master / 4 slaves + default slave
// =============================================================
// Address map (decoded on addr[31:16]):
//   0x0000_xxxx  m0  SRAM (1 KB data memory)
//   0x0001_xxxx  m1  UART TX
//   0x0002_xxxx  m2  GPIO
//   0x0003_xxxx  m3  Mailbox / TOHOST            (Phase 6)
//   anything else    default slave: DECERR        (Phase 6)
//
// Phase 6: the default slave answers every unmapped access with
// DECERR (2'b11) and read data 0xDEADBEEF. Without it a load/store
// to an unmapped address never got READY and the CPU hung forever.
// Assumes a single outstanding transaction (true for axi_lite_master).
// =============================================================

module axi_lite_interconnect (
    input clk,
    input rst,

    // Master port (from CPU AXI Master)
    input [31:0] s_awaddr,
    input        s_awvalid,
    output       s_awready,
    input [31:0] s_wdata,
    input [3:0]  s_wstrb,
    input        s_wvalid,
    output       s_wready,
    output [1:0] s_bresp,
    output       s_bvalid,
    input        s_bready,
    input [31:0] s_araddr,
    input        s_arvalid,
    output       s_arready,
    output [31:0] s_rdata,
    output [1:0] s_rresp,
    output       s_rvalid,
    input        s_rready,

    // Slave port 0 (SRAM 0x0000xxxx)
    output [31:0] m0_awaddr, output m0_awvalid, input m0_awready,
    output [31:0] m0_wdata, output [3:0] m0_wstrb, output m0_wvalid, input m0_wready,
    input [1:0] m0_bresp, input m0_bvalid, output m0_bready,
    output [31:0] m0_araddr, output m0_arvalid, input m0_arready,
    input [31:0] m0_rdata, input [1:0] m0_rresp, input m0_rvalid, output m0_rready,

    // Slave port 1 (UART 0x0001xxxx)
    output [31:0] m1_awaddr, output m1_awvalid, input m1_awready,
    output [31:0] m1_wdata, output [3:0] m1_wstrb, output m1_wvalid, input m1_wready,
    input [1:0] m1_bresp, input m1_bvalid, output m1_bready,
    output [31:0] m1_araddr, output m1_arvalid, input m1_arready,
    input [31:0] m1_rdata, input [1:0] m1_rresp, input m1_rvalid, output m1_rready,

    // Slave port 2 (GPIO 0x0002xxxx)
    output [31:0] m2_awaddr, output m2_awvalid, input m2_awready,
    output [31:0] m2_wdata, output [3:0] m2_wstrb, output m2_wvalid, input m2_wready,
    input [1:0] m2_bresp, input m2_bvalid, output m2_bready,
    output [31:0] m2_araddr, output m2_arvalid, input m2_arready,
    input [31:0] m2_rdata, input [1:0] m2_rresp, input m2_rvalid, output m2_rready,

    // Slave port 3 (Mailbox 0x0003xxxx)
    output [31:0] m3_awaddr, output m3_awvalid, input m3_awready,
    output [31:0] m3_wdata, output [3:0] m3_wstrb, output m3_wvalid, input m3_wready,
    input [1:0] m3_bresp, input m3_bvalid, output m3_bready,
    output [31:0] m3_araddr, output m3_arvalid, input m3_arready,
    input [31:0] m3_rdata, input [1:0] m3_rresp, input m3_rvalid, output m3_rready
);

    // -------------------------------------------------------------------------
    // Address decode
    // -------------------------------------------------------------------------
    wire sel_m0_w = (s_awaddr[31:16] == 16'h0000); // SRAM
    wire sel_m1_w = (s_awaddr[31:16] == 16'h0001); // UART
    wire sel_m2_w = (s_awaddr[31:16] == 16'h0002); // GPIO
    wire sel_m3_w = (s_awaddr[31:16] == 16'h0003); // Mailbox
    wire sel_none_w = ~(sel_m0_w | sel_m1_w | sel_m2_w | sel_m3_w);

    wire sel_m0_r = (s_araddr[31:16] == 16'h0000);
    wire sel_m1_r = (s_araddr[31:16] == 16'h0001);
    wire sel_m2_r = (s_araddr[31:16] == 16'h0002);
    wire sel_m3_r = (s_araddr[31:16] == 16'h0003);
    wire sel_none_r = ~(sel_m0_r | sel_m1_r | sel_m2_r | sel_m3_r);

    // -------------------------------------------------------------------------
    // Default (error) slave
    // -------------------------------------------------------------------------
    reg def_bvalid;
    reg def_rvalid;

    // Accept AW and W together (the master presents both at once)
    wire def_wr_accept = sel_none_w & s_awvalid & s_wvalid & ~def_bvalid;
    wire def_rd_accept = sel_none_r & s_arvalid & ~def_rvalid;

    always @(posedge clk) begin
        if (rst) begin
            def_bvalid <= 1'b0;
            def_rvalid <= 1'b0;
        end else begin
            if (def_wr_accept)                 def_bvalid <= 1'b1;
            else if (def_bvalid && s_bready)   def_bvalid <= 1'b0;

            if (def_rd_accept)                 def_rvalid <= 1'b1;
            else if (def_rvalid && s_rready)   def_rvalid <= 1'b0;
        end
    end

    // -------------------------------------------------------------------------
    // Write address channel
    // -------------------------------------------------------------------------
    assign m0_awaddr = s_awaddr;
    assign m1_awaddr = s_awaddr;
    assign m2_awaddr = s_awaddr;
    assign m3_awaddr = s_awaddr;

    assign m0_awvalid = s_awvalid & sel_m0_w;
    assign m1_awvalid = s_awvalid & sel_m1_w;
    assign m2_awvalid = s_awvalid & sel_m2_w;
    assign m3_awvalid = s_awvalid & sel_m3_w;

    assign s_awready = (sel_m0_w & m0_awready) |
                       (sel_m1_w & m1_awready) |
                       (sel_m2_w & m2_awready) |
                       (sel_m3_w & m3_awready) |
                       def_wr_accept;

    // -------------------------------------------------------------------------
    // Write data channel (routed with the AW address; the master holds it)
    // -------------------------------------------------------------------------
    assign m0_wdata = s_wdata;
    assign m1_wdata = s_wdata;
    assign m2_wdata = s_wdata;
    assign m3_wdata = s_wdata;

    assign m0_wstrb = s_wstrb;
    assign m1_wstrb = s_wstrb;
    assign m2_wstrb = s_wstrb;
    assign m3_wstrb = s_wstrb;

    assign m0_wvalid = s_wvalid & sel_m0_w;
    assign m1_wvalid = s_wvalid & sel_m1_w;
    assign m2_wvalid = s_wvalid & sel_m2_w;
    assign m3_wvalid = s_wvalid & sel_m3_w;

    assign s_wready = (sel_m0_w & m0_wready) |
                      (sel_m1_w & m1_wready) |
                      (sel_m2_w & m2_wready) |
                      (sel_m3_w & m3_wready) |
                      def_wr_accept;

    // -------------------------------------------------------------------------
    // Write response channel (only one slave responds at a time)
    // -------------------------------------------------------------------------
    assign s_bvalid = m0_bvalid | m1_bvalid | m2_bvalid | m3_bvalid | def_bvalid;
    assign s_bresp  = m0_bvalid  ? m0_bresp :
                      m1_bvalid  ? m1_bresp :
                      m2_bvalid  ? m2_bresp :
                      m3_bvalid  ? m3_bresp :
                      def_bvalid ? 2'b11    :   // DECERR
                                   2'b00;

    assign m0_bready = s_bready & m0_bvalid;
    assign m1_bready = s_bready & m1_bvalid;
    assign m2_bready = s_bready & m2_bvalid;
    assign m3_bready = s_bready & m3_bvalid;

    // -------------------------------------------------------------------------
    // Read address channel
    // -------------------------------------------------------------------------
    assign m0_araddr = s_araddr;
    assign m1_araddr = s_araddr;
    assign m2_araddr = s_araddr;
    assign m3_araddr = s_araddr;

    assign m0_arvalid = s_arvalid & sel_m0_r;
    assign m1_arvalid = s_arvalid & sel_m1_r;
    assign m2_arvalid = s_arvalid & sel_m2_r;
    assign m3_arvalid = s_arvalid & sel_m3_r;

    assign s_arready = (sel_m0_r & m0_arready) |
                       (sel_m1_r & m1_arready) |
                       (sel_m2_r & m2_arready) |
                       (sel_m3_r & m3_arready) |
                       def_rd_accept;

    // -------------------------------------------------------------------------
    // Read data channel
    // -------------------------------------------------------------------------
    assign s_rvalid = m0_rvalid | m1_rvalid | m2_rvalid | m3_rvalid | def_rvalid;
    assign s_rdata  = m0_rvalid  ? m0_rdata :
                      m1_rvalid  ? m1_rdata :
                      m2_rvalid  ? m2_rdata :
                      m3_rvalid  ? m3_rdata :
                      def_rvalid ? 32'hDEAD_BEEF :
                                   32'b0;
    assign s_rresp  = m0_rvalid  ? m0_rresp :
                      m1_rvalid  ? m1_rresp :
                      m2_rvalid  ? m2_rresp :
                      m3_rvalid  ? m3_rresp :
                      def_rvalid ? 2'b11    :   // DECERR
                                   2'b00;

    assign m0_rready = s_rready & m0_rvalid;
    assign m1_rready = s_rready & m1_rvalid;
    assign m2_rready = s_rready & m2_rvalid;
    assign m3_rready = s_rready & m3_rvalid;

endmodule
