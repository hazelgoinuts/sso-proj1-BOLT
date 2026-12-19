#!/usr/bin/env python3
"""Make the control binary for a binary optimized with --branch-hint.

usage: neutral_prefix.py HINT_BINARY OUT [--expect N] [--list FILE]

Copy HINT_BINARY to OUT and replace every branch-taken hint prefix (0x3E in
front of a conditional jump) by the prefix 0x2E. Redwood Cove ignores 0x2E on a
conditional jump, so OUT has exactly the code layout of HINT_BINARY, byte for
byte and address for address, but no hints. Measuring HINT_BINARY against OUT
shows the effect of the hints alone; measuring OUT against the binary without
prefixes shows the effect of the added bytes alone.

The hinted jumps are found with llvm-objdump ($LLVM_OBJDUMP, default
/opt/bolt/tools/llvm-objdump). --expect N fails unless exactly N jumps are
found; pass the number that llvm-bolt reports. --list writes the address of
every hinted jump, one per line, for lbr_hinted.py.
"""
import argparse
import os
import re
import shutil
import struct
import subprocess
import sys

HINTED_JCC = re.compile(r"^\s*([0-9a-f]+):\s+3e (7[0-9a-f]|0f 8[0-9a-f]) ")


def load_segments(path):
    """Return [(vaddr, offset, filesz)] of the PT_LOAD segments of an ELF64 file."""
    with open(path, "rb") as f:
        head = f.read(64)
        if head[:5] != b"\x7fELF\x02":
            sys.exit(f"{path}: not an ELF64 file")
        phoff, = struct.unpack_from("<Q", head, 32)
        phentsize, phnum = struct.unpack_from("<HH", head, 54)
        f.seek(phoff)
        segments = []
        for _ in range(phnum):
            ph = f.read(phentsize)
            p_type, _flags, offset, vaddr, _paddr, filesz = struct.unpack_from("<IIQQQQ", ph)
            if p_type == 1:
                segments.append((vaddr, offset, filesz))
        return segments


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("hint_binary")
    ap.add_argument("out")
    ap.add_argument("--expect", type=int)
    ap.add_argument("--list")
    ap.add_argument("--byte", type=lambda x: int(x, 16), default=0x2E,
                    help="replacement byte in hex (default 2e)")
    args = ap.parse_args()

    objdump = os.environ.get("LLVM_OBJDUMP", "/opt/bolt/tools/llvm-objdump")
    # BOLT keeps the original code in .bolt.org.text; it is not executed.
    sections = []
    for line in subprocess.run([objdump, "-h", args.hint_binary], check=True, text=True,
                               capture_output=True).stdout.splitlines():
        fields = line.split()
        if len(fields) >= 5 and fields[-1] == "TEXT" and not fields[1].startswith(".bolt.org"):
            sections.append(fields[1])
    command = [objdump, "-d", args.hint_binary] + [f"--section={s}" for s in sections]
    addresses = []
    with subprocess.Popen(command, stdout=subprocess.PIPE, text=True) as proc:
        for line in proc.stdout:
            match = HINTED_JCC.match(line)
            if match:
                addresses.append(int(match.group(1), 16))
    if proc.returncode:
        sys.exit(f"{objdump} failed")
    if args.expect is not None and len(addresses) != args.expect:
        sys.exit(f"{args.hint_binary}: found {len(addresses)} hinted jumps, expected {args.expect}")

    segments = load_segments(args.hint_binary)
    shutil.copyfile(args.hint_binary, args.out)
    shutil.copymode(args.hint_binary, args.out)
    with open(args.out, "r+b") as f:
        for address in addresses:
            for vaddr, offset, filesz in segments:
                if vaddr <= address < vaddr + filesz:
                    f.seek(offset + address - vaddr)
                    break
            else:
                sys.exit(f"address {address:#x} is in no loadable segment")
            if f.read(1) != b"\x3e":
                sys.exit(f"no 0x3E prefix at {address:#x}")
            f.seek(-1, os.SEEK_CUR)
            f.write(bytes([args.byte]))
    if args.list:
        with open(args.list, "w") as f:
            f.writelines(f"{address:x}\n" for address in addresses)
    print(f"{os.path.basename(args.out)}: control binary, {len(addresses)} hint prefixes replaced by {args.byte:#04x}")


if __name__ == "__main__":
    main()
