@echo off
rem Compile all SystemVerilog/Verilog files for the RISC‑V single‑cycle core

rem Use Icarus Verilog with SystemVerilog support
iverilog -gsystem-verilog -s tb_top -o simv ^
    testbench\tb_top.sv ^
    alu.v ^
    control_unit.v ^
    pipeline_regs.v ^
    forwarding_unit.v ^
    hazard_detection.v ^
    register_file.v ^
    axi_lite_master.v ^
    axi_lite_interconnect.v ^
    axi_lite_sram.v ^
    uart_tx.v ^
    gpio.v ^
    csr_file.v ^
    instruction_memory.v ^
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
