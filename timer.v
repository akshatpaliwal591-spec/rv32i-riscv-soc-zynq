`timescale 1ns / 1ps

// =============================================================
// timer.v  –  Phase 7: 32-bit down-counting timer with prescaler
// =============================================================
//  0x00 CTRL      [0] EN  [1] AUTO_RELOAD  [2] IE
//  0x04 LOAD      reload value          (period = (LOAD+1) ticks)
//  0x08 COUNT     current value (write sets it)
//  0x0C PRESCALE  one tick every (PRESCALE+1) clocks
//  0x10 STATUS    [0] EXPIRED (W1C)
//  On a tick with COUNT == 0: EXPIRED <= 1, then COUNT <= LOAD
//  (AUTO_RELOAD) or EN <= 0 (one-shot).   irq = IE & EXPIRED
// =============================================================

module timer (
    input         clk,
    input         rst,
    output        irq,

    input  [31:0] s_awaddr,  input s_awvalid, output s_awready,
    input  [31:0] s_wdata,   input [3:0] s_wstrb, input s_wvalid, output s_wready,
    output [1:0]  s_bresp,   output s_bvalid, input s_bready,
    input  [31:0] s_araddr,  input s_arvalid, output s_arready,
    output [31:0] s_rdata,   output [1:0] s_rresp, output s_rvalid, input s_rready
);
    wire        wr_en;  wire [7:0] wr_addr; wire [31:0] wr_data; wire [3:0] wr_strb;
    wire        rd_en;  wire [7:0] rd_addr; reg  [31:0] rd_data;

    axil_regif #(.AW(8)) regif (
        .clk(clk), .rst(rst),
        .s_awaddr(s_awaddr), .s_awvalid(s_awvalid), .s_awready(s_awready),
        .s_wdata(s_wdata), .s_wstrb(s_wstrb), .s_wvalid(s_wvalid), .s_wready(s_wready),
        .s_bresp(s_bresp), .s_bvalid(s_bvalid), .s_bready(s_bready),
        .s_araddr(s_araddr), .s_arvalid(s_arvalid), .s_arready(s_arready),
        .s_rdata(s_rdata), .s_rresp(s_rresp), .s_rvalid(s_rvalid), .s_rready(s_rready),
        .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data), .wr_strb(wr_strb),
        .rd_en(rd_en), .rd_addr(rd_addr), .rd_data(rd_data)
    );

    reg        en, autoreload, ie, expired;
    reg [31:0] load, count, prescale, pcnt;

    wire tick = en && (pcnt == prescale);

    always @(*) begin
        case (rd_addr)
            8'h00: rd_data = {29'b0, ie, autoreload, en};
            8'h04: rd_data = load;
            8'h08: rd_data = count;
            8'h0C: rd_data = prescale;
            8'h10: rd_data = {31'b0, expired};
            default: rd_data = 32'b0;
        endcase
    end

    assign irq = ie & expired;

    always @(posedge clk) begin
        if (rst) begin
            en <= 1'b0; autoreload <= 1'b0; ie <= 1'b0; expired <= 1'b0;
            load <= 32'b0; count <= 32'b0; prescale <= 32'b0; pcnt <= 32'b0;
        end else begin
            // ---- counting ----
            if (!en)        pcnt <= 32'b0;
            else if (tick)  pcnt <= 32'b0;
            else            pcnt <= pcnt + 1'b1;

            if (tick) begin
                if (count == 32'b0) begin
                    expired <= 1'b1;
                    if (autoreload) count <= load;
                    else            en    <= 1'b0;
                end else begin
                    count <= count - 1'b1;
                end
            end

            // ---- register writes (win over the counter) ----
            if (wr_en) begin
                case (wr_addr)
                    8'h00: begin en <= wr_data[0]; autoreload <= wr_data[1]; ie <= wr_data[2]; end
                    8'h04: load     <= wr_data;
                    8'h08: count    <= wr_data;
                    8'h0C: prescale <= wr_data;
                    8'h10: if (wr_data[0]) expired <= 1'b0;
                    default: ;
                endcase
            end
        end
    end

endmodule
