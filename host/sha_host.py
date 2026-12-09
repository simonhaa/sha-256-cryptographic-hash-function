#!/usr/bin/env python3
"""Send a message to the FPGA SHA-256 over UART and check it against hashlib.

Protocol: 4-byte big-endian length, then the raw message bytes.
The FPGA core does the padding and replies with the 32-byte digest.

    pip install pyserial
    python sha_host.py /dev/ttyUSB0 "hello world"      (COM3 on Windows)
"""
import hashlib
import struct
import sys

import serial


def fpga_sha256(port: serial.Serial, msg: bytes) -> bytes:
    port.reset_input_buffer()
    port.write(struct.pack(">I", len(msg)) + msg)
    digest = port.read(32)
    if len(digest) != 32:
        raise RuntimeError(f"timed out: got {len(digest)} of 32 digest bytes")
    return digest


if __name__ == "__main__":
    dev = sys.argv[1] if len(sys.argv) > 1 else "/dev/ttyUSB0"
    msg = (sys.argv[2] if len(sys.argv) > 2 else "abc").encode()
    with serial.Serial(dev, 115200, timeout=2) as port:
        got = fpga_sha256(port, msg)
    want = hashlib.sha256(msg).digest()
    print("FPGA   :", got.hex())
    print("hashlib:", want.hex())
    print("PASS" if got == want else "FAIL")