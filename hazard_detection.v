`timescale 1ns / 1ps

module hazard_detection(
    input [4:0] if_id_rs1,
    input [4:0] if_id_rs2,
    input [4:0] id_ex_rd,
    input id_ex_lb,
    input branch_taken, // from EX stage (flush IF/ID and ID/EX)
    input jump_taken,   // from EX stage (flush IF/ID and ID/EX)
    
    output reg pc_stall,
    output reg if_id_stall,
    output reg if_id_flush,
    output reg id_ex_flush
);

    always @(*) begin
        // Defaults
        pc_stall = 0;
        if_id_stall = 0;
        if_id_flush = 0;
        id_ex_flush = 0;
        
        // Control hazard (Branch/Jump taken)
        // Assuming branch resolution is in EX stage.
        // We need to flush the instructions that followed the branch into IF and ID stages.
        if (branch_taken || jump_taken) begin
            if_id_flush = 1;
            id_ex_flush = 1;
        end 
        // Data hazard (Load-use)
        else if (id_ex_lb && ((id_ex_rd == if_id_rs1) || (id_ex_rd == if_id_rs2))) begin
            // Stall PC and IF/ID, insert bubble in ID/EX
            pc_stall = 1;
            if_id_stall = 1;
            id_ex_flush = 1;
        end
    end

endmodule
