`timescale 1ns / 1ps

// =============================================================
// pwm.v  –  Phase 7: 4-channel PWM, shared period counter
// =============================================================
//  0x00 CTRL      [3:0] channel enable
//  0x04 PERIOD    counter runs 0 .. PERIOD  (PERIOD+1 steps)
//  0x08 PRESCALE  one step every (PRESCALE+1) clocks
//  0x10 DUTY0  0x14 DUTY1  0x18 DUTY2  0x1C DUTY3
//  pwm_out[i] = EN[i] & (counter < DUTY[i])
//  DUTY >= PERIOD+1 -> always high, DUTY = 0 -> always low.
//  New DUTY/PERIOD values take effect at the next period start
//  (shadow registers), so the output never glitches.
// =============================================================

module pwm #(
    parameter NCH = 4
)(
    input              clk,
    input              rst,
    output reg [NCH-1:0] pwm_out,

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

    reg [NCH-1:0] en;
    reg [31:0]    period, prescale, pcnt, cnt;
    reg [31:0]    duty     [0:NCH-1];   // software-visible
    reg [31:0]    duty_act [0:NCH-1];   // in use this period
    reg [31:0]    period_act;

    wire step      = (pcnt == prescale);
    wire wrap      = step && (cnt >= period_act);

    always @(*) begin
        rd_data = 32'b0;
        case (rd_addr)
            8'h00: rd_data = {{(32-NCH){1'b0}}, en};
            8'h04: rd_data = period;
            8'h08: rd_data = prescale;
            8'h0C: rd_data = cnt;
            default:
                if (rd_addr[7:4] == 4'h1 && rd_addr[3:2] < NCH)
                    rd_data = duty[rd_addr[3:2]];
        endcase
    end

    integer i;
    always @(posedge clk) begin
        if (rst) begin
            en <= 0; period <= 32'd0; prescale <= 32'd0; pcnt <= 32'd0; cnt <= 32'd0;
            period_act <= 32'd0; pwm_out <= 0;
            for (i = 0; i < NCH; i = i + 1) begin duty[i] <= 32'd0; duty_act[i] <= 32'd0; end
        end else begin
            pcnt <= step ? 32'd0 : pcnt + 1'b1;
            if (wrap) begin
                cnt        <= 32'd0;
                period_act <= period;
                for (i = 0; i < NCH; i = i + 1) duty_act[i] <= duty[i];
            end else if (step) begin
                cnt <= cnt + 1'b1;
            end

            for (i = 0; i < NCH; i = i + 1)
                pwm_out[i] <= en[i] & (cnt < duty_act[i]);

            if (wr_en) begin
                case (wr_addr)
                    8'h00: en       <= wr_data[NCH-1:0];
                    8'h04: period   <= wr_data;
                    8'h08: prescale <= wr_data;
                    default:
                        if (wr_addr[7:4] == 4'h1 && wr_addr[3:2] < NCH)
                            duty[wr_addr[3:2]] <= wr_data;
                endcase
            end
        end
    end

endmodule
