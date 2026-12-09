## **Project Name:** SHA-256 Cryptographic Hash Function

## **Team Members:** Simon Ha, Yicong Lei, Jerry Li, Mingchuan Li

## **Link to Project Demo Video:** [insert link here]

## **Project Overview:**

This is our EC311 final project. It is a hardware implementation of the SHA-256 hash function written in Verilog, running on a Nexys A7-100T FPGA. A PC host sends any message over the USB serial link, and the FPGA hashes the message, returning the 32-byte message digest back to the PC.

How it works:
PC Host (sha_host.py) ——UART——> uart_wrapper ——> sha256_top ——> sha256 core ——> (32-byte digest block) ——> UART ——> PC Host

After reviewing documentation about SHA-256 from [NIST FIPS 180-4](https://csrc.nist.gov/pubs/fips/180-4/upd1/final), the Secure Hash Standard (SHS), which specifies the cryptographic hash algorithms that generate message digests, we drafted a block diagram that displayed how the hash function works:

<p align="center">
  <img width="790" height="540" alt="sha256_block_diagram drawio" src="https://github.com/user-attachments/assets/c5369fae-d277-474f-a427-adf22326668b" />
</p>

Next, we created a plain reference model in Python (`model/sha256.py`) that was written directly off of NIST's specifications, and checked it against Python's built-in `hashlib`. Alongside it, the trace script `model/gen_trace.py` runs the model on three given messages and records every round's values to (schedule word W, constant K, and the working variables a—h) into `sim/trace_*.hex`. These traces let us check our Verilog round logic one round at a time.

We began drafting our actual hardware implementation starting from the ground up. The round core's functions in `round_functions/`, the round core itself `round_core.v`, the message schedule `message_schedule`, the hash state `hash_state.v`, the k-rom constants `k_rom.v`, the padding `padding.v`, and the sha256 control fsm `sha256.v` were then built and tested, each with their own self-checking testbenches under the `sim/` folder. The core takes the message one byte at a time, pads it, and runs the 64 compression rounds on each 512-bit message block, taking about 66 clock cycles per block (with the last block taking 67 cycles). 

Communication between the PC goes through a UART made up of `src/uart_rx.v`, `uart_tx.v`, and `uart_wrapper.v`. It runs at 115,200 baud in the standard 8N1 format (8 data bits, no parity bit, 1 stop bit), and the wrapper sends the 32-byte digest to the PC after the hashing is done. The top module `src/sha256_top.v` connects the UART to the core and defines this following protocol: PC sends a 4-byte message length followed by the actual message, and then the FPGA sends back the computed digest. The top module also synchronizes the reset input, drops a message if the line goes quiet for 100 ms during the reception, and recovers from framing errors.

On the PC side, the host `host/sha_host.py` sends a message as text, as hex bytes (--hex) or from a file (--file), and checks the digest against `hashlib`. Finally, `constraints/Nexys-A7-100T-Master.xdc` maps the design's clock, reset switch (SW0), and UART signals to the FPGA board's pins.

## **How to run this project**:

### Browser demo on the test branch

From the repository root, run `python demo/run_demo.py` with Python 3, Node.js 24 and either Vivado 2024.1 or Icarus Verilog. It runs the browser transport tests and the UART-to-SHA-256 Verilog testbench, then opens Hashbench on localhost. Use `--check-only` to exit after the tests. Keep the terminal open while using the page.

In desktop Chrome or Edge, select **Browser reference** and compute `abc`. Switch to **File**, select `demo/message-56.txt`, and compute again. Its digest starts with `784f623b`, matching the 56-byte line in the Verilog simulation.

For a live board, build with `vivado -mode batch -source board/build.tcl`, then use the steps below to program `build/nexys_a7/sha256_top.bit`. With SW0 down and the serial port available, click **Connect board**, select the board's port, and choose **Compute digest**. **Verified against browser reference** confirms all 32 returned bytes match. Hashbench accepts up to 65,535 bytes per FPGA transfer.

### 1. Set up the board
1) Clone this repository in a folder
2) Generate the bitstream
3) Set the **JP1 mode jumper** to **JTAG**
4) Set **SW[0] down** (up holds the design in reset)
5) Connect the board's **PROG/UART** micro-USB port to your computer and turn the power switch **on**

### 2. Program the FPGA
1) In Vivado, open **Hardware Manager** -> **Open Target** -> **Auto Connect**.
2) Click **Program Device**, select 'sha256_top.bit', and click **Program**.
3) Close the Hardware Manager so it releases the USB connection.

### 3. Install Python and pyserial (if it isn't already installed)
1) Install Python 3 from python.org if 'python --version' doesn't work (on Windows, tick **"Add Python.exe to PATH"** in the installer).
2) Install pyserial (Windows, in any terminal):
```python -m pip install pyserial```

### 4. Find the board's serial port
- **Windows:** Device Manager -> Ports (COM & LPT) -> USB Serial Port (COM**x**)
- **macOS:** `ls /dev/cu.usbserial-*` -> use the one ending in **B**
- **Either:** `python -m serial.tools.list_ports -v`

### 5. Hash a message
From the repo folder (replace `COM4` with your port):

`python host/sha_host.py COM4 "abc"`

Expected output:

length : 3 bytes
FPGA   : ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
hashlib: ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
PASS
`PASS` means the FPGA's digest matches Python's `hashlib`

### 6. Run NIST Test Vectors
Copy a `Msg` value from NIST's `SHA256ShortMsg.rsp` and compare the result with its `MD`:

python host/sha_host.py COM4 --hex "4cace422e4a015a75492b3b3bbfbdf3758eaff4fe504b46a26c90dacc119fa9050f603d2b58b398cad6d6d9fa922a154d9e0bc4389968274b0"

Expected `MD`: `4d54b2d284a6794581224e08f675541c8feab6eefa3ac1cfe5da4e03e62f72e4`

### Troubleshooting:
Problem | Fix
`timed out: got 0 of 32 digest bytes`       | Check SW0 is down, the port is the USB Serial Port, and the board was programmed.

`could not open port` / `Access is denied`  | Another program has the port open — close Vivado's Hardware Manager or any serial monitor.

`Python was not found` (Windows)            | Python isn't installed; install it from python.org with "Add to PATH" ticked, then open a new terminal.

Worked once, then times out                 | A run was interrupted mid-message; flip SW0 up and down to reset.

Board lost the design after unplugging      | FPGA configuration is lost on power-off; program it again (step 2).

## Code Structure Overview

