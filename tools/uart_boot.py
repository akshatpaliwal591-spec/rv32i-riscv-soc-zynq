#!/usr/bin/env python3
"""
uart_boot.py - Phase 8: send a program to the RISC-V UART bootloader

The bootloader (sw/apps/boot) waits for one frame:

    offset  size  field
    0       4     magic  "RVBL"
    4       4     length of the image in bytes   (little-endian)
    8       4     CRC-32 of the image            (little-endian, zlib.crc32)
    12      len   image: a program built with  python sw/build.py --boot <app>
                  (linked at 0x0800_1000, the bootloader owns 0x0800_0000-0FFF)

It answers "OK" and jumps to 0x0800_1000, or "ERR len|crc|overrun" and
waits for the next frame.

USAGE:
    python tools/uart_boot.py sw/build/ctest_boot.bin --port COM5 [--baud 115200]
        send to real hardware (needs:  pip install pyserial), then print
        what the program writes to the console
    python tools/uart_boot.py sw/build/ctest_boot.bin --hex out.hex
        write the frame as one byte per line, for tb_soc +uart_in=out.hex
"""
import argparse
import struct
import sys
import zlib

MAGIC = b"RVBL"
APP_MAX = 12 * 1024


def frame(image: bytes) -> bytes:
    if not 0 < len(image) <= APP_MAX:
        sys.exit(f"[ERROR] image is {len(image)} bytes, the bootloader accepts 1..{APP_MAX}")
    return MAGIC + struct.pack("<II", len(image), zlib.crc32(image)) + image


def write_hex(data: bytes, path: str):
    with open(path, "w", encoding="utf-8") as f:
        for b in data:
            f.write(f"{b:02x}\n")


def send_serial(data: bytes, port: str, baud: int):
    try:
        import serial
    except ImportError:
        sys.exit("[ERROR] pyserial is not installed:  pip install pyserial")
    with serial.Serial(port, baud, timeout=2) as s:
        banner = s.read_until(b"\n")
        print(f"[boot] {banner.decode(errors='replace').strip() or '(no banner: press reset?)'}")
        s.write(data)
        s.flush()
        reply = s.read_until(b"\n").decode(errors="replace").strip()
        print(f"[boot] {reply}")
        if reply != "OK":
            sys.exit(1)
        s.timeout = 0.5
        try:
            while True:                     # console until Ctrl+C
                chunk = s.read(256)
                if chunk:
                    sys.stdout.write(chunk.decode(errors="replace"))
                    sys.stdout.flush()
        except KeyboardInterrupt:
            pass


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("image", help="raw binary built with  sw/build.py --boot")
    ap.add_argument("--port", help="serial port, e.g. COM5 or /dev/ttyUSB1")
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--hex", help="write the frame as a byte-per-line hex file instead")
    a = ap.parse_args()
    data = frame(open(a.image, "rb").read())
    if a.hex:
        write_hex(data, a.hex)
        print(f"[OK] {len(data)} byte frame -> {a.hex}")
    elif a.port:
        send_serial(data, a.port, a.baud)
    else:
        ap.error("give --port or --hex")


if __name__ == "__main__":
    main()
