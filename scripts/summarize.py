#!/usr/bin/env python3
"""Summarize measurements written by measure.py.

usage: summarize.py [--base NAME] [--events a,b,...] FILE.csv [FILE.csv ...]

For every workload print one Markdown table: a row per event, and for each
variant the mean over the runs, the standard deviation in percent of the mean,
and the change of the mean relative to the base variant (default "base").
"""
import argparse
import csv
import statistics
from collections import defaultdict


def fmt(value: float) -> str:
    if value >= 1e6:
        return f"{value / 1e6:.1f}M"
    return f"{value:.3f}"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("files", nargs="+")
    ap.add_argument("--base", default="base")
    ap.add_argument("--events", default="")
    args = ap.parse_args()
    wanted = [e for e in args.events.split(",") if e]

    data = defaultdict(list)  # (workload, variant, event) -> values
    workloads, variants, events = [], [], []
    for path in args.files:
        for workload, variant, _run, event, value in csv.reader(open(path)):
            data[(workload, variant, event)].append(float(value))
            for seen, item in ((workloads, workload), (variants, variant), (events, event)):
                if item not in seen:
                    seen.append(item)
    variants.sort(key=lambda v: v != args.base)

    for workload in workloads:
        present = [v for v in variants if any((workload, v, e) in data for e in events)]
        runs = max(len(data[(workload, v, e)]) for v in present for e in events)
        print(f"\n### {workload} ({runs} runs per variant)\n")
        print("| event | " + " | ".join(present) + " |")
        print("| --- |" + " --- |" * len(present))
        for event in wanted or events:
            if not any((workload, v, event) in data for v in present):
                continue
            base = data.get((workload, args.base, event))
            cells = []
            for variant in present:
                values = data.get((workload, variant, event))
                if not values:
                    cells.append("n/a")
                    continue
                mean = statistics.mean(values)
                sd = statistics.stdev(values) if len(values) > 1 else 0.0
                cell = f"{fmt(mean)} ±{100 * sd / mean if mean else 0:.2f}%"
                if base and variant != args.base and statistics.mean(base):
                    cell += f" ({100 * (mean / statistics.mean(base) - 1):+.2f}%)"
                cells.append(cell)
            print(f"| {event} | " + " | ".join(cells) + " |")


if __name__ == "__main__":
    main()
