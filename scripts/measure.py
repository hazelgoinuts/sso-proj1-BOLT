#!/usr/bin/env python3
"""Measure several variants of one workload, interleaved.

usage: measure.py OUT.csv WORKLOAD RUNS NAME=COMMAND [NAME=COMMAND ...]

Each round runs every variant once; the order rotates from round to round so
that no variant always runs first. One warm-up round is run and discarded.
Every command is pinned to core $CPU (default 2) and run through `bash -c`.

The script appends rows "workload,variant,run,event,value" to OUT.csv. It
always records wall-clock time (event "seconds"). When `perf stat` can count
user-mode hardware events it also records cycles, instructions, branches and
branch-misses. On Intel Granite Rapids, where the event codes were checked, it
adds mispredicted taken and not-taken conditional branches and front-end
resteers (baclears). $EXTRA_EVENTS, a perf event list with a name= for each
event, is counted in addition.
"""
import csv
import os
import shutil
import subprocess
import sys
import tempfile
import time

GENERIC = ["cycles", "instructions", "branches", "branch-misses"]
# Raw events, valid for the Redwood Cove core of Granite Rapids (family 6,
# models 173 and 174).
GRANITE_RAPIDS = {
    "cond_taken": "cpu/event=0xc4,umask=0x1,name=cond_taken/",
    "misp_cond_taken": "cpu/event=0xc5,umask=0x1,name=misp_cond_taken/",
    "misp_cond_ntaken": "cpu/event=0xc5,umask=0x10,name=misp_cond_ntaken/",
    "baclears": "cpu/event=0x60,umask=0x1,name=baclears/",
}


def cpu_is_granite_rapids() -> bool:
    try:
        info = open("/proc/cpuinfo").read()
    except OSError:
        return False
    fields = {}
    for line in info.split("\n\n")[0].splitlines():
        key, _, value = line.partition(":")
        fields[key.strip()] = value.strip()
    return (fields.get("vendor_id") == "GenuineIntel"
            and fields.get("cpu family") == "6"
            and fields.get("model") in ("173", "174"))


def perf_counts(events: str, command: list) -> dict:
    """Run command under perf stat and return {event name: count}."""
    with tempfile.NamedTemporaryFile("r", suffix=".perf") as out:
        subprocess.run(["perf", "stat", "-x,", "-o", out.name, "-e", events, "--"] + command,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
        counts = {}
        for row in csv.reader(out):
            if len(row) > 2 and row[0].replace(".", "").isdigit():
                counts[row[2].removesuffix(":u")] = float(row[0])
        return counts


def usable_events() -> str:
    """Return the perf event list that works here, or "" without perf."""
    if not shutil.which("perf"):
        return ""
    events = [e + ":u" for e in GENERIC]
    try:
        if len(perf_counts(",".join(events), ["true"])) != len(events):
            return ""
    except (subprocess.CalledProcessError, OSError):
        return ""
    if cpu_is_granite_rapids():
        events += [spec + "u" for spec in GRANITE_RAPIDS.values()]
    if os.environ.get("EXTRA_EVENTS"):
        events.append(os.environ["EXTRA_EVENTS"])
    return ",".join(events)


def main() -> None:
    if len(sys.argv) < 5:
        sys.exit(__doc__)
    out_path, workload, runs = sys.argv[1], sys.argv[2], int(sys.argv[3])
    variants = [v.split("=", 1) for v in sys.argv[4:]]
    cpu = os.environ.get("CPU", "2")
    pin = ["taskset", "-c", cpu] if shutil.which("taskset") else []
    events = usable_events()
    if not events:
        print("measure.py: perf hardware counters unavailable, recording wall-clock time only",
              file=sys.stderr)

    with open(out_path, "a", newline="") as out:
        writer = csv.writer(out)
        for run in range(runs + 1):  # run 0 is the warm-up
            order = variants[run % len(variants):] + variants[:run % len(variants)]
            for name, command in order:
                argv = pin + ["bash", "-c", command]
                start = time.perf_counter()
                if events:
                    counts = perf_counts(events, argv)
                else:
                    subprocess.run(argv, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                   check=True)
                    counts = {}
                counts["seconds"] = time.perf_counter() - start
                if run == 0:
                    continue
                for event, value in counts.items():
                    writer.writerow([workload, name, run, event, f"{value:.6f}"])
            out.flush()


if __name__ == "__main__":
    main()
