// Backup of original data_path (single‑cycle) before pipeline conversion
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

    // ... (original single‑cycle logic) ...

endmodule
