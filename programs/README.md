# Phase 3 – GCC Toolchain Integration

## What is this?
This folder contains everything needed to write programs in C or RISC-V Assembly and run them
on your custom pipelined RISC-V processor.

## Folder Structure

    programs/
        startup.S       <- Assembly startup code (sets up stack, calls main)
        test_program.c  <- C program with fibonacci + loop sum to test the CPU
        linker.ld       <- Linker script placing code at address 0x0 (your instruction memory base)

    tools/
        compile.bat     <- Windows script: runs GCC toolchain to produce instruction.hex
        hex_convert.py  <- Python fallback: converts a flat binary to byte-per-line hex

## How to Use (with RISC-V GCC Toolchain installed)

    1. Install the toolchain:
       Download from: https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases
       Add to PATH, e.g.: C:\xpack-riscv-none-elf-gcc-13.x.x-x.x\bin

    2. Compile your program:
       cd programs
       ..\tools\compile.bat

       This produces: instruction.hex in the project root.

    3. Simulate:
       cd ..
       .\compile_and_run.bat

       Watch for PASS or FAIL in the console output.

## How to Use (WITHOUT GCC – Python hex_convert fallback)

    If you do not have the RISC-V toolchain yet, you can still test the processor using
    hand-assembled hex programs. The instruction.hex in the root has been updated with a
    hand-assembled program that exercises all key pipeline paths (forwarding, load-use stall).

## What Programs Are Provided?

    test_program.c:
        - Computes 1+2+3+...+10 = 55 and stores in x10
        - Computes fibonacci(7) = 13 and stores in x11
        - Final register values can be checked by the self-checking testbench.

## Toolchain Cheat Sheet (for interviews!)

    riscv64-unknown-elf-gcc -march=rv32i -mabi=ilp32 -nostdlib -T linker.ld startup.S test_program.c -o test.elf
    riscv64-unknown-elf-objcopy -O binary test.elf test.bin
    python ../tools/hex_convert.py test.bin ../instruction.hex
