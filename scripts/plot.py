#!/usr/bin/env python3
"""Plot the synthetic-workload sweep.

usage: plot.py OUT.png RESULTS_DIR

Reads RESULTS_DIR/synth_{loop,tail,mix}.csv (written by synth.sh) and draws,
against the number of handlers N:
  left   change in cycles of the --branch-hint binary relative to plain BOLT
  right  mispredicted branches per handler call, without and with hints
Falls back to wall-clock seconds when the files have no cycle counts.
"""
import csv
import os
import statistics
import sys
from collections import defaultdict

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

CALLS = 40_000_000  # handler calls per measured run (gen.py default)


def load(path):
    data = defaultdict(list)  # (n, variant, event) -> values
    for workload, variant, _run, event, value in csv.reader(open(path)):
        data[(int(workload.rsplit("-", 1)[1]), variant, event)].append(float(value))
    return data


def main() -> None:
    out, results = sys.argv[1], sys.argv[2]
    fig, (left, right) = plt.subplots(1, 2, figsize=(11, 4.2))
    colors = {"loop": "tab:blue", "tail": "tab:orange", "mix": "tab:green"}
    for shape, color in colors.items():
        path = os.path.join(results, f"synth_{shape}.csv")
        if not os.path.exists(path):
            continue
        data = load(path)
        sizes = sorted({key[0] for key in data})
        metric = "cycles" if any(key[2] == "cycles" for key in data) else "seconds"
        mean = lambda n, variant, event: statistics.mean(data[(n, variant, event)])
        change = [100 * (mean(n, "hint", metric) / mean(n, "base", metric) - 1) for n in sizes]
        left.plot(sizes, change, "o-", color=color, label=shape)
        if any(key[2] == "branch-misses" for key in data):
            for variant, style in (("base", "--"), ("hint", "-")):
                misses = [mean(n, variant, "branch-misses") / CALLS for n in sizes]
                right.plot(sizes, misses, "o" + style, color=color,
                           label=f"{shape}, {'no hint' if variant == 'base' else 'hint'}")
    left.axhline(0, color="gray", linewidth=0.8)
    left.set_xscale("log", base=2)
    left.set_xlabel("handlers (N)")
    left.set_ylabel(f"{metric}: --branch-hint vs. plain BOLT (%)")
    left.set_title("Run-time change")
    left.legend()
    right.set_xscale("log", base=2)
    right.set_xlabel("handlers (N)")
    right.set_ylabel("mispredicted branches per handler call")
    right.set_title("Branch mispredictions")
    right.legend(fontsize=8)
    for axis in (left, right):
        axis.grid(alpha=0.3)
    fig.tight_layout()
    fig.savefig(out, dpi=150)


if __name__ == "__main__":
    main()
