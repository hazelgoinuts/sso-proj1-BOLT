#!/usr/bin/env python3
"""Count how many mispredicted taken conditional branches are hinted ones.

usage: lbr_hinted.py BINARY HINTED.txt PERF.data [DUMP.csv]

PERF.data must be recorded from BINARY with
  perf record -a -C CPU -e branches:u -c PERIOD -j any,save_type,u -- \
    taskset -c CPU setarch -R ...
Each sample then holds the last 32 taken branches, with their type and whether
they were mispredicted. Only samples of processes named like BINARY are used.
Counting per CPU (-a -C) instead of per process matters for a workload made of
many identical processes: per process, every one of them would be sampled at
the same few points of its run. HINTED.txt lists the addresses of the hinted jumps of
BINARY (neutral_prefix.py --list). The control binary has its jumps at the
same addresses, so the same list serves both.

The script prints one CSV row:
  conditional branches taken, of those mispredicted, taken at a hinted jump,
  of those mispredicted
counted over all last-branch records that lie in BINARY. With DUMP.csv it
also writes one row per jump: address in BINARY, hinted (1 or 0), taken,
mispredicted.

`setarch -R` switches address randomization off, so that a position-independent
BINARY is loaded at the same address in every process: 0x555555554000 rounded
down to the largest segment alignment.
"""
import os
import re
import struct
import subprocess
import sys

PIE_BASE = 0x555555554000
ENTRY = re.compile(r"0x([0-9a-f]+)/0x[0-9a-f]+/([MP])/[^/]*/[^/]*/[^/]*/COND")


def image(path):
    """Return (load base, lowest address, highest address) of an ELF64 file."""
    with open(path, "rb") as f:
        head = f.read(64)
        e_type, = struct.unpack_from("<H", head, 16)
        phoff, = struct.unpack_from("<Q", head, 32)
        phentsize, phnum = struct.unpack_from("<HH", head, 54)
        f.seek(phoff)
        low, high, align = None, 0, 1
        for _ in range(phnum):
            ph = f.read(phentsize)
            p_type, _flags, _offset, vaddr, _paddr, _filesz, memsz, p_align = \
                struct.unpack_from("<IIQQQQQQ", ph)
            if p_type == 1:
                low = vaddr if low is None else min(low, vaddr)
                high = max(high, vaddr + memsz)
                align = max(align, p_align)
    base = PIE_BASE & ~(align - 1) if e_type == 3 else 0
    return base, base + low, base + high


def main() -> None:
    if len(sys.argv) not in (4, 5):
        sys.exit(__doc__)
    binary, hinted_path, data = sys.argv[1:4]
    per_jump = {}  # address -> [taken, mispredicted]
    base, low, high = image(binary)
    hinted = {base + int(line, 16) for line in open(hinted_path)}
    taken = misp = hinted_taken = hinted_misp = 0
    # The kernel keeps 15 characters of a process name.
    command = ["perf", "script", "-i", data, "--comms", os.path.basename(binary)[:15],
               "-F", "brstack"]
    with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                          text=True) as proc:
        for line in proc.stdout:
            for match in ENTRY.finditer(line):
                address = int(match.group(1), 16)
                if not low <= address < high:
                    continue
                mispredicted = match.group(2) == "M"
                taken += 1
                misp += mispredicted
                counts = per_jump.setdefault(address, [0, 0])
                counts[0] += 1
                counts[1] += mispredicted
                if address in hinted:
                    hinted_taken += 1
                    hinted_misp += mispredicted
    if taken and not hinted_taken:
        print("lbr_hinted.py: no record at a hinted jump; was perf run under setarch -R?",
              file=sys.stderr)
    if len(sys.argv) == 5:
        with open(sys.argv[4], "w") as f:
            f.write("address,hinted,taken,mispredicted\n")
            for address in sorted(per_jump):
                f.write(f"{address - base:x},{int(address in hinted)},"
                        f"{per_jump[address][0]},{per_jump[address][1]}\n")
    print(f"{taken},{misp},{hinted_taken},{hinted_misp}")


if __name__ == "__main__":
    main()
