# Phase 5 – CSRs, Zicsr Extension & Machine-Mode Trap Infrastructure – Change Log
# ==================================================================================
# VERIFIED: All self-check tests PASS after Phase 5 implementation.
# Results: 19 PASS, 0 FAIL
# ==================================================================================

## What is Phase 5?
  We add the RISC-V **Machine-mode privilege layer** to the SoC:
  - A dedicated **CSR register file** holding all M-mode registers
  - **Zicsr extension** instructions: CSRRW, CSRRS, CSRRC and their I-variants
  - **MRET** instruction for returning from trap handlers
  - **ECALL** exception trigger
  - **Pipeline trap FSM**: flushes all stages and redirects PC to mtvec
  - **mcycle/mcycleh** 64-bit free-running counter
  - **Timer interrupt** logic: fires when mcycle ≥ mtimecmp and MIE is enabled

  Before Phase 5:   CPU ──AXI──► Interconnect ──► SRAM / UART / GPIO
  After Phase 5:    Same SoC, PLUS:
                      CSR file embedded in CPU core
                      Interrupt/exception vectoring (mtvec redirect)
                      Privileged instructions (CSRRW/RS/RC, MRET, ECALL)

---

## Files Added

### csr_file.v
  WHY: CSRs are the RISC-V "control plane". Without them, the processor
       cannot handle exceptions, service interrupts, or support any OS.
       The CSR file is the privileged register bank alongside the normal
       integer register file.

  WHAT: Implements the M-mode minimum CSR set:

    | CSR Addr | Name       | Purpose                              |
    |----------|------------|--------------------------------------|
    | 0x300    | mstatus    | MIE (global IRQ enable), MPIE        |
    | 0x304    | mie        | Per-source interrupt enable (MTIE)   |
    | 0x305    | mtvec      | Trap vector base address              |
    | 0x340    | mscratch   | Scratch for trap handlers             |
    | 0x341    | mepc       | Exception return address              |
    | 0x342    | mcause     | Cause code for trap                   |
    | 0x344    | mip        | Pending interrupts (read-only)        |
    | 0xB00    | mcycle     | Cycle counter low 32 bits             |
    | 0xB80    | mcycleh    | Cycle counter high 32 bits            |
    | 0xF14    | mhartid    | Hardware thread ID (hardwired to 0)   |
    | 0x321    | mtimecmp   | Timer compare threshold (custom)      |

  KEY DESIGN:
    Two separate port architecture:
    - READ port (combinational): driven by instruction_ID[31:20] in ID stage
    - WRITE port (registered):  driven by csr_addr_WB in WB stage
    This decoupling is CRITICAL – if both ports shared the same address,
    a non-CSR instruction in WB would read an incorrect CSR into ID.

  mcycle:
    Increments every clock cycle unconditionally (even during stall).
    Wraps to mcycleh on overflow. Software can read a consistent snapshot
    via CSRRS x24, mcycle, x0 (read-only semantics when rs1=x0).

  Timer IRQ:
    Fires when: mcycle_reg >= mtimecmp_reg AND mtimecmp_reg != 0
                AND mie_reg[7]=1 (MTIE) AND mstatus_reg[3]=1 (MIE).
    Setting mtimecmp=0 disables the timer (safe default at reset).

  INTERVIEW POINT:
    "CSRs use atomic read-before-write: the OLD value is returned to rd
     in the same instruction that writes the NEW value. This enables the
     classic mscratch swap pattern in trap handlers without needing extra
     load/store instructions."

---

## Files Modified

### control_unit.v
  CHANGE: Added input port `csr_addr_field` (instruction[31:20]).
          Added 5 new output ports: csr_en, csr_op[1:0], csr_use_imm, mret_en, ecall_en.
          Added new SYSTEM opcode case (7'b1110011):
            - funct3=000 + csr_addr=0x302 → MRET (mret_en=1)
            - funct3=000 (others)          → ECALL (ecall_en=1)
            - funct3≠0                     → Zicsr (csr_en=1)
              funct3[2]=0: register source (CSRRW/RS/RC)
              funct3[2]=1: immediate source (CSRRWI/RSI/RCI)
              funct3[1:0]: 01=WRITE, 10=SET, 11=CLEAR

  INTERVIEW POINT:
    "The RISC-V SYSTEM opcode packs six different instruction families
     into one encoding. funct3 distinguishes CSR from privileged instructions,
     and within CSR, funct3[2] chooses register vs. 5-bit unsigned immediate."

### pipeline_regs.v
  CHANGE: Added CSR passthrough fields to all three pipeline registers:
    - id_ex_reg: +csr_en, +csr_op[1:0], +csr_addr[11:0], +csr_use_imm,
                 +csr_rdata[31:0], +mret_en, +ecall_en
    - ex_mem_reg: +csr_en, +csr_op[1:0], +csr_addr[11:0], +csr_wdata[31:0],
                  +csr_rdata[31:0], +mret_en
    - mem_wb_reg: +csr_en, +csr_addr[11:0], +csr_wdata[31:0],
                  +csr_rdata[31:0], +mret_en

  WHY: CSR instructions span all 5 pipeline stages. The old CSR value
       (for rd writeback) must travel from ID all the way to WB, and the
       computed new CSR value must travel from EX to WB.

### top_riscv.v
  CHANGE: Complete rewrite of pipeline interconnect to support CSR datapath.

  SPECIFIC ADDITIONS:

  a) CSR control unit wiring:
     - Connected new csr_addr_field, csr_en, csr_op, csr_use_imm,
       mret_en, ecall_en signals from control_unit to id_ex_reg.

  b) CSR read in ID stage:
     - csr_addr_ID = instruction_ID[31:20]
     - csr_rdata_ID = csr_file.csr_rdata (combinational)
     - This "old CSR value" propagates ID→EX→MEM→WB for rd writeback.

  c) CSR write value computation in EX stage:
     - csr_src_EX = csr_use_imm ? {27'b0, rs1_EX} : alu_src1 (forwarded)
     - csr_wdata_EX:
         WRITE (01): csr_src_EX
         SET   (10): csr_rdata_EX | csr_src_EX
         CLEAR (11): csr_rdata_EX & ~csr_src_EX
     This uses the forwarded rs1 value, respecting pipeline hazards.

  d) WB stage writeback mux extended:
     assign write_data_WB = mem_to_reg_WB ? mem_data_out_WB :
                            csr_en_WB     ? csr_rdata_WB    :   ← NEW
                                            alu_result_WB;

  e) Trap FSM:
     - trap_pending = timer_irq | ecall_in_EX
     - trap_flush: assert for one cycle, flush all 4 pipeline regs,
       redirect PC to mtvec (via IFU branch_taken/branch_target override)
     - trap_en → csr_file records mepc=pc_EX, mcause, clears MIE
     - Priority: trap > mret > branch (prevents recursive trap issue)

  f) MRET path:
     - mret_flush asserts when MRET reaches WB stage (mret_en_WB=1)
     - Redirects PC to mepc_out (csr_file output)
     - csr_file restores MIE from MPIE

  g) New top-level port: ext_irq (external interrupt from SoC)

  INTERVIEW POINT:
    "We detect traps at the EX stage because that's when we have all the
     information needed: the branch condition, the CSR operation, and
     the ECALL flag. Detecting earlier (ID) risks false positives from
     hazard bubbles; detecting later (MEM/WB) means more wrongly-fetched
     instructions to flush."

### top_soc.v
  CHANGE: Added ext_irq input port. Connected to cpu.ext_irq.
  WHY: The SoC owns the interrupt controller (PLIC in real systems).
       ext_irq flows from the SoC into the CPU's CSR file where it
       is visible in the mip register as MEIP (bit 11).

### instruction.hex
  CHANGE: Extended test program with 6 new instructions (PC=60..84):
    - addi x20, x0, 0xAB     → load scratch value (171)
    - csrrw x21, mscratch, x20 → atomic swap: x21=0, mscratch=171
    - csrrs x22, mhartid, x0  → read mhartid (always 0)
    - lui  x23, 0x100         → load trap handler base 0x00100000
    - csrrw x0, mtvec, x23   → set mtvec to trap handler address
    - csrrs x24, mcycle, x0  → snapshot current cycle count
    - jal  x0, 0             → halt (infinite loop)

  ENCODING BUG CAUGHT AND FIXED:
    Initial encoding of `lui x23, 0x100` was wrong (used rd=x1 then rd=x3).
    The LUI rd field sits in bits[11:7]. For rd=x23=10111:
      byte0 = {rd[0]=1, opcode=0110111} = 0xB7
      byte1 = {imm[15:12]=0000, rd[4:1]=1011} = 0x0B
      byte2 = imm[23:16] = 0x10  ← critical: this is the MSB of the imm
      byte3 = imm[31:24] = 0x00
    Correct LE encoding: B7 0B 10 00 → 0x00100BB7

### testbench/tb_top.sv
  CHANGE:
    - Added ext_irq(1'b0) to top_soc instantiation.
    - Increased simulation run to 500 cycles (was 350).
    - Updated header to "Phase 3, 4 & 5".
    - Added new check section "CSR File Check Results (Phase 5)":
        x21 = 0         (old mscratch returned by CSRRW)
        x22 = 0         (mhartid always 0)
        mscratch = 0xAB (written by CSRRW)
        mtvec = 0x100000 (written by second CSRRW)
        x24 != 0        (mcycle counter running)

### compile_and_run.bat
  CHANGE: Added csr_file.v to the iverilog source list.

---

## Key Zicsr Concepts for Interviews

  1. What is atomic read-modify-write in CSRs?
     "CSRRW rd, csr, rs1" in one instruction:
       temp = CSR[csr]        ; save old value
       CSR[csr] = GPR[rs1]   ; write new value
       GPR[rd] = temp         ; return old value to rd
     This is atomic from software's perspective (no interrupt between read and write).

  2. What is the mscratch swap pattern?
     On trap entry:
       csrrw x_scratch, mscratch, x1   ; save x1, load handler's scratch
     On trap exit:
       csrrw x1, mscratch, x_scratch   ; restore x1
     This lets the handler use registers without corrupting user state.

  3. What is mstatus.MIE and MPIE?
     MIE  (bit 3): global Machine Interrupt Enable. Cleared on trap.
     MPIE (bit 7): previous MIE, saved automatically when trap occurs.
     MRET restores MIE = MPIE, MPIE = 1 (re-enables interrupts on return).

  4. What is mtvec?
     Trap Vector Base Address. When a trap occurs, the PC is set to mtvec
     (Direct mode: mtvec[1:0]=00) or mtvec + (cause × 4) (Vectored mode).
     Our implementation uses Direct mode only.

  5. What is the pipeline impact of a trap?
     The trap FSM:
     1. Detects trap condition (interrupt or ECALL in EX stage)
     2. Asserts trap_flush: clears all 4 pipeline registers (inserts 4 NOPs)
     3. Redirects PC to mtvec via branch_taken/branch_target override
     4. Writes mepc and mcause to the CSR file synchronously
     5. Clears mstatus.MIE to disable further interrupts
     Total latency from detection to first handler instruction: 1 cycle (redirect),
     then the normal pipeline fill time (4 cycles for first instruction to reach EX).
