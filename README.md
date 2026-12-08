# sha-256-encryption-algorithm
EC311 Final Project

Slides: https://docs.google.com/presentation/d/1LMLFeCZPQ-jRy-v0VdLtv9dspcTb299BJwz7SYDYcsU/edit?usp=sharing

## Local web interface

Run this command from the repository root, then open
[Hashbench](http://127.0.0.1:8765/) in a desktop browser.

```sh
python -m http.server 8765 --bind 127.0.0.1 --directory web/dist
```

Choose SHA-256, HMAC-SHA-256, or Merkle-256 and enter text or a binary
file. **Browser reference** works immediately. To use hardware, load the
bitstream as described below, open the same address in desktop Chrome or
Edge, choose **Connect board** and select the board's serial port. Select
the FPGA as the execution target and compute. The browser compares the
hardware digest with an independent calculation. Close other serial clients
before connecting. Message and key data stay in the browser and, in hardware
mode, pass over the local USB connection.

### Try all three modes with `abc`

Select **Text**, enter the three lowercase letters `abc` with no trailing
newline, and choose **Compute digest**. For HMAC, select a text key and
enter `key`. Use **Copy hex** to compare the result with the matching row.

| Mode | Expected hexadecimal result |
| --- | --- |
| SHA-256 | `ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad` |
| HMAC-SHA-256 | `9c196e32dc0175f86f4b1cb89289d6619de6bee699e4c378e68309ed97a1a6ab` |
| Merkle-256 | `609f6e36d2405585188d5cfd761f407c7cc46a7d3f314c88270469dde315fcd1` |

This message fits in one Merkle leaf, so its root is SHA-256 of the four
bytes `00 61 62 63`. The leading zero identifies a leaf in the tree.

## SHA-256 and HMAC-SHA-256 over USB-UART

The Nexys A7-100T can hash a binary file or compute a keyed authentication
tag. Both operations use the team's existing SHA-256 core. The HMAC controller
buffers up to one 64-byte key block. When a 65th key byte arrives, it hashes
the buffered bytes and the rest of the key. It then computes
`SHA256((K0 XOR opad) || SHA256((K0 XOR ipad) || message))`, where `K0` is
the normalized key zero-padded to 64 bytes. Messages stream through the core.

## Streaming Merkle root

Merkle-256 splits the input into consecutive **256-byte leaves**. The FPGA
hashes each leaf as `SHA256(0x00 || bytes)` and each pair of children as
`SHA256(0x01 || left_digest || right_digest)`. An odd node moves unchanged to
the next level. Empty input forms one empty leaf. For a 513-byte file the
FPGA hashes leaves A, B and C of 256, 256 and 1 byte respectively, then
returns `parent(parent(A, B), C)`, where A, B and C denote the leaf digests.

The hardware reuses the same SHA-256 core for leaves and parents. As
equal-size subtrees arrive, it merges them and keeps at most eight pending
digests in a 256-byte stack. This covers all 256 leaves of a maximum-size
UART request without buffering the file on the FPGA.

### Run a board demo

1. From the repository root, run `vivado -mode batch -source board/build.tcl`
   with Vivado 2024.1. The build checks setup and hold timing before writing
   `build/nexys_a7/nexys_a7_hash.bit`.
2. Connect the Nexys A7-100T's PROG/UART USB port, load that bitstream in
   Vivado Hardware Manager, then press and release the center button to reset.
3. Install the host dependency with `python -m pip install pyserial`. Use
   `python -m serial.tools.list_ports` to find the board's port. Substitute
   that port and your file paths in either command.

```sh
python model/uart_hash.py COM4 message.bin --verify
python model/uart_hash.py COM4 message.bin --key key.bin --verify
python model/uart_hash.py COM4 message.bin --merkle --verify
```

The client prints the 256-bit result as hex. With `--verify`, it also
compares every digest byte against Python. An empty key file selects HMAC
with an empty key. The UART request accepts up to 65,535 bytes per field.
Press Center before retrying an interrupted transfer to clear the partial frame.

### UART protocol

Use 115200 baud, 8 data bits, no parity, one stop bit. Send one request at
a time. Multibyte lengths and the digest are big-endian.

| Step | Bytes on the wire |
| --- | --- |
| Host sends header | Opcode (`01` SHA-256, `02` HMAC, `03` Merkle), 2-byte key length, 2-byte message length. Raw SHA and Merkle require key length zero. |
| FPGA requests data | For each `06` credit, send exactly the next 16 bytes or the remainder of the current field if shorter. Finish the key before the message. Empty fields use no credit. |
| FPGA returns result | `00` followed by 32 binary digest bytes. An invalid header returns `15`. |

### RTL interface and simulation

Pulse `start` on `sha256_engine` while `busy` is low. It samples
`hmac_mode` at that edge. Send the HMAC key when `key_ready` is high, then
send the message when `msg_ready` is high. Raw SHA-256 goes directly to the
message. A rising clock edge with the appropriate ready signal and
`byte_valid` transfers one byte. Assert `last` with the final byte or on a
ready cycle by itself to end the field. Hold pending input stable during a
stall. The one-cycle `done` pulse marks a completed result. The digest stays
available until the next completion or reset.

With GNU Make, Icarus Verilog and Python installed, run `make test` from the
repository root. `make run-sha256_engine_tb` checks raw hashes, RFC 4231 HMAC
vectors, key and padding boundaries, stalls and resets. `make run-sha256_uart_tb`
checks complete serial transactions and recovery after invalid headers.
`make run-sha256_merkle_tb` checks the tree against independent roots,
including the 65,535-byte input. To exercise browser hashing and the serial
protocol with a simulated port, run `node --test web/hash-api.test.mjs`
with Node.js 24.
