# C software for the RISC-V SoC

```bat
python sw\build.py --all              :: every app in sw\apps -> sw\build\<app>.hex
python sw\build.py hello              :: one app
python sw\build.py --boot ctest       :: image for the UART bootloader (+ .uart.hex frame)
vvp simv_soc +prog=sw/build/hello.hex :: run in tb_soc (build it with run_soc_tests.bat)
```

## Toolchain

Any RISC-V GCC with an `rv32i/ilp32` multilib, e.g. [xPack riscv-none-elf-gcc](https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack). `build.py` uses `RISCV_PREFIX` if set (`C:/tools/xpack/bin/riscv-none-elf-`), else `PATH`, else a few known install folders.

## Layout

| Path | What |
|------|------|
| `common/crt0.S` | start-up code and `_exit` (TOHOST protocol) |
| `common/link.ld` | ROM `0x0800_0000` (IMEM via the data bus), RAM `0x10`–`0x4000` |
| `common/soc.h` | peripheral registers, CSR macros |
| `common/lib.c` | UART, printf/snprintf, string functions, `CHECK(id, cond)` |
| `apps/hello` | hello world |
| `apps/ctest` | self-test of the runtime and compiler output (13 checks) |
| `apps/irqc` | interrupts and exceptions handled in C |
| `apps/boot` | UART bootloader (first 4 KB of IMEM) |

## Writing a program

```c
#include "lib.h"
#include "soc.h"

int main(void)
{
    printf("x = %d\n", 42);
    CHECK(1, 2 + 2 == 4);      /* on failure: prints and exits with test id 1 */
    return 0;                  /* 0 -> TOHOST = 1 (PASS), n -> (n<<1)|1      */
}
```

Put it in `sw/apps/<name>/main.c` (more `.c`/`.S` files in the folder are linked too).

Exit codes: `main` returning n gives "FAIL in test n". An unexpected trap gives test `0x100 + mcause` (exceptions) or `0x900 + cause` (interrupts); `mepc` is left in `s11`.

## Bootloader

1. Load `sw/build/boot.hex` into IMEM (PS loader, or `IMEM_INIT_FILE`).
2. `python sw\build.py --boot myapp`
3. `python tools\uart_boot.py sw\build\myapp_boot.bin --port COM5` (needs `pip install pyserial`), or in simulation:
   `vvp simv_soc +prog=sw/build/boot.hex +uart_in=sw/build/myapp_boot.uart.hex +timeout=2000000`
