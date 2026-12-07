# Phase 8 design notes

## 1. Why C did not work before

The core is Harvard: instructions come from IMEM, loads and stores go to the AXI bus. GCC puts string literals, `const` tables, switch jump tables and the start values of initialised globals in the program image. With the image only in IMEM, a `lw` of a constant read the SRAM instead, so `printf("hi")` printed garbage. The old `programs/linker.ld` had a 1 KB IMEM and documented this limit.

## 2. Options considered

| Option | Cost | Decision |
|--------|------|----------|
| Copy all .rodata to RAM in crt0 | needs the data to be readable somewhere first: same problem | no |
| Unified memory: fetch from the AXI bus | every fetch becomes a multi-cycle bus access; needs a cache | later (with a cache) |
| **Second port on the IMEM, mapped on the data bus** | one extra LUTRAM read port + a small bridge | **chosen** |

LUTRAM gives any number of asynchronous read ports cheaply (each port is another copy of the LUTs). Writes stay single-ported: the PS load port has priority over the data port, and both are only used while the program is not fetching from the written word.

## 3. Address aliasing

Fetch uses `pc[AW+1:2]` and ignores the upper bits, so IMEM appears at `0x0000_0000` (reset) and `0x0800_0000` (where the data bus sees it). The program is linked at `0x0800_0000`. Reset starts at `0x0`, so crt0's first two instructions are an absolute jump (`lui` + `jalr`) to the high alias. After it, `auipc`-based addresses (which GCC/GAS use for `la` in non-PIC code) point at the data port. A relative jump would not work: it would stay in the low alias.

## 4. Memory map seen by C

| Region | Address | Contents |
|--------|---------|----------|
| ROM | `0x0800_0000`–`0x0800_3FFF` | .text, .rodata, .data load image (LMA) |
| RAM | `0x0000_0010`–`0x0000_3FFF` | .data (VMA), .bss, heap, stack (top `0x4000`) |

RAM starts at `0x10`: a variable at address 0 would compare equal to `NULL`, and GCC assumes no object has address 0. `__global_pointer$` sits 2 KB into the small-data area, so one `addi`/`lw` from `gp` reaches ±2 KB of globals.

## 5. Byte writes into a word-only RAM

The IMEM write port writes whole words. `imem_bridge` reads the old word on the same cycle (async read), merges the bytes selected by `WSTRB` and writes the result: a read-modify-write that takes no extra cycle because the read is combinational.

## 6. Self-modifying code rule

After writing code into IMEM, instructions already fetched are stale. The bootloader runs the new code with an indirect call (`jalr`), which flushes the pipeline. On cores with an instruction cache this is what `FENCE.I` is for.

## 7. Bootloader protocol

`"RVBL" | len (u32 LE) | crc32 (u32 LE) | len bytes`, loaded at `0x0800_1000` (the bootloader owns the first 4 KB).

- **Hunt** for the magic with a 32-bit shift register, so garbage before the frame is skipped.
- **Receive first, check later.** The receive loop only builds words and stores them. The bitwise CRC (about 50 instructions per byte) would be too slow for back-to-back bytes at the simulation baud rate (160 cycles per byte). It runs once at the end over IMEM, which also proves the IMEM writes landed.
- **Overrun check.** The UART's sticky `RX_OVERRUN` flag is cleared before the hunt and checked after the payload: a dropped byte gives `ERR overrun`, not a corrupt program.
- At 115200 baud and 100 MHz a byte takes 8680 cycles, so the board has far more margin than the simulation.

## 8. Interrupt handlers in C

`__attribute__((interrupt("machine")))` makes GCC save every register the handler uses (including caller-saved ones, because the interrupted code did not expect a call) and return with `mret`. The function address goes straight into `mtvec` (direct mode, 4-byte aligned). An `ecall` handler must advance `mepc` by 4, or it returns to the `ecall` forever.

## 9. Known limits

- 16 KB IMEM and 16 KB RAM. The next step is BRAM with a registered fetch, which needs the PC presented one cycle early.
- No RV32M yet: `*`, `/`, `%` call libgcc (`__mulsi3`: about 32 iterations).
- The block design loops `uart_tx` back to `uart_rx`. To use printf or the bootloader from a PC, make the UART pins external and add an XDC for a Pmod plus a USB-UART adapter.
