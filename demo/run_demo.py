"""Check the Verilog and browser transport, then open Hashbench on localhost."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import webbrowser
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer


ROOT = Path(__file__).resolve().parents[1]


def run(args, cwd):
    result = subprocess.run(args, cwd=cwd, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
    print(result.stdout, flush=True)
    result.check_returncode()
    return result.stdout


def vivado_tool(name):
    if found := shutil.which(name):
        return found
    roots = [os.environ.get("XILINX_VIVADO"), "C:/Xilinx/Vivado/2024.1"]
    for root in filter(None, roots):
        path = Path(root, "bin", name + (".bat" if os.name == "nt" else ""))
        if path.is_file():
            return str(path)
    raise RuntimeError("Install Icarus Verilog or run from a Vivado command prompt.")


def check_rtl():
    print("\nSimulating the FPGA UART pins and SHA-256 core", flush=True)
    sources = sorted((ROOT / "src").rglob("*.v")) + [ROOT / "sim/sha256_top_tb.v"]
    top = "sha256_top_tb"
    with tempfile.TemporaryDirectory(prefix="sha256-demo-") as work:
        if shutil.which("iverilog") and shutil.which("vvp"):
            run(["iverilog", "-g2005", "-s", top, "-o", "top.vvp", *sources], work)
            output = run(["vvp", "top.vvp"], work)
        else:
            run([vivado_tool("xvlog"), *sources], work)
            run([vivado_tool("xelab"), top, "-s", "demo_sim"], work)
            output = run([vivado_tool("xsim"), "demo_sim", "-runall"], work)
    # The upstream testbench calls $finish even on mismatch or watchdog timeout.
    if "*** sha_uart_top_tb PASS ***" not in output or "ERROR" in output or "FAIL" in output:
        raise RuntimeError("UART / SHA-256 simulation failed or did not finish.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-only", action="store_true", help="exit after the tests")
    parser.add_argument("--port", default=8765, type=int, help="localhost port (default 8765)")
    args = parser.parse_args()
    node = shutil.which("node")
    if not node:
        raise RuntimeError("Install Node.js 24 to run the browser transport tests.")
    print("Checking Hashbench with reference vectors and a simulated serial port", flush=True)
    run([node, "--test", "--test-reporter=tap", "web/hash-api.test.mjs"], ROOT)
    check_rtl()
    print("PASS  |  Browser transport tests and FPGA RTL simulation", flush=True)
    if args.check_only:
        return
    handler = partial(SimpleHTTPRequestHandler, directory=str(ROOT / "web/dist"))
    with ThreadingHTTPServer(("127.0.0.1", args.port), handler) as server:
        url = f"http://127.0.0.1:{server.server_port}/"
        print(f"Open {url} in Chrome or Edge. Press Ctrl+C here to stop.", flush=True)
        webbrowser.open(url)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
