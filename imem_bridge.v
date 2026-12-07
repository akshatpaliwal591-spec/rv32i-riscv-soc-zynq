`timescale 1ns / 1ps

// =============================================================
// imem_bridge.v  –  Phase 8: instruction memory on the data bus
// =============================================================
// Maps the IMEM into the data address space (0x0800_0000 in top_soc)
// so that C programs linked there can read constants and their .data
// load image, and a bootloader can write new code.
//
//   read : async IMEM read port, captured by axil_regif
//   write: read-modify-write with the AXI byte strobes, so SB/SH work
//          on a RAM that only supports full-word writes
//
// After writing code, execute any jump before running it: younger
// instructions already in the pipeline were fetched from the old
// contents (same rule as FENCE.I on bigger cores).
// =============================================================

module imem_bridge #(
    parameter AW = 12                       // IMEM word-address bits
)(
    input             clk,
    input             rst,

    output [AW-1:0]   imem_addr,
    input  [31:0]     imem_rdata,
    output            imem_we,
    output [31:0]     imem_wdata,

    input  [31:0] s_awaddr,  input s_awvalid, output s_awready,
    input  [31:0] s_wdata,   input [3:0] s_wstrb, input s_wvalid, output s_wready,
    output [1:0]  s_bresp,   output s_bvalid, input s_bready,
    input  [31:0] s_araddr,  input s_arvalid, output s_arready,
    output [31:0] s_rdata,   output [1:0] s_rresp, output s_rvalid, input s_rready
);
    wire        wr_en;  wire [15:0] wr_addr; wire [31:0] wr_data; wire [3:0] wr_strb;
    wire        rd_en;  wire [15:0] rd_addr; wire [31:0] rd_data;

    axil_regif #(.AW(16)) regif (
        .clk(clk), .rst(rst),
        .s_awaddr(s_awaddr), .s_awvalid(s_awvalid), .s_awready(s_awready),
        .s_wdata(s_wdata), .s_wstrb(s_wstrb), .s_wvalid(s_wvalid), .s_wready(s_wready),
        .s_bresp(s_bresp), .s_bvalid(s_bvalid), .s_bready(s_bready),
        .s_araddr(s_araddr), .s_arvalid(s_arvalid), .s_arready(s_arready),
        .s_rdata(s_rdata), .s_rresp(s_rresp), .s_rvalid(s_rvalid), .s_rready(s_rready),
        .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data), .wr_strb(wr_strb),
        .rd_en(rd_en), .rd_addr(rd_addr), .rd_data(rd_data)
    );

    // one address for both directions: a write cycle needs the old word
    assign imem_addr  = wr_en ? wr_addr[AW+1:2] : rd_addr[AW+1:2];
    assign rd_data    = imem_rdata;
    assign imem_we    = wr_en;
    assign imem_wdata = { wr_strb[3] ? wr_data[31:24] : imem_rdata[31:24],
                          wr_strb[2] ? wr_data[23:16] : imem_rdata[23:16],
                          wr_strb[1] ? wr_data[15:8]  : imem_rdata[15:8],
                          wr_strb[0] ? wr_data[7:0]   : imem_rdata[7:0] };

endmodule
