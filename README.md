## **Project Name:** SHA-256 Cryptographic Hash Function

## **Team Members:** Simon Ha, Yicong Lei, Jerry Li, Mingchuan Li

## **Link to Project Demo Video:** [insert link here]

## **Project Overview:**

This is our EC311 final project. It is a hardware implementation of the SHA-256 hash function written in Verilog, running on a Nexys A7-100T FPGA. A PC host sends any message over the USB serial link, and the FPGA hashes the message, returning the 32-byte message digest back to the PC.

How it works:
PC Host (sha_host.py) ——UART——> uart_wrapper ——> sha256_top ——> sha256 core
                     <——UART—— (sends 32-byte digest back) <—————————┘

After reviewing documentation about SHA-256 from [NIST FIPS 180-4](https://csrc.nist.gov/pubs/fips/180-4/upd1/final), the Secure Hash Standard (SHS), which specifies the cryptographic hash algorithms that generate message digests, we drafted a block diagram that displayed how the hash function works:

Next, we wrote a Python model (sha256.py) to get the general idea of how the hash function works, and checked it against Python's hash function from the hashlib standard library. 

## **How to run this project**:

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

