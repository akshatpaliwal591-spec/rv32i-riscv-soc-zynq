`timescale 1ns / 1ps

// IF/ID Pipeline Register
module if_id_reg(
    input clk,
    input rst,
    input flush,
    input stall,
    input [31:0] pc_in,
    input [31:0] instr_in,
    output reg [31:0] pc_out,
    output reg [31:0] instr_out
);
    always @(posedge clk) begin
        if (rst) begin
            pc_out <= 32'b0;
            instr_out <= 32'b0;
        end else if (!stall) begin
            if (flush) begin
                pc_out <= 32'b0;
                instr_out <= 32'b0;
            end else begin
                pc_out <= pc_in;
                instr_out <= instr_in;
            end
        end
    end
endmodule

// ID/EX Pipeline Register
module id_ex_reg(
    input clk,
    input rst,
    input flush,
    input stall,
    
    // Control Signals
    input [5:0] alu_control_in,
    input lb_in,
    input sw_in,
    input lui_control_in,
    input auipc_en_in,
    input jump_in,
    input jalr_en_in,
    input beq_control_in,
    input bneq_control_in,
    input bgeq_control_in,
    input blt_control_in,
    input bltu_control_in,
    input bgeu_control_in,
    input reg_write_in,
    input mem_to_reg_in,
    // Phase 5: CSR signals
    input        csr_en_in,
    input  [1:0] csr_op_in,
    input [11:0] csr_addr_in,
    input        csr_use_imm_in,
    input [31:0] csr_rdata_in,   // old CSR value read in ID (for rd writeback)
    input        mret_en_in,
    input        ecall_en_in,
    
    // Data Signals
    input [31:0] pc_in,
    input [31:0] read_data1_in,
    input [31:0] read_data2_in,
    input [31:0] imm_val_in,
    input [4:0] rs1_in,
    input [4:0] rs2_in,
    input [4:0] rd_in,
    input [2:0] store_width_in,   // funct3 for load/store width and sign extension
    
    // Control Signals Out
    output reg [5:0] alu_control_out,
    output reg lb_out,
    output reg sw_out,
    output reg lui_control_out,
    output reg auipc_en_out,
    output reg jump_out,
    output reg jalr_en_out,
    output reg beq_control_out,
    output reg bneq_control_out,
    output reg bgeq_control_out,
    output reg blt_control_out,
    output reg bltu_control_out,
    output reg bgeu_control_out,
    output reg reg_write_out,
    output reg mem_to_reg_out,
    // Phase 5: CSR signals
    output reg        csr_en_out,
    output reg  [1:0] csr_op_out,
    output reg [11:0] csr_addr_out,
    output reg        csr_use_imm_out,
    output reg [31:0] csr_rdata_out,
    output reg        mret_en_out,
    output reg        ecall_en_out,
    
    // Data Signals Out
    output reg [31:0] pc_out,
    output reg [31:0] read_data1_out,
    output reg [31:0] read_data2_out,
    output reg [31:0] imm_val_out,
    output reg [4:0] rs1_out,
    output reg [4:0] rs2_out,
    output reg [4:0] rd_out,
    output reg [2:0] store_width_out  // funct3 passed to MEM stage
);
    always @(posedge clk) begin
        if (rst) begin
            alu_control_out  <= 6'b0;
            lb_out           <= 1'b0;
            sw_out           <= 1'b0;
            lui_control_out  <= 1'b0;
            auipc_en_out     <= 1'b0;
            jump_out         <= 1'b0;
            jalr_en_out      <= 1'b0;
            beq_control_out  <= 1'b0;
            bneq_control_out <= 1'b0;
            bgeq_control_out <= 1'b0;
            blt_control_out  <= 1'b0;
            bltu_control_out <= 1'b0;
            bgeu_control_out <= 1'b0;
            reg_write_out    <= 1'b0;
            mem_to_reg_out   <= 1'b0;
            csr_en_out       <= 1'b0;
            csr_op_out       <= 2'b0;
            csr_addr_out     <= 12'b0;
            csr_use_imm_out  <= 1'b0;
            csr_rdata_out    <= 32'b0;
            mret_en_out      <= 1'b0;
            ecall_en_out     <= 1'b0;
            
            pc_out           <= 32'b0;
            read_data1_out   <= 32'b0;
            read_data2_out   <= 32'b0;
            imm_val_out      <= 32'b0;
            rs1_out          <= 5'b0;
            rs2_out          <= 5'b0;
            rd_out           <= 5'b0;
            store_width_out  <= 3'b010; // default word
        end else if (!stall) begin
            if (flush) begin
                alu_control_out  <= 6'b0;
                lb_out           <= 1'b0;
                sw_out           <= 1'b0;
                lui_control_out  <= 1'b0;
                auipc_en_out     <= 1'b0;
                jump_out         <= 1'b0;
                jalr_en_out      <= 1'b0;
                beq_control_out  <= 1'b0;
                bneq_control_out <= 1'b0;
                bgeq_control_out <= 1'b0;
                blt_control_out  <= 1'b0;
                bltu_control_out <= 1'b0;
                bgeu_control_out <= 1'b0;
                reg_write_out    <= 1'b0;
                mem_to_reg_out   <= 1'b0;
                csr_en_out       <= 1'b0;
                csr_op_out       <= 2'b0;
                csr_addr_out     <= 12'b0;
                csr_use_imm_out  <= 1'b0;
                csr_rdata_out    <= 32'b0;
                mret_en_out      <= 1'b0;
                ecall_en_out     <= 1'b0;
                
                pc_out           <= 32'b0;
                read_data1_out   <= 32'b0;
                read_data2_out   <= 32'b0;
                imm_val_out      <= 32'b0;
                rs1_out          <= 5'b0;
                rs2_out          <= 5'b0;
                rd_out           <= 5'b0;
                store_width_out  <= 3'b010;
            end else begin
                alu_control_out  <= alu_control_in;
                lb_out           <= lb_in;
                sw_out           <= sw_in;
                lui_control_out  <= lui_control_in;
                auipc_en_out     <= auipc_en_in;
                jump_out         <= jump_in;
                jalr_en_out      <= jalr_en_in;
                beq_control_out  <= beq_control_in;
                bneq_control_out <= bneq_control_in;
                bgeq_control_out <= bgeq_control_in;
                blt_control_out  <= blt_control_in;
                bltu_control_out <= bltu_control_in;
                bgeu_control_out <= bgeu_control_in;
                reg_write_out    <= reg_write_in;
                mem_to_reg_out   <= mem_to_reg_in;
                csr_en_out       <= csr_en_in;
                csr_op_out       <= csr_op_in;
                csr_addr_out     <= csr_addr_in;
                csr_use_imm_out  <= csr_use_imm_in;
                csr_rdata_out    <= csr_rdata_in;
                mret_en_out      <= mret_en_in;
                ecall_en_out     <= ecall_en_in;
                
                pc_out           <= pc_in;
                read_data1_out   <= read_data1_in;
                read_data2_out   <= read_data2_in;
                imm_val_out      <= imm_val_in;
                rs1_out          <= rs1_in;
                rs2_out          <= rs2_in;
                rd_out           <= rd_in;
                store_width_out  <= store_width_in;
            end
        end
    end
endmodule

// EX/MEM Pipeline Register
module ex_mem_reg(
    input clk,
    input rst,
    input stall,
    
    // Control Signals
    input lb_in,
    input sw_in,
    input [2:0] store_width_in,   // funct3 for load/store width and sign extension
    input reg_write_in,
    input mem_to_reg_in,
    // Phase 5: CSR signals
    input        csr_en_in,
    input  [1:0] csr_op_in,
    input [11:0] csr_addr_in,
    input [31:0] csr_wdata_in,   // computed new CSR value
    input [31:0] csr_rdata_in,   // old CSR value (for rd)
    input        mret_en_in,
    
    // Data Signals
    input [31:0] alu_result_in,
    input [31:0] read_data2_in,
    input [4:0] rd_in,
    
    // Control Signals Out
    output reg lb_out,
    output reg sw_out,
    output reg [2:0] store_width_out,
    output reg reg_write_out,
    output reg mem_to_reg_out,
    // Phase 5: CSR signals
    output reg        csr_en_out,
    output reg  [1:0] csr_op_out,
    output reg [11:0] csr_addr_out,
    output reg [31:0] csr_wdata_out,
    output reg [31:0] csr_rdata_out,
    output reg        mret_en_out,
    
    // Data Signals Out
    output reg [31:0] alu_result_out,
    output reg [31:0] read_data2_out,
    output reg [4:0] rd_out
);
    always @(posedge clk) begin
        if (rst) begin
            lb_out          <= 1'b0;
            sw_out          <= 1'b0;
            store_width_out <= 3'b010;  // default to word
            reg_write_out   <= 1'b0;
            mem_to_reg_out  <= 1'b0;
            csr_en_out      <= 1'b0;
            csr_op_out      <= 2'b0;
            csr_addr_out    <= 12'b0;
            csr_wdata_out   <= 32'b0;
            csr_rdata_out   <= 32'b0;
            mret_en_out     <= 1'b0;
            
            alu_result_out  <= 32'b0;
            read_data2_out  <= 32'b0;
            rd_out          <= 5'b0;
        end else if (!stall) begin
            lb_out          <= lb_in;
            sw_out          <= sw_in;
            store_width_out <= store_width_in;
            reg_write_out   <= reg_write_in;
            mem_to_reg_out  <= mem_to_reg_in;
            csr_en_out      <= csr_en_in;
            csr_op_out      <= csr_op_in;
            csr_addr_out    <= csr_addr_in;
            csr_wdata_out   <= csr_wdata_in;
            csr_rdata_out   <= csr_rdata_in;
            mret_en_out     <= mret_en_in;
            
            alu_result_out  <= alu_result_in;
            read_data2_out  <= read_data2_in;
            rd_out          <= rd_in;
        end
    end
endmodule

// MEM/WB Pipeline Register
module mem_wb_reg(
    input clk,
    input rst,
    input stall,
    
    // Control Signals
    input reg_write_in,
    input mem_to_reg_in,
    // Phase 5: CSR signals
    input        csr_en_in,
    input [11:0] csr_addr_in,
    input [31:0] csr_wdata_in,
    input [31:0] csr_rdata_in,
    input        mret_en_in,
    
    // Data Signals
    input [31:0] mem_data_in,
    input [31:0] alu_result_in,
    input [4:0] rd_in,
    input [2:0] store_width_in,
    
    // Control Signals Out
    output reg reg_write_out,
    output reg mem_to_reg_out,
    // Phase 5: CSR signals
    output reg        csr_en_out,
    output reg [11:0] csr_addr_out,
    output reg [31:0] csr_wdata_out,
    output reg [31:0] csr_rdata_out,
    output reg        mret_en_out,
    
    // Data Signals Out
    output reg [31:0] mem_data_out,
    output reg [31:0] alu_result_out,
    output reg [4:0] rd_out,
    output reg [2:0] store_width_out
);
    always @(posedge clk) begin
        if (rst) begin
            reg_write_out  <= 1'b0;
            mem_to_reg_out <= 1'b0;
            csr_en_out     <= 1'b0;
            csr_addr_out   <= 12'b0;
            csr_wdata_out  <= 32'b0;
            csr_rdata_out  <= 32'b0;
            mret_en_out    <= 1'b0;
            
            mem_data_out   <= 32'b0;
            alu_result_out <= 32'b0;
            rd_out         <= 5'b0;
            store_width_out <= 3'b010;
        end else if (!stall) begin
            reg_write_out  <= reg_write_in;
            mem_to_reg_out <= mem_to_reg_in;
            csr_en_out     <= csr_en_in;
            csr_addr_out   <= csr_addr_in;
            csr_wdata_out  <= csr_wdata_in;
            csr_rdata_out  <= csr_rdata_in;
            mret_en_out    <= mret_en_in;
            
            mem_data_out   <= mem_data_in;
            alu_result_out <= alu_result_in;
            rd_out         <= rd_in;
            store_width_out <= store_width_in;
        end
    end
endmodule
