# Phase 7 – Interrupts, peripherals and a precise trap path

Goal: grow the core into a small SoC that can run interrupt-driven software (FreeRTOS next). The trap path, which had never been tested end to end, now works and is verified. Design notes are in [`DESIGN.md`](DESIGN.md). Every modified file is backed up in [`orig/`](orig/).

## Results

| Regression | Before | After |
|------------|--------|-------|
| `compile_and_run.bat` (tb_top) | 21/21 | 21/21 |
| `run_axi_wrapper_tb.bat` (tb_axi_wrapper) | 17/17 | 17/17 |
| `run_soc_tests.bat` (tb_soc, new) | – | 6/6 programs |

To check that `irq_test` would catch the old trap bugs, each bug was put back into `top_riscv.v` one at a time:

| Mutant | Result |
|--------|--------|
| T1: EX instruction not killed on a trap (register write) | FAIL in test 9 (checksum) |
| T2: MRET not executed in EX | FAIL in test 1 |
| T3: no wait for older CSR writes | FAIL (hangs: trap taken with stale `mtvec`) |
| T4: load-use stall wins over the trap flush | FAIL in test 9 |
| T5: interrupts taken on bubbles | FAIL (hangs) |

A store that executes twice is invisible to a program when both copies write the same RAM word with the same value. It only matters for I/O, and the kill logic covers stores and loads in the same way as register writes.

## CPU (`top_riscv.v`, `csr_file.v`, `control_unit.v`)

- **Precise traps in EX.** Exceptions, interrupts and MRET are decided in the EX stage. The EX instruction is killed and becomes a bubble in EX/MEM. `mepc` is its PC. MEM and WB complete normally. This fixes bugs T1 and T2.
- **CSR ordering.** A trap or MRET waits, at most 2 cycles, while an older CSR write is still in MEM/WB. This fixes T3.
- **Flush overrides stall.** The flush now wins over the load-use stall in IF/ID. This fixes T4.
- **Valid bits** (`valid_ID/EX/MEM/WB`): interrupts are only taken on real instructions (fixes T5), and `minstret` counts retired instructions.
- **Standard interrupts.** Inputs are `irq_msip`, `irq_mtip`, `irq_meip`. `mip`/`mie` use bits 3/7/11. Priority is MEI > MSI > MTI. `mtvec` vectored mode sends interrupts to BASE + 4·cause. The custom `mtimecmp` CSR (0x321) and the `ext_irq` core port are removed.
- **Decode** now covers EBREAK (cause 3, `mtval` = PC), WFI (NOP) and FENCE (NOP). Unknown opcodes, reserved funct3/funct7 encodings and MUL/DIV raise an illegal instruction (cause 2). Before, unknown encodings were NOPs, and EBREAK/WFI were treated as ECALL.
- **New CSRs:** misa, mtval, minstret(h), read-only cycle/instret shadows, mvendorid/marchid/mimpid. `mstatus.MPP` reads 3.

## Bus and peripherals

| File | What |
|------|------|
| `axi_lite_xbar.v` | New parameterised 1-to-N AXI4-Lite crossbar (BASE/MASK per slave, DECERR default slave). Replaces `axi_lite_interconnect.v`. |
| `axil_regif.v` | New AXI4-Lite → `wr_en`/`rd_en` register strobes. All new peripherals use it. |
| `axi_lite_sram.v` | Size parameter, 16 KB by default (was 1 KB), `ram_style = "block"` |
| `uart.v` | Replaces `uart_tx.v`: TX + RX, 16-byte FIFOs, status, overrun/frame error, IRQ, run-time BAUD register. The TX register offsets are unchanged. |
| `gpio.v` | Adds a 2-flop input synchroniser, per-pin edge IRQs (rising/falling), and a W1C pending register |
| `timer.v` | New: 32-bit down counter, prescaler, one-shot or auto-reload, IRQ |
| `pwm.v` | New: 4 channels, shared period, prescaler, glitch-free shadow registers |
| `spi_master.v` | New: modes 0–3, programmable SCK, CS register, DONE IRQ |
| `i2c_master.v` | New: byte-level commands (START/STOP/WRITE/READ/NACK), open drain, clock stretching, NACK detection, IRQ |
| `clint.v` | New: msip, 64-bit mtime/mtimecmp (SiFive layout) |
| `plic.v` | New: 6 level-triggered sources, priorities, threshold, enable, claim/complete |
| `top_soc.v` | Rewritten around the crossbar (10 slaves); new SPI/I2C/PWM/UART-RX pins |
| `riscv_soc_axi.v` | New pins, using the Xilinx `_i/_o/_t` I2C convention. CTRL bit 1 drives `ext_irq` (PLIC source 6). |

## Verification and tools

- **`testbench/tb_soc.sv` (new).** Loads any program through the IMEM port (`+prog=`). It models these board connections: UART, SPI and GPIO loopbacks; `ext_irq` = `gpio_out[7]`; an I2C bus with pull-ups. It also contains a behavioural I2C slave with clock stretching, an independent SPI wire monitor and a PWM duty-cycle measurement.
- **`programs/phase7/*.S` (new).** `irq_test`, `plic_test`, `uart_test`, `spi_test`, `i2c_test`, `pwm_timer_test`.
- **`run_soc_tests.bat` (new)** assembles and runs all six programs.
- **`tools/rvasm.py`** gains `.equ`, `la`, `call`, `wfi`, `fence`, `csrs`/`csrc`/`csrwi`/`csrsi`/`csrci`, `not`, `neg`, `seqz`, `snez`, `bltz`/`bgez`/`bgtz`/`blez`, `bgt`/`ble`/`bgtu`/`bleu`, and the new CSR names. Existing programs assemble bit-for-bit the same.
- **`programs/selftest`:** the unmapped-address test now uses `0x0100_0000`, because `0x0005_0000` is the PWM.
- **`tb_top.sv`, `tb_axi_wrapper.sv`** are updated for the new ports. The wrapper testbench loops UART and SPI back.

## Vivado scripts

- `common.tcl` has the new RTL file list.
- `package_ip.tcl` removes any IIC/SPI bus interface Vivado infers, so the pins stay plain ports.
- `build_bd.tcl` adds PL-internal loopbacks: UART tx→rx, SPI mosi→miso, and I2C `_t`→`_i` (idle, pulled-up bus). The System ILA gains `pwm_out` and `spi_sck` probes.

These scripts were dry-run with stubbed Vivado commands only, because Vivado is not installed on this PC.

## Known limitations

- Misaligned loads/stores and AXI error responses (DECERR) do not trap yet.
- Accesses to unimplemented CSRs read 0 instead of trapping.
- WFI does not stall. It is a NOP, which the spec allows.
