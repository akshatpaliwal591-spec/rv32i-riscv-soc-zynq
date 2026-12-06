`timescale 1ns / 1ps

module instruction_memory(
    input clk,
    input [31:0] pc,                    
    input reset,                        
    output [31:0] instruction_code      
);
    
    reg [7:0] memory [1023:0]; // 1KB memory, byte addressable
    integer i;

    initial begin
        for (i = 0; i < 1024; i = i + 1)
            memory[i] = 8'b0;
        // Load the instructions from hex file
        $readmemh("instruction.hex", memory);
    end
    
    // INSTRUCTION FETCHING FROM THE MEMORY (Little Endian)
    // The RISC-V PC always points to the first byte of the instruction
    assign instruction_code = {memory[pc+3], memory[pc+2], memory[pc+1], memory[pc]}; 
    
endmodule
