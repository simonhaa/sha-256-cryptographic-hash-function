"""Write per-round SHA-256 traces for the round_core testbench.

Each line of sim/trace_N.hex is one round, as 10 words of 8 hex digits
with no spaces:  W_t  K_t  a  b  c  d  e  f  g  h
where a..h are the working variables AFTER round t.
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
    os.makedirs(SIM_DIR, exist_ok=True)
    for n, msg in enumerate(MESSAGES):
        trace = make_trace(msg)
        path = os.path.join(SIM_DIR, f"trace_{n}.hex")
        with open(path, "w") as fh:
            for row in trace:
                fh.write("".join(f"{v:08x}" for v in row) + "\n")
        print(f"wrote {os.path.normpath(path)}  ({len(msg)}-byte message, {len(trace)} rounds)")

if __name__ == "__main__":
    main()