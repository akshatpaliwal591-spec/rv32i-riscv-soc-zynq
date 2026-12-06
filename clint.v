`timescale 1ns / 1ps

// =============================================================
// clint.v  –  Phase 7: Core-Local INTerruptor (SiFive layout, 1 hart)
// =============================================================
//  0x0000 msip          [0] machine software interrupt  -> mip.MSIP
//  0x4000 mtimecmp lo
//  0x4004 mtimecmp hi
//  0xBFF8 mtime lo      (writable)
//  0xBFFC mtime hi      (writable)
//  mtime counts up by 1 every TICK_DIV clocks.
//  mtip = (mtime >= mtimecmp). mtimecmp resets to all ones, so no
//  timer interrupt is pending after reset.
//  Write mtimecmp hi first with 0xFFFFFFFF, then lo, then hi (the
//  usual RV32 sequence) to avoid a spurious interrupt.
// =============================================================

module clint #(
    parameter TICK_DIV = 1
)(
    input         clk,
    input         rst,
    output        msip,
    output        mtip,

    input  [31:0] s_awaddr,  input s_awvalid, output s_awready,
    input  [31:0] s_wdata,   input [3:0] s_wstrb, input s_wvalid, output s_wready,
    output [1:0]  s_bresp,   output s_bvalid, input s_bready,
    input  [31:0] s_araddr,  input s_arvalid, output s_arready,
    output [31:0] s_rdata,   output [1:0] s_rresp, output s_rvalid, input s_rready
);
    wire        wr_en;  wire [15:0] wr_addr; wire [31:0] wr_data; wire [3:0] wr_strb;
    wire        rd_en;  wire [15:0] rd_addr; reg  [31:0] rd_data;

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

    reg        msip_r;
    reg [63:0] mtime, mtimecmp;
    reg [31:0] div_cnt;

    assign msip = msip_r;
    assign mtip = (mtime >= mtimecmp);

    always @(*) begin
        case (rd_addr)
            16'h0000: rd_data = {31'b0, msip_r};
            16'h4000: rd_data = mtimecmp[31:0];
            16'h4004: rd_data = mtimecmp[63:32];
            16'hBFF8: rd_data = mtime[31:0];
            16'hBFFC: rd_data = mtime[63:32];
            default:  rd_data = 32'b0;
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            msip_r   <= 1'b0;
            mtime    <= 64'd0;
            mtimecmp <= {64{1'b1}};
            div_cnt  <= 32'd0;
        end else begin
            if (div_cnt == TICK_DIV - 1) begin
                div_cnt <= 32'd0;
                mtime   <= mtime + 1'b1;
            end else begin
                div_cnt <= div_cnt + 1'b1;
            end

            if (wr_en) begin
                case (wr_addr)
                    16'h0000: msip_r          <= wr_data[0];
                    16'h4000: mtimecmp[31:0]  <= wr_data;
                    16'h4004: mtimecmp[63:32] <= wr_data;
                    16'hBFF8: mtime[31:0]     <= wr_data;
                    16'hBFFC: mtime[63:32]    <= wr_data;
                    default: ;
                endcase
            end
        end
    end

endmodule
