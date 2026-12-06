`timescale 1ns / 1ps

// =============================================================
// gpio.v  –  Phase 7: 8-bit GPIO with edge-triggered interrupts
// =============================================================
//  0x00 OUT       R/W  output pins
//  0x04 IN        R    input pins (2-flop synchronised)
//  0x08 IRQ_EN    R/W  per-pin interrupt enable
//  0x0C IRQ_PEND  R/W1C per-pin edge seen (write 1 to clear)
//  0x10 IRQ_EDGE  R/W  0 = rising edge, 1 = falling edge
//  irq = |(IRQ_PEND & IRQ_EN)
// =============================================================

module gpio (
    input             clk,
    input             rst,
    output reg [7:0]  gpio_out,
    input      [7:0]  gpio_in,
    output            irq,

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

    reg [7:0] in_s1, in_s2, in_prev;
    reg [7:0] irq_en, irq_pend, irq_edge;

    wire [7:0] rise = in_s2 & ~in_prev;
    wire [7:0] fall = ~in_s2 & in_prev;
    wire [7:0] hit  = (rise & ~irq_edge) | (fall & irq_edge);

    always @(*) begin
        case (rd_addr)
            8'h00: rd_data = {24'b0, gpio_out};
            8'h04: rd_data = {24'b0, in_s2};
            8'h08: rd_data = {24'b0, irq_en};
            8'h0C: rd_data = {24'b0, irq_pend};
            8'h10: rd_data = {24'b0, irq_edge};
            default: rd_data = 32'b0;
        endcase
    end

    assign irq = |(irq_pend & irq_en);

    always @(posedge clk) begin
        if (rst) begin
            gpio_out <= 8'h00;
            in_s1    <= 8'h00;
            in_s2    <= 8'h00;
            in_prev  <= 8'h00;
            irq_en   <= 8'h00;
            irq_pend <= 8'h00;
            irq_edge <= 8'h00;
        end else begin
            in_s1   <= gpio_in;
            in_s2   <= in_s1;
            in_prev <= in_s2;
            // set has priority over a simultaneous W1C so no edge is lost
            irq_pend <= (irq_pend & ~((wr_en && wr_addr == 8'h0C) ? wr_data[7:0] : 8'h00)) | hit;
            if (wr_en) begin
                case (wr_addr)
                    8'h00: gpio_out <= wr_data[7:0];
                    8'h08: irq_en   <= wr_data[7:0];
                    8'h10: irq_edge <= wr_data[7:0];
                    default: ;
                endcase
            end
        end
    end

endmodule
