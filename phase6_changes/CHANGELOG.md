# Phase 6 – FPGA IP Core (Zynq UltraScale+) – Change Log

**Verified in Icarus Verilog:**
- Core regression `compile_and_run.bat`: **21 PASS, 0 FAIL** (the 19 original checks plus 2 new ones)
- IP regression `run_axi_wrapper_tb.bat`: **17 PASS, 0 FAIL**

**Not yet verified:** Vivado synthesis and implementation, and the Vitis app. Neither Vivado nor a C compiler is installed on this PC.

The original files are kept in `phase6_changes/orig/`.

---

## What is Phase 6?

The SoC becomes an IP core that the Zynq UltraScale+ PS (Cortex-A53) can drive.
Over AXI4-Lite, the PS can:

- load a RISC-V program,
- start and stop the core, and
- read its result,

all without re-synthesising the design. Full board flow: `docs/RISCV_IP_Core_Zynq_UltraScalePlus_Guide.pdf`.

```
 Zynq PS --M_AXI_HPM0_FPD--> SmartConnect --S_AXI--> riscv_soc_axi
                                                      |- CTRL/STATUS/PC/CYCLES/TOHOST/ID regs
                                                      |- IMEM write window 0x1000-0x1FFF
                                                      '- top_soc (CPU + AXI bus + SRAM/UART/GPIO/MAILBOX)
```

---

## Files added

| File | Purpose |
|------|---------|
| `riscv_soc_axi.v` | IP top level. AXI4-Lite slave with Xilinx port names, `aclk`/`aresetn`, `done_irq`. Register map is in the file header. |
| `mailbox.v` | TOHOST slave at `0x0003_0000`. A program writes 1 (pass) or `(N<<1)\|1` (fail at test N). |
| `testbench/tb_axi_wrapper.sv` | Acts as the PS: reads ID, loads the program over AXI, runs it, polls DONE, checks pass and fail detection, reloads a second program. |
| `run_axi_wrapper_tb.bat` | Builds and runs the IP testbench. |
| `programs/selftest/selftest.S` | Self-checking program with 12 tests: ALU, shifts, compares, logic, LUI/AUIPC, forwarding, SRAM + load-use, all 6 branches, JAL/JALR, GPIO, unmapped address, CSRs. |
| `programs/phase5_test/phase5_test.S` | Source of `instruction.hex`: the phase-5 program plus a TOHOST write. |
| `tools/rvasm.py` | Small RV32I + Zicsr assembler. Needs no GCC; outputs one word per line. |
| `tools/hex2header.py` | Converts a `.hex` file into a C array for the Vitis app. |
| `tools/bytes2words.py` | Converts old byte-per-line hex files to the word format. |
| `fpga/vitis/riscv_test_app.c`, `program.h` | Bare-metal Cortex-A53 test harness. |

---

## Files changed: FPGA readiness

| File | Change | Why |
|------|--------|-----|
| `INSTRUCTION_MEMORY.v` | Byte-wide 1 KB ROM replaced by a word-wide 4 KB LUTRAM. It has an async read, a sync write port, and an `INIT_FILE` parameter. Empty words hold NOP. | The PS can load programs at run time, so a new test no longer needs a 20-minute rebuild. The word-wide array maps cleanly to LUTRAM. |
| `instruction.hex` | Now **one 32-bit word per line**, generated from `programs/phase5_test/phase5_test.S`. | Matches the new memory format. |
| `top_riscv.v` | Adds the `IMEM_INIT_FILE` parameter, an IMEM write port, and a `dbg_pc` output. | Program loading and debug. |
| `top_soc.v` | Adds the `UART_CLKS_PER_BIT` parameter (default 868 = 100 MHz / 115200), the `IMEM_INIT_FILE` parameter, the mailbox slave, and the new ports. | The hard-coded value of 10 gave 10 Mbaud at 100 MHz. |
| `axi_lite_interconnect.v` | Adds a 4th slave (mailbox) and a default slave that answers unmapped addresses with DECERR and `0xDEADBEEF`. Also fixes the address comments. | Before, a load or store to an unmapped address hung the CPU forever. |
| `testbench/tb_top.sv` | Overrides the parameters for simulation and adds the TOHOST and DBG_PC checks. | |
| `tools/hex_convert.py`, `programs/compile.bat`, `programs/hello_world/build.bat`, `gen_hex.py` | Now output the word-per-line format. `hello_world` uses `objcopy -O binary` plus `hex_convert.py`. | Keeps the GCC flow compatible with the new IMEM. |

---

## Bugs found by the new self-checking program, and fixed

The original 19-check testbench never exercised these paths. Each one breaks GCC-compiled code.

| # | File | Bug | Fix |
|---|------|-----|-----|
| 1 | `alu.v` | **SLLI** computed `imm << shamt` instead of `rs1 << shamt`. | `src1 << shamt` |
| 2 | `alu.v` / `control_unit.v` | **SRAI** used the R-type SRA path, which shifts by register `x[shamt]`, not by shamt. | New ALU code `6'b010010`: `$signed(src1) >>> shamt` |
| 3 | `alu.v` | **SRA/SRAI** did a logical shift: `>>>` on an unsigned operand. | `$signed(src1) >>> ...` |
| 4 | `alu.v` | **SLT, BLT** compared unsigned. | `$signed` compare |
| 5 | `alu.v` | **SLTI** had its operands reversed (`imm < rs1`) and compared unsigned. | `$signed(src1) < $signed(imm)` |
| 6 | `alu.v` | **BGE** had its operands reversed and compared unsigned. **BGEU** had its operands reversed. | `src1 >= src2` (signed / unsigned) |
| 7 | `alu.v` | **SLL/SRL/SRA** used all 32 bits of rs2 as the shift amount. | `rs2[4:0]` |
| 8 | `alu.v` | No `default` in the case statement. | `default: result = 0` (avoids X and latch inference) |
| 9 | `top_riscv.v` | **GPR forwarding from MEM** sent `alu_result_MEM` for CSR instructions. A CSR instruction followed by a use of its rd read garbage. | Forward `csr_rdata_MEM` when `csr_en_MEM` |
| 10 | `top_riscv.v` | **CSR read-after-write hazard.** CSRs are read in ID and written in WB, so a CSR access within 3 instructions of a CSR write saw the old value. | MEM/WB-to-EX CSR forwarding plus a WB-to-ID bypass |
| 11 | `top_riscv.v` | **CSRRS/CSRRC with rs1=x0 still wrote the CSR.** The spec forbids this, and it pushed stale `mcycle` values back. | Write suppressed: the address is retargeted to unimplemented CSR 0x000 |
| 12 | `csr_file.v` | **`mcycle_reg`/`mcycleh_reg` were assigned in two `always` blocks.** Icarus accepts this, but Vivado synthesis errors on a multi-driven net. | Single driver block |
| 13 | old `instruction.hex` | `lw x6,0(x5)` was encoded `00028303`, which is **LB**. It passed only because 15 fits in a byte. | The assembler emits the correct `0002a303` |

---

## Register map of `riscv_soc_axi` (S_AXI, 16 KB window)

| Offset | Name | Access | Meaning |
|--------|------|--------|---------|
| 0x0000 | CTRL | RW | bit0 HOLD: 1 = RISC-V held in reset. Reset value is 1. |
| 0x0004 | STATUS | RO | bit0 RUNNING, bit1 DONE |
| 0x0008 | DBG_PC | RO | Fetch PC |
| 0x000C | CYCLES | RO | Cycles since HOLD was released. Freezes at DONE. |
| 0x0010 | GPIO_OUT | RO | `gpio_out[7:0]` |
| 0x0014 | TOHOST | RO | Last value written by the CPU to `0x0003_0000` |
| 0x0018 | ID | RO | `0x52563332` ("RV32") |
| 0x1000–0x1FFF | IMEM | WO | Program word i at `0x1000 + 4*i`. Write only while HOLD = 1. |

CPU-side address map: SRAM `0x0000_xxxx`, UART `0x0001_xxxx`, GPIO `0x0002_xxxx`, MAILBOX `0x0003_xxxx`. Everything else returns DECERR.

---

## Vivado automation (`fpga/vivado/`)

| File | Purpose |
|------|---------|
| `common.tcl` | Shared settings: RTL file list, `key=value` options, board-to-part lookup, a GUI-safe `finish` |
| `synth_check.tcl` / `.bat` | Out-of-context synthesis with utilization and timing reports. Fails if latches are inferred or the timing estimate fails. |
| `package_ip.tcl` / `.bat` | Packages `user.org:user:riscv_soc_axi:1.0` into `fpga/ip_repo`: S_AXI, clock/reset association, 16 KB memory map, UART parameter |
| `build_bd.tcl` / `.bat` | Builds the Zynq UltraScale+ block design (HPM0_FPD, SmartConnect, reset, constant `gpio_in`, IRQ, System ILA), then bitstream, reports and `.xsa` |
| `run_all.bat` | Runs all three steps: `run_all.bat board=zcu104 jobs=8` |
| `README.md` | Usage and options |

These scripts were dry-run with Vivado commands stubbed in Tcl 8.6. They have not been run in a real Vivado yet.

---

## Next steps (on the Vivado machine)

1. `fpga\vivado\run_all.bat board=<your board>`. This runs the synthesis check, packaging, and the block design through to bitstream and `.xsa`.
2. In Vitis, create a platform from `fpga/build/riscv_zynq_<board>.xsa` and run `fpga/vitis/riscv_test_app.c` (guide section 7).
