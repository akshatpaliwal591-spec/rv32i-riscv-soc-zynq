@echo off
REM =======================================================================
REM compile.bat  –  Build RISC-V C program and produce instruction.hex
REM =======================================================================
REM REQUIREMENTS:
REM   riscv64-unknown-elf-gcc OR riscv-none-elf-gcc must be on PATH.
REM   Download from:
REM   https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases
REM
REM HOW IT WORKS:
REM   Step 1: GCC cross-compiles C + Assembly to an ELF binary.
REM           -march=rv32i   → target RV32I base ISA (no extensions)
REM           -mabi=ilp32    → 32-bit integer ABI
REM           -nostdlib      → no C standard library (bare metal)
REM           -O0            → no optimization (easier to trace in waveform)
REM           -T linker.ld   → use our custom linker script
REM
REM   Step 2: objcopy strips the ELF header → produces raw binary (.bin)
REM
REM   Step 3: hex_convert.py reads the raw binary bytes and writes one
REM           32-bit word per line → instruction.hex used by $readmemh
REM           (Phase 6 format)
REM =======================================================================

echo [Phase 3] Compiling RISC-V C program...

REM -----------------------------------------------------------------------
REM Check which GCC variant is installed
REM -----------------------------------------------------------------------
where riscv64-unknown-elf-gcc >nul 2>&1
if %errorlevel%==0 (
    set GCC=riscv64-unknown-elf-gcc
    set OBJCOPY=riscv64-unknown-elf-objcopy
    goto :found_toolchain
)
where riscv-none-elf-gcc >nul 2>&1
if %errorlevel%==0 (
    set GCC=riscv-none-elf-gcc
    set OBJCOPY=riscv-none-elf-objcopy
    goto :found_toolchain
)
where riscv32-unknown-elf-gcc >nul 2>&1
if %errorlevel%==0 (
    set GCC=riscv32-unknown-elf-gcc
    set OBJCOPY=riscv32-unknown-elf-objcopy
    goto :found_toolchain
)

echo [ERROR] No RISC-V GCC toolchain found on PATH.
echo.
echo Please install one of the following:
echo   xPack RISC-V GCC: https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases
echo   SiFive Freedom Tools: https://github.com/sifive/freedom-tools/releases
echo.
echo After installing, add the bin/ folder to your PATH and re-run this script.
echo.
echo ALTERNATIVE: Use tools\hex_convert.py with a hand-assembled .bin file.
exit /b 1

:found_toolchain
echo [INFO] Using toolchain: %GCC%

REM -----------------------------------------------------------------------
REM Step 1: Compile C + Assembly to ELF
REM -----------------------------------------------------------------------
%GCC% ^
    -march=rv32i ^
    -mabi=ilp32 ^
    -nostdlib ^
    -nostartfiles ^
    -O0 ^
    -T linker.ld ^
    startup.S ^
    test_program.c ^
    -o test.elf

if %errorlevel% neq 0 (
    echo [ERROR] Compilation failed. Check GCC output above.
    exit /b %errorlevel%
)
echo [OK] ELF file created: test.elf

REM -----------------------------------------------------------------------
REM Step 2: Convert ELF to raw binary
REM -----------------------------------------------------------------------
%OBJCOPY% -O binary test.elf test.bin

if %errorlevel% neq 0 (
    echo [ERROR] objcopy failed.
    exit /b %errorlevel%
)
echo [OK] Binary created: test.bin

REM -----------------------------------------------------------------------
REM Step 3: Convert raw binary to word-per-line hex for $readmemh
REM -----------------------------------------------------------------------
python ..\tools\hex_convert.py test.bin ..\instruction.hex

if %errorlevel% neq 0 (
    echo [ERROR] hex_convert.py failed. Ensure Python 3 is installed.
    exit /b %errorlevel%
)
echo [OK] instruction.hex updated. Ready for simulation!
echo.
echo Run: cd .. ^&^& .\compile_and_run.bat
