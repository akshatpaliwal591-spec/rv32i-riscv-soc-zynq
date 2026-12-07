# RV32I 5-Stage Pipelined RISC-V SoC

[![Simulation](https://img.shields.io/badge/simulation-core%2021%2F21%20%7C%20AXI%20IP%2017%2F17%20%7C%20SoC%206%2F6-brightgreen)]()
[![ISA](https://img.shields.io/badge/ISA-RV32I%20%2B%20Zicsr%20%2B%20M--mode%20traps-blue)]()
[![Simulator](https://img.shields.io/badge/simulator-Icarus%20Verilog-lightgrey)]()

A 5-stage pipelined RISC-V processor (RV32I + Zicsr, machine mode). It is built into a small SoC with a parameterised AXI4-Lite crossbar, standard CLINT and PLIC interrupt controllers, and self-written peripherals: UART, GPIO, timer, PWM, SPI and I2C. The SoC is also packaged as an FPGA IP core (`riscv_soc_axi`) for the Zynq UltraScale+.

- **Phase 6:** FPGA IP core and Vivado flow. See [`phase6_changes/CHANGELOG.md`](phase6_changes/CHANGELOG.md) and the board guide [`docs/RISCV_IP_Core_Zynq_UltraScalePlus_Guide.pdf`](docs/RISCV_IP_Core_Zynq_UltraScalePlus_Guide.pdf).
- **Phase 7:** interrupts, peripherals and a precise trap path. See [`phase7_changes/CHANGELOG.md`](phase7_changes/CHANGELOG.md) and [`phase7_changes/DESIGN.md`](phase7_changes/DESIGN.md).

---

## Features

| Category | Detail |
|----------|--------|
| **ISA** | RV32I + Zicsr, machine mode. ECALL, EBREAK, MRET, WFI (NOP), FENCE (NOP). Unknown encodings raise an illegal-instruction exception. |
| **Pipeline** | IF → ID → EX → MEM → WB. MEM→EX and WB→EX forwarding (including CSR results), 1-cycle load-use stall, branches resolved in EX (2-cycle penalty). |
| **Traps** | Precise. Exceptions, interrupts and MRET are all decided in EX. The EX instruction is killed, `mepc` is its PC, and older instructions retire. Interrupt priority is MEI > MSI > MTI. `mtvec` supports direct and vectored mode. |
| **CSRs** | mstatus, misa, mie, mip, mtvec, mscratch, mepc, mcause, mtval, mcycle(h), minstret(h), cycle/instret shadows, mvendorid/marchid/mimpid/mhartid |
| **Interrupts** | CLINT: `msip`, 64-bit `mtime`/`mtimecmp`. PLIC: 6 sources, 3-bit priorities, threshold, claim/complete. Standard SiFive/RISC-V layout, as FreeRTOS and Zephyr expect. |
| **Bus** | AXI4-Lite. `axi_lite_xbar` is a 1-master / N-slave crossbar with a base and mask per slave. A DECERR default slave reads 0xDEADBEEF. |
| **Peripherals** | 16 KB SRAM (block RAM). UART TX+RX with 16-byte FIFOs. 8-bit GPIO with edge IRQs. 32-bit timer with prescaler and auto-reload. 4-channel PWM. SPI master (modes 0–3). I2C master (open drain, clock stretching). TOHOST mailbox. |
| **Instruction memory** | 16 KB, loadable at run time over AXI (Zynq PS), from a hex file, or by the UART bootloader. Also readable/writable on the data bus at `0x0800_0000` (Phase 8), so C constants and self-loading work. |
| **Software** | C with GCC (`sw/`): crt0, linker script, printf, interrupt handlers in C, UART bootloader with CRC-32 |
| **Verification** | Core testbench 21/21. AXI IP testbench 20/20. SoC testbench 12/12: 6 assembly programs (including an interrupt stress test that is mutation-checked against the old trap bugs), 3 C programs, and the same 3 loaded through the bootloader. |
| **FPGA IP** | `riscv_soc_axi.v`: AXI4-Lite control slave (load/run/status), `done_irq`, single clock `aclk`, active-low `aresetn` |

---

## SoC address map

| Base | Size | Slave | Interrupt |
|------|------|-------|-----------|
| `0x0000_0000` | 64 KB window (16 KB RAM) | SRAM | – |
| `0x0001_0000` | 64 KB | UART | PLIC 1 |
| `0x0002_0000` | 64 KB | GPIO | PLIC 2 |
| `0x0003_0000` | 64 KB | Mailbox (TOHOST) | – |
| `0x0004_0000` | 64 KB | Timer | PLIC 3 |
| `0x0005_0000` | 64 KB | PWM | – |
| `0x0006_0000` | 64 KB | SPI master | PLIC 4 |
| `0x0007_0000` | 64 KB | I2C master | PLIC 5 |
| `0x0200_0000` | 64 KB | CLINT | mip.MSIP / mip.MTIP |
| `0x0800_0000` | 64 KB window (16 KB IMEM) | IMEM data port (Phase 8): C code, constants, bootloader writes | – |
| `0x0C00_0000` | 64 MB | PLIC | mip.MEIP |
| (pin) | | `ext_irq` | PLIC 6 |
| anything else | | default slave: DECERR, reads `0xDEADBEEF` | |

## Peripheral registers (byte offsets)

**UART** (`uart.v`)
| Off | Name | Description |
|-----|------|-------------|
| 0x00 | DATA | W: push to TX FIFO. R: pop RX FIFO; `[7:0]` byte, `[31]` = 1 if the FIFO was empty |
| 0x04 | STATUS | `[0]` TX_BUSY `[1]` TX_FULL `[2]` RX_VALID `[3]` RX_FULL `[4]` RX_OVERRUN (W1C) `[5]` FRAME_ERR (W1C) |
| 0x08 | IE | `[0]` RX_VALID irq, `[1]` TX_EMPTY irq |
| 0x0C | BAUD | clocks per bit (reset = `UART_CLKS_PER_BIT`) |

**GPIO** (`gpio.v`): 0x00 OUT, 0x04 IN, 0x08 IRQ_EN, 0x0C IRQ_PEND (W1C), 0x10 IRQ_EDGE (0 = rising, 1 = falling)

**Timer** (`timer.v`): 0x00 CTRL (`[0]` EN `[1]` AUTO_RELOAD `[2]` IE), 0x04 LOAD, 0x08 COUNT, 0x0C PRESCALE, 0x10 STATUS (`[0]` EXPIRED, W1C). It counts down. Period = (LOAD+1) × (PRESCALE+1) clocks.

**PWM** (`pwm.v`): 0x00 CTRL (`[3:0]` enable), 0x04 PERIOD, 0x08 PRESCALE, 0x0C CNT (read only), 0x10–0x1C DUTY0–3. `out = cnt < DUTY`. New values take effect at the next period.

**SPI** (`spi_master.v`): 0x00 DATA (a write starts an 8-bit transfer; a read returns the received byte), 0x04 STATUS (`[0]` BUSY `[1]` DONE W1C), 0x08 CTRL (`[0]` CPOL `[1]` CPHA `[2]` IE), 0x0C CLKDIV (half period = CLKDIV+1 clocks, minimum 2), 0x10 CS (`cs_n` pin)

**I2C** (`i2c_master.v`):
- 0x00 CLKDIV: quarter period = CLKDIV+1 clocks.
- 0x04 TXDATA.
- 0x08 CMD: `[0]` START `[1]` STOP `[2]` WRITE `[3]` READ `[4]` NACK.
- 0x0C RXDATA.
- 0x10 STATUS: `[0]` BUSY `[1]` RX_NACK `[2]` DONE (W1C).
- 0x14 CTRL: `[0]` IE.

**CLINT** (`clint.v`): 0x0000 msip, 0x4000/0x4004 mtimecmp lo/hi (reset all ones), 0xBFF8/0xBFFC mtime lo/hi

**PLIC** (`plic.v`): 0x000000 + 4·id priority, 0x001000 pending, 0x002000 enable, 0x200000 threshold, 0x200004 claim/complete

**Mailbox** (`mailbox.v`): 0x00 TOHOST. Writing 1 means PASS; writing (N<<1)|1 means test N failed.

---

## Supported instructions

| Group | Instructions |
|-------|--------------|
| R-type | ADD SUB SLL SLT SLTU XOR SRL SRA OR AND |
| I-type | ADDI SLTI SLTIU XORI ORI ANDI SLLI SRLI SRAI |
| Loads / stores | LB LH LW LBU LHU, SB SH SW (AXI `wstrb` byte enables) |
| Branches / jumps | BEQ BNE BLT BGE BLTU BGEU, JAL, JALR |
| Upper immediate | LUI, AUIPC |
| Zicsr | CSRRW CSRRS CSRRC CSRRWI CSRRSI CSRRCI |
| System | ECALL (cause 11), EBREAK (cause 3, `mtval` = PC), MRET, WFI (NOP), FENCE / FENCE.I (NOP) |
| Illegal | Unknown opcodes, reserved funct3/funct7, and MUL/DIV (M is not implemented yet) trap with cause 2 |

Misaligned accesses and accesses to unimplemented CSRs do not trap yet. Unimplemented CSRs read as 0.

---

## Pipeline

| Stage | Module(s) | Key operations |
|-------|-----------|----------------|
| **IF** | `instruction_fetch_unit`, `instruction_memory` | PC advance / redirect (trap > MRET > branch), fetch |
| **ID** | `control_unit`, `register_file`, `imm_gen`, `csr_file` | Decode (incl. illegal detection), register and CSR read |
| **EX** | `alu`, `forwarding_unit`, `hazard_detection`, trap logic | ALU, branch resolve, CSR write value, **trap / interrupt / MRET decision** |
| **MEM** | `axi_lite_master` | AXI-Lite load/store (stalls the pipeline until the response arrives) |
| **WB** | `register_file`, `csr_file` | Register and CSR write-back, `minstret` count |

---

## Directory structure

```
Proccesor/
├── top_riscv.v                # CPU core: datapath, hazards, precise trap logic
├── alu.v  control_unit.v  imm_gen.v  register_file.v  csr_file.v
├── forwarding_unit.v  hazard_detection.v  pipeline_regs.v
├── instruction_fetch_unit.v  INSTRUCTION_MEMORY.v
├── top_soc.v                  # SoC: CPU + AXI master + crossbar + peripherals
├── axi_lite_master.v          # CPU -> AXI4-Lite bridge
├── axi_lite_xbar.v            # 1-to-N AXI4-Lite crossbar (Phase 7)
├── axil_regif.v               # AXI4-Lite -> register strobes helper (Phase 7)
├── axi_lite_sram.v            # 16 KB SRAM
├── uart.v  gpio.v  timer.v  pwm.v  spi_master.v  i2c_master.v  mailbox.v
├── clint.v  plic.v            # interrupt controllers (Phase 7)
├── imem_bridge.v              # IMEM on the data bus at 0x0800_0000 (Phase 8)
├── riscv_soc_axi.v            # IP-core top for the Zynq PS (Phase 6/7/8)
├── instruction.hex            # program for tb_top (from programs/phase5_test)
├── compile_and_run.bat        # core regression        (tb_top, 21 checks)
├── run_axi_wrapper_tb.bat     # IP regression          (tb_axi_wrapper, 20 checks)
├── run_soc_tests.bat          # SoC regression         (tb_soc, 12 runs: asm + C + bootloader)
├── testbench/                 # tb_top.sv, tb_axi_wrapper.sv, tb_soc.sv (+ I2C slave model)
├── programs/                  # phase5_test, selftest, phase7/*.S (+ .hex)
├── sw/                        # C runtime (crt0, link.ld, lib), apps, build.py (Phase 8)
├── tools/                     # rvasm.py (mini assembler), hex2header.py, uart_boot.py, ...
├── fpga/vivado/               # synth check, IP packaging, block design (Tcl)
├── fpga/vitis/                # bare-metal Cortex-A53 test app
├── docs/                      # guides and engineering notes
└── phase2_changes/ … phase8_changes/   # per-phase change logs and backups
```

---

## Running the simulations

Prerequisites: [Icarus Verilog](http://iverilog.icarus.com/) and Python 3 on `PATH`. [GTKWave](http://gtkwave.sourceforge.net/) is optional.

```bat
compile_and_run.bat        :: core: phase-5 program, 21 checks
run_axi_wrapper_tb.bat     :: IP wrapper: load over AXI, selftest, 20 checks
run_soc_tests.bat          :: SoC: interrupts + peripherals (asm), C programs, bootloader
```

`run_soc_tests.bat` assembles every program in `programs/phase7/` and runs each one on `testbench/tb_soc.sv`:

| Program | What it checks |
|---------|----------------|
| `irq_test.S` | ECALL/EBREAK/illegal causes and `mepc`/`mtval`; a CSR write right before a trap; MRET wrong path; MSI masking via `mie`/`mstatus`; vectored `mtvec`; MTI; **about 150 timer interrupts on a load/store/branch loop with a checksum that must match the interrupt-free run**; WFI; counters |
| `plic_test.S` | Timer, UART RX, GPIO rising/falling edge, ext_irq through the PLIC; priority order; threshold; enable mask; auto-reload; claim of 0 |
| `uart_test.S` | TX→RX loopback, FIFO full, overrun (W1C), baud change, IRQ lines |
| `spi_test.S` | All four SPI modes in loopback, plus an independent wire-level monitor (`+spi`) |
| `i2c_test.S` | Writes, repeated-start reads, ACK/NACK and clock stretching against an I2C slave model at 0x50 (`+i2c`) |
| `pwm_timer_test.S` | Timer one-shot, prescaler and auto-reload. The testbench measures PWM duty 25/50/75/0 % (`+pwm`). |

It then builds the C programs in `sw/apps/` (Phase 8; skipped with a warning if no RISC-V GCC is found) and runs them directly and through the UART bootloader:

| Program | What it checks |
|---------|----------------|
| `hello` | printf over the UART (the testbench prints the line as `UART> ...`) |
| `ctest` | .data/.bss start-up, constants read from IMEM, libgcc mul/div, jump tables, recursion, function pointers, printf formats, byte stores |
| `irqc` | MTI, MSI, PLIC and ECALL handled by a C function marked `interrupt("machine")` |
| `boot` + each of the above | the bootloader receives the program over the UART, checks CRC-32 and runs it |

To run one program: `vvp simv_soc +prog=programs/phase7/irq_test.hex`

### Writing programs in C

```bat
python sw\build.py --all
vvp simv_soc +prog=sw/build/ctest.hex
```

See [`sw/README.md`](sw/README.md) for the memory layout, the toolchain and the bootloader.

### Writing programs without GCC

```bat
python tools\rvasm.py my_test.S my_test.hex --listing
python tools\hex2header.py my_test.hex fpga\vitis\program.h
```

`rvasm.py` supports RV32I, Zicsr, `.equ` constants, and common pseudo-instructions (`li`, `la`, `call`, `ret`, `csrr`/`csrw`/`csrs`/`csrc`, `bgt`/`ble`, ...).

---

## FPGA flow (Vivado)

See [`fpga/vivado/README.md`](fpga/vivado/README.md). With Vivado on PATH:

```bat
fpga\vivado\run_all.bat board=zcu104 jobs=8
```

This runs the synthesis check, packages the IP, and builds the Zynq UltraScale+ block design (with UART/SPI loopbacks inside the PL), the bitstream and `fpga/build/riscv_zynq_<board>.xsa` for Vitis.

---

## Roadmap

See [`docs/FutureWork.md`](docs/FutureWork.md). Next steps:
- ~~GCC toolchain, UART bootloader~~ (done in Phase 8), FreeRTOS port (CLINT/PLIC are now standard), Zephyr as a stretch goal
- RV32M, then RV32C, then a custom instruction with benchmarks
- riscv-tests / riscv-arch-test compliance, cocotb, riscv-formal
- CoreMark/MHz, Fmax and LUT/FF numbers measured on the board
