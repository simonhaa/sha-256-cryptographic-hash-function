## **Project Name:** SHA-256 Cryptographic Hash Function

## **Team Members:** Simon Ha, Yicong Lei, Jerry Li, Mingchuan Li

**Programming a Nexys A7-100T after cloning?** The `test` branch includes the [ready-to-program bitstream](board/sha256_top.bit). Follow [Set up the board](#1-set-up-the-board) to load it in Vivado and verify your first hash.

## Run the browser demo

**Already have the `test` branch open?** From the repository folder, run this command to start Hashbench. The browser demo needs Python 3.8+ and desktop Chrome or Edge.

```powershell
python -m http.server 8765 --bind 127.0.0.1 --directory web/dist
```

**Starting from a fresh folder?** Paste this whole block into PowerShell.

```powershell
git clone --branch test https://github.com/simonhaa/sha-256-cryptographic-hash-function.git
cd sha-256-cryptographic-hash-function
python -m http.server 8765 --bind 127.0.0.1 --directory web/dist
```

Open [Hashbench on localhost](http://127.0.0.1:8765/) in Chrome or Edge. Keep PowerShell open during the demo. Press **Ctrl+C** there when finished.

### What to show on screen

1. **Hash some text.** Choose **Text** and **Browser reference**. Enter `abc` with no trailing newline and click **Compute digest**. Point to **Reference digest ready** and the first eight hex digits, `ba7816bf`.
2. **Hash a file.** Click **File**, choose `demo/message-56.txt` from the downloaded repository, and click **Compute digest** again. The input reads **56 bytes** and the digest starts with `784f623b`.
3. **Repeat on the FPGA** if you have the programmed board connected. Leave the file selected, set **SW0 down**, click **Connect board**, and select its USB serial port. With **Compute on** showing **FPGA board**, click **Compute digest**. Point to **Verified against browser reference**. For the first board setup, follow [Set up the board](#1-set-up-the-board) below.

| Input | Expected SHA-256 digest |
| --- | --- |
| **Text** · `abc` (three bytes, no newline) | `ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad` |
| **File** · [message-56.txt](demo/message-56.txt) | `784f623b787495078e93ff28a25b581df0584055a7e71d8cd90c454716b92f51` |

The file contains the same 56 bytes as the simulation's `len 56` case. At 55 bytes the padding marker and length still fit in one SHA-256 block. At 56 bytes the length moves to a second block.

### Show the testbench during the demo

Leave the browser open. In a second terminal at the repository root, run the following with Node.js 24 and either Vivado 2024.1 or Icarus Verilog (`iverilog` and `vvp`) installed.

```powershell
python demo/run_demo.py --check-only
```

Find the `len 56  OK` result and compare its digest with the file result in the browser. The final line reads `PASS  |  Browser transport tests and FPGA RTL simulation`. For a single command that runs the tests and then opens the page, stop the standalone server and run `python demo/run_demo.py`.

## **Project Overview:**

This is our EC311 final project. It is a hardware implementation of the SHA-256 hash function written in Verilog, running on a Nexys A7-100T FPGA. A PC host sends any message over the USB serial link, and the FPGA hashes the message, returning the 32-byte message digest back to the PC.

How it works:
Hashbench or the Python host sends a four-byte big-endian length and the message over UART. The FPGA top module feeds the message into the SHA-256 core and returns its 32-byte digest over the same link.

After reviewing documentation about SHA-256 from [NIST FIPS 180-4](https://csrc.nist.gov/pubs/fips/180-4/upd1/final), the Secure Hash Standard (SHS), which specifies the cryptographic hash algorithms that generate message digests, we drafted a block diagram that displayed how the hash function works:

<p align="center">
  <img width="790" height="540" alt="sha256_block_diagram drawio" src="https://github.com/user-attachments/assets/c5369fae-d277-474f-a427-adf22326668b" />
</p>

Next, we created a plain reference model in Python (`model/sha256.py`) that was written directly off of NIST's specifications, and checked it against Python's built-in `hashlib`. Alongside it, the trace script `model/gen_trace.py` runs the model on three given messages and records every round's values to (schedule word W, constant K, and the working variables a—h) into `sim/trace_*.hex`. These traces let us check our Verilog round logic one round at a time.

We began drafting our actual hardware implementation starting from the ground up. The round core's functions in `round_functions/`, the round core itself `round_core.v`, the message schedule `message_schedule`, the hash state `hash_state.v`, the k-rom constants `k_rom.v`, the padding `padding.v`, and the sha256 control fsm `sha256.v` were then built and tested, each with their own self-checking testbenches under the `sim/` folder. The core takes the message one byte at a time, pads it, and runs the 64 compression rounds on each 512-bit message block, taking about 66 clock cycles per block (with the last block taking 67 cycles). 

Communication between the PC goes through a UART made up of `src/uart_rx.v`, `uart_tx.v`, and `uart_wrapper.v`. It runs at 115,200 baud in the standard 8N1 format (8 data bits, no parity bit, 1 stop bit), and the wrapper sends the 32-byte digest to the PC after the hashing is done. The top module `src/sha256_top.v` connects the UART to the core and defines this following protocol: PC sends a 4-byte message length followed by the actual message, and then the FPGA sends back the computed digest. The top module also synchronizes the reset input, drops a message if the line goes quiet for 100 ms during the reception, and recovers from framing errors.

On the PC side, the host `host/sha_host.py` sends a message as text, as hex bytes (--hex) or from a file (--file), and checks the digest against `hashlib`. Finally, `constraints/Nexys-A7-100T-Master.xdc` maps the design's clock, reset switch (SW0), and UART signals to the FPGA board's pins.

## **How to run this project**:

### 1. Set up the board

From inside an existing clone, get the version that includes the bitstream:

```powershell
git fetch origin
git switch test
git pull --ff-only origin test
```

Use a **Nexys A7-100T** and a computer with Vivado Hardware Manager and the Digilent cable drivers installed. Connect a micro-USB **data cable** to **PROG/UART (J6)**, turn the board on, and slide **SW0 down**. SW0 up holds the hash engine in reset. JTAG programming works with JP1 in any position. [Nexys A7 reference manual, section 2.1](https://digilent.com/reference/_media/reference/programmable-logic/nexys-a7/nexys-a7_rm.pdf#page=9)

### 2. Program the FPGA

1. On the Vivado welcome screen, select **Open Hardware Manager → Open Target → Auto Connect**.
2. Right-click **xc7a100t** and choose **Program Device**. In **Bitstream file**, browse to **`board/sha256_top.bit`** inside your clone and click **Program**.
3. Check that the board’s **DONE** LED lights. Close Hardware Manager and leave the board powered for the hash test below. After a power cycle, repeat these programming steps.

**To rebuild after changing the Verilog or constraints**, run `vivado -mode batch -source board/build.tcl` from a Vivado command prompt at the repository root. After a successful build, select the new `build/nexys_a7/sha256_top.bit` in **Program Device**. The bundled copy in `board/` was built with Vivado 2024.1.

### Verify the board in Hashbench

1. From the repository root, run `python -m http.server 8765 --bind 127.0.0.1 --directory web/dist`. Leave it running and open [Hashbench](http://127.0.0.1:8765/) in desktop Chrome or Edge. Close any serial terminal using the board.
2. Click **Connect board**, choose the board's USB serial port, and confirm **Compute on** reads **FPGA board**.
3. Choose **Text**, enter `abc` with no trailing newline, and click **Compute digest**. Look for **Verified against browser reference** and a digest starting with `ba7816bf`. This confirms all 32 bytes returned by the FPGA match the browser's calculation. Hashbench accepts up to 65,535 bytes per FPGA transfer.
4. Click **Disconnect board** to release the port before using the Python host.

### 3. Install pyserial for the optional Python host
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

- [Hashbench](web/dist/index.html) provides text and file inputs, browser hashing, and the Web Serial connection.
- [Browser tests](web/hash-api.test.mjs) exercise reference hashes, UART framing, fragmented replies, and connection failures.
- [FPGA testbench](sim/sha256_top_tb.v) drives the UART pins and checks known digests, back-to-back messages, and timeout recovery.
- [Demo launcher](demo/run_demo.py) runs both test suites and serves the page locally.

