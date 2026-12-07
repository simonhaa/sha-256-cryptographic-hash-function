"""Compute SHA-256, HMAC-SHA-256, or a Merkle root on the FPGA over UART."""

import argparse
import hashlib
import hmac
import math
from pathlib import Path
import struct


MAX_FIELD = 0xffff
CHUNK_SIZE = 16


def load_field(path):
    with path.open("rb") as file:
        data = file.read(MAX_FIELD + 1)
    if len(data) > MAX_FIELD:
        raise ValueError(f"{path} exceeds the {MAX_FIELD}-byte UART field limit")
    return data


def read_exact(port, size):
    # A pySerial read with a timeout waits for the requested count or expiry.
    data = port.read(size)
    if len(data) != size:
        raise TimeoutError(f"UART timed out after receiving {len(data)} of {size} bytes")
    return data


def expect_status(port, expected):
    value = read_exact(port, 1)[0]
    if value == 0x15:
        raise ValueError("FPGA rejected the request header")
    if value != expected:
        raise ValueError(f"unexpected UART status 0x{value:02x}, expected 0x{expected:02x}")


def merkle_root(message):
    leaves = [hashlib.sha256(b"\x00" + message[i:i + 256]).digest()
              for i in range(0, max(1, len(message)), 256)]
    while len(leaves) > 1:
        parents = [hashlib.sha256(b"\x01" + leaves[i] + leaves[i + 1]).digest()
                   for i in range(0, len(leaves) - 1, 2)]
        if len(leaves) % 2:
            parents.append(leaves[-1])
        leaves = parents
    return leaves[0]


def request_digest(port, message, key=None, *, merkle=False):
    """Return the binary FPGA digest. An empty key selects HMAC as well."""
    if merkle and key is not None:
        raise ValueError("Merkle mode requires a zero key length and no key file")
    opcode = 0x03 if merkle else (0x01 if key is None else 0x02)
    key_bytes = b"" if key is None else key
    if max(len(key_bytes), len(message)) > MAX_FIELD:
        raise ValueError(f"each UART field is limited to {MAX_FIELD} bytes")
    port.write(struct.pack(">BHH", opcode, len(key_bytes), len(message)))
    for field in (key_bytes, message):
        for offset in range(0, len(field), CHUNK_SIZE):
            expect_status(port, 0x06)
            port.write(field[offset:offset + CHUNK_SIZE])
    expect_status(port, 0x00)
    return read_exact(port, 32)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", help="serial port, e.g. COM3 or /dev/ttyUSB0")
    parser.add_argument("message", type=Path, help="binary message file")
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--key", type=Path, help="binary key file to select HMAC-SHA-256")
    modes.add_argument("--merkle", action="store_true", help="compute the FPGA's 256-byte-chunk Merkle root")
    parser.add_argument("--baud", type=int, default=115200, help="baud rate (default 115200)")
    parser.add_argument("--timeout", type=float, default=2.0, help="I/O timeout in seconds (default 2)")
    parser.add_argument("--verify", action="store_true", help="check the returned digest against Python")
    args = parser.parse_args()
    if args.baud <= 0 or not math.isfinite(args.timeout) or args.timeout <= 0:
        parser.error("baud and timeout must be positive finite values")
    try:
        message = load_field(args.message)
        key = None if args.key is None else load_field(args.key)
        try:
            import serial
        except ImportError:
            parser.exit(1, "Install pySerial with: python -m pip install pyserial\n")
        with serial.Serial(args.port, args.baud, timeout=args.timeout, write_timeout=args.timeout) as port:
            digest = request_digest(port, message, key, merkle=args.merkle)
        if args.verify:
            if args.merkle:
                expected = merkle_root(message)
            elif key is not None:
                expected = hmac.digest(key, message, "sha256")
            else:
                expected = hashlib.sha256(message).digest()
            if digest != expected:
                raise ValueError(f"digest mismatch: FPGA {digest.hex()}, Python {expected.hex()}")
        print(digest.hex())
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
