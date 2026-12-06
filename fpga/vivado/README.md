# Vivado scripts for the RISC-V IP on Zynq UltraScale+

These scripts automate sections 5 and 6 of `docs/RISCV_IP_Core_Zynq_UltraScalePlus_Guide.pdf`:

1. Check that the RTL synthesises.
2. Package the IP.
3. Build the block design.
4. Generate the bitstream.
5. Export the `.xsa` file for Vitis.

## One command

Open a command prompt in which Vivado works. Either run `C:\Xilinx\Vivado\<version>\settings64.bat` first, or set `VIVADO=C:\Xilinx\Vivado\<version>\bin\vivado.bat`. Then:

```bat
cd C:\Users\paliw\Desktop\RiscV\Proccesor\fpga\vivado
run_all.bat board=zcu104 jobs=8
```

| Step | Script | Output |
|------|--------|--------|
| 1 | `synth_check.bat` → `synth_check.tcl` | `fpga/build/synth_check/summary.txt` (LUTs, FFs, latches, WNS estimate). Stops the flow if latches are found or timing fails. |
| 2 | `package_ip.bat` → `package_ip.tcl` | `fpga/ip_repo/riscv_soc_axi/` (IP `user.org:user:riscv_soc_axi:1.0`) |
| 3 | `build_bd.bat` → `build_bd.tcl` | `fpga/build/riscv_zynq_<board>.xsa` (with bitstream), `reports_<board>/`, the Vivado project `vivado_<board>/riscv_zynq.xpr`, and `address_map_<board>.txt` |

Logs go to `fpga/build/logs/`.

## Options (`key=value`, the same for every script)

| Option | Default | Meaning |
|--------|---------|---------|
| `board` | `zcu104` | Board-files keyword: `zcu102`, `zcu104`, `zcu106`, `ultra96v2`, `kv260_som`, `kr260_som`, ... |
| `part` | from board | FPGA part. Use it when board files are not installed, e.g. `part=xczu7ev-ffvc1156-2-e`. |
| `freq` | `100` | PL clock (`pl_clk0`) in MHz. The UART divider is computed from it. |
| `baud` | `115200` | UART baud rate |
| `jobs` | `4` | Parallel Vivado jobs |
| `gpio_in` | `0x5A` | Constant driven on `gpio_in`. `programs/selftest` expects `0x5A`. |
| `ila` | `1` | Add a System ILA probing `uart_tx`, `gpio_out`, `done_irq`, `pwm_out` and `spi_sck` |
| `impl` | `1` | `0` = only create the block design, then open it in the GUI |

Examples:

```bat
run_all.bat board=kv260_som
run_all.bat board=ultra96v2 freq=50
build_bd.bat board=zcu102 impl=0
synth_check.bat part=xczu3eg-sbva484-1-e
```

## What the block design contains

- **Zynq UltraScale+ MPSoC** with the board preset applied.
  - Only `M_AXI_HPM0_FPD` is enabled.
  - `pl_clk0` runs at `freq`.
  - `pl_ps_irq0` is enabled.
- **AXI SmartConnect and Processor System Reset**, added by connection automation.
- **`riscv_soc_axi_0`**:
  - `S_AXI` is mapped at `0xA000_0000` with a 16 KB window.
  - `done_irq` drives `pl_ps_irq0`.
  - `gpio_in` comes from a constant set by the `gpio_in` option.
- **`system_ila_0`**, if `ila=1`.

No FPGA pins are used, so **no XDC file is needed** and the same flow works on every Zynq UltraScale+ board. To drive LEDs or a PMOD UART later, make `gpio_out` / `uart_tx` external in the GUI. Then add an XDC with pin locations from your board's master XDC.

## After the script: Vitis

1. Create a platform from `fpga/build/riscv_zynq_<board>.xsa` (standalone, `psu_cortexa53_0`).
2. Create an application from the Hello World template. Replace its source with `fpga/vitis/riscv_test_app.c` and `fpga/vitis/program.h`.
3. Boot the board in JTAG mode, open a terminal on the PS UART at 115200 8N1, and run the app. The expected output ends with `RESULT  : PASS`.

## Status

The scripts were dry-run on a Tcl interpreter with Vivado commands stubbed. That checks the Tcl syntax, argument handling, file copying, and the order of steps. They have **not yet been run in a real Vivado**. If a step fails, read the matching log in `fpga/build/logs/`. Most likely causes:

- A Vivado version that names a PS property differently: the `CONFIG.PSU__*` settings in `build_bd.tcl`.
- Board files that aren't installed.
