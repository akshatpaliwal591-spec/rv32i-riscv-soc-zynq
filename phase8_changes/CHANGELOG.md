# Phase 8 – C programs: GCC runtime, IMEM data port, UART bootloader

Goal: run ordinary C on the SoC (printf, globals, constants, interrupts in C) and load new programs over a serial line without the Zynq PS. Design notes are in [`DESIGN.md`](DESIGN.md). Every modified file is backed up in [`orig/`](orig/).

## Results

| Regression | Before | After |
|------------|--------|-------|
| `compile_and_run.bat` (tb_top) | 21/21 | 21/21 |
| `run_axi_wrapper_tb.bat` (tb_axi_wrapper) | 17/17 | 20/20 (3 new IMEM window checks) |
| `run_soc_tests.bat` (tb_soc) | 6/6 programs | 12/12 (6 asm, 3 C, 3 C via the bootloader) |

Negative checks run by hand:

| Check | Result |
|-------|--------|
| C program executes an illegal instruction | `_trap_default` reports TOHOST = ((0x100 + 2) << 1) \| 1, i.e. "test 258" |
| Bootloader gets a frame with one flipped bit | answers `ERR crc`, does not run it, waits again |

## Hardware

| File | Change |
|------|--------|
| `INSTRUCTION_MEMORY.v` | 16 KB (parameter `AW` = 12). New data-side port: async read `d_rdata`, write `d_we`/`d_wdata`. The PS load port keeps priority. |
| `imem_bridge.v` (new) | AXI4-Lite slave in front of the data port. Reads return the IMEM word; writes do read-modify-write with the byte strobes, so SB/SH work. |
| `top_riscv.v`, `top_soc.v` | `IMEM_AW` parameter; crossbar slave 10 = IMEM data port at `0x0800_0000` (64 KB window). |
| `riscv_soc_axi.v` | AXI address 16 bits. IMEM windows: `0x8000-0xBFFF` (whole 16 KB) and legacy `0x1000-0x1FFF` (first 4 KB). |
| `uart.v` | **Bug fix:** reading DATA with an empty RX FIFO returned `{1, 23'b0, stale byte}`; now exactly `0x8000_0000`. |
| `fpga/vivado/build_bd.tcl`, `common.tcl` | 64 KB address segment; `imem_bridge.v` in the RTL list. |

## Software (`sw/`, new)

| File | What |
|------|------|
| `sw/common/crt0.S` | Start-up: jump to the `0x0800_0000` alias, gp/sp, default trap handler, copy .data, zero .bss, call main, `_exit` → TOHOST |
| `sw/common/link.ld` | ROM `0x0800_0000` 16 KB (.text/.rodata/.data image), RAM `0x10`–`0x4000` (.data/.bss/stack) |
| `sw/common/lib.c/.h` | UART I/O, printf/snprintf, puts, memcpy/memmove/memset/memcmp, strlen/strcmp, `CHECK()` |
| `sw/common/soc.h` | Register map of every peripheral, CSR macros, CLINT helpers |
| `sw/build.py` | Finds the toolchain, builds `sw/apps/<app>` → `.elf .lst .map .bin .hex`; `--boot` builds for the bootloader |
| `sw/apps/hello` | printf + mcycle |
| `sw/apps/ctest` | 13 self-checks: .data/.bss, ROM constants, libgcc mul/div (32 and 64 bit), jump tables, recursion, function pointers, struct copy, printf formats, byte/half stores, memmove, CRC-16, CSRs |
| `sw/apps/irqc` | Interrupts in C with `__attribute__((interrupt("machine")))`: MTI, MSI, PLIC MEI with claim/complete, ECALL, interrupts during a C loop |
| `sw/apps/boot` | UART bootloader (920 bytes) |
| `tools/uart_boot.py` | Host side: frames an image, sends it over a serial port or writes a byte hex file for simulation |

## Testbenches and scripts

- `tb_soc.sv`: UART console monitor (prints `UART> ...`), UART feeder `+uart_in=<file>` (+`+uart_gap=N`), `+dump_imem=<file>`, `+noconsole`.
- `tb_axi_wrapper.sv`: loads through the `0x8000` window; checks both windows and a word past 4 KB.
- `run_soc_tests.bat`: builds and runs the C programs, directly and through the bootloader (skipped with a warning if no GCC is found).
- `fpga/vitis/riscv_test_app.c`, `tools/hex2header.py`: 4096-word programs through the `0x8000` window.

## Bug found and fixed

The first bootloader run "received" a frame before the testbench had sent a byte. Trace: the UART returned `0x800000xx` for an empty FIFO; the low byte is whatever the FIFO slot under the read pointer holds, X in simulation. GCC compiled `(d & EMPTY) ? -1 : d & 0xFF` as `bltz`. The core compares the whole word, so X low bits made the branch condition X, which Verilog treats as not taken, and the program used the garbage byte. Silicon would have branched correctly, but the RTL should never put undefined data on the bus. Fixed in `uart.v`. A second bootloader issue was found in the same trace: the overrun flag was cleared *after* the magic word, which could hide bytes lost while the FIFO was full. It is now cleared before the hunt.
