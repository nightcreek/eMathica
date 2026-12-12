# D03 Non-Apple Core Validation

日期：2026-10-10。验证 D03 当前 non-Apple gate；不修改 D03 状态，不冻结 `.emathica` schema。本报告记录 Linux core build/test 与 publication adapter 证据；当前决策状态以[架构决策状态表](Architecture-Decision-Status.md)为准，并与[macOS crash-safe publication 首片](Crash-Safe-Publication-First-Slice.md)配套阅读。

## 结论

Linux Swift 6.2.4 下，MathSemantics、Formula、Document、Persistence、Geometry，以及可选的 PlaneFeature、Notebook、NotebookUI core 全部构建并通过测试。真实 reopen integration package 也在 Linux Release 下通过 28 项测试。Linux 文件发布使用同目录临时文件、完整写入、`fsync(file)`、`rename`、`fsync(parent directory)`，并仅在目录同步成功后生成 Document receipt。独立 writer 被 SIGKILL 后，新的 verifier 在三个检查点分别读到完整 D0、D0、D1；payload 包含 Notebook Formula、Plane Expr、持久化 Symbol identity 和 Geometry。

本报告形成时，non-Apple Linux/Docker Desktop gate 的构建、测试与发布探针均通过；建议将 D03 送交纵切验证状态的独立评审，且当时没有修改 canonical status。Linux 容器 `/tmp` 使用 Docker overlayfs，结果不能外推为 ext4/XFS 等配置的断电持久性保证。当前 D03 状态以架构决策状态表为准。

## 验证环境

| 项目 | 实测值 |
|---|---|
| OS | Ubuntu 24.04.5 LTS (Noble) 容器 |
| Kernel | LinuxKit `6.12.72-linuxkit`, `aarch64` |
| Architecture | `aarch64-unknown-linux-gnu` |
| Swift | Swift 6.2.4 (`swift-6.2.4-RELEASE`) |
| Toolchain source | Docker Hub official `docker.io/library/swift:6.2`, image digest `sha256:eccc7a97f9b9881d9659e2e788081fd7675f86d39793b51200bfb178398b3784`, platform `linux/arm64` |
| Publication filesystem | 测试目标位于容器 `/tmp`，`overlayfs` (`overlay`, Docker Desktop Linux VM) |
| Workspace mount | `/workspace` 为 Docker Desktop host bind mount，容器报告 `fakeowner`；publication temp 与目标未放在此 mount 上 |

该环境提供真实 Linux kernel、Glibc、Swift Linux runtime 与 POSIX calls，但不是独立 Linux 主机/裸机文件系统。容器删除后其 overlay 数据不作为持久存储。

## Package build / test

下列八个 package 使用 Linux SwiftPM 分别运行 `swift test`（debug）：

| Package | 测试数 | 结果 |
|---|---:|---|
| MathSemantics | 18 | PASS |
| Formula | 59 | PASS |
| Document | 8 | PASS |
| Persistence | 3 | PASS |
| Geometry | 9 | PASS |
| PlaneFeature | 10 | PASS |
| Notebook | 3 | PASS |
| NotebookUI core | 14 | PASS |
| FormulaUI shared core | 37 | PASS |
| **合计** | **161** | **PASS** |

另在 Linux Release 下运行 `swift test --package-path 03-Validation/Document-Runtime-Reopen-Slice`：28 项测试通过，覆盖 Notebook Formula reopen、Plane Expr reopen、Symbol identity restore、Geometry reference/persistence、archive limits、fault injection、receipt、revision fence 和 publication timing。FormulaUIApple 不是该 integration package 的依赖。FormulaUI 自身的 SwiftPM manifest 同时声明 core 与 Apple product；独立 Linux `swift test` 运行 37 项 FormulaUI core tests。SwiftPM 虽扫描/编译 Apple target 源文件，但 CoreText/CoreGraphics 实现由 `canImport` 条件排除，Linux build 没有导入或链接 Apple framework。

这条依赖闭包中的正式 core Swift targets 在 Linux 上实际编译/运行成功；没有发现需要从 MathSemantics、Formula、Document、Persistence、Geometry 或这些消费者中移除的 Apple-only import。`Foundation` 用于值/数据和文件 URL 支持，在这些 Linux builds 中正常编译。

## Portability audit 与最小修正

核心 package 依赖方向保持不变，未改 Package manifest，也未引入跨包平台分支。non-Apple 相关实现仅位于隔离验证层：

- `DurablePublication.swift` 现将 POSIX `open/write/fsync/close/unlink/rename` 通过窄 wrapper 调到 Darwin 或 Glibc。
- macOS 仍额外调用 `F_FULLFSYNC`；Linux 不编译该 Darwin-only flag。
- Linux `PublicationProcessProbe` 使用 Glibc `kill`；Linux 进程协调由 shell driver 完成，避免 Linux Foundation `Process.waitUntilExit()` 在本容器中的挂起行为。
- `MemorySampler.c` 已按 Apple/Linux 分别采样：Apple 使用 Mach 与 malloc zone；Linux 使用 `getrusage`、`/proc/self/statm`、`mallinfo2`。Linux 可用的 peak RSS 是进程高水位，不是逐 fixture 精确分配计数。

首轮 Linux compile 暴露并修正了一个未包在条件编译中的 `Darwin.fsync(directoryFD)`，以及 Linux Swift 6 strict-concurrency 对 C `stderr` 全局变量的拒绝。专门路径用例还暴露了 Foundation 在 Linux 上对“父目录为 symlink、目标 leaf 尚不存在”的 `resolvingSymlinksInPath()` 差异。destination normalization 已改为：目标已存在时解析完整路径；目标不存在时先解析已存在的 parent，再附加 basename。父目录 alias 测试在 Linux 和 macOS 均通过，令 capture、revision fence 和 publication 使用同一 destination identity。

## Linux publication contract

```text
captured committed snapshot
  → bounded SnapshotArchive encode
  → unique same-directory temp (O_EXCL, mode 0600)
  → write all bytes (retry EINTR / handle short writes)
  → fsync(temp file)
  → atomic rename(temp, destination)
  → fsync(containing directory)
  → `.published(.fileAndDirectorySynced)` receipt
  → matching Document acknowledgeSave
```

Linux 没有在本实现中尝试模拟 `F_FULLFSYNC`。两端共享的是 publication 阶段和 host acknowledgement contract；两端 receipt 表示 file 与 parent-directory sync 调用成功，不表示相同硬件持久化等级。Linux `fsync` 的断电效果依赖文件系统、mount 选项、块设备/虚拟化缓存及存储硬件，当前 overlayfs 环境无法验证这些配置。

### 故障注入与路径策略

| 检查项 | Linux 实测结果 |
|---|---|
| encode / temp create / partial write / write-complete-before-flush / post-flush-pre-rename | 注入失败后原 D0 字节和 decode 结果不变；未完成 temp 会在 defer 清理 |
| pre-rename atomic-replace stage failure | 归类为 `atomicReplace`；D0 保持完整 |
| post-rename / pre-directory-sync，或 directory-sync 后 receipt 前 | 返回 `publicationUnknown`，不产生成功 receipt；目标为完整 D1 |
| receipt/capture mismatch、oversize archive、reopen decode | 保持既有结构化失败；不 acknowledge 保存成功 |
| 同目录约束 | temp 由目标父目录构造；rename 发生在同一 directory/filesystem |
| destination 不存在 / 已存在 / 相同 revision 重发 | 创建、校验并替换、重复 revision 均通过 |
| stale temp | 仅清理精确 destination 前缀且超过 24 小时的 temp；新 temp 保留；正常 reopen 只读 destination |
| alias/normalized path | Linux 和 macOS 的父目录 symlink alias 解析到同一 destination identity |
| revision fence | 已有更高 revision 拒绝旧 capture；迟到旧 receipt 不清除新 revision dirty 状态 |
| 同进程并发 | 静态 lock 串行访问，destination revision 不回退；没有实现跨进程 writer lock |

故障 hook 在操作阶段边界注入。它验证阶段分类、旧文件保全/新文件未知状态，不会强制内核的 `rename` 或 `fsync` 系统调用返回错误。真实 syscall 错误码分支仍未逐个模拟。多个独立进程写同一目标不在本 gate 内。

### Independent process kill

Release executable 加 shell driver，命令：

```sh
swift run -c release --package-path 03-Validation/Document-Runtime-Reopen-Slice PublicationProcessProbe
bash 03-Validation/Document-Runtime-Reopen-Slice/Scripts/run_linux_process_kill_probe.sh
```

driver 使用 seed 模式建立 D0 和 D1 payload，启动 writer 子进程，在 marker 出现时发 `SIGKILL`，再启动独立 verifier 进程。Verifier decode 完整 archive，恢复 Formula/Notebook、Plane Expr、Symbol scope/declaration correspondence、Geometry，并验证 Geometry reference 解析及 Formula/Expr 内容。Linux 实测：

| Writer kill checkpoint | verifier revision | 结果 |
|---|---:|---|
| `duringTempWrite` | 0 | 完整 D0 |
| `afterFlushBeforeReplace` | 0 | 完整 D0 |
| `afterAtomicReplace` | 1 | 完整 D1 |

`post-rename` checkpoint 处的 D1 仍完整，即使进程未执行后续 directory sync。这个进程终止试验验证文件内容可观察为 old-or-new；它不模拟 kernel crash 或断电。 macOS Release 集成 suite 和现有 Darwin process probe 也通过 28 项及三个相同阶段，原始 macOS publication 记录见[首片报告](Crash-Safe-Publication-First-Slice.md)。

## Linux Release characterization

Release integration test 用相同 100 / 1,000 / 5,000 blocks 与 terms fixture；publication 数值是三次样本中按 total 排序的中位样本，reopen 是三次中位。性能只记录 Linux 环境，不与 macOS 比快慢。

| Blocks / terms | Archive bytes | Encode | Temp write | File `fsync` | Rename | Directory `fsync` | Total publication | Reopen median | Process peak RSS |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 100 | 83,400 | 0.007 ms | 0.036 ms | 0.392 ms | 0.008 ms | 0.197 ms | 2.696 ms | 0.018 ms | 123,392,000 B (117.7 MiB) |
| 1,000 | 834,817 | 0.025 ms | 0.160 ms | 0.772 ms | 0.014 ms | 0.219 ms | 2.059 ms | 0.089 ms | 123,392,000 B (117.7 MiB) |
| 5,000 | 4,182,245 | 0.143 ms | 1.188 ms | 1.841 ms | 0.014 ms | 0.178 ms | 7.562 ms | 0.449 ms | 173,768,704 B (165.7 MiB) |

fsync 波动使 100 与 1,000 的 total 非单调；这是该临时 overlayfs 环境的噪声，不视为规模增长证据。5,000 fixture 没有观察到异常增长或无法完成。RSS 为同一测试进程的 `ru_maxrss` 累计高水位；100 与 1,000 行相同说明该指标不是各 fixture 的独立峰值。没有做优化或跨平台性能结论。

## macOS / Linux contract 对照

| Concern | macOS adapter | Linux adapter |
|---|---|---|
| File sync | `fsync(file)` + `F_FULLFSYNC(file)` | `fsync(file)` |
| Atomic replace | 同目录 POSIX `rename` | 同目录 POSIX `rename` |
| Directory sync | `fsync(parent directory)` | `fsync(parent directory)` |
| Process-kill old/new | 三个 checkpoint 均完整 D0/D1 | 三个 checkpoint 均完整 D0/D1 |
| Temp cleanup | 24h + destination prefix | 同一规则，测试通过 |
| Revision fence | normalized path + document/revision check | 同一逻辑；父 symlink normalization 有 Linux 专项修正和测试 |
| Durable receipt level | file/dir sync 均成功后 receipt | file/dir sync 均成功后 receipt |

高层成功/acknowledgement contract 等价，syscall 不必相同；Linux receipt 的存储硬件耐久等级不能据此等同 macOS 的额外 `F_FULLFSYNC`。两者都没有本机断电/内核崩溃证明。

## D03 review evidence

本轮及已有证据已覆盖：

- typed active runtime B；旧 snapshot coexistence。
- Notebook Formula、Plane Expr、Geometry 与 Symbol identity reopen。
- live runtime instance freshness 与 Document save capture/receipt acknowledgement。
- macOS durable publication + old/new process-kill probe。
- Linux core packages/消费者 build and tests + Glibc publication adapter。
- Linux old/new process-kill probe、revision/receipt fault paths、Release latency/RSS characterization。

本报告当时建议对 D03 是否推进到已验证纵切状态进行**独立评审**，且未更新状态。其余限制仍属于后续决策/实现边界：Linux 以外的非 Apple 平台（Windows）、实际 ext4/XFS 与断电/内核崩溃耐久性、跨进程 writer coordination、正式 Persistence save/publish API provenance、D04 migration/最终 wire schema，以及 resource-sidecar 多文件原子事务。当前状态以架构决策状态表为准。

验证器结果：architecture status consistency check 通过（6 个 decision、Markdown 同步）；design-set/local-link validation 通过（25 个 package/design、869 个本地链接）。
