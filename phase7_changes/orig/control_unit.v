`timescale 1ns / 1ps

// =============================================================
// control_unit.v  –  Phase 5: added Zicsr + MRET + ECALL
// =============================================================
module control_unit(
    input reset,                    // Reset signal
    input [6:0] funct7,            // function 7 field
    input [2:0] funct3,            // function 3 field
    input [6:0] opcode,            // opcode field
    input [11:0] csr_addr_field,   // instruction[31:20] for CSR address
    output reg [5:0] alu_control,   // ALU control
    output reg lb,                  // Load enable
    output reg mem_to_reg,          // Memory to register
    output reg bneq_control,        // Branch not equal
    output reg beq_control,         // Branch equal
    output reg bgeq_control,        // Branch greater/equal (signed)
    output reg blt_control,         // Branch less than (signed)
    output reg bltu_control,        // Branch less than unsigned
    output reg bgeu_control,        // Branch greater/equal unsigned
    output reg jump,                // Jump (JAL)
    output reg jalr_en,             // Indirect jump (JALR)
    output reg sw,                  // Store word
    output reg reg_write,           // Register write enable
    output reg lui_control,         // Load upper immediate
    output reg auipc_en,            // Add upper immediate to PC
    // ── Phase 5: Zicsr extension ──────────────────────────────
    output reg csr_en,              // CSR instruction active
    output reg [1:0] csr_op,        // 01=WRITE 10=SET 11=CLEAR
    output reg csr_use_imm,         // 1=use zimm (rs1 field as 5-bit imm)
    output reg mret_en,             // MRET instruction
    output reg ecall_en             // ECALL instruction
);

    // Default values for all control signals
    always @(*) begin
        // Default (no operation)
        alu_control   = 6'b0;
        lb            = 0;
        mem_to_reg    = 0;
        bneq_control  = 0;
        beq_control   = 0;
        bgeq_control  = 0;
        blt_control   = 0;
        bltu_control  = 0;
        bgeu_control  = 0;
        jump          = 0;
        jalr_en       = 0;
        sw            = 0;
        reg_write     = 0;
        lui_control   = 0;
        auipc_en      = 0;
        // Phase 5 defaults
        csr_en        = 0;
        csr_op        = 2'b00;
        csr_use_imm   = 0;
        mret_en       = 0;
        ecall_en      = 0;

        if (reset) begin
            // All signals stay at default zeros on reset
        end else begin
            case (opcode)
                // R‑type instructions
                7'b0110011: begin
                    reg_write = 1;
                    case (funct3)
                        3'b000: alu_control = (funct7 == 7'b0000000) ? 6'b000001 : // ADD
                                         (funct7 == 7'b0100000) ? 6'b000010 : 6'b0; // SUB
                        3'b001: alu_control = (funct7 == 7'b0000000) ? 6'b000011 : 6'b0; // SLL
                        3'b010: alu_control = (funct7 == 7'b0000000) ? 6'b000100 : 6'b0; // SLT
                        3'b011: alu_control = (funct7 == 7'b0000000) ? 6'b000101 : 6'b0; // SLTU
                        3'b100: alu_control = (funct7 == 7'b0000000) ? 6'b000110 : 6'b0; // XOR
                        3'b101: alu_control = (funct7 == 7'b0000000) ? 6'b000111 : // SRL
                                         (funct7 == 7'b0100000) ? 6'b001000 : 6'b0; // SRA
                        3'b110: alu_control = (funct7 == 7'b0000000) ? 6'b001001 : 6'b0; // OR
                        3'b111: alu_control = (funct7 == 7'b0000000) ? 6'b001010 : 6'b0; // AND
                        default: alu_control = 6'b0;
                    endcase
                end
                // I‑type ALU immediate
                7'b0010011: begin
                    reg_write = 1;
                    case (funct3)
                        3'b000: alu_control = 6'b001011; // ADDI
                        3'b001: alu_control = 6'b001100; // SLLI
                        3'b010: alu_control = 6'b100011; // SLTI (signed - fixed in alu.v, Phase 6)
                        3'b011: alu_control = 6'b100100; // SLTIU
                        3'b100: alu_control = 6'b001111; // XORI
                        3'b101: alu_control = (funct7 == 7'b0000000) ? 6'b010000 : // SRLI
                                         (funct7 == 7'b0100000) ? 6'b010010 : 6'b0; // SRAI (Phase 6: own ALU code, uses shamt)
                        3'b110: alu_control = 6'b010001; // ORI
                        3'b111: alu_control = 6'b001110; // ANDI
                        default: alu_control = 6'b0;
                    endcase
                end
                // Load instructions (LW, LH, LB, etc.)
                // FIX: Use ADDI ALU path (6'b001011) to compute: addr = rs1 + sign_extend(imm)
                // This is the correct RISC-V effective address calculation.
                7'b0000011: begin
                    mem_to_reg = 1;
                    lb = 1;
                    reg_write = 1;
                    alu_control = 6'b001011; // ADDI: addr = rs1 + imm
                end
                // Store instructions (SW, SH, SB)
                // FIX: Use ADDI ALU path (6'b001011) to compute: addr = rs1 + sign_extend(imm)
                // The 'sw' signal enables the write; the ALU just computes the address.
                7'b0100011: begin
                    sw = 1;
                    reg_write = 0;
                    alu_control = 6'b001011; // ADDI: addr = rs1 + imm (all store widths)
                end
                // Branch instructions
                7'b1100011: begin
                    reg_write = 0;
                    case (funct3)
                        3'b000: begin beq_control = 1;  alu_control = 6'b011011; end // BEQ
                        3'b001: begin bneq_control = 1; alu_control = 6'b011100; end // BNE
                        3'b100: begin blt_control = 1;  alu_control = 6'b100000; end // BLT (signed)
                        3'b101: begin bgeq_control = 1; alu_control = 6'b011111; end // BGE (signed)
                        3'b110: begin bltu_control = 1; alu_control = 6'b100110; end // BLTU (unsigned)
                        3'b111: begin bgeu_control = 1; alu_control = 6'b100111; end // BGEU (unsigned)
                        default: ;
                    endcase
                end
                // LUI
                7'b0110111: begin
                    lui_control = 1;
                    reg_write = 1;
                end
                // AUIPC (add upper immediate to PC)
                7'b0010111: begin
                    auipc_en  = 1;
                    reg_write = 1;
                end
                // JAL (jump and link)
                7'b1101111: begin
                    jump = 1;
                    reg_write = 1;
                end
                // JALR (indirect jump and link)
                7'b1100111: begin
                    jalr_en   = 1;
                    reg_write = 1;
                    alu_control = 6'b001011; // ADDI: target = rs1 + sign_ext(imm)
                end
                // ── SYSTEM instructions: Zicsr + ECALL + MRET ──────────────
                // INTERVIEW POINT:
                //   opcode 7'b1110011 covers all SYSTEM instructions.
                //   funct3=0 → ECALL/EBREAK/MRET (privileged)
                //   funct3≠0 → Zicsr (CSRRW, CSRRS, CSRRC and their I variants)
                //   For CSR instructions: funct3[2] distinguishes register (0)
                //   from immediate (1) variants; funct3[1:0] gives the op.
                7'b1110011: begin
                    if (funct3 == 3'b000) begin
                        // Privileged: ECALL or MRET
                        // MRET: instr[31:20] = 12'b001100000010
                        if (csr_addr_field == 12'h302) begin
                            mret_en   = 1;
                            reg_write = 0;
                        end else begin
                            // ECALL (and EBREAK treated as ECALL for simplicity)
                            ecall_en  = 1;
                            reg_write = 0;
                        end
                    end else begin
                        // Zicsr: CSR read/modify/write
                        csr_en      = 1;
                        reg_write   = 1;        // always write old CSR value to rd
                        csr_use_imm = funct3[2]; // funct3[2]=1 for immediate variants
                        case (funct3[1:0])
                            2'b01: csr_op = 2'b01; // CSRRW / CSRRWI: WRITE
                            2'b10: csr_op = 2'b10; // CSRRS / CSRRSI: SET
                            2'b11: csr_op = 2'b11; // CSRRC / CSRRCI: CLEAR
                            default: csr_op = 2'b00;
                        endcase
                    end
                end
                default: begin
                    // Keep defaults (zeros)
                end
            endcase
        end
    end

endmodule
