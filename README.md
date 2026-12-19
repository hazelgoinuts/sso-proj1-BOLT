# BOLT `--branch-hint`：按 profile 插入 x86 分支跳转提示

系统优化课程项目一。在主线 LLVM BOLT 中新增一个优化：利用 profile 找出最终布局里仍然大概率跳转的条件分支，在指令前加分支跳转提示前缀 `0x3E`。预测器里没有这条分支的记录时，Intel Redwood Cove 及之后的处理器按提示预测为跳转。

- 设计文档：[`docs/design.md`](docs/design.md)（PDF：`docs/design.pdf`）
- 代码补丁：[`patch/0001-BOLT-Add-profile-guided-x86-branch-taken-hints.patch`](patch/0001-BOLT-Add-profile-guided-x86-branch-taken-hints.patch)
- 实验数据：[`docs/RESULTS.md`](docs/RESULTS.md)，原始数据在 `docs/data/`（`docs/data/image_rerun/` 和 `image_rerun2/` 是在镜像内两次重新运行 `reproduce.sh full` 得到的数据）

基线：LLVM 主线提交 `26cafef4afad66edea9d65e665b8b896f85f40ec`（2026-12-15）。

## 提交内容

| 要求 | 位置 |
| --- | --- |
| 代码 patch | `patch/0001-*.patch`，用 `git am` 或 `git apply` 应用到基线提交 |
| Docker 镜像 | [`bolt-branch-hint.tar.gz`](https://github.com/hazelgoinuts/sso-proj1-BOLT/releases/download/v1.0/bolt-branch-hint.tar.gz)（GitHub Release `v1.0` 的附件，约 401 MB，sha256 `49fe89d33b6bb7c59b1d85d6155b244ff0fb6fbb0a5e02adecacc1ff016a3b29`），内含带补丁的 `llvm-bolt`、基线 `llvm-bolt`、测试负载和一键脚本 |
| 设计文档 | `docs/design.md` 和 `docs/design.pdf` |

## 用 Docker 镜像复现

```bash
# 1. 下载并导入镜像
curl -LO https://github.com/hazelgoinuts/sso-proj1-BOLT/releases/download/v1.0/bolt-branch-hint.tar.gz
docker load -i bolt-branch-hint.tar.gz

# 2. 一键测试和复现（快速模式，约 5 分钟）
docker run --rm --privileged bolt-branch-hint:1.0

# 3. 设计文档中的全部实验（约 40 分钟），并把结果留在宿主机的 ./out 目录
docker run --rm --privileged -v "$PWD/out:/opt/bolt-hint/results" \
  bolt-branch-hint:1.0 ./reproduce.sh full
```

`--privileged` 是为了让容器里的 `perf` 能读硬件计数器。脚本会按环境自动降级：

| 环境 | 脚本的行为 |
| --- | --- |
| x86-64 Linux，CPU 是 Granite Rapids 或 Meteor Lake，`perf` 和 LBR 可用 | 重新采集 profile，报告周期数、分支预测失败数等全部指标。设计文档的数据来自这种环境。 |
| `perf` 可用但没有 LBR | 使用镜像里预存的 profile，仍报告硬件计数。 |
| `perf` 不可用（没有 `--privileged`、虚拟机没有虚拟 PMU、非 Linux 宿主） | 使用预存的 profile，只报告运行时间。 |

提示前缀只在 Redwood Cove 及之后的 Intel 处理器上起作用。在其他处理器上，功能检查（回归测试、输出一致、不加选项时输出与主线相同）照常通过，但看不到性能差别。这一点在一台 Emerald Rapids 机器（Xeon Platinum 8575C）上用提交的镜像验证过，结果见设计文档 4.13 节，数据在 `docs/data/emr/`。

### `reproduce.sh` 做了什么

1. 运行回归测试 `patch/branch-hint.s`（与补丁里的 `bolt/test/X86/branch-hint.s` 是同一个文件）。
2. 合成负载：生成 N 个处理函数的程序，采集 profile，分别用基线 BOLT 和带 `--branch-hint` 的 BOLT 优化，测量两者。
3. clang 负载：对用基线提交构建的 clang 做同样的事，测量它编译文件的开销。
4. 仅完整模式：阈值对比（50、80、95），以及 profile 与实际行为不符的反例。

每一步都检查两件事：带补丁的 `llvm-bolt` 不加 `--branch-hint` 时，输出文件与基线 `llvm-bolt` 逐字节相同；优化后的程序输出与原程序一致。任何一项不满足，脚本报错退出。

结果写到 `results/*.csv`，汇总表写到 `results/SUMMARY.md`。设计文档以用户态周期数为准。运行时间还包含内核态时间（进程启动、缺页），在 clang 的 `short` 负载上不如周期数稳定。

### 单独运行某个实验

```bash
docker run --rm -it --privileged bolt-branch-hint:1.0 bash
scripts/synth.sh loop 7 4000 16000        # 合成负载：形状 loop，7 轮，N=4000 和 16000
scripts/clang.sh 7                        # clang 负载，7 轮
scripts/threshold.sh 7 50 80 95           # 阈值对比（先运行 clang.sh）
MEASURE_LEN=1 TAG=mismatch scripts/synth.sh loop 7 16000   # profile 与实际行为不符的反例
scripts/repeat.sh tail 6 7 500 4000       # 整个流程重复 6 次，看每次构建的变化是否稳定

# 对照实验（设计文档 4.10 到 4.12 节）。CONTROL=1 增加变体 ctl：与 hint 地址相同，
# 但提示前缀换成了没有意义的前缀
CONTROL=1 scripts/repeat.sh loop 3 7 1000 4000 16000   # 分开提示的作用和多一个字节的作用
scripts/prefix_bytes.sh 7 16000                         # 对照是否依赖所选的替换字节
CONTROL=1 scripts/clang.sh 9                            # clang 上的对照
scripts/lbr_hinted.sh                                   # 被提示的分支占 clang 多少预测失败（先运行上一条）
MEASURE_LEN="1 2 3 4 5 6 8 12 16" CONTROL=1 TAG=ratio scripts/synth.sh loop 7 16000   # 运行时跳转比例扫描
scripts/summarize.py results/*.csv        # 汇总成表
```

直接使用带补丁的 BOLT：

```bash
/opt/bolt/new/bin/llvm-bolt app -o app.bolt -data=app.fdata \
  -reorder-blocks=ext-tsp -reorder-functions=cdsort -split-functions \
  --branch-hint [--branch-hint-threshold=80] [--branch-hint-min-count=1]
```

## 从源码构建

```bash
scripts/build_bolt.sh /path/to/dir     # 拉取基线提交，构建基线和带补丁的 llvm-bolt
```

需要 git、CMake 3.31 以上、ninja、clang 和 lld。8 核机器上约 15 分钟。在 LLVM 构建目录里运行回归测试：

```bash
build-new/bin/llvm-lit -v build-new/tools/bolt/test/X86/branch-hint.s
```

（需要在 cmake 配置时加 `-DBOLT_CLANG_EXE=... -DBOLT_LLD_EXE=...` 并构建 `bolt-test-depends`。）

## 目录

| 路径 | 内容 |
| --- | --- |
| `patch/` | 代码补丁；回归测试文件及其依赖的 `link_fdata.py` 的副本 |
| `docs/` | 设计文档、图、实验数据 |
| `reproduce.sh` | 一键测试和复现 |
| `scripts/` | 采集 profile、生成 BOLT 变体和对照二进制、测量、LBR 归因、汇总、画图、构建 |
| `workloads/synth/` | 合成负载的生成器 |
| `workloads/clang/` | clang 负载的运行脚本和输入生成脚本（二进制和输入只在镜像里） |
| `docker/` | Dockerfile 和镜像构建脚本 |
