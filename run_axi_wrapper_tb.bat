@echo off
rem =====================================================================
rem run_axi_wrapper_tb.bat - Phase 6: simulate the packaged IP top
rem   (riscv_soc_axi) the way the Zynq PS will drive it over AXI.
rem =====================================================================

python tools\rvasm.py programs\selftest\selftest.S programs\selftest\selftest.hex
if %errorlevel% neq 0 exit /b %errorlevel%

iverilog -gsystem-verilog -s tb_axi_wrapper -o simv_axi ^
    testbench\tb_axi_wrapper.sv ^
    riscv_soc_axi.v ^
    top_soc.v ^
    top_riscv.v ^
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
    instruction_fetch_unit.v

if %errorlevel% neq 0 (
    echo Compilation failed
    exit /b %errorlevel%
)

vvp simv_axi
