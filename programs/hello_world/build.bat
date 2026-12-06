@echo off
set GCC=riscv-none-elf-gcc
set OBJCOPY=riscv-none-elf-objcopy
set OBJDUMP=riscv-none-elf-objdump

echo Compiling Hello World...
%GCC% -march=rv32i -mabi=ilp32 -ffreestanding -nostdlib -T linker.ld boot.S hello.c -o hello.elf
if %ERRORLEVEL% neq 0 (
    echo Compilation failed!
    exit /b %ERRORLEVEL%
)

echo Generating Hex file for Instruction Memory (Phase 6: one 32-bit word per line)...
%OBJCOPY% -O binary --only-section=.text hello.elf hello.bin
python ..\..\tools\hex_convert.py hello.bin instruction.hex

echo Generating disassembly...
%OBJDUMP% -d hello.elf > hello.asm

echo Done! Copy instruction.hex to the processor root directory to simulate.
