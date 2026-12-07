@echo off
rem =====================================================================
rem compile_and_run.bat - core regression (tb_top, 21 checks)
rem   Phase 6: instruction.hex is now ONE 32-bit word per line.
rem   Regenerate it with:
rem     python tools\rvasm.py programs\phase5_test\phase5_test.S instruction.hex
rem =====================================================================

iverilog -gsystem-verilog -s tb_top -o simv ^
    testbench\tb_top.sv ^
    alu.v ^
    control_unit.v ^
    pipeline_regs.v ^
    forwarding_unit.v ^
    hazard_detection.v ^
    register_file.v ^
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
    mailbox.v ^
    csr_file.v ^
    INSTRUCTION_MEMORY.v ^
    imm_gen.v ^
    instruction_fetch_unit.v ^
    top_riscv.v ^
    top_soc.v

if %errorlevel% neq 0 (
    echo Compilation failed
    exit /b %errorlevel%
)

rem Run the simulation and generate VCD waveform
vvp simv
