"""Write per-round SHA-256 traces for the round_core testbench.
For each message in MESSAGES, it calls the sha256(msg, trace) from sha256.py. 
Passing the trace list makes the model append one entry per round.

This script checks the model's digest against Python's hashlib—essentially comparing our model with a known, correct one 

What it actually does:
- checks that there are exactly 64 entries (meaning the message fits in one block)
    - messages are limited to 55 bytes
- writes sim/trace_N.hex
    - each line is one round: 10 words of 8 hex digits with no spaces
        - {w_t, k_t, a, b, c, d, e, f, g, h}, where {a, ..., h} are the working variables after round t
"""

import hashlib
import os

from sha256 import sha256

# Single-block messages only (55 bytes or fewer). The count must match
# NTRACES in sim/round_core_tb.v.
MESSAGES = [b"abc", b"", b"a" * 55]     # trace inputs

# Resolve sim/ relative to this file, so it works from any working directory
HERE    = os.path.dirname(os.path.abspath(__file__))        # gives the path to model/
SIM_DIR = os.path.join(HERE, "..", "sim")                   # goes up one level to the repo root and then down to sim/

def make_trace(msg):
    trace = []
    digest = sha256(msg, trace)

    # Model must agree with standard library
    assert digest == hashlib.sha256(msg).digest(), f"model mismatch for {msg!r}"
    # More than 64 entries means a multi-block message
    assert len(trace) == 64, f"{msg!r} is {len(msg)} bytes: single-block messages only"
    return trace

def main():
    os.makedirs(SIM_DIR, exist_ok=True) # creates SIM_DIR if it doesn't exist; does nothing if it does
    for n, msg in enumerate(MESSAGES):  # gives a counter along with each item: (0, b"abc"), (1, b""), (2, b"a"*55)
        trace = make_trace(msg)
        path = os.path.join(SIM_DIR, f"trace_{n}.hex")  # trace output
        with open(path, "w") as fh:                     # row = (W_t, K_t, a, b, c, d, e, f, g, h)
            for row in trace:
                # formats one integer as lowercase hex, padded with zeroes to 8 digits & concatenates them
                fh.write("".join(f"{v:08x}" for v in row) + "\n")   # outputs 80-character line
        print(f"wrote {os.path.normpath(path)}  ({len(msg)}-byte message, {len(trace)} rounds)")

if __name__ == "__main__":
    main()
    print([f"{v:08x}" for v in make_trace(b"abc")[0]])