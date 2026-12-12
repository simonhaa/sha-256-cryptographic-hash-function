## **Project Name:** SHA-256 Cryptographic Hash Function

## **Team Members:** Simon Ha, Yicong Lei, Jerry Li, Mingchuan Li

## **Link to Project Demo Video:** https://drive.google.com/file/d/1Y6-bzv-Jdsk5qKgUHaW_q2B_U09VU-QD/view?usp=drive_link

## **Project Overview:**

This is a hardware implementation of the SHA-256 hash function written in Verilog, running on a Nexys A7-100T FPGA. A PC host sends any message over the USB serial link, and the FPGA hashes the message, returning the 32-byte message digest back to the PC. The SHA-256 core compresses a 512-bit block in 66 clock cycles (0.66 μs for 100 MHz), for a throughput of about 394 Mbit/s including byte input (1 byte fed per cycle). End-to-end performance is limited by the 115,200 baud.

**How it works**:
Hashbench or the Python host sends the message over USB serial. The FPGA computes SHA-256 and returns the 32-byte digest to the same host.
<p align="center">
  <img width="741" height="421" alt="sha256 drawio (1)" src="https://github.com/user-attachments/assets/99cd5b6d-0e17-423f-b262-05635dc54083" />
</p>

After reviewing documentation about SHA-256 from [NIST FIPS 180-4](https://csrc.nist.gov/pubs/fips/180-4/upd1/final), the Secure Hash Standard (SHS), which specifies the cryptographic hash algorithms that generate message digests, we drafted a block diagram that displayed how the hash function works:

<p align="center">
  <img width="851" height="610" alt="sha256_bd drawio (1)" src="https://github.com/user-attachments/assets/30aa67c6-1e5d-4ba9-aa01-44fa322ce979" />
</p>

Next, we created a plain reference model in Python (`model/sha256.py`) that was written directly off of NIST's specifications, and checked it against Python's built-in `hashlib`. Alongside it, the trace script `model/gen_trace.py` runs the model on three given messages and records every round's values to (schedule word W, constant K, and the working variables a—h) into `sim/trace_*.hex`. These traces let us check our Verilog round logic one round at a time.

We began drafting our actual hardware implementation starting from the ground up. The round core's functions in `round_functions/`, the round core itself `round_core.v`, the message schedule `message_schedule`, the hash state `hash_state.v`, the k-rom constants `k_rom.v`, the padding `padding.v`, and the sha256 control fsm `sha256.v` were then built and tested, each with their own self-checking testbenches under the `sim/` folder. The core takes the message one byte at a time, pads it, and runs the 64 compression rounds on each 512-bit message block, taking about 66 clock cycles per block (with the last block taking 67 cycles). 

Communication between the PC goes through a UART made up of `src/uart_rx.v`, `uart_tx.v`, and `uart_wrapper.v`. It runs at 115,200 baud in the standard 8N1 format (8 data bits, no parity bit, 1 stop bit), and the wrapper sends the 32-byte digest to the PC after the hashing is done. The top module `src/sha256_top.v` connects the UART to the core and defines this following protocol: PC sends a 4-byte message length followed by the actual message, and then the FPGA sends back the computed digest. The top module also synchronizes the reset input, drops a message if the line goes quiet for 100 ms during the reception, and recovers from framing errors.

On the PC side, the host `host/sha_host.py` sends a message as text, as hex bytes (--hex) or from a file (--file), and checks the digest against `hashlib`. Finally, `constraints/Nexys-A7-100T-Master.xdc` maps the design's clock, reset switch (SW0), and UART signals to the FPGA board's pins.

For a graphical alternative to the command-line host, Hashbench (`web/dist/index.html`) is a single-page browser interface that speaks the same protocol. It connects to the board through the browser's Web Serial API, sends a typed message or a file, shows the returned digest in hexadecimal and as a 256-bit pattern, and checks it against a SHA-256 digest computed in the browser. It can also compute the browser reference on its own, without a board.

## **How to run this project**:

### 1. Get the code
For a fresh clone:
```powershell
git clone https://github.com/simonhaa/sha-256-cryptographic-hash-function.git
cd sha-256-cryptographic-hash-function
```
If you already have a clone, run `git switch main` and `git pull --ff-only origin main` from the repository folder.

### 2. Set up the board
1. Set the **JP1 mode jumper** to **JTAG**.
2. Set **SW0 down** (up holds the design in reset).
3. Connect the board's **PROG/UART** micro-USB port to your computer with a micro-USB data cable and turn the power switch **on**.

### 3. Program the FPGA
Use the [prebuilt Nexys A7-100T bitstream](board/sha256_top.bit), or generate one in Vivado from `src/` with `sha256_top` as the top module and `constraints/Nexys-A7-100T-Master.xdc` as the constraints file.
1. In Vivado, open **Hardware Manager** → **Open Target** → **Auto Connect**.
2. Click **Program Device**, select `sha256_top.bit`, and click **Program**.
3. Close the Hardware Manager so it releases the USB connection.

### 4. Hash a message
Use either the browser (4A) or the command line (4B). Only one of them can use the board's serial port at a time, and any serial terminal using the board must be closed first.

#### 4A. Hashbench (browser)
1. From the repository folder, start the web server with Python 3.8 or later:
   ```powershell
   python -m http.server 8765 --bind 127.0.0.1 --directory web/dist
   ```
2. Leave the terminal open and open [Hashbench on localhost](http://127.0.0.1:8765/) in desktop Chrome or Edge.
3. Click **Connect board**, select the board's USB serial port, and confirm **Compute on** shows **FPGA board**.
4. Choose **Text**, type `abc` with no spaces or newline, and click **Compute digest**. The digest should start with `ba7816bf`. **Verified against browser reference** means all 32 bytes from the FPGA match the browser's calculation.
5. Click **Disconnect board** when finished or before using the Python host. To stop the web server, press **Ctrl+C** in the terminal.

To try Hashbench without a board, choose **Browser reference** under **Compute on**.

#### 4B. Python host (command line)
1. Install Python 3 from python.org if `python --version` doesn't work (on Windows, tick **"Add python.exe to PATH"** in the installer).
2. Install pyserial:
   ```powershell
   python -m pip install pyserial
   ```
3. Find the board's serial port ([section 5](#5-find-the-boards-serial-port)), then run this from the repository folder, replacing `COM4` with your port:
   ```powershell
   python host/sha_host.py COM4 "abc"
   ```

Expected output:
```text
length : 3 bytes
FPGA   : ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
hashlib: ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
PASS
```
`PASS` means the FPGA's digest matches Python's `hashlib`.

### 5. Find the board's serial port
- **Windows:** Device Manager → Ports (COM & LPT) → **USB Serial Port (COM*x*)**
- **macOS:** `ls /dev/cu.usbserial-*` → use the one ending in **B**
- **Either:** `python -m serial.tools.list_ports -v`

### 6. Run NIST test vectors
Copy a `Msg` value from NIST's `SHA256ShortMsg.rsp` and compare the result with its `MD`:
```bash
python host/sha_host.py COM4 --hex "4cace422e4a015a75492b3b3bbfbdf3758eaff4fe504b46a26c90dacc119fa9050f603d2b58b398cad6d6d9fa922a154d9e0bc4389968274b0"
```
Expected `MD`: `4d54b2d284a6794581224e08f675541c8feab6eefa3ac1cfe5da4e03e62f72e4`

### Troubleshooting

| Problem | Fix |
|---|---|
| `timed out: got 0 of 32 digest bytes` | Check SW0 is down, the port is the USB Serial Port, and the board was programmed. |
| `could not open port` / `Access is denied` | Another program has the port open. Close Vivado's Hardware Manager or any serial monitor. |
| `Python was not found` (Windows) | Python isn't installed. Install it from python.org with "Add to PATH" ticked, then open a new terminal. |
| Worked once, then times out | A run was interrupted mid-message. Flip SW0 up and down to reset. |
| Board lost the design after unplugging | FPGA configuration is lost on power-off. Program it again (section 3). |

## **Code Structure Overview**

### Repository Layout
```text
sha-256-cryptographic-hash-function/
├── src/              Verilog design: SHA-256 core, UART and top module
│   └── round_functions/
├── sim/              testbenches (<module>_tb.v) and trace_*.hex test data
├── model/            Python reference model and trace generator
├── host/             sha_host.py, the command-line host
├── web/dist/         Hashbench browser interface (index.html)
├── constraints/      Nexys A7-100T pin constraints
├── build/            simulation output (generated by make)
└── Makefile          make (all testbenches) / make run-<testbench>
```

### Top Module
`sha256_top.v` connects the UART to the SHA-256 core and implements the host protocol: the PC sends a 4-byte message length (big-endian) + the message bytes, and the FPGA sends back the 32-byte digest. The FSM moves through `LEN` (collects the length), `START` (pulses the core's `start`), `DATA` (passes bytes to the core through a one-byte hold register, raising `last` on the final byte), `WAIT` (wait for `done`) and `REPLY` (raises `digest_valid` flag to hand digest to `uart_wrapper.v`). If the line goes quiet for 100 ms during the reception, the partial input is dropped and the core is reset. The `DRAIN` state ignores the input until the line is quiet. The external reset switch `SW0` passes through a two flip-flop synchronizer.

### SHA-256 Core
`sha256.v` is the hashing engine. It takes the message one byte at a time (`start`, `byte`, `byte_valid`, `last`, `ready`) and pads it. Bytes are collected in a 512-bit buffer. Each full 64-byte block is hashed as soon as it fills up. The final partial block is padded either in one block (tail of 0-55 bytes, `PAD`), or across two blocks when the 64-bit length doesn't fit (tail of 56-63 bytes, `EXTRA`). Each block takes 66 clock cycles: `LOAD` (1), `ROUNDS` (64, 1 round per cycle), `UPDATE` (1). `done` pulses for 1 cycle when `digest` holds the results.

`hash_state.v` holds the 256-bit values H0-H7. It loads the standard initial values (H_INIT) on reset or at the start of a message. Each block adds the working variables a-h into H with eight parallel 32-bit adders. Its output is the digest.

`round_core.v` holds the eight working variables a-h and performs one compression round per cycle. On `load` it copies in the current hash state; on each `en` it computes the temporary word T1 = h + Σ1(e) + Ch(e,f,g) + K<sub>t</sub> + W<sub>t</sub> and T2 = Σ0(a) + Maj(a,b,c), then shifts the variables down and updates `a` and `e`. All additions are modulo 2<sup>32</sup>.

`message_schedule.v` produces the 64 schedule words W<sub>t</sub> with a 16-word sliding window instead of storing all 64 in a register. On `load`, the 512-bit message block is copied to each slot in the window, with each slot holding a 32-bit word. On `shift`, it drops the oldest word and the newest word is computed with σ1(W<sub>t+14</sub>) + WW<sub>t+9</sub> + σ0(W<sub>t+1</sub>) + W<sub>t</sub>. The current word W<sub>t</sub> is always `win[0]`.

`k_rom.v` is a combinational lookup table of 64 round constants K<sub>t</sub>, indexed by the round number.

`padding.v` is purely combinational. It takes the final block's tail of up to 55 bytes, copies it to the top of a 512-bit block, appends the `1` bit, and writes the length in the bottom 64 bits. Since this module only sees the tail, `sha256.v` replaces those 64 bits with the full message length.

`round_functions/` contains the SHA-256 logic functions (FIPS 180-4, Section 4.1.2):
- `rotr.v`: 32-bit rotate right by a parameter `N`
- `big_sigma0.v`: Σ0(x) = ROTR<sup>2</sup>(x) ⊕ ROTR<sup>13</sup>(x) ⊕ ROTR<sup>22</sup>(x)
- `big_sigma1.v`: Σ1(x) = ROTR<sup>6</sup>(x) ⊕ ROTR<sup>11</sup>(x) ⊕ ROTR<sup>25</sup>(x)
- `sigma0.v`: σ0(x) = ROTR<sup>7</sup>(x) ⊕ ROTR<sup>18</sup>(x) ⊕ SHR<sup>3</sup>(x)
- `sigma1.v`: σ1(x) = ROTR<sup>17</sup>(x) ⊕ ROTR<sup>19</sup>(x) ⊕ SHR<sup>10</sup>(x)
- `ch.v`: Ch(x,y,z) = (x ∧ y) ⊕ (¬x ∧ z)
- `maj.v`: Maj(x,y,z) = (x ∧ y) ⊕ (x ∧ z) ⊕ (y ∧ z)

### UART
`uart_rx.v` receives 8N1 serial data (8 data bits, no parity bit, 1 stop bit) at `BAUD_RATE`. The incoming line passes through a two flip-flop synchronizer, the start bit is confirmed at its midpoint, and each data bit is sampled in the middle of their bit times. It pulses `rx_valid` for one cycle per valid byte, or `framing_error` if the stop bit is 0. If `framing_error` occurs, it waits until the line is high.

`uart_tx.v` sends one byte per `tx_start` pulse, 8 data bits (LSB first), and a stop bit. `tx_busy` is high for the whole frame and `tx_done` is pulsed when it ends. The line idles high.

`uart_wrapper.v` combines both `uart_rx` and `uart_tx`. It passes the received bytes to `sha256_top.v`, and when `digest_valid` is pulsed from the top module, it latches the 256-bit digest and sends it as 32 bytes, MSB first. `digest_ready` is high whenever it can accept a new digest.

`uart_loopback.v` is a test module that checks whether `uart_rx` and `uart_tx` work together. It sends every received byte back to the PC through a one-byte buffer and raises `overflow` if a byte arrives while the buffer is full.

### Host and Model
`host/sha_host.py` runs on the PC. It sends a message as text, hex (`--hex`, for NIST test vectors) or a file (`--file`), reads the 32-byte digest back, and checks it against Python's `hashlib`.

`model/sha256.py` is a plain Python reference of the SHA-256 hash function, written from FIPS 180-4 and verified against `hashlib`. `model/gen_trace.py` runs on three single-block messages and writes every round's values (W<sub>t</sub>, K<sub>t</sub>, a-h) to `sim/trace_*.hex`, which `round_core_tb` and `message_schedule_tb` compare every round.

### Web Interface
`web/dist/index.html` (Hashbench) is a self-contained web page, with its HTML, CSS and JavaScript in one file and no build step or external libraries. It does in the browser what `host/sha_host.py` does from the command line: it opens the board's serial port with the Web Serial API (115,200 baud, 8N1), sends the 4-byte big-endian length followed by the message, and reads back exactly 32 bytes. Every result is compared with a reference digest from the browser's built-in `crypto.subtle.digest("SHA-256")`; on a mismatch, both digests are shown. Messages can be typed as UTF-8 text or loaded from a file, up to 65,535 bytes per FPGA transfer, and a transfer that doesn't finish within its expected time on the wire plus 5 seconds is aborted. Web Serial only works in desktop Chrome or Edge on `localhost` or HTTPS, so the page is served locally with `python -m http.server` (see [4A. Hashbench](#4a-hashbench-browser)).

### Constraints and Testbenches
`constraints/Nexys-A7-100T-Master.xdc` maps the 100 MHz clock (E3), reset switch SW0 (J15) and the USB-UART lines (C4 -> `rx`, D4 -> `tx`).

`sim/` holds a testbench for each module (`<module>_tb.v`). `sha256_tb` checks the full core on 13 messages from 0 to 300 bytes, covering all types of padding boundaries, and `sha256_top_tb` tests the whole design through the serial pins against digests computed with `hashlib`. Testbenches can be run all by `make`; specific testbenches can be run by `make run-<name>`.
