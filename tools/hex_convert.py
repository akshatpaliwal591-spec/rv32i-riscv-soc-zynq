#!/usr/bin/env python3
"""
hex_convert.py – Convert a raw binary file to word-per-line hex format
=======================================================================
PHASE 6: the instruction memory is now 32 bits wide, so this script writes
ONE 32-bit little-endian word per line (it used to write one byte per line).
PURPOSE:
    $readmemh in Verilog/SystemVerilog reads a text file where each
    line contains one hexadecimal byte (or word). This script converts
    a raw binary file (e.g., from objcopy -O binary) into that format.

USAGE:
    python hex_convert.py <input.bin> <output.hex>

EXAMPLE:
    python hex_convert.py test.bin ../instruction.hex

HOW IT WORKS:
    1. Read the binary file as raw bytes.
    2. Group bytes in fours (little-endian) and write each 32-bit word as an
       8-character lowercase hex string, one per line.
    3. Pad with zeros if the file is smaller than MIN_SIZE (Verilog
       $readmemh will warn otherwise).

WHY THIS EXISTS (Interview talking point):
    Even without a GCC toolchain, you can hand-assemble instructions,
    pack them into a .bin, and use this script to load them into the
    simulator. This decouples the Verilog world from the software world.
"""

import sys
import os

MIN_SIZE = 4096  # 1024 words = full 4 KB IMEM (avoids $readmemh warnings)


def main():
    if len(sys.argv) != 3:
        print("Usage: python hex_convert.py <input.bin> <output.hex>")
        sys.exit(1)

    input_file = sys.argv[1]
    output_file = sys.argv[2]

    if not os.path.exists(input_file):
        print(f"[ERROR] Input file not found: {input_file}")
        sys.exit(1)

    with open(input_file, "rb") as f:
        data = bytearray(f.read())

    # Pad to MIN_SIZE to suppress Verilog $readmemh warnings
    if len(data) < MIN_SIZE:
        data.extend(b'\x00' * (MIN_SIZE - len(data)))

    if len(data) % 4:
        data.extend(b'\x00' * (4 - len(data) % 4))
    if len(data) > 4096:
        print(f"[ERROR] program is {len(data)} bytes; IMEM holds 4096")
        sys.exit(1)

    with open(output_file, "w") as f:
        for i in range(0, len(data), 4):
            word = int.from_bytes(data[i:i + 4], "little")
            f.write(f"{word:08x}\n")

    print(f"[OK] Converted {input_file} -> {output_file} ({len(data) // 4} words)")


if __name__ == "__main__":
    main()
