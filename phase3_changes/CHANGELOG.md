# Phase 3 – GCC Toolchain Integration – Change Log
# ==========================================================
# LAST VERIFIED: All 9 self-check tests PASS in simulation.
# ==========================================================

## Overview
Phase 3 connects the pipelined RISC-V processor to the real-world software
ecosystem. Instead of manually writing hex bytes, programs can now be written
in C or Assembly, compiled with the RISC-V GCC cross-compiler, and loaded
directly into simulation via $readmemh.

---

## Files Added

### `programs/startup.S`
  WHY: C programs can't run on bare metal without setup. This file does what
       the OS normally handles: zeros all registers, sets the stack pointer,
       then calls main(). This is called a "crt0" (C runtime zero).
  WHAT: A minimal RISC-V assembly startup that jumps to main() after clearing
        the register file and setting sp = 0x3FC.

### `programs/linker.ld`
  WHY: Without a linker script, GCC places .text at 0x80000000 (Linux default),
       but our instruction memory starts at 0x00000000. The linker script forces
       code into IMEM (0x0) and data into DMEM (0x1000).
  WHAT: A MEMORY-region-based linker script with .text, .rodata, .data, .bss
        sections mapped to IMEM and DMEM.

### `programs/test_program.c`
  WHY: A real C program demonstrates that the processor can run software
       written by a programmer, not a hardware engineer.
  WHAT: Computes sum(1..10)=55 and fibonacci(7)=13. Uses loops (branch),
        function calls (JAL/JALR), and integer arithmetic — covering most
        pipeline paths.

### `programs/compile.bat`
  WHY: Automates the 3-step GCC→objcopy→hex_convert flow so the user
       only runs one command.
  WHAT: Detects which GCC variant is installed, compiles C+Assembly to ELF,
        strips to binary, converts to byte-per-line hex.
       GCC flags explained:
         -march=rv32i   → compile for RV32I base ISA (no extensions, matches our CPU)
         -mabi=ilp32    → 32-bit integer ABI (int=32, long=32, pointer=32)
         -nostdlib      → no C standard library (we have no OS)
         -O0            → no optimization (easier to trace in waveform)
         -T linker.ld   → use our custom linker script

### `tools/hex_convert.py`
  WHY: $readmemh needs text in "one hex byte per line" format. objcopy produces
       raw binary. This Python script bridges the gap — no toolchain needed for
       simple tests.
  WHAT: Reads a .bin file byte-by-byte, writes each as a 2-char hex line.
        Also pads to 1024 bytes to suppress Verilog warnings.

---

## Files Modified

### `testbench/tb_top.sv` (REPLACED tb_top)
  WHY: The old testbench just ran the clock for 10000ns and printed nothing.
       A self-checking testbench is the industry standard — it tells you
       PASS or FAIL automatically.
  WHAT: Rewritten from scratch with:
    - reset sequence (3 cycles hold)
    - 200-cycle execution window (covers any hazard stalls)
    - `check()` task that compares actual vs. expected register values
    - Final summary: "X PASS, Y FAIL"
    - Accesses register file directly via: dut.rfu.reg_mem[N]
  Interview angle: "Hierarchical signal access lets the testbench peek inside
    the DUT without adding probe outputs to the RTL."

### `instruction.hex` (REPLACED old ad-hoc bytes)
  WHY: The old hex was a random mix of instructions from early testing.
       Phase 3 needs a precise, documented, self-consistent program.
  WHAT: 11 hand-assembled RV32I instructions that cover:
    - ADDI (immediate arithmetic + sign extension)
    - ADD, SUB (register arithmetic + forwarding)
    - SW (store word → tests write path of data memory)
    - LW (load word → triggers load-use hazard stall)
    - ADD after LW → verifies the stall resolved correctly
    - JAL x0, 0 → infinite loop (halts cleanly, no runaway PC)
  Expected results: x1=5 x2=10 x3=15 x4=5 x5=0 x6=15 x7=20 x8=0xFFFFFFFF x9=4

---

## Verification Results
  Simulation run: .\compile_and_run.bat
  Output:
    [PASS] x1 = 5          (addi x1,x0,5)
    [PASS] x2 = 10         (addi x2,x0,10)
    [PASS] x3 = 15         (add  x3,x1,x2)
    [PASS] x4 = 5          (sub  x4,x2,x1)
    [PASS] x5 = 0          (addi x5,x0,0)
    [PASS] x6 = 15         (lw   x6,0(x5))
    [PASS] x7 = 20         (add  x7,x6,x1)
    [PASS] x8 = -1         (addi x8,x0,-1)
    [PASS] x9 = 4          (add  x9,x8,x1)
    *** ALL TESTS PASSED – PIPELINE IS CORRECT ***

---

## Top Interview Topics from Phase 3

  1. What is a bare-metal startup file?
     → It performs the init an OS would normally do: zero registers,
       set sp, call main(). Essential when there's no OS.

  2. What does a linker script do?
     → It tells the linker WHERE in address space to place each section.
       Code at 0x0 (our IMEM), data at 0x1000 (our DMEM).

  3. What is $readmemh and why do we use it?
     → A Verilog system task that reads a text hex file into a memory array.
       It decouples firmware from RTL — you can change the program without
       touching any Verilog.

  4. What is a self-checking testbench?
     → A testbench that compares DUT outputs to golden values automatically.
       Enables regression testing — run it after any RTL change to ensure
       no regressions.

  5. How did you verify the load-use hazard was handled correctly?
     → The test program has LW x6, 0(x5) followed immediately by
       ADD x7, x6, x1. Without a stall, x7 would use the old (wrong) value
       of x6. The testbench checks x7=20, which is only correct if the
       hazard detection unit inserted a stall cycle.
