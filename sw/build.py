#!/usr/bin/env python3
"""
build.py - Phase 8: build C programs for the RISC-V SoC

USAGE:
    python sw/build.py <app> [<app> ...]     build sw/apps/<app>/
    python sw/build.py --all                 build every app
    python sw/build.py --boot <app> ...      build for the UART bootloader:
                                             linked at 0x0800_1000 (max 12 KB),
                                             output <app>_boot.* plus
                                             <app>_boot.uart.hex (the framed
                                             stream for tb_soc +uart_in=)
    python sw/build.py --clean

OUTPUT (sw/build/):
    <app>.elf   linked program (debug info, for objdump / gdb)
    <app>.lst   disassembly with C source interleaved
    <app>.map   linker map: where every function / variable landed
    <app>.bin   raw ROM image (objcopy -O binary), starts at 0x0800_0000
    <app>.hex   one 32-bit little-endian word per line, for $readmemh
                (tb_soc +prog=...) and for the PS loader on the FPGA

TOOLCHAIN:
    Any riscv-none-elf / riscv64-unknown-elf GCC with an rv32i/ilp32
    multilib. Set RISCV_PREFIX (e.g. C:/tools/xpack/bin/riscv-none-elf-)
    or put it on PATH; otherwise a few known install folders are searched.
"""
import glob
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
COMMON = os.path.join(HERE, "common")
APPS = os.path.join(HERE, "apps")
OUT = os.path.join(HERE, "build")

ARCH = ["-march=rv32i_zicsr", "-mabi=ilp32", "-mcmodel=medlow"]
CFLAGS = ARCH + [
    "-Os", "-g", "-Wall", "-Wextra",
    "-ffreestanding",                    # no hosted libc assumptions
    "-ffunction-sections", "-fdata-sections",   # so --gc-sections can drop unused code
    "-fno-tree-loop-distribute-patterns",       # don't turn loops into memset() calls
    "-I", COMMON,
]
LDFLAGS = ARCH + [
    "-nostdlib", "-nostartfiles",        # our crt0 + lib.c instead of newlib
    "-T", os.path.join(COMMON, "link.ld"),
    "-Wl,--gc-sections",
]
LIBS = ["-lgcc"]                         # __mulsi3, __divsi3, ... (no RV32M)
ROM_SIZE = 16 * 1024
BOOT_SIZE = 4 * 1024                     # the bootloader owns 0x0800_0000-0FFF
APP_BASE = 0x08001000                    # where it loads programs

sys.path.insert(0, os.path.join(HERE, "..", "tools"))
from uart_boot import frame, write_hex  # noqa: E402


def find_prefix():
    env = os.environ.get("RISCV_PREFIX")
    if env:
        return env
    for p in ("riscv-none-elf-", "riscv64-unknown-elf-", "riscv32-unknown-elf-"):
        if shutil.which(p + "gcc"):
            return p
    candidates = (glob.glob("C:/tools/xpack*/bin/riscv-none-elf-gcc.exe")
                  + glob.glob("C:/Efinity/*/toolchain/bin/riscv-none-elf-gcc.exe")
                  + glob.glob("/opt/xpack*/bin/riscv-none-elf-gcc"))
    if candidates:
        return candidates[-1][: -len("gcc.exe") if candidates[-1].endswith(".exe") else -len("gcc")]
    sys.exit("[ERROR] no RISC-V GCC found: set RISCV_PREFIX or add it to PATH")


def run(cmd, **kw):
    r = subprocess.run(cmd, **kw)
    if r.returncode != 0:
        sys.exit(f"[ERROR] command failed: {' '.join(cmd)}")
    return r


def bin2hex(bin_path, hex_path, limit):
    data = open(bin_path, "rb").read()
    if len(data) > limit:
        sys.exit(f"[ERROR] {bin_path}: {len(data)} bytes > {limit} byte limit")
    data += b"\0" * (-len(data) % 4)
    with open(hex_path, "w", encoding="utf-8") as f:
        for i in range(0, len(data), 4):
            f.write(f"{int.from_bytes(data[i:i + 4], 'little'):08x}\n")
    return len(data)


def boot_linker_script():
    """link.ld with ROM moved above the bootloader."""
    src = open(os.path.join(COMMON, "link.ld"), encoding="utf-8").read()
    old = "ORIGIN = 0x08000000, LENGTH = 16K"
    if old not in src:
        sys.exit("[ERROR] link.ld: ROM line not found, update boot_linker_script()")
    path = os.path.join(OUT, "link_boot.ld")
    with open(path, "w", encoding="utf-8") as f:
        f.write(src.replace(old, f"ORIGIN = 0x{APP_BASE:08X}, LENGTH = 12K"))
    return path


def build(app, prefix, boot=False):
    src_dir = os.path.join(APPS, app)
    if not os.path.isdir(src_dir):
        sys.exit(f"[ERROR] no such app: {src_dir}")
    os.makedirs(OUT, exist_ok=True)
    sources = (sorted(glob.glob(os.path.join(src_dir, "*.c")) + glob.glob(os.path.join(src_dir, "*.S")))
               + [os.path.join(COMMON, "crt0.S"), os.path.join(COMMON, "lib.c")])
    name = app + "_boot" if boot else app
    ldflags = LDFLAGS
    if boot:
        ldflags = [x if not x.endswith("link.ld") else boot_linker_script() for x in LDFLAGS]
    limit = ROM_SIZE - BOOT_SIZE if boot else BOOT_SIZE if app == "boot" else ROM_SIZE
    elf = os.path.join(OUT, name + ".elf")
    run([prefix + "gcc"] + CFLAGS + ldflags + sources + LIBS
        + ["-Wl,-Map," + os.path.join(OUT, name + ".map"), "-o", elf])
    with open(os.path.join(OUT, name + ".lst"), "w", encoding="utf-8") as f:
        run([prefix + "objdump", "-d", "-S", "-C", elf], stdout=f)
    binf = os.path.join(OUT, name + ".bin")
    run([prefix + "objcopy", "-O", "binary", elf, binf])
    n = bin2hex(binf, os.path.join(OUT, name + ".hex"), limit)
    if boot:
        write_hex(frame(open(binf, "rb").read()), os.path.join(OUT, name + ".uart.hex"))
    size = subprocess.run([prefix + "size", elf], capture_output=True, text=True).stdout.splitlines()[-1].split()
    print(f"[OK] {name:12s} ROM {n:6d} B ({100 * n // limit}% of {limit // 1024} KB)  "
          f"text {size[0]}  data {size[1]}  bss {size[2]}  -> sw/build/{name}.hex")


def main():
    args = sys.argv[1:]
    if not args:
        print(__doc__)
        sys.exit(1)
    if args == ["--clean"]:
        shutil.rmtree(OUT, ignore_errors=True)
        return
    boot = args[0] == "--boot"
    if boot:
        args = args[1:]
    if args == ["--all"]:
        args = sorted(d for d in os.listdir(APPS) if os.path.isdir(os.path.join(APPS, d)))
    prefix = find_prefix()
    for app in args:
        build(app, prefix, boot)


if __name__ == "__main__":
    main()
