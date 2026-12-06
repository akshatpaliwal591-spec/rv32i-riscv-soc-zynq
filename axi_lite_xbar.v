`timescale 1ns / 1ps

// =============================================================
// axi_lite_xbar.v  –  Phase 7: parameterised 1-master / N-slave
//                     AXI4-Lite crossbar (replaces the hand-wired
//                     axi_lite_interconnect.v)
// =============================================================
// Slave i is selected when (addr & MASK_i) == BASE_i. BASES/MASKS are
// packed 32-bit fields, slave 0 in bits [31:0]. The first match wins.
// Unmatched addresses go to a built-in default slave that answers
// DECERR (2'b11) with read data 0xDEADBEEF, so the CPU never hangs.
//
// Address, write data and strobes are broadcast to every slave; only
// the VALID / READY / response signals are per slave. Assumes a single
// outstanding transaction (true for axi_lite_master).
// =============================================================

module axi_lite_xbar #(
    parameter          N     = 2,
    parameter [N*32-1:0] BASES = {32'h0001_0000, 32'h0000_0000},
    parameter [N*32-1:0] MASKS = {32'hFFFF_0000, 32'hFFFF_0000}
)(
    input              clk,
    input              rst,

    // ---- from the master ----
    input  [31:0]      s_awaddr,
    input              s_awvalid,
    output             s_awready,
    input  [31:0]      s_wdata,
    input  [3:0]       s_wstrb,
    input              s_wvalid,
    output             s_wready,
    output reg [1:0]   s_bresp,
    output             s_bvalid,
    input              s_bready,
    input  [31:0]      s_araddr,
    input              s_arvalid,
    output             s_arready,
    output reg [31:0]  s_rdata,
    output reg [1:0]   s_rresp,
    output             s_rvalid,
    input              s_rready,

    // ---- to the slaves (shared) ----
    output [31:0]      m_awaddr,
    output [31:0]      m_wdata,
    output [3:0]       m_wstrb,
    output [31:0]      m_araddr,

    // ---- to/from the slaves (one bit / field per slave) ----
    output [N-1:0]     m_awvalid,
    input  [N-1:0]     m_awready,
    output [N-1:0]     m_wvalid,
    input  [N-1:0]     m_wready,
    input  [N-1:0]     m_bvalid,
    input  [N*2-1:0]   m_bresp,
    output [N-1:0]     m_bready,
    output [N-1:0]     m_arvalid,
    input  [N-1:0]     m_arready,
    input  [N-1:0]     m_rvalid,
    input  [N*32-1:0]  m_rdata,
    input  [N*2-1:0]   m_rresp,
    output [N-1:0]     m_rready
);

    // ---------------- address decode ----------------
    reg [N-1:0] sel_w, sel_r;
    reg         hit_w, hit_r;
    integer     i;

    always @(*) begin
        sel_w = {N{1'b0}};
        sel_r = {N{1'b0}};
        hit_w = 1'b0;
        hit_r = 1'b0;
        for (i = 0; i < N; i = i + 1) begin
            if (!hit_w && ((s_awaddr & MASKS[i*32 +: 32]) == BASES[i*32 +: 32])) begin
                sel_w[i] = 1'b1;
                hit_w    = 1'b1;
            end
            if (!hit_r && ((s_araddr & MASKS[i*32 +: 32]) == BASES[i*32 +: 32])) begin
                sel_r[i] = 1'b1;
                hit_r    = 1'b1;
            end
        end
    end

    // ---------------- default (error) slave ----------------
    reg  def_bvalid, def_rvalid;
    wire def_wr_accept = !hit_w & s_awvalid & s_wvalid & !def_bvalid;
    wire def_rd_accept = !hit_r & s_arvalid & !def_rvalid;

    always @(posedge clk) begin
        if (rst) begin
            def_bvalid <= 1'b0;
            def_rvalid <= 1'b0;
        end else begin
            if (def_wr_accept)               def_bvalid <= 1'b1;
            else if (def_bvalid && s_bready) def_bvalid <= 1'b0;
            if (def_rd_accept)               def_rvalid <= 1'b1;
            else if (def_rvalid && s_rready) def_rvalid <= 1'b0;
        end
    end

    // ---------------- shared request fields ----------------
    assign m_awaddr = s_awaddr;
    assign m_wdata  = s_wdata;
    assign m_wstrb  = s_wstrb;
    assign m_araddr = s_araddr;

    // ---------------- write channels ----------------
    assign m_awvalid = sel_w & {N{s_awvalid}};
    assign m_wvalid  = sel_w & {N{s_wvalid}};
    assign s_awready = (|(sel_w & m_awready)) | def_wr_accept;
    assign s_wready  = (|(sel_w & m_wready))  | def_wr_accept;

    assign s_bvalid  = (|m_bvalid) | def_bvalid;
    assign m_bready  = m_bvalid & {N{s_bready}};

    // ---------------- read channels ----------------
    assign m_arvalid = sel_r & {N{s_arvalid}};
    assign s_arready = (|(sel_r & m_arready)) | def_rd_accept;

    assign s_rvalid  = (|m_rvalid) | def_rvalid;
    assign m_rready  = m_rvalid & {N{s_rready}};

    // ---------------- response muxes ----------------
    integer j;
    always @(*) begin
        s_bresp = def_bvalid ? 2'b11 : 2'b00;
        s_rresp = def_rvalid ? 2'b11 : 2'b00;
        s_rdata = def_rvalid ? 32'hDEAD_BEEF : 32'h0;
        for (j = 0; j < N; j = j + 1) begin
            if (m_bvalid[j]) s_bresp = m_bresp[j*2 +: 2];
            if (m_rvalid[j]) begin
                s_rdata = m_rdata[j*32 +: 32];
                s_rresp = m_rresp[j*2 +: 2];
            end
        end
    end

endmodule
