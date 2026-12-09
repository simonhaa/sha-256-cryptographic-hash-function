#!/usr/bin/env python3
"""Send a message to the FPGA SHA-256 over UART and check it against hashlib.

Protocol: 4-byte big-endian length, then the raw message bytes.
The FPGA pads and hashes the message and replies with the 32-byte digest.

Usage
    python sha_host.py PORT "text message"
    python sha_host.py PORT --hex "616263"            # hex bytes, e.g. NIST test vectors
    python sha_host.py PORT --file message.bin        # any file, sent as raw bytes
    python sha_host.py PORT --hex ""                  # empty message (NIST Len = 0)

PORT is COM5 (Windows) or /dev/cu.usbserial-XXXXXXXXB (macOS).
Requires: python -m pip install pyserial
"""
import argparse
import hashlib
import struct

import serial

BAUD = 115200


def fpga_sha256(port: serial.Serial, msg: bytes) -> bytes:
    port.reset_input_buffer()                           # 1. clear's old bytes
    port.write(struct.pack(">I", len(msg)) + msg)       # 2. send length + message
    digest = port.read(32)                              # 3. wait for digest back
    if len(digest) != 32:
        raise RuntimeError(f"timed out: got {len(digest)} of 32 digest bytes")
    return digest


def main() -> None:
    ap = argparse.ArgumentParser(description="Hash a message on the FPGA over UART.")
    ap.add_argument("port", help="serial port, e.g. COM5 or /dev/cu.usbserial-XXXXB")
    src = ap.add_mutually_exclusive_group()
    src.add_argument("text", nargs="?", default=None, help="message as text (UTF-8)")
    src.add_argument("--hex", dest="hexmsg", help="message as hex bytes, e.g. 616263")
    src.add_argument("--file", help="read the message from a file (raw bytes)")
    args = ap.parse_args()

    if args.hexmsg is not None:
        hexstr = "".join(args.hexmsg.split())          # allow spaces and line breaks
        if hexstr.lower().startswith("0x"):
            hexstr = hexstr[2:]
        msg = bytes.fromhex(hexstr)
    elif args.file is not None:
        with open(args.file, "rb") as f:
            msg = f.read()
    else:
        msg = (args.text or "").encode("utf-8")

    # UART sends ~11.5 KB/s: allow the whole transfer time plus margin
    timeout = 2 + (len(msg) + 36) * 10 / BAUD * 1.5

    with serial.Serial(args.port, BAUD, timeout=timeout) as port:
        got = fpga_sha256(port, msg)                # Our SHA-256's 32-byte digest
    want = hashlib.sha256(msg).digest()             # Python's own 32-byte digest

    print(f"length : {len(msg)} bytes")
    print(f"FPGA   : {got.hex()}")
    print(f"hashlib: {want.hex()}")
    print("PASS" if got == want else "FAIL")


if __name__ == "__main__":
    main()