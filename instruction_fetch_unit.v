`timescale 1ns / 1ps

module instruction_fetch_unit(
    input clk,
    input reset,
    input stall,
    input branch_taken,
    input [31:0] branch_target,
    output reg [31:0] pc
);
    
    always @(posedge clk) begin
        if (reset) begin
            pc <= 32'b0;
        end else if (branch_taken) begin
            pc <= branch_target;
        end else if (!stall) begin
            pc <= pc + 4;
        end
    end

endmodule
