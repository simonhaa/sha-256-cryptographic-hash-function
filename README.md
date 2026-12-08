# Hashbench | SHA-256 on the Nexys A7

This EC311 project computes SHA-256 for UTF-8 text and binary files. The standalone [Hashbench page](web/dist/index.html) can run the calculation in your browser or send the same bytes to a Nexys A7-100T over USB and verify the FPGA's digest. [Project slides](https://docs.google.com/presentation/d/1LMLFeCZPQ-jRy-v0VdLtv9dspcTb299BJwz7SYDYcsU/edit?usp=sharing)

## Try it in your browser

Open the local copy of `web/dist/index.html`. The page includes its own styling and JavaScript. Select **Text** or **File**, choose **Browser reference**, and click **Compute digest**. Use **Copy hex** to copy the full 256-bit result.

For a quick check, enter `abc` with no trailing newline. The expected digest is `ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad`.

## Compute on the FPGA

1. From the repository root, run `vivado -mode batch -source board/build.tcl` with Vivado 2024.1. Connect the Nexys A7-100T's PROG/UART USB port and program the board with `build/nexys_a7/nexys_a7_hash.bit` in Vivado Hardware Manager. Press and release Center to reset.
2. Start the local web server from the repository root with `python -m http.server 8765 --bind 127.0.0.1 --directory web/dist`. Open [Hashbench on localhost](http://127.0.0.1:8765/) in desktop Chrome or Edge.
3. Close any serial terminal using the board. Click **Connect board**, select its serial port, and confirm that **Compute on** shows **FPGA board**.
4. Enter text or select a file of up to **65,535 bytes**, then click **Compute digest**. The page displays the FPGA result and checks it against the browser's SHA-256 calculation. **Verified against browser reference** means all 32 bytes match.

Click **Disconnect board** to release the port. If a transfer is interrupted, press Center on the board before reconnecting.

## Tests

Run `node --test web/hash-api.test.mjs` with Node.js 24 to check SHA-256 and the serial protocol with a simulated port. Run `make test` with GNU Make, Icarus Verilog, and Python for the RTL simulation suite.
