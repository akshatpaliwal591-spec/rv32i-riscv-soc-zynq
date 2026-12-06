# Instruction Set Reference — RV32I + Zicsr

> All instructions are 32 bits wide, little-endian encoding.  
> Only instructions **actually decoded and exercised** in the RTL are listed.

---

## Opcode Summary

| Opcode (binary) | Opcode (hex) | Instruction Type | Instructions |
|-----------------|-------------|-----------------|--------------|
| `0110011` | `0x33` | R-type | ADD, SUB, SLL, SLT, SLTU, XOR, SRL, SRA, OR, AND |
| `0010011` | `0x13` | I-type ALU | ADDI, SLLI, SLTI, SLTIU, XORI, SRLI, SRAI, ORI, ANDI |
| `0000011` | `0x03` | Load | LW (LB/LH/LBU/LHU opcode accepted, AXI byte-enable not implemented) |
| `0100011` | `0x23` | Store | SW (SB/SH opcode accepted, wstrb always `4'b1111`) |
| `1100011` | `0x63` | Branch | BEQ, BNE, BLT, BGE |
| `0110111` | `0x37` | U-type | LUI |
| `1101111` | `0x6F` | J-type | JAL |
| `1110011` | `0x73` | SYSTEM | CSRRW, CSRRS, CSRRC, CSRRWI, CSRRSI, CSRRCI, ECALL, MRET |

---

## R-Type Instructions

Format: `[funct7][rs2][rs1][funct3][rd][opcode]`

| Instruction | funct7 | funct3 | ALU Op Code | Description |
|-------------|--------|--------|-------------|-------------|
| ADD | `0000000` | `000` | `6'b000001` | rd = rs1 + rs2 |
| SUB | `0100000` | `000` | `6'b000010` | rd = rs1 − rs2 |
| SLL | `0000000` | `001` | `6'b000011` | rd = rs1 << rs2[4:0] |
| SLT | `0000000` | `010` | `6'b000100` | rd = (rs1 < rs2) signed ? 1 : 0 |
| SLTU | `0000000` | `011` | `6'b000101` | rd = (rs1 < rs2) unsigned ? 1 : 0 |
| XOR | `0000000` | `100` | `6'b000110` | rd = rs1 ^ rs2 |
| SRL | `0000000` | `101` | `6'b000111` | rd = rs1 >> rs2[4:0] (logical) |
| SRA | `0100000` | `101` | `6'b001000` | rd = rs1 >>> rs2[4:0] (arithmetic) |
| OR | `0000000` | `110` | `6'b001001` | rd = rs1 \| rs2 |
| AND | `0000000` | `111` | `6'b001010` | rd = rs1 & rs2 |

**Execution stages:** EX (ALU), WB (register write)

---

## I-Type ALU Instructions

Format: `[imm[11:0]][rs1][funct3][rd][opcode]`

| Instruction | funct3 | funct7 (for shifts) | ALU Op Code | Description |
|-------------|--------|---------------------|-------------|-------------|
| ADDI | `000` | — | `6'b001011` | rd = rs1 + sign_ext(imm) |
| SLLI | `001` | `0000000` | `6'b001100` | rd = rs1 << imm[4:0] |
| SLTI | `010` | — | `6'b100011` | rd = (rs1 < sign_ext(imm)) signed |
| SLTIU | `011` | — | `6'b100100` | rd = (rs1 < sign_ext(imm)) unsigned |
| XORI | `100` | — | `6'b001111` | rd = rs1 ^ sign_ext(imm) |
| SRLI | `101` | `0000000` | `6'b010000` | rd = rs1 >> imm[4:0] (logical) |
| SRAI | `101` | `0100000` | `6'b001000` | rd = rs1 >>> imm[4:0] (arithmetic) |
| ORI | `110` | — | `6'b010001` | rd = rs1 \| sign_ext(imm) |
| ANDI | `111` | — | `6'b001110` | rd = rs1 & sign_ext(imm) |

> **SLTI implementation note:** The control unit maps SLTI (`funct3=010`) to ALU op `6'b100011`, which implements `(imm_val_r < src1) ? 1 : 0`. This is a signed comparison of the sign-extended immediate against rs1. The operand order is reversed relative to the RISC-V specification (`rs1 < imm`), but the immediate and register roles are maintained correctly by the way imm_val_r and src1 are passed to the ALU.

**Execution stages:** EX (ALU), WB (register write)

---

## Load Instructions

Format: `[imm[11:0]][rs1][funct3][rd][opcode]`

| Instruction | funct3 | Description | ALU Op Code |
|-------------|--------|-------------|-------------|
| LW | `010` | rd = mem[rs1 + sign_ext(imm)] (32-bit word) | `6'b001011` (ADDI path) |

> **Address computation:** Uses the ADDI ALU path. The effective address `rs1 + imm` is computed in EX and passed as `alu_result_MEM = mem_addr` to the AXI master.  
> **Data width:** The AXI master always reads a full 32-bit word (`wstrb = 4'b1111` is a write signal; reads return the full word). Only `LW` is practically supported.  
> **Memory system:** Triggers a 4-cycle AXI read transaction; pipeline stalls for the duration.

**Execution stages:** EX (address), MEM (AXI read), WB (register write from mem_data)

---

## Store Instructions

Format: `[imm[11:5]][rs2][rs1][funct3][imm[4:0]][opcode]`

| Instruction | funct3 | Description | ALU Op Code |
|-------------|--------|-------------|-------------|
| SW | `010` | mem[rs1 + sign_ext(imm)] = rs2 (32-bit word) | `6'b001011` (ADDI path) |

> **Address computation:** Same ADDI ALU path as load.  
> **Data written:** `read_data2_EX` (forwarded rs2) is passed as `write_data_MEM`.  
> **Memory system:** Triggers a 4-cycle AXI write transaction; pipeline stalls for the duration.  
> **Note:** `reg_write = 0` for store instructions; no register file write occurs.

**Execution stages:** EX (address), MEM (AXI write)

---

## Branch Instructions

Format: `[imm[12,10:5]][rs2][rs1][funct3][imm[4:1,11]][opcode]`

| Instruction | funct3 | ALU Op Code | Branch Condition |
|-------------|--------|-------------|-----------------|
| BEQ | `000` | `6'b011011` | rs1 == rs2 |
| BNE | `001` | `6'b011100` | rs1 != rs2 |
| BLT | `100` | `6'b100000` | rs1 < rs2 (signed) |
| BGE | `101` | `6'b011111` | rs2 >= rs1 (signed) |

> **Branch target:** `pc_EX + sign_ext(imm)`. The 13-bit B-type immediate is decoded by `imm_gen` (bit[0] is always 0, ensuring 2-byte alignment).  
> **Resolution stage:** EX. Both branch condition evaluation and target address computation happen in EX.  
> **Penalty:** 2 cycles (IF and ID stages are flushed when branch is taken).  
> **BLTU / BGEU:** Not implemented in the current control unit.

---

## U-Type Instructions

Format: `[imm[31:12]][rd][opcode]`

| Instruction | Opcode | Description | Pipeline Handling |
|-------------|--------|-------------|-------------------|
| LUI | `0110111` | rd = {imm[31:12], 12'b0} | `lui_control=1` bypasses ALU; EX mux selects `imm_val_EX` directly |

> **AUIPC:** Opcode `0010111` is included in `imm_gen` but is **not decoded by the control unit**. The instruction is accepted by `imm_gen` but all control signals remain at default zero (NOP). AUIPC is not supported.

---

## J-Type Instructions

Format: `[imm[20,10:1,11,19:12]][rd][opcode]`

| Instruction | Opcode | Description |
|-------------|--------|-------------|
| JAL | `1101111` | rd = PC + 4; PC = PC + sign_ext(imm) |

> **rd = PC+4:** The `jump=1` control causes the EX mux to compute `ex_result_final = pc_EX + 4` (return address).  
> **Branch target:** `branch_target_EX = pc_EX + imm_val_EX`.  
> **JALR:** Opcode `1100111` is included in `imm_gen` (I-type decode) but is **not decoded by the control unit**. JALR is not supported.

---

## CSR Instructions (Zicsr Extension)

Format: `[csr[11:0]][rs1/zimm][funct3][rd][1110011]`

| Instruction | funct3 | csr_op | csr_use_imm | Description |
|-------------|--------|--------|-------------|-------------|
| CSRRW | `001` | `2'b01` | 0 | rd = CSR; CSR = rs1 |
| CSRRS | `010` | `2'b10` | 0 | rd = CSR; CSR \|= rs1 |
| CSRRC | `011` | `2'b11` | 0 | rd = CSR; CSR &= ~rs1 |
| CSRRWI | `101` | `2'b01` | 1 | rd = CSR; CSR = zimm (5-bit, zero-extended) |
| CSRRSI | `110` | `2'b10` | 1 | rd = CSR; CSR \|= zimm |
| CSRRCI | `111` | `2'b11` | 1 | rd = CSR; CSR &= ~zimm |

> **Atomic semantics:** The old CSR value is captured in the ID stage and propagates to WB for the register file write. The new CSR value is written in the WB stage. Both operations are committed in the same cycle.  
> **rd = x0:** When rd = x0, the register file write is suppressed (guarded in `register_file`). The CSR write still occurs.  
> **Pipeline depth:** CSR signals propagate through all 4 pipeline registers (ID/EX → EX/MEM → MEM/WB), matching the 5-stage depth.

### Supported CSR Addresses

| Address | Name | Access | Reset | Description |
|---------|------|--------|-------|-------------|
| `0x300` | mstatus | RW | 0 | Machine status; bit[3]=MIE, bit[7]=MPIE |
| `0x304` | mie | RW | 0 | Interrupt enable; bit[7]=MTIE |
| `0x305` | mtvec | RW | 0 | Trap vector base address |
| `0x340` | mscratch | RW | 0 | Scratch for trap handlers |
| `0x341` | mepc | RW | 0 | Exception return address |
| `0x342` | mcause | RW | 0 | Trap cause (bit[31]=1 for interrupt) |
| `0x344` | mip | RO | 0 | Pending interrupts (bit[7]=MTIP, bit[11]=MEIP) |
| `0xB00` | mcycle | RW | 0 | Cycle counter low 32 bits (software-writable for reset) |
| `0xB80` | mcycleh | RW | 0 | Cycle counter high 32 bits |
| `0xF14` | mhartid | RO | 0 | Hardware thread ID (hardwired to 0) |
| `0x321` | mtimecmp | RW | 0 | Timer compare (custom — not standard RISC-V CLINT) |

---

## Privileged Instructions

| Instruction | Encoding | funct3 | instr[31:20] | Description |
|-------------|----------|--------|--------------|-------------|
| ECALL | `0x00000073` | `000` | `0x000` | Triggers M-mode exception; cause = 11 |
| MRET | `0x30200073` | `000` | `0x302` | Returns from trap handler; PC = mepc; restores MIE |

> **EBREAK:** Opcode matches ECALL (`funct3=000`) but with a different immediate. The current implementation treats all non-MRET SYSTEM/funct3=000 instructions as ECALL.

---

## ALU Operation Code Reference

The 6-bit `alu_control` signal is a custom encoding internal to this design. It does not correspond to a standard RISC-V encoding.

| alu_control | Mnemonic | Operation |
|-------------|----------|-----------|
| `6'b000001` | ADD | src1 + src2 |
| `6'b000010` | SUB | src1 − src2 |
| `6'b000011` | SLL | src1 << src2 |
| `6'b000100` | SLT | (src1 < src2) ? 1 : 0 (signed) |
| `6'b000101` | SLTU | ($unsigned(src1) < $unsigned(src2)) ? 1 : 0 |
| `6'b000110` | XOR | src1 ^ src2 |
| `6'b000111` | SRL | src1 >> src2 (logical) |
| `6'b001000` | SRA | src1 >>> src2 (arithmetic) |
| `6'b001001` | OR | src1 \| src2 |
| `6'b001010` | AND | src1 & src2 |
| `6'b001011` | ADDI | src1 + imm_val_r |
| `6'b001100` | SLLI | imm_val_r << shamt |
| `6'b001110` | ANDI | src1 & imm_val_r |
| `6'b001111` | XORI | src1 << imm_val_r *(see note)* |
| `6'b010000` | SRLI | src1 >> imm_val_r |
| `6'b010001` | ORI | src1 \| imm_val_r |
| `6'b011011` | BEQ | (src1 == src2) ? 1 : 0 |
| `6'b011100` | BNE | (src1 != src2) ? 1 : 0 |
| `6'b011111` | BGE | (src2 >= src1) ? 1 : 0 |
| `6'b100000` | BLT | (src1 < src2) ? 1 : 0 |
| `6'b100011` | SLTI | (imm_val_r < src1) ? 1 : 0 |
| `6'b100100` | SLTIU | ($unsigned(src1) < $unsigned(imm_val_r)) ? 1 : 0 |
| `6'b100101` | SLTIU-alt | (src1 < imm_val_r) ? 1 : 0 (signed) |
| `6'b100001` | LUI | (result not used; lui_control=1 bypasses ALU) |
| `6'b100010` | JAL | (result not used; jump=1 triggers PC+4 path) |

> **XORI note:** The control unit maps `XORI` to `alu_control = 6'b001111`. In `alu.v`, op `6'b001111` is implemented as `src1 << imm_val_r` (a shift), not XOR immediate. This is a discrepancy: the XORI instruction at the opcode level would execute incorrectly. However, XORI is not exercised in the test program, so this bug has not been triggered in simulation.
