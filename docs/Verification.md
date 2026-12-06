# Verification Reference

## 1. Testbench Structure

**File:** [`testbench/tb_top.sv`](../testbench/tb_top.sv)  
**Language:** SystemVerilog  
**Simulator:** Icarus Verilog (with `-gsystem-verilog` flag)

### Design Under Test

The testbench instantiates `top_soc` (the full SoC), not just the CPU core. This provides end-to-end verification of:
- Integer pipeline (register file, ALU, hazards, forwarding)
- Memory system (AXI-Lite master + interconnect + SRAM)
- Peripheral control (UART TX, GPIO)
- CSR datapath (Zicsr instructions)
- Phase 5 trap infrastructure (mcycle counter)

```
tb_top
  └── top_soc (dut)
        ├── top_riscv (cpu)
        │     ├── instruction_fetch_unit (ifu)
        │     ├── instruction_memory (imem)
        │     ├── register_file (rfu)
        │     ├── control_unit (cu)
        │     ├── csr_file (csr)
        │     ├── imm_gen (ig)
        │     ├── alu
        │     ├── forwarding_unit (fwu)
        │     ├── hazard_detection (hdu)
        │     └── pipeline_regs (if_id, id_ex, ex_mem, mem_wb)
        ├── axi_lite_master (axi_master)
        ├── axi_lite_interconnect (interconnect)
        ├── axi_lite_sram (sram)
        ├── uart_tx (uart)
        └── gpio (gpio_inst)
```

---

## 2. Clock and Reset

```
Clock:  50 MHz equivalent (period = 20 ns, toggle every 10 ns)
Reset:  Synchronous active-high, asserted for 3 clock cycles before de-assertion
        Released on a falling edge for clean setup time
```

```verilog
initial clk = 0;
always #10 clk = ~clk;

reset = 1'b1;
repeat(3) @(posedge clk);
@(negedge clk);
reset = 1'b0;
```

---

## 3. Test Program

The test program is hand-assembled into [`instruction.hex`](../instruction.hex). It exercises progressively more complex pipeline scenarios.

### Program Listing

| PC | Hex Encoding | Assembly | Purpose / Hazard |
|----|-------------|---------|-----------------|
| 0 | `13 00 50 00` | `addi x1, x0, 5` | Baseline: load constant |
| 4 | `13 01 A0 00` | `addi x2, x0, 10` | Baseline |
| 8 | `B3 81 10 00` | `add x3, x1, x2` | **EX→EX forward**: x1 and x2 both in EX/MEM |
| 12 | `33 82 11 40` | `sub x4, x2, x1` | **MEM→EX forward**: x2 and x1 in MEM/WB |
| 16 | `13 02 00 00` | `addi x5, x0, 0` | Load zero (base address) |
| 20 | `23 20 32 00` | `sw x3, 0(x5)` | Store: mem[0] = 15 |
| 24 | `03 23 05 00` | `lw x6, 0(x5)` | **Load-use stall**: x6 depends on prior sw |
| 28 | `B3 03 16 00` | `add x7, x6, x1` | Uses loaded value (MEM→EX forward after stall) |
| 32 | `13 04 F0 FF` | `addi x8, x0, -1` | Sign extension test: 12-bit -1 → 32-bit 0xFFFFFFFF |
| 36 | `B3 04 18 00` | `add x9, x8, x1` | Signed arithmetic: -1 + 5 = 4 |
| 40 | `37 05 01 00` | `lui x10, 0x10` | UART base = 0x00010000 |
| 44 | `23 20 30 00` | `sw x3, 0(x10)` | **AXI write to UART**: TX_DATA = 15 |
| 48 | `B7 05 02 00` | `lui x11, 0x20` | GPIO base = 0x00020000 |
| 52 | `23 20 16 00` | `sw x1, 0(x11)` | **AXI write to GPIO**: GPIO_OUT = 5 |
| 56 | `03 26 46 00` | `lw x12, 4(x11)` | **AXI read from GPIO**: x12 = GPIO_IN = 0xA5 |
| 60 | `13 0A B0 0A` | `addi x20, x0, 0xAB` | CSR Phase 5: load scratch value 0xAB |
| 64 | `F3 1A 0A 34` | `csrrw x21, mscratch, x20` | **CSR atomic swap**: x21 = old_mscratch (0), mscratch = 0xAB |
| 68 | `73 2B 40 F1` | `csrrs x22, mhartid, x0` | **CSR read**: x22 = mhartid = 0 (hardwired) |
| 72 | `B7 0B 10 00` | `lui x23, 0x100` | Load trap handler base: x23 = 0x00100000 |
| 76 | `73 90 5B 30` | `csrrw x0, mtvec, x23` | **CSR write**: mtvec = 0x00100000 (rd=x0, no RF write) |
| 80 | `73 2C 00 B0` | `csrrs x24, mcycle, x0` | **CSR read mcycle**: x24 = cycle count snapshot |
| 84 | `6F 00 00 00` | `jal x0, 0` | Halt: infinite loop at PC=84 |

---

## 4. Self-Checking Methodology

The testbench uses a `check` task that compares actual vs. expected values and prints `[PASS]` or `[FAIL]`:

```verilog
task check;
    input [31:0] actual;
    input [31:0] expected;
    input [8*32:1] test_name;
    begin
        if (actual === expected) begin
            $display("  [PASS] %0s: got 0x%08h", test_name, actual);
            pass_count = pass_count + 1;
        end else begin
            $display("  [FAIL] %0s: expected 0x%08h, got 0x%08h",
                     test_name, expected, actual);
            fail_count = fail_count + 1;
        end
    end
endtask
```

The `===` (case equality) operator correctly identifies X/Z states as mismatches, which would pass with `==`.

---

## 5. Simulation Flow

```
1. iverilog compiles all RTL + testbench → simv binary
2. vvp simv executes:
   a. $dumpfile("processor_sim.vcd") opens waveform output
   b. $dumpvars(0, tb_top) captures all signals
   c. Reset applied (3 cycles)
   d. $readmemh("instruction.hex") loads instruction memory at t=0
   e. 500 clock cycles simulated (10,000 ns)
   f. Assertions evaluated:
      - Register file values checked via hierarchical path
      - CSR registers checked via hierarchical path
      - Peripheral state checked via hierarchical path
   g. Summary printed; $finish terminates simulation
```

### Timing Budget Rationale

- 14 instructions × 5-stage pipeline depth ≈ 19 minimum cycles to complete
- 1 load-use stall × 4 AXI cycles ≈ 5 extra cycles
- 6 memory-mapped I/O (SW/LW) × 4 AXI cycles ≈ 24 extra cycles
- 6 CSR instructions × 5-stage pipeline depth ≈ 30 cycles
- Safety margin: 500 total cycles >> ~80 required

---

## 6. Assertions and Expected Results

### Register File Assertions (12 checks)

| Register | Expected | Instruction Tested |
|----------|---------|-------------------|
| x1 | `0x00000005` | `addi x1, x0, 5` |
| x2 | `0x0000000A` | `addi x2, x0, 10` |
| x3 | `0x0000000F` | `add x3, x1, x2` (EX→EX forward) |
| x4 | `0x00000005` | `sub x4, x2, x1` (MEM→EX forward) |
| x5 | `0x00000000` | `addi x5, x0, 0` |
| x6 | `0x0000000F` | `lw x6, 0(x5)` (load-use stall) |
| x7 | `0x00000014` | `add x7, x6, x1` (MEM→EX forward) |
| x8 | `0xFFFFFFFF` | `addi x8, x0, -1` (sign extension) |
| x9 | `0x00000004` | `add x9, x8, x1` (negative arithmetic) |
| x10 | `0x00010000` | `lui x10, 0x10` (UART base address) |
| x11 | `0x00020000` | `lui x11, 0x20` (GPIO base address) |
| x12 | `0x000000A5` | `lw x12, 4(x11)` (GPIO_IN read) |

### AXI Peripheral Assertions (2 checks)

| Target | Expected | Source |
|--------|---------|--------|
| `dut.uart.tx_shift_reg` | `0x0F` | SW to UART TX_DATA |
| `gpio_out` (top-level) | `0x05` | SW to GPIO_OUT |

### CSR Assertions (5 checks)

| Target | Expected | Source |
|--------|---------|--------|
| `dut.cpu.rfu.reg_mem[21]` | `0x00000000` | Old mscratch returned to rd by CSRRW |
| `dut.cpu.rfu.reg_mem[22]` | `0x00000000` | mhartid hardwired to 0 |
| `dut.cpu.csr.mscratch_reg` | `0x000000AB` | New value written by CSRRW |
| `dut.cpu.csr.mtvec_reg` | `0x00100000` | Written by second CSRRW |
| `dut.cpu.rfu.reg_mem[24]` | != `0` | mcycle counter running |

**Total: 19 assertions — 19/19 passing.**

---

## 7. Waveform Analysis

The simulation generates `processor_sim.vcd`. To view with GTKWave:

```bash
gtkwave processor_sim.vcd
```

### Recommended Signal Groups

**Control flow:**
```
tb_top.dut.cpu.ifu.pc
tb_top.dut.cpu.IF_ID.instr_out
tb_top.dut.cpu.combined_pc_stall
tb_top.dut.cpu.hdu.if_id_flush
tb_top.dut.cpu.hdu.id_ex_flush
```

**Data forwarding:**
```
tb_top.dut.cpu.fwu.forward_a
tb_top.dut.cpu.fwu.forward_b
tb_top.dut.cpu.alu_src1
tb_top.dut.cpu.alu_src2
tb_top.dut.cpu.alu_inst.result
```

**AXI transaction:**
```
tb_top.dut.axi_master.state
tb_top.dut.axi_master.mem_stall
tb_top.dut.cpu.mem_addr
tb_top.dut.cpu.mem_sw
tb_top.dut.cpu.mem_lb
```

**CSR path:**
```
tb_top.dut.cpu.csr.mtvec_reg
tb_top.dut.cpu.csr.mscratch_reg
tb_top.dut.cpu.csr.mcycle_reg
tb_top.dut.cpu.csr_en_WB
tb_top.dut.cpu.csr_waddr_WB
```

---

## 8. Corner Cases Exercised

| Scenario | Test | Verified |
|----------|------|----------|
| Write to x0 (rd=x0) | `csrrw x0, mtvec, x23` | RF write suppressed; CSR write occurs ✓ |
| Sign extension of 12-bit negative | `addi x8, x0, -1` | x8 = 0xFFFFFFFF ✓ |
| Negative arithmetic | `add x9, x8, x1` | -1 + 5 = 4 ✓ |
| EX→EX forwarding | `add x3, x1, x2` immediately after both sources written | x3 = 15 ✓ |
| Load-use stall | `lw x6` followed immediately by `add x7, x6, x1` | x7 = 20 ✓ |
| AXI peripheral read | `lw x12, 4(x11)` from GPIO_IN | x12 = 0xA5 ✓ |
| CSR atomic RMW | `csrrw x21, mscratch, x20` | x21=old(0), mscratch=new(0xAB) ✓ |
| Hardwired-zero CSR | `csrrs x22, mhartid, x0` | x22 = 0 ✓ |
| Free-running counter | `csrrs x24, mcycle, x0` | x24 > 0 ✓ |

---

## 9. Known Limitations

| Limitation | Impact | Notes |
|------------|--------|-------|
| No branch coverage test | Branches are implemented and wired but no taken-branch test is exercised in the current program | Adding a `bne`/`beq` test would verify the 2-cycle flush |
| XORI ALU bug | `XORI` instruction would produce wrong results (ALU op `6'b001111` is a left shift, not XOR-immediate) | Not exercised in simulation |
| AUIPC not implemented | Programs using `auipc` (required for position-independent code) will execute as NOP | Opcode in `imm_gen` but not in `control_unit` |
| JALR not implemented | Indirect jumps (required for function returns in compiled C) not supported | Opcode in `imm_gen` but not decoded |
| Sub-word memory access | Only full 32-bit word LW/SW; LB/LH/LBU/LHU/SB/SH byte-enables not wired through AXI | `wstrb` always `4'b1111` |
| Single test program | Regression coverage depends on one manually written hex program | No automated random or directed test generator |
| Trap redirect not verified | `mtvec` is written and verified, but no test verifies the pipeline actually redirects execution to `mtvec` | Timer IRQ / ECALL execution path not end-to-end verified |
| No formal verification | No SystemVerilog assertions (SVA) or formal property checks | Simulation-only verification |
