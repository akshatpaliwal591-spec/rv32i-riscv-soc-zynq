`timescale 1ns / 1ps

module data_memory(
    input clk,
    input rst,
    input [31:0] addr,
    input [31:0] wr_data,
    input sw, // store word
    input lb, // load word (or byte, but treated as word for now)
    output [31:0] data_out
);
    // 1KB Data Memory (256 words x 32 bits)
    reg [31:0] data_mem [255:0];
    
    // Address is byte-addressable, but memory is word-addressable
    wire [29:0] word_addr = addr[31:2];
    
    integer i;
    
    always @(posedge clk) begin
        if (rst) begin
            for(i = 0; i < 256; i = i + 1)
                data_mem[i] <= 32'b0;
        end else if (sw) begin
            data_mem[word_addr] <= wr_data;
        end
    end
    
    assign data_out = (lb) ? data_mem[word_addr] : 32'b0;
    
endmodule
