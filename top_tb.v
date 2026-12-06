`timescale 1ns / 1ps


module top_tb(
    );
    
    reg clk;
    reg reset;
    reg [4:0] address;
    reg [31:0] instruction_code;
    reg [7:0] instruction_code_2;
    reg [31:0] data_in_top;
    reg wr_en;
     
     top_riscv dut(clk,reset);


     
   initial begin
    $dumpfile("processor_sim.vcd");
    $dumpvars(0, top_tb);
    clk = 0;
end

// Clock generation
always #10 clk = ~clk;

// Test sequence and finish
initial begin
    #10000;
    $display("Simulation complete");
    $finish;
end
            

   initial
    begin
        reset = 1'b1;
        #100;
        reset = 1'b0;
     end
     
        


endmodule
