# sha-256-encryption-algorithm
EC311 Final Project

Slides: https://docs.google.com/presentation/d/1LMLFeCZPQ-jRy-v0VdLtv9dspcTb299BJwz7SYDYcsU/edit?usp=sharing

## SHA-256 and HMAC-SHA-256 over USB-UART

The Nexys A7-100T can hash a binary file or compute a keyed authentication
tag. Both operations use the team's existing SHA-256 core. The HMAC controller
buffers up to one 64-byte key block. When a 65th key byte arrives, it hashes
the buffered bytes and the rest of the key. It then computes
`SHA256((K0 XOR opad) || SHA256((K0 XOR ipad) || message))`, where `K0` is
the normalized key zero-padded to 64 bytes. Messages stream through the core.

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
| Host sends header | Opcode (`01` SHA-256 or `02` HMAC), 2-byte key length, 2-byte message length. SHA-256 requires key length zero. |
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
