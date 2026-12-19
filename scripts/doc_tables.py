#!/usr/bin/env python3
"""Print the compact tables of docs/design.md from measurement files.

usage: doc_tables.py synth FILE.csv      one row per size N
       doc_tables.py variants FILE.csv   one row per event, one column per variant
       doc_tables.py control FILE.csv    repeat.sh with CONTROL=1: one row per size N,
                                         mean and range over the rounds
       doc_tables.py ratio FILE.csv      synth.sh with several MEASURE_LEN: one row per length

Counts are means over the runs, in millions. "±" is the largest standard
deviation of the two variants in percent of the mean.
"""
import csv
import statistics as st
import sys
from collections import defaultdict


def load(path):
    data = defaultdict(list)
    order = []
    for workload, variant, _run, event, value in csv.reader(open(path)):
        data[(workload, variant, event)].append(float(value))
        if (workload, variant) not in order:
            order.append((workload, variant))
    return data, order


def mean(values):
    return st.mean(values)


def sd(values):
    return 100 * st.stdev(values) / st.mean(values) if len(values) > 1 and st.mean(values) else 0.0


def synth(path):
    data, order = load(path)
    print("| N | 周期数（基线） | 周期数（提示） | 变化 | 噪声 | 预测失败（基线） | 预测失败（提示） |")
    print("| ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for workload in dict.fromkeys(w for w, _ in order):
        b, h = data[(workload, "base", "cycles")], data[(workload, "hint", "cycles")]
        mb, mh = data[(workload, "base", "branch-misses")], data[(workload, "hint", "branch-misses")]
        print(f"| {workload.rsplit('-', 1)[1]} | {mean(b) / 1e6:.1f}M | {mean(h) / 1e6:.1f}M | "
              f"{100 * (mean(h) / mean(b) - 1):+.2f}% | ±{max(sd(b), sd(h)):.2f}% | "
              f"{mean(mb) / 1e6:.2f}M | {mean(mh) / 1e6:.2f}M |")


def variants(path):
    data, order = load(path)
    names = {"seconds": "运行时间（秒）", "cycles": "周期数", "instructions": "指令数",
             "branch-misses": "分支预测失败", "misp_cond_taken": "应跳转却预测失败",
             "misp_cond_ntaken": "不该跳转却预测失败", "baclears": "前端重定向（baclears）"}
    for workload in dict.fromkeys(w for w, _ in order):
        cols = [v for w, v in order if w == workload]
        cols.sort(key=lambda v: v != "base")
        print(f"\n{workload}\n")
        print("| 指标 | " + " | ".join(cols) + " |")
        print("| --- |" + " ---: |" * len(cols))
        for event, label in names.items():
            base = data.get((workload, "base", event))
            if not base:
                continue
            cells = []
            for v in cols:
                x = data[(workload, v, event)]
                value = f"{mean(x):.3f}" if event == "seconds" else f"{mean(x) / 1e6:.1f}M"
                cell = f"{value} ±{sd(x):.2f}%"
                if v != "base":
                    cell += f"（{100 * (mean(x) / mean(base) - 1):+.2f}%）"
                cells.append(cell)
            print(f"| {label} | " + " | ".join(cells) + " |")


def control(path):
    data, order = load(path)
    sizes, rounds = [], []
    for workload, _ in order:
        size, rnd = workload.rsplit("-", 1)[1].split("/round")
        if size not in sizes:
            sizes.append(size)
        if rnd not in rounds:
            rounds.append(rnd)
    shape = order[0][0].rsplit("-", 1)[0]

    def change(size, new, old, spread=True):
        values = [100 * (mean(data[(f"{shape}-{size}/round{r}", new, "cycles")]) /
                         mean(data[(f"{shape}-{size}/round{r}", old, "cycles")]) - 1) for r in rounds]
        if not spread:
            return f"{mean(values):+.2f}%"
        return f"{mean(values):+.2f}%（{min(values):+.2f} 到 {max(values):+.2f}）"

    def misses(size, variant):
        return mean([mean(data[(f"{shape}-{size}/round{r}", variant, "branch-misses")]) for r in rounds]) / 1e6

    print(f"{shape}，{len(rounds)} 次构建\n")
    print("| N | 对照相对基线 | 提示相对对照 | 提示相对基线 | 预测失败（基线 / 对照 / 提示） |")
    print("| ---: | ---: | ---: | ---: | ---: |")
    for size in sizes:
        print(f"| {size} | {change(size, 'ctl', 'base')} | {change(size, 'hint', 'ctl')} | "
              f"{change(size, 'hint', 'base', spread=False)} | "
              f"{misses(size, 'base'):.2f}M / {misses(size, 'ctl'):.2f}M / {misses(size, 'hint'):.2f}M |")


def ratio(path):
    data, order = load(path)
    print("| 记录长度 | 回边跳转比例 | 周期数（基线） | 对照相对基线 | 提示相对对照 | 提示相对基线 | "
          "预测失败（基线 / 对照 / 提示） |")
    print("| ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for workload in dict.fromkeys(w for w, _ in order):
        length = int(workload.rsplit("/len", 1)[1])
        cycles = {v: mean(data[(workload, v, "cycles")]) for v in ("base", "ctl", "hint")}
        miss = {v: mean(data[(workload, v, "branch-misses")]) / 1e6 for v in ("base", "ctl", "hint")}
        print(f"| {length} | {100 * (length - 1) / length:.0f}% | {cycles['base'] / 1e6:.1f}M | "
              f"{100 * (cycles['ctl'] / cycles['base'] - 1):+.2f}% | "
              f"{100 * (cycles['hint'] / cycles['ctl'] - 1):+.2f}% | "
              f"{100 * (cycles['hint'] / cycles['base'] - 1):+.2f}% | "
              f"{miss['base']:.2f}M / {miss['ctl']:.2f}M / {miss['hint']:.2f}M |")


if __name__ == "__main__":
    {"synth": synth, "variants": variants, "control": control, "ratio": ratio}[sys.argv[1]](sys.argv[2])
