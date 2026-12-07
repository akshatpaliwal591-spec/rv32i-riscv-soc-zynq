`timescale 1ns / 1ps

// =============================================================
// top_riscv.v  –  Phase 5: CSR datapath + Trap/Interrupt FSM
//                 Phase 7: precise traps in EX, CLINT/PLIC interrupts,
//                          EBREAK / illegal instruction, valid bits
// =============================================================
// KEY ADDITIONS (Phase 5):
//   1. Instantiates csr_file (CSR register file)
//   2. CSR read happens in ID stage (combinational)
//   3. CSR write-value computed in EX stage (using forwarded rs1)
//   4. CSR write-back to register file: old CSR value → rd (WB)
//   5. Trap FSM: on exception/interrupt flush pipeline + redirect PC
//   6. MRET: restore PC from mepc
// =============================================================

module top_riscv #(
    parameter IMEM_INIT_FILE = "instruction.hex",  // "" on FPGA: loaded over AXI
    parameter IMEM_AW        = 12                  // Phase 8: 2^12 words = 16 KB
)(
    input clk,
    input reset,
    
    // External Memory Interface (to AXI master)
    output [31:0] mem_addr,
    output [31:0] mem_wr_data,
    output        mem_sw,
    output        mem_lb,
    output [3:0]  mem_wstrb,         // 4-bit write strobe for AXI
    input  [31:0] mem_rd_data,
    input         mem_stall,

    // Phase 7: standard machine interrupt lines (CLINT / PLIC)
    input         irq_msip,          // software  interrupt (CLINT msip)
    input         irq_mtip,          // timer     interrupt (CLINT mtime >= mtimecmp)
    input         irq_meip,          // external  interrupt (PLIC)

    // Phase 6: instruction-memory load port + debug
    input         imem_we,
    input  [IMEM_AW-1:0] imem_waddr, // word address
    input  [31:0] imem_wdata,

    // Phase 8: data-side IMEM port (imem_bridge on the AXI bus)
    input  [IMEM_AW-1:0] imem_d_addr,
    output [31:0]        imem_d_rdata,
    input                imem_d_we,
    input  [31:0]        imem_d_wdata,
    output [31:0] dbg_pc             // current fetch PC
);
    
    // -------------------------------------------------------------------------
    // IF Stage Signals
    // -------------------------------------------------------------------------
    wire [31:0] pc_IF;
    wire [31:0] instruction_IF;
    wire stall_pc;
    wire branch_taken_EX;
    wire [31:0] branch_target_EX;

    // Phase 7: traps and MRET are resolved in EX (see the trap logic at the
    // bottom of this file and phase7_changes/DESIGN.md)
    wire        trap_flush;           // take a trap now (EX instruction killed)
    wire        mret_flush;           // execute MRET now (redirect to mepc)
    wire        sys_wait;             // trap/MRET waits for older CSR writes
    wire        kill_EX;              // EX instruction becomes a bubble
    wire [31:0] trap_pc;              // mtvec (direct or vectored)
    wire [31:0] mepc_out_wire;        // mepc:  MRET redirect destination
    wire [31:0] mret_pc = mepc_out_wire;

    // Combined stall (AXI backpressure, load-use, waiting trap/MRET)
    wire combined_pc_stall = stall_pc | mem_stall | sys_wait;

    // PC source mux: trap > mret > branch > normal
    wire        use_trap    = trap_flush;
    wire        use_mret    = mret_flush & ~trap_flush;
    wire        use_branch  = branch_taken_EX & ~trap_flush & ~mret_flush;
    wire [31:0] pc_next_override = use_trap   ? trap_pc      :
                                   use_mret   ? mret_pc      :
                                   use_branch ? branch_target_EX :
                                                32'b0;
    wire take_override = use_trap | use_mret | use_branch;

    instruction_fetch_unit ifu(
        .clk(clk),
        .reset(reset),
        .stall(combined_pc_stall),
        .branch_taken(take_override),
        .branch_target(pc_next_override),
        .pc(pc_IF)
    );

    instruction_memory #(
        .AW(IMEM_AW),
        .INIT_FILE(IMEM_INIT_FILE)
    ) imu (
        .clk(clk),
        .pc(pc_IF),
        .instruction_code(instruction_IF),
        .we(imem_we),
        .waddr(imem_waddr),
        .wdata(imem_wdata),
        .d_addr(imem_d_addr),
        .d_rdata(imem_d_rdata),
        .d_we(imem_d_we),
        .d_wdata(imem_d_wdata)
    );

    assign dbg_pc = pc_IF;

    // -------------------------------------------------------------------------
    // IF/ID Pipeline Register
    // -------------------------------------------------------------------------
    wire [31:0] pc_ID;
    wire [31:0] instruction_ID;
    wire if_id_stall;
    wire if_id_flush;
    
    // Phase 7: a trap/MRET flush must win over the load-use stall (if_id_reg
    // gives stall priority), otherwise a stale instruction survives (bug T4).
    wire combined_if_id_stall = (if_id_stall | mem_stall | sys_wait) & ~(trap_flush | mret_flush);
    wire combined_if_id_flush = if_id_flush | trap_flush | mret_flush;

    if_id_reg if_id(
        .clk(clk),
        .rst(reset),
        .flush(combined_if_id_flush),
        .stall(combined_if_id_stall),
        .pc_in(pc_IF),
        .instr_in(instruction_IF),
        .pc_out(pc_ID),
        .instr_out(instruction_ID)
    );

    // -------------------------------------------------------------------------
    // ID Stage Signals
    // -------------------------------------------------------------------------
    wire [4:0] rs1_ID = instruction_ID[19:15];
    wire [4:0] rs2_ID = instruction_ID[24:20];
    wire [4:0] rd_ID  = instruction_ID[11:7];
    
    wire [5:0] alu_control_ID;
    wire lb_ID, sw_ID, mem_to_reg_ID, reg_write_ID, jump_ID, jalr_en_ID, lui_control_ID, auipc_en_ID;
    wire beq_control_ID, bneq_control_ID, bgeq_control_ID, blt_control_ID;
    wire bltu_control_ID, bgeu_control_ID;
    // funct3 from instruction — used to derive store/load width and sign ext
    wire [2:0] store_width_ID = instruction_ID[14:12]; // full funct3
    // Phase 5: CSR control signals
    wire       csr_en_ID;
    wire [1:0] csr_op_ID;
    wire       csr_use_imm_ID;
    wire       mret_en_ID;
    wire       ecall_en_ID;
    wire       ebreak_en_ID;          // Phase 7
    wire       illegal_ID;            // Phase 7
    wire [11:0] csr_addr_ID = instruction_ID[31:20];  // CSR address field

    control_unit cu(
        .reset(reset),
        .funct7(instruction_ID[31:25]),
        .funct3(instruction_ID[14:12]),
        .opcode(instruction_ID[6:0]),
        .csr_addr_field(csr_addr_ID),
        .rs1_rd_nonzero(|{instruction_ID[19:15], instruction_ID[11:7]}),
        .alu_control(alu_control_ID),
        .lb(lb_ID),
        .mem_to_reg(mem_to_reg_ID),
        .bneq_control(bneq_control_ID),
        .beq_control(beq_control_ID),
        .bgeq_control(bgeq_control_ID),
        .blt_control(blt_control_ID),
        .bltu_control(bltu_control_ID),
        .bgeu_control(bgeu_control_ID),
        .jump(jump_ID),
        .jalr_en(jalr_en_ID),
        .sw(sw_ID),
        .reg_write(reg_write_ID),
        .lui_control(lui_control_ID),
        .auipc_en(auipc_en_ID),
        .csr_en(csr_en_ID),
        .csr_op(csr_op_ID),
        .csr_use_imm(csr_use_imm_ID),
        .mret_en(mret_en_ID),
        .ecall_en(ecall_en_ID),
        .ebreak_en(ebreak_en_ID),
        .illegal(illegal_ID)
    );

    wire [31:0] imm_val_ID;
    imm_gen ig(
        .instr(instruction_ID),
        .imm_val(imm_val_ID)
    );

    wire [31:0] read_data1_ID, read_data2_ID;
    wire [31:0] write_data_WB;
    wire reg_write_WB;
    wire [4:0] rd_WB;

    register_file rfu(
        .clk(clk),
        .rst(reset),
        .reg_write(reg_write_WB),
        .read_reg_num1(rs1_ID),
        .read_reg_num2(rs2_ID),
        .write_reg_num(rd_WB),
        .write_data(write_data_WB),
        .read_data1(read_data1_ID),
        .read_data2(read_data2_ID)
    );

    // ─── Phase 5: Read CSR in ID stage ───────────────────────────────────────
    // The CSR file is instantiated at the bottom of this file.
    // csr_read_ID is the OLD value of the CSR (combinational read from ID
    // stage). This is what gets written to rd in the WB stage.
    wire [31:0] csr_rdata_ID;  // old CSR value for rd writeback
    // Phase 6: CSR hazard handling (assigned after the WB-stage declarations)
    wire [31:0] csr_rdata_ID_byp;  // ID read with WB->ID bypass
    wire [31:0] csr_rdata_EX_fwd;  // EX value with MEM/WB->EX forwarding

    // -------------------------------------------------------------------------
    // ID/EX Pipeline Register
    // -------------------------------------------------------------------------
    wire id_ex_flush;
    // Phase 5: flush ID/EX on trap or MRET too
    wire combined_id_ex_flush = id_ex_flush | trap_flush | mret_flush;
    wire combined_id_ex_stall = mem_stall | sys_wait;           // Phase 7
    
    wire [5:0] alu_control_EX;
    wire lb_EX, sw_EX, lui_control_EX, auipc_en_EX, jump_EX, jalr_en_EX;
    wire beq_control_EX, bneq_control_EX, bgeq_control_EX, blt_control_EX;
    wire bltu_control_EX, bgeu_control_EX;
    wire reg_write_EX, mem_to_reg_EX;
    wire [2:0] store_width_EX;   // load/store width from funct3
    // Phase 5: CSR signals in EX
    wire        csr_en_EX;
    wire  [1:0] csr_op_EX;
    wire [11:0] csr_addr_EX;
    wire        csr_use_imm_EX;
    wire [31:0] csr_rdata_EX;
    wire        mret_en_EX;
    wire        ecall_en_EX;
    
    wire [31:0] pc_EX, read_data1_EX, read_data2_EX, imm_val_EX;
    wire [4:0] rs1_EX, rs2_EX, rd_EX;

    id_ex_reg id_ex(
        .clk(clk),
        .rst(reset),
        .flush(combined_id_ex_flush),
        .stall(combined_id_ex_stall),
        
        .alu_control_in(alu_control_ID),
        .lb_in(lb_ID),
        .sw_in(sw_ID),
        .lui_control_in(lui_control_ID),
        .auipc_en_in(auipc_en_ID),
        .jump_in(jump_ID),
        .jalr_en_in(jalr_en_ID),
        .beq_control_in(beq_control_ID),
        .bneq_control_in(bneq_control_ID),
        .bgeq_control_in(bgeq_control_ID),
        .blt_control_in(blt_control_ID),
        .bltu_control_in(bltu_control_ID),
        .bgeu_control_in(bgeu_control_ID),
        .reg_write_in(reg_write_ID),
        .mem_to_reg_in(mem_to_reg_ID),
        .csr_en_in(csr_en_ID),
        .csr_op_in(csr_op_ID),
        .csr_addr_in(csr_addr_ID),
        .csr_use_imm_in(csr_use_imm_ID),
        .csr_rdata_in(csr_rdata_ID_byp),          // Phase 6: bypassed
        .mret_en_in(mret_en_ID),
        .ecall_en_in(ecall_en_ID),
        
        .pc_in(pc_ID),
        .read_data1_in(read_data1_ID),
        .read_data2_in(read_data2_ID),
        .imm_val_in(imm_val_ID),
        .rs1_in(rs1_ID),
        .rs2_in(rs2_ID),
        .rd_in(rd_ID),
        .store_width_in(store_width_ID),
        
        .alu_control_out(alu_control_EX),
        .lb_out(lb_EX),
        .sw_out(sw_EX),
        .lui_control_out(lui_control_EX),
        .auipc_en_out(auipc_en_EX),
        .jump_out(jump_EX),
        .jalr_en_out(jalr_en_EX),
        .beq_control_out(beq_control_EX),
        .bneq_control_out(bneq_control_EX),
        .bgeq_control_out(bgeq_control_EX),
        .blt_control_out(blt_control_EX),
        .bltu_control_out(bltu_control_EX),
        .bgeu_control_out(bgeu_control_EX),
        .reg_write_out(reg_write_EX),
        .mem_to_reg_out(mem_to_reg_EX),
        .csr_en_out(csr_en_EX),
        .csr_op_out(csr_op_EX),
        .csr_addr_out(csr_addr_EX),
        .csr_use_imm_out(csr_use_imm_EX),
        .csr_rdata_out(csr_rdata_EX),
        .mret_en_out(mret_en_EX),
        .ecall_en_out(ecall_en_EX),
        
        .pc_out(pc_EX),
        .read_data1_out(read_data1_EX),
        .read_data2_out(read_data2_EX),
        .imm_val_out(imm_val_EX),
        .rs1_out(rs1_EX),
        .rs2_out(rs2_EX),
        .rd_out(rd_EX),
        .store_width_out(store_width_EX)
    );

    // -------------------------------------------------------------------------
    // EX Stage Signals
    // -------------------------------------------------------------------------
    wire [1:0] forward_a, forward_b;
    // Phase 6: value forwarded from MEM. For a CSR instruction rd receives the
    // OLD CSR value, not the ALU result, so forward csr_rdata_MEM in that case
    // (before: "csrrs t2,..." followed by "bne t2,..." compared garbage).
    wire [31:0] fwd_data_MEM;      // assigned after the EX/MEM register

    wire [31:0] alu_src1 = (forward_a == 2'b10) ? write_data_WB :
                           (forward_a == 2'b01) ? fwd_data_MEM : read_data1_EX;
                           
    wire [31:0] alu_src2_fwd = (forward_b == 2'b10) ? write_data_WB :
                                (forward_b == 2'b01) ? fwd_data_MEM : read_data2_EX;

    wire [31:0] alu_result_EX;
    wire [4:0] shamt_EX = imm_val_EX[4:0]; 
    
    alu alu_unit(
        .src1(alu_src1),
        .src2(alu_src2_fwd),
        .alu_control(alu_control_EX),
        .imm_val_r(imm_val_EX),
        .shamt(rs2_EX), 
        .result(alu_result_EX)
    );

    // Branch Condition Logic
    wire beq  = (alu_result_EX == 1 && beq_control_EX)  ? 1 : 0;
    wire bneq = (alu_result_EX == 1 && bneq_control_EX) ? 1 : 0;
    wire bge  = (alu_result_EX == 1 && bgeq_control_EX) ? 1 : 0;
    wire blt  = (alu_result_EX == 1 && blt_control_EX)  ? 1 : 0;
    wire bltu = (alu_result_EX == 1 && bltu_control_EX) ? 1 : 0;
    wire bgeu = (alu_result_EX == 1 && bgeu_control_EX) ? 1 : 0;
    
    assign branch_taken_EX  = beq | bneq | bge | blt | bltu | bgeu | jump_EX | jalr_en_EX;
    // JALR: target = rs1 + imm (computed by ALU via ADDI path)
    // JAL:  target = PC  + imm
    assign branch_target_EX = jalr_en_EX ? (alu_result_EX & ~32'h1) :   // JALR: rs1+imm, clear bit0
                                            (pc_EX + imm_val_EX);        // JAL + branches

    wire [31:0] ex_result_final = (jump_EX || jalr_en_EX) ? (pc_EX + 4)  :  // JAL/JALR: rd = PC+4
                                  (auipc_en_EX)            ? (pc_EX + imm_val_EX) :  // AUIPC: rd = PC+imm
                                  (lui_control_EX)         ? imm_val_EX   :  // LUI: rd = imm
                                                             alu_result_EX;   // normal ALU

    // ─── Phase 5: Compute CSR write value in EX stage ────────────────────────
    // INTERVIEW POINT:
    //   The CSR new value (what gets written to the CSR) is computed here
    //   using the forwarded rs1 value (or the zero-extended 5-bit immediate).
    //   The old CSR value (csr_rdata_EX, read in ID) is used for SET/CLEAR.
    //   The old value is also passed all the way to WB to be written to rd.
    wire [31:0] csr_src_EX = csr_use_imm_EX ? {27'b0, rs1_EX} : alu_src1;
    wire [31:0] csr_wdata_EX;
    assign csr_wdata_EX = (csr_op_EX == 2'b01) ? csr_src_EX :                        // WRITE
                          (csr_op_EX == 2'b10) ? (csr_rdata_EX_fwd | csr_src_EX) :   // SET
                          (csr_op_EX == 2'b11) ? (csr_rdata_EX_fwd & ~csr_src_EX) :  // CLEAR
                                                  csr_rdata_EX_fwd;                    // NOP

    // Phase 6: CSRRS/CSRRC (and the I forms) with rs1/zimm = 0 must NOT write
    // the CSR (RISC-V spec). Writing anyway would e.g. push a stale mcycle
    // value back. The write is suppressed by retargeting it to CSR 0x000,
    // which is not implemented and therefore ignored by csr_file.
    wire        csr_no_write_EX = (csr_op_EX == 2'b10 || csr_op_EX == 2'b11) && (rs1_EX == 5'd0);
    wire [11:0] csr_waddr_EX    = csr_no_write_EX ? 12'h000 : csr_addr_EX;

    // -------------------------------------------------------------------------
    // Forwarding and Hazard Units
    // -------------------------------------------------------------------------
    wire reg_write_MEM;
    wire [4:0] rd_MEM;
    wire [31:0] alu_result_MEM;
    
    forwarding_unit fwd(
        .id_ex_rs1(rs1_EX),
        .id_ex_rs2(rs2_EX),
        .ex_mem_rd(rd_MEM),
        .ex_mem_reg_write(reg_write_MEM),
        .mem_wb_rd(rd_WB),
        .mem_wb_reg_write(reg_write_WB),
        .forward_a(forward_a),
        .forward_b(forward_b)
    );

    hazard_detection hdu(
        .if_id_rs1(rs1_ID),
        .if_id_rs2(rs2_ID),
        .id_ex_rd(rd_EX),
        .id_ex_lb(lb_EX),
        .branch_taken(branch_taken_EX),
        .jump_taken(1'b0), 
        .pc_stall(stall_pc),
        .if_id_stall(if_id_stall),
        .if_id_flush(if_id_flush),
        .id_ex_flush(id_ex_flush)
    );

    // -------------------------------------------------------------------------
    // EX/MEM Pipeline Register
    // -------------------------------------------------------------------------
    wire lb_MEM, sw_MEM, mem_to_reg_MEM;
    wire [2:0] store_width_MEM;
    wire [31:0] write_data_MEM;
    // Phase 5: CSR signals in MEM
    wire        csr_en_MEM;
    wire  [1:0] csr_op_MEM;
    wire [11:0] csr_addr_MEM;
    wire [31:0] csr_wdata_MEM;
    wire [31:0] csr_rdata_MEM;
    wire        mret_en_MEM;

    ex_mem_reg ex_mem(
        .clk(clk),
        .rst(reset),
        .stall(mem_stall),
        
        // Phase 7: kill_EX turns the EX instruction into a bubble (trap taken
        // on it, or it is an ECALL/MRET still waiting) - fixes bug T1.
        .lb_in(lb_EX & ~kill_EX),
        .sw_in(sw_EX & ~kill_EX),
        .store_width_in(store_width_EX),
        .reg_write_in(reg_write_EX & ~kill_EX),
        .mem_to_reg_in(mem_to_reg_EX & ~kill_EX),
        .csr_en_in(csr_en_EX & ~kill_EX),
        .csr_op_in(csr_op_EX),
        .csr_addr_in(csr_waddr_EX),               // Phase 6: 0x000 when write suppressed
        .csr_wdata_in(csr_wdata_EX),
        .csr_rdata_in(csr_rdata_EX_fwd),          // Phase 6: forwarded old value -> rd
        .mret_en_in(1'b0),                        // Phase 7: MRET handled in EX
        
        .alu_result_in(ex_result_final),
        .read_data2_in(alu_src2_fwd),
        .rd_in(rd_EX),
        
        .lb_out(lb_MEM),
        .sw_out(sw_MEM),
        .store_width_out(store_width_MEM),
        .reg_write_out(reg_write_MEM),
        .mem_to_reg_out(mem_to_reg_MEM),
        .csr_en_out(csr_en_MEM),
        .csr_op_out(csr_op_MEM),
        .csr_addr_out(csr_addr_MEM),
        .csr_wdata_out(csr_wdata_MEM),
        .csr_rdata_out(csr_rdata_MEM),
        .mret_en_out(mret_en_MEM),
        
        .alu_result_out(alu_result_MEM),
        .read_data2_out(write_data_MEM),
        .rd_out(rd_MEM)
    );

    // -------------------------------------------------------------------------
    // MEM Stage Signals
    // -------------------------------------------------------------------------
    assign fwd_data_MEM     = csr_en_MEM ? csr_rdata_MEM : alu_result_MEM;   // Phase 6

    assign mem_addr         = alu_result_MEM;
    assign mem_sw           = sw_MEM;
    assign mem_lb           = lb_MEM;

    reg [3:0] wstrb_MEM;
    reg [31:0] wdata_aligned_MEM;
    always @(*) begin
        wstrb_MEM = 4'b0000;
        wdata_aligned_MEM = write_data_MEM;
        if (sw_MEM) begin
            case (store_width_MEM[1:0])
                2'b00: begin // SB
                    wstrb_MEM = 4'b0001 << alu_result_MEM[1:0];
                    wdata_aligned_MEM = {4{write_data_MEM[7:0]}}; // Broadcast byte
                end
                2'b01: begin // SH
                    wstrb_MEM = 4'b0011 << alu_result_MEM[1:0];
                    wdata_aligned_MEM = {2{write_data_MEM[15:0]}}; // Broadcast half
                end
                default: begin // SW
                    wstrb_MEM = 4'b1111;
                end
            endcase
        end
    end
    assign mem_wstrb = wstrb_MEM;
    assign mem_wr_data = wdata_aligned_MEM;

    wire [31:0] mem_data_out_MEM = mem_rd_data;

    // -------------------------------------------------------------------------
    // MEM/WB Pipeline Register
    // -------------------------------------------------------------------------
    wire mem_to_reg_WB;
    wire [31:0] mem_data_out_WB;
    wire [31:0] alu_result_WB;
    wire [2:0] store_width_WB;
    // Phase 5: CSR signals in WB
    wire        csr_en_WB;
    wire [11:0] csr_addr_WB;
    wire [31:0] csr_wdata_WB;
    wire [31:0] csr_rdata_WB;
    wire        mret_en_WB;

    mem_wb_reg mem_wb(
        .clk(clk),
        .rst(reset),
        .stall(mem_stall),
        
        .reg_write_in(reg_write_MEM),
        .mem_to_reg_in(mem_to_reg_MEM),
        .csr_en_in(csr_en_MEM),
        .csr_addr_in(csr_addr_MEM),
        .csr_wdata_in(csr_wdata_MEM),
        .csr_rdata_in(csr_rdata_MEM),
        .mret_en_in(mret_en_MEM),
        
        .mem_data_in(mem_data_out_MEM),
        .alu_result_in(alu_result_MEM),
        .rd_in(rd_MEM),
        .store_width_in(store_width_MEM),
        
        .reg_write_out(reg_write_WB),
        .mem_to_reg_out(mem_to_reg_WB),
        .csr_en_out(csr_en_WB),
        .csr_addr_out(csr_addr_WB),
        .csr_wdata_out(csr_wdata_WB),
        .csr_rdata_out(csr_rdata_WB),
        .mret_en_out(mret_en_WB),
        
        .mem_data_out(mem_data_out_WB),
        .alu_result_out(alu_result_WB),
        .rd_out(rd_WB),
        .store_width_out(store_width_WB)
    );

    // -------------------------------------------------------------------------
    // Phase 6: CSR read-after-write hazards
    // -------------------------------------------------------------------------
    // CSRs are read in ID but written in WB, so a CSR instruction that follows
    // another CSR write to the same CSR within 3 instructions saw a stale value.
    //  * MEM/WB -> EX forwarding: producer still in flight when consumer is in EX
    //  * WB -> ID bypass: producer writes at the same edge the consumer leaves ID
    // (Hardware trap/MRET updates are not forwarded: they flush the pipeline.)
    assign csr_rdata_EX_fwd =
        (csr_en_MEM && csr_addr_MEM == csr_addr_EX) ? csr_wdata_MEM :
        (csr_en_WB  && csr_addr_WB  == csr_addr_EX) ? csr_wdata_WB  :
                                                      csr_rdata_EX;

    assign csr_rdata_ID_byp =
        (csr_en_WB && csr_addr_WB == csr_addr_ID) ? csr_wdata_WB : csr_rdata_ID;

    // -------------------------------------------------------------------------
    // WB Stage Signals
    // -------------------------------------------------------------------------
    // Sub-word load logic
    reg [31:0] load_data_WB;
    always @(*) begin
        load_data_WB = mem_data_out_WB;
        case (store_width_WB[1:0])
            2'b00: begin // LB / LBU
                case (alu_result_WB[1:0])
                    2'b00: load_data_WB = { {24{store_width_WB[2] ? 1'b0 : mem_data_out_WB[7]}}, mem_data_out_WB[7:0] };
                    2'b01: load_data_WB = { {24{store_width_WB[2] ? 1'b0 : mem_data_out_WB[15]}}, mem_data_out_WB[15:8] };
                    2'b10: load_data_WB = { {24{store_width_WB[2] ? 1'b0 : mem_data_out_WB[23]}}, mem_data_out_WB[23:16] };
                    2'b11: load_data_WB = { {24{store_width_WB[2] ? 1'b0 : mem_data_out_WB[31]}}, mem_data_out_WB[31:24] };
                endcase
            end
            2'b01: begin // LH / LHU
                if (alu_result_WB[1])
                    load_data_WB = { {16{store_width_WB[2] ? 1'b0 : mem_data_out_WB[31]}}, mem_data_out_WB[31:16] };
                else
                    load_data_WB = { {16{store_width_WB[2] ? 1'b0 : mem_data_out_WB[15]}}, mem_data_out_WB[15:0] };
            end
            default: load_data_WB = mem_data_out_WB; // LW
        endcase
    end

    // INTERVIEW POINT:
    //   For CSR instructions, rd receives the OLD CSR value (captured in ID,
    //   propagated through all registers). This is the standard RISC-V
    //   read-before-write semantic for Zicsr. The NEW value is written to
    //   the CSR register file in the same WB cycle.
    assign write_data_WB = (mem_to_reg_WB)  ? load_data_WB :
                           (csr_en_WB)       ? csr_rdata_WB    :
                                               alu_result_WB;

    // ─────────────────────────────────────────────────────────────────────────
    // Phase 7: valid bits (bubbles vs. real instructions) - fixes bug T5
    // ─────────────────────────────────────────────────────────────────────────
    // These follow exactly the same stall/flush rules as the pipeline
    // registers they shadow.
    reg valid_ID, valid_EX, valid_MEM, valid_WB;
    reg ebreak_EX, illegal_EX;

    always @(posedge clk) begin
        if (reset) begin
            valid_ID <= 1'b0; valid_EX <= 1'b0; valid_MEM <= 1'b0; valid_WB <= 1'b0;
            ebreak_EX <= 1'b0; illegal_EX <= 1'b0;
        end else begin
            if (!combined_if_id_stall)
                valid_ID <= ~combined_if_id_flush;
            if (!combined_id_ex_stall) begin
                if (combined_id_ex_flush) begin
                    valid_EX <= 1'b0; ebreak_EX <= 1'b0; illegal_EX <= 1'b0;
                end else begin
                    valid_EX   <= valid_ID;
                    ebreak_EX  <= ebreak_en_ID & valid_ID;
                    illegal_EX <= illegal_ID   & valid_ID;   // bubbles decode as 0x00000000
                end
            end
            if (!mem_stall) begin
                valid_MEM <= valid_EX & ~kill_EX;
                valid_WB  <= valid_MEM;
            end
        end
    end

    // ─────────────────────────────────────────────────────────────────────────
    // Phase 7: trap / interrupt / MRET logic (all decided in EX)
    // ─────────────────────────────────────────────────────────────────────────
    wire        mstatus_mie;
    wire [31:0] irq_pending;          // mip & mie
    wire [31:0] mtvec_out_wire;

    // An older CSR write still in MEM/WB may change mstatus/mie/mtvec/mepc:
    // traps and MRET wait for it (bug T3). At most 2 cycles.
    wire sys_block = csr_en_MEM | csr_en_WB;

    wire ecall_X   = ecall_en_EX & valid_EX;
    wire mret_X    = mret_en_EX  & valid_EX;
    wire exc_EX    = ecall_X | ebreak_EX | illegal_EX;

    wire irq_any   = |irq_pending;
    wire irq_take  = irq_any & mstatus_mie & valid_EX & ~mret_X & ~sys_block & ~mem_stall;

    assign trap_flush = (irq_take | (exc_EX & ~sys_block)) & ~mem_stall;
    assign mret_flush = mret_X & ~sys_block & ~mem_stall & ~irq_take;
    assign sys_wait   = (exc_EX | mret_X) & sys_block;
    assign kill_EX    = trap_flush | sys_wait;

    // Interrupt priority: MEI > MSI > MTI (privileged spec)
    wire [3:0] irq_code = irq_pending[11] ? 4'd11 :
                          irq_pending[3]  ? 4'd3  : 4'd7;
    wire [3:0] exc_code = illegal_EX ? 4'd2  :
                          ebreak_EX  ? 4'd3  : 4'd11;     // 11 = ECALL from M-mode

    wire [31:0] trap_cause_wire = irq_take ? {1'b1, 27'b0, irq_code} : {28'b0, exc_code};
    wire [31:0] trap_epc_wire   = pc_EX;
    wire [31:0] trap_val_wire   = 32'b0;
    wire        ebreak_now      = ebreak_EX & ~irq_take;
    wire [31:0] trap_val_final  = ebreak_now ? pc_EX : trap_val_wire;   // mtval = PC for EBREAK

    // mtvec MODE 1 (vectored): interrupts go to BASE + 4*cause
    wire [31:0] mtvec_base = {mtvec_out_wire[31:2], 2'b00};
    assign trap_pc = (irq_take && mtvec_out_wire[0]) ? (mtvec_base + {26'b0, irq_code, 2'b00})
                                                      : mtvec_base;

    csr_file csr(
        .clk(clk),
        .rst(reset),
        .csr_raddr(csr_addr_ID),
        .csr_rdata(csr_rdata_ID),
        .csr_waddr(csr_addr_WB),
        .csr_wdata(csr_wdata_WB),
        .csr_en(csr_en_WB),
        .trap_en(trap_flush),
        .trap_epc(trap_epc_wire),
        .trap_cause(trap_cause_wire),
        .trap_val(trap_val_final),
        .mret_en(mret_flush),
        .instret_inc(valid_WB & ~mem_stall),
        .irq_msip(irq_msip),
        .irq_mtip(irq_mtip),
        .irq_meip(irq_meip),
        .mstatus_mie(mstatus_mie),
        .irq_pending(irq_pending),
        .mtvec_out(mtvec_out_wire),
        .mepc_out(mepc_out_wire)
    );

endmodule
