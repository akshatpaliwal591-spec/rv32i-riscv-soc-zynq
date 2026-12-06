`timescale 1ns / 1ps

// =============================================================
// plic.v  –  Phase 7: small Platform-Level Interrupt Controller
//            (standard RISC-V PLIC layout, 1 hart / 1 context)
// =============================================================
//  0x000000 + 4*id  priority[id]     (id 1..NSRC, 3 bits, 0 = never)
//  0x001000         pending bits     (read-only, bit id)
//  0x002000         enable bits      (context 0, bit id)
//  0x200000         threshold        (3 bits)
//  0x200004         claim (read) / complete (write id)
//
//  Sources are level-sensitive. Gateway: a source becomes PENDING when
//  its line is high and it is not already pending or in service.
//  Claim returns the highest-priority enabled pending id with
//  priority > threshold (ties -> lowest id), clears its pending bit
//  and marks it in service until the id is written to complete.
//  meip = (such an id exists).
// =============================================================

module plic #(
    parameter NSRC = 6                    // sources 1..NSRC (max 31)
)(
    input             clk,
    input             rst,
    input  [NSRC:1]   src,
    output            meip,

    input  [31:0] s_awaddr,  input s_awvalid, output s_awready,
    input  [31:0] s_wdata,   input [3:0] s_wstrb, input s_wvalid, output s_wready,
    output [1:0]  s_bresp,   output s_bvalid, input s_bready,
    input  [31:0] s_araddr,  input s_arvalid, output s_arready,
    output [31:0] s_rdata,   output [1:0] s_rresp, output s_rvalid, input s_rready
);
    wire        wr_en;  wire [21:0] wr_addr; wire [31:0] wr_data; wire [3:0] wr_strb;
    wire        rd_en;  wire [21:0] rd_addr; reg  [31:0] rd_data;

    axil_regif #(.AW(22)) regif (
        .clk(clk), .rst(rst),
        .s_awaddr(s_awaddr), .s_awvalid(s_awvalid), .s_awready(s_awready),
        .s_wdata(s_wdata), .s_wstrb(s_wstrb), .s_wvalid(s_wvalid), .s_wready(s_wready),
        .s_bresp(s_bresp), .s_bvalid(s_bvalid), .s_bready(s_bready),
        .s_araddr(s_araddr), .s_arvalid(s_arvalid), .s_arready(s_arready),
        .s_rdata(s_rdata), .s_rresp(s_rresp), .s_rvalid(s_rvalid), .s_rready(s_rready),
        .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data), .wr_strb(wr_strb),
        .rd_en(rd_en), .rd_addr(rd_addr), .rd_data(rd_data)
    );

    reg [2:0]    prio [1:NSRC];
    reg [NSRC:1] pending, enable, inservice;
    reg [2:0]    threshold;

    // ---------------- arbitration ----------------
    reg [4:0] best_id;
    reg [2:0] best_prio;
    integer   k;
    always @(*) begin
        best_id   = 5'd0;
        best_prio = threshold;
        for (k = 1; k <= NSRC; k = k + 1) begin
            if (pending[k] && enable[k] && (prio[k] > best_prio)) begin
                best_id   = k;
                best_prio = prio[k];
            end
        end
    end
    assign meip = (best_id != 5'd0);

    // ---------------- read mux ----------------
    always @(*) begin
        rd_data = 32'b0;
        if (rd_addr == 22'h001000)      rd_data = {{(31-NSRC){1'b0}}, pending, 1'b0};
        else if (rd_addr == 22'h002000) rd_data = {{(31-NSRC){1'b0}}, enable, 1'b0};
        else if (rd_addr == 22'h200000) rd_data = {29'b0, threshold};
        else if (rd_addr == 22'h200004) rd_data = {27'b0, best_id};
        else if (rd_addr[21:12] == 10'd0 && rd_addr[11:2] >= 1 && rd_addr[11:2] <= NSRC)
            rd_data = {29'b0, prio[rd_addr[11:2]]};
    end

    wire claim = rd_en && (rd_addr == 22'h200004) && (best_id != 5'd0);

    integer i;
    always @(posedge clk) begin
        if (rst) begin
            pending   <= {NSRC{1'b0}};
            enable    <= {NSRC{1'b0}};
            inservice <= {NSRC{1'b0}};
            threshold <= 3'd0;
            for (i = 1; i <= NSRC; i = i + 1) prio[i] <= 3'd0;
        end else begin
            // gateway
            for (i = 1; i <= NSRC; i = i + 1)
                if (src[i] && !pending[i] && !inservice[i]) pending[i] <= 1'b1;

            if (claim) begin
                pending[best_id]   <= 1'b0;
                inservice[best_id] <= 1'b1;
            end

            if (wr_en) begin
                if (wr_addr == 22'h002000)      enable    <= wr_data[NSRC:1];
                else if (wr_addr == 22'h200000) threshold <= wr_data[2:0];
                else if (wr_addr == 22'h200004) begin
                    if (wr_data[4:0] >= 1 && wr_data[4:0] <= NSRC)
                        inservice[wr_data[4:0]] <= 1'b0;
                end
                else if (wr_addr[21:12] == 10'd0 && wr_addr[11:2] >= 1 && wr_addr[11:2] <= NSRC)
                    prio[wr_addr[11:2]] <= wr_data[2:0];
            end
        end
    end

endmodule
