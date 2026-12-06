@echo off
rem =====================================================================
rem synth_check.bat - runs fpga\vivado\synth_check.tcl in Vivado batch mode
rem Usage:  synth_check.bat [board=zcu104] [part=...] [freq=100] [baud=115200] [jobs=4]
rem Vivado must be on PATH: run "C:\Xilinx\Vivado\<ver>\settings64.bat" first,
rem or set VIVADO=C:\Xilinx\Vivado\<ver>\bin\vivado.bat
rem =====================================================================
setlocal
set "HERE=%~dp0"
if not defined VIVADO set "VIVADO=vivado"
where %VIVADO% >nul 2>&1
if errorlevel 1 if not exist "%VIVADO%" (
    echo [ERROR] Vivado not found. Run settings64.bat from your Vivado install, or set VIVADO=...\bin\vivado.bat
    exit /b 1
)
if not exist "%HERE%..\build\logs" mkdir "%HERE%..\build\logs"
call "%VIVADO%" -mode batch -nojournal -log "%HERE%..\build\logs\synth_check.log" -source "%HERE%synth_check.tcl" -tclargs %*
exit /b %errorlevel%
