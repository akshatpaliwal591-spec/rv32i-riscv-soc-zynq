@echo off
rem =====================================================================
rem run_all.bat - full flow: synthesis check -> package IP -> block design,
rem               bitstream and XSA for Vitis.
rem Usage:  run_all.bat board=zcu104 [freq=100] [jobs=8]
rem         run_all.bat board=kv260_som
rem         run_all.bat board=ultra96v2 freq=50
rem Output: fpga\build\riscv_zynq_<board>.xsa  (+ reports, logs)
rem =====================================================================
setlocal
set "HERE=%~dp0"

echo.
echo ===== [1/3] Synthesis check =====
call "%HERE%synth_check.bat" %*
if errorlevel 1 (
    echo [STOP] synthesis check reported problems - see fpga\build\synth_check\summary.txt
    exit /b 1
)

echo.
echo ===== [2/3] Package IP =====
call "%HERE%package_ip.bat" %*
if errorlevel 1 (
    echo [STOP] IP packaging failed - see fpga\build\logs\package_ip.log
    exit /b 1
)

echo.
echo ===== [3/3] Block design + bitstream + XSA =====
call "%HERE%build_bd.bat" %*
if errorlevel 2 (
    echo [WARN] bitstream built but TIMING NOT MET - re-run with a lower freq=
    exit /b 2
)
if errorlevel 1 (
    echo [STOP] block design / implementation failed - see fpga\build\logs\build_bd.log
    exit /b 1
)

echo.
echo ===== Done. Next: create a Vitis platform from fpga\build\riscv_zynq_^<board^>.xsa =====
