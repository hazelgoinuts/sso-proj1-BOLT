#!/usr/bin/env python3
"""Run one BOLT regression test without the LLVM test suite.

usage: run_lit_test.py TEST.s

The test is a normal lit test from bolt/test. In the LLVM build tree it runs
under llvm-lit (see README). This script executes the same RUN lines with the
few tools the test needs, so the Docker image does not have to ship the whole
LLVM test environment:

  llvm-bolt                       from $BOLT_NEW
  llvm-mc, llvm-strip,
  llvm-objdump, llvm-bat-dump,
  FileCheck,
  link_fdata.py                   from $LIT_TOOLS (default /opt/bolt/tools)
  %clang                          $TEST_CC (default: cc), used only to link

It prints PASS or FAIL and exits with status 0 or 1.
"""
import os
import re
import subprocess
import sys
import tempfile


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    test = os.path.abspath(sys.argv[1])
    tools = os.environ.get("LIT_TOOLS", "/opt/bolt/tools")
    bolt = os.environ.get("BOLT_NEW", "/opt/bolt/new/bin")
    paths = {
        "llvm-bolt": f"{bolt}/llvm-bolt",
        "link_fdata": f"{sys.executable} {tools}/link_fdata.py",
        "%clang": os.environ.get("TEST_CC", "cc"),
        "%cflags": "",
    }
    for tool in ("llvm-mc", "llvm-strip", "llvm-objdump", "llvm-bat-dump", "FileCheck"):
        paths[tool] = f"{tools}/{tool}"

    # Collect RUN lines; a trailing backslash continues the command.
    commands, current = [], ""
    for line in open(test):
        match = re.match(r"#\s*RUN:\s?(.*)", line.rstrip("\n"))
        if not match:
            continue
        text = match.group(1).rstrip()
        if text.endswith("\\"):
            current += text[:-1] + " "
        else:
            commands.append(current + text)
            current = ""

    names = sorted(paths, key=len, reverse=True)
    pattern = re.compile(r"(?<![\w/.%-])(" + "|".join(map(re.escape, names)) + r")(?![\w-])")
    with tempfile.TemporaryDirectory() as tmp:
        base = os.path.join(tmp, os.path.basename(test) + ".tmp")
        for command in commands:
            command = pattern.sub(lambda m: paths[m.group(1)], command)
            command = command.replace("%s", test).replace("%t", base)
            result = subprocess.run(["bash", "-o", "pipefail", "-c", command],
                                    capture_output=True, text=True)
            if result.returncode != 0:
                print(f"FAIL: {os.path.basename(test)}\n$ {command}\n{result.stdout}{result.stderr}")
                sys.exit(1)
    print(f"PASS: {os.path.basename(test)} ({len(commands)} RUN commands)")


if __name__ == "__main__":
    main()
