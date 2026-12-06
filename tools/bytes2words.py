#!/usr/bin/env python3
"""
bytes2words.py - convert an old byte-per-line $readmemh file (pre-Phase 6
instruction.hex format) into the word-per-line format used by the Phase 6
instruction_memory. Little-endian: byte 0 is the LSB of word 0.

USAGE:
    python bytes2words.py <bytes.hex> <words.hex>
"""
import sys


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(1)
    data = []
    for line in open(sys.argv[1], encoding="utf-8"):
        line = line.split("//")[0].strip()
        if not line:
            continue
        if line.startswith("@"):
            sys.exit("[ERROR] @address records are not supported; use objcopy -O binary + hex_convert.py")
        data += line.split()
    data += ["00"] * (-len(data) % 4)
    with open(sys.argv[2], "w") as f:
        for i in range(0, len(data), 4):
            f.write("".join(reversed(data[i:i + 4])).lower() + "\n")
    print(f"[OK] {len(data) // 4} words -> {sys.argv[2]}")


if __name__ == "__main__":
    main()
