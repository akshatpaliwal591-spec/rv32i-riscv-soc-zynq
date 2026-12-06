`timescale 1ns / 1ps

module forwarding_unit(
    input [4:0] id_ex_rs1,
    input [4:0] id_ex_rs2,
    input [4:0] ex_mem_rd,
    input ex_mem_reg_write,
    input [4:0] mem_wb_rd,
    input mem_wb_reg_write,
    
    // 00: from register file, 01: forward from EX/MEM, 10: forward from MEM/WB
    output reg [1:0] forward_a,
    output reg [1:0] forward_b
);

    always @(*) begin
        // Default: use register file
        forward_a = 2'b00;
        forward_b = 2'b00;
        
        // Forward A (rs1)
        if (ex_mem_reg_write && (ex_mem_rd != 0) && (ex_mem_rd == id_ex_rs1)) begin
            forward_a = 2'b01; // Forward from EX/MEM
        end else if (mem_wb_reg_write && (mem_wb_rd != 0) && (mem_wb_rd == id_ex_rs1)) begin
            forward_a = 2'b10; // Forward from MEM/WB
        end
        
        // Forward B (rs2)
        if (ex_mem_reg_write && (ex_mem_rd != 0) && (ex_mem_rd == id_ex_rs2)) begin
            forward_b = 2'b01; // Forward from EX/MEM
        end else if (mem_wb_reg_write && (mem_wb_rd != 0) && (mem_wb_rd == id_ex_rs2)) begin
            forward_b = 2'b10; // Forward from MEM/WB
        end
    end

endmodule
