`timescale 1ns / 1ps

module register_file(
    input clk,
    input rst,
    input reg_write,
    input [4:0] read_reg_num1,
    input [4:0] read_reg_num2,
    input [4:0] write_reg_num,
    input [31:0] write_data,
    output [31:0] read_data1,
    output [31:0] read_data2
);

    reg [31:0] reg_mem [31:0];
    integer i;

    always @(posedge clk) begin
        if (rst) begin
            for(i = 0; i < 32; i = i + 1)
                reg_mem[i] <= 32'b0;
        end else if (reg_write && write_reg_num != 5'b0) begin
            reg_mem[write_reg_num] <= write_data;
        end
    end

    // Register 0 is hardwired to 0. Internal forwarding added.
    assign read_data1 = (read_reg_num1 == 5'b0) ? 32'b0 : 
                        (reg_write && read_reg_num1 == write_reg_num) ? write_data : 
                        reg_mem[read_reg_num1];
                        
    assign read_data2 = (read_reg_num2 == 5'b0) ? 32'b0 : 
                        (reg_write && read_reg_num2 == write_reg_num) ? write_data : 
                        reg_mem[read_reg_num2];

endmodule
