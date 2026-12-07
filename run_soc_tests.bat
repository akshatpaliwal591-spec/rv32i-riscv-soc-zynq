@echo off
rem =====================================================================
rem run_soc_tests.bat - SoC regression
rem   Phase 7: assembles every program in programs\phase7 and runs it
rem   Phase 8: builds the C programs in sw\apps (needs a RISC-V GCC, see
rem            sw\build.py; skipped with a warning if none is found),
rem            runs them directly and through the UART bootloader.
rem   Needs Python and Icarus Verilog on PATH.
rem =====================================================================
setlocal
cd /d %~dp0

for %%P in (irq_test plic_test uart_test spi_test i2c_test pwm_timer_test) do (
    python tools\rvasm.py programs\phase7\%%P.S programs\phase7\%%P.hex || exit /b 1
)

iverilog -gsystem-verilog -s tb_soc -o simv_soc ^
    testbench\tb_soc.sv ^
    top_soc.v ^
    top_riscv.v ^
    alu.v ^
    control_unit.v ^
    pipeline_regs.v ^
    forwarding_unit.v ^
    hazard_detection.v ^
    register_file.v ^
    csr_file.v ^
    INSTRUCTION_MEMORY.v ^
    imm_gen.v ^
    instruction_fetch_unit.v ^
    axi_lite_master.v ^
    imem_bridge.v ^
    axil_regif.v ^
    axi_lite_xbar.v ^
    axi_lite_sram.v ^
    uart.v ^
    gpio.v ^
    timer.v ^
    pwm.v ^
    spi_master.v ^
    i2c_master.v ^
    clint.v ^
    plic.v ^
    mailbox.v
if errorlevel 1 (
    echo Compilation failed
    exit /b 1
)

vvp simv_soc +prog=programs/phase7/irq_test.hex
vvp simv_soc +prog=programs/phase7/plic_test.hex
vvp simv_soc +prog=programs/phase7/uart_test.hex
vvp simv_soc +prog=programs/phase7/spi_test.hex +spi
vvp simv_soc +prog=programs/phase7/i2c_test.hex +i2c
vvp simv_soc +prog=programs/phase7/pwm_timer_test.hex +pwm

rem ---------------- Phase 8: C programs ----------------
python sw\build.py --all
if errorlevel 1 (
    echo WARNING: C build failed or no RISC-V GCC found - skipping the C tests
    goto :done
)
python sw\build.py --boot hello ctest irqc || goto :done
vvp simv_soc +prog=sw/build/hello.hex
vvp simv_soc +prog=sw/build/ctest.hex
vvp simv_soc +prog=sw/build/irqc.hex
rem the same programs loaded over the UART by the bootloader
for %%P in (hello ctest irqc) do (
    vvp simv_soc +prog=sw/build/boot.hex +uart_in=sw/build/%%P_boot.uart.hex +timeout=2000000
)
:done
endlocal
