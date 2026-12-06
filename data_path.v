`timescale 1ns / 1ps

module data_path(
    input clk,
    input rst,
    input [31:0] instruction,
    input [31:0] pc,
    input [5:0] alu_control,
    input jump,
    input beq_control,
    input bneq_control,
    input bgeq_control,
    input blt_control,
    input lb,
    input sw,
    input lui_control,
    input reg_write,
    input [31:0] imm_val,
    
    output beq, bneq, bge, blt
);

    wire [4:0] rs1 = instruction[19:15];
    wire [4:0] rs2 = instruction[24:20];
    wire [4:0] rd  = instruction[11:7];
    
    wire [31:0] read_data1;
    wire [31:0] read_data2;
    wire [31:0] write_data;
    wire [31:0] alu_result;
    wire [31:0] mem_data_out;
    
    // Write Data Multiplexer
    assign write_data = (jump)        ? (pc + 4) : 
                        (lui_control) ? imm_val : 
                        (lb)          ? mem_data_out : 
                                        alu_result;

    // Register File
    register_file rfu (
        .clk(clk),
        .rst(rst),
        .reg_write(reg_write),
        .read_reg_num1(rs1),
        .read_reg_num2(rs2),
        .write_reg_num(rd),
        .write_data(write_data),
        .read_data1(read_data1),
        .read_data2(read_data2)
    );
    
    // ALU
    alu alu_unit(
        .src1(read_data1),
        .src2(read_data2),
        .alu_control(alu_control),
        .imm_val_r(imm_val),
        .shamt(instruction[24:20]), 
        .result(alu_result)
    );
    
    // Data Memory - Address comes from ALU calculation (rs1 + imm)
    data_memory dmu(
        .clk(clk),
        .rst(rst),
        .addr(alu_result),
        .wr_data(read_data2),
        .sw(sw),
        .lb(lb),
        .data_out(mem_data_out)
    );
    
    // Branch condition logic based on ALU comparisons
    assign beq  = (alu_result == 1 && beq_control == 1) ? 1 : 0;
    assign bneq = (alu_result == 1 && bneq_control == 1) ? 1 : 0;
    assign bge  = (alu_result == 1 && bgeq_control == 1) ? 1 : 0;
    assign blt  = (alu_result == 1 && blt_control == 1) ? 1 : 0;

endmodule
