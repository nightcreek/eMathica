# D03 Crash-Safe Publication First Slice

日期：2026-10-10。仅验证保存发布的正确性与受控性能，不冻结 `.emathica` wire schema，不修改 D03 状态。D03 的权威状态见[架构决策状态表](Architecture-Decision-Status.md)。本报告中的 non-Apple gate 状态是本报告形成时的记录；后续 Linux 证据见[D03 Non-Apple Core Validation](D03-Non-Apple-Core-Validation.md)。

## 结论

已达到 `CRASH_SAFE_PUBLICATION_FIRST_SLICE_READY` 的**macOS validation slice**：正式 `DocumentRuntime` capture/acknowledgement 与隔离的 macOS filesystem adapter 打通；只有文件和父目录同步成功后才产生可用于 acknowledge 的 receipt。故障注入、独立 writer/verifier 子进程、完整三类 payload reopen 和 Release 数据均通过。

这不是跨平台断电安全证明，也不是正式 `Persistence` target 的生产文件写入 API。本报告形成时不推进 D03 状态；后续状态变化以架构决策状态表为准。

## 边界与实现

| 层 | 实际职责 | 证据范围 |
|---|---|---|
| Document | `captureCommittedForSave(to:)` 固定不可变 snapshot、runtime、destination 和 operation ID；`acknowledgeSave` 校验 capture/runtime/document/revision/destination/operation 和 durability，并按目标记录已保存 revision | 正式 `DocumentRuntime` 实现与测试；不做编码或文件 I/O |
| Persistence | `SnapshotArchive` 负责有界 archive encode/decode；最大 archive 64 MiB、payload 32 MiB、partition 1,024 项 | 正式 target 仍只依赖 `DocumentModel`；不包含 publication adapter |
| Filesystem publication | `DurableFilePublisher` 位于 `03-Validation/Document-Runtime-Reopen-Slice`，仅 macOS/Darwin；按 DRAFT 捕获做编码、写临时文件、同步、替换、目录同步和回执 | 真实本机文件系统故障注入与子进程探针 |

## 正式成功时刻

```text
committed capture
  → bounded SnapshotArchive encode
  → same-directory unique temp (O_EXCL, mode 0600)
  → write all bytes
  → fsync(temp) + F_FULLFSYNC(temp)
  → rename(temp, destination)
  → fsync(containing directory)
  → `.published(.fileAndDirectorySynced)` receipt
  → matching Document acknowledgeSave
```

只有最后一次目录 `fsync` 成功后 publisher 才返回成功 receipt；Document 再核对 receipt 与 capture 后记为已保存。encode 成功、temp 写入或 flush 成功均不算正式保存成功。替换后若目录同步或回执确认失败，结果为 `publicationUnknown`，不发成功 receipt；destination 可能已是完整 D1。

receipt 精确关联规范化 destination path token、DocumentID、captured revision、operation UUID 和发布状态。`acknowledgeSave` 拒绝不匹配或仅 atomic visibility 的 receipt。receipt 构造器仅通过 Document adapter SPI 暴露；SPI 是模块依赖约束，不是抵御同进程恶意代码的安全凭证。正式 Persistence adapter 仍未提供；签名/密封式 receipt 不属于本 slice。

## Fault injection 与 old-or-new 结果

每个 pre-replace fault 都从完整 D0 开始尝试发布 D1，断言 destination 字节仍与 D0 相同且可由 `SnapshotArchive.decode` 完整解码；失败临时文件被清除。

| 注入位置/失败分类 | 结果 |
|---|---|
| archive encode 前 / encode 尺寸越限 | D0 不变；没有正式 temp 或目标变更 |
| temp create 后 | D0 不变；temp 清理 |
| temp write 中 | D0 不变；partial temp 清理 |
| write 完成、flush 前 | D0 不变；temp 清理 |
| flush 后、replace 前 | D0 不变；temp 清理 |
| atomic replace 调用前/失败分类 | D0 不变；temp 清理 |
| replace 后、目录 sync/receipt 前 | 返回 `publicationUnknown`；destination 是完整且可 decode 的 D1 |
| reopen decode 错误 | `reopenDecode`，不报告保存成功 |
| receipt destination/capture mismatch | Document 拒绝 acknowledge |

不同故障保持结构化 stage：`archiveEncode`、`tempCreate`、`write`、`flush`、`atomicReplace`、`directorySync`、`receipt`、`receiptMismatch`、`reopenDecode`。post-replace uncertainty 不被压成普通失败，也不伪称回滚。

故障 hook 注入在阶段边界；它没有替换 `rename`/`fsync` 系统调用本身。因此实际 `open`/`write`/`fsync`/`F_FULLFSYNC`/`rename`/directory-`fsync` 返回 errno 的每一种内核故障都未逐一强制触发。`beforeAtomicReplace` 验证了 replace-stage 原子失败路径的清理/错误分类；`afterAtomicReplace` 验证提交点之后必须报 unknown。系统调用的成功路径由真实文件系统执行。

### 独立进程 kill probe

Release `PublicationProcessProbe` 通过 writer 子进程在可控 checkpoint 停住，父进程发送 `SIGKILL`，之后启动新的 verifier 进程重新 decode destination。D0/D1 均包含 Notebook Formula、Plane Expr、Geometry；verifier 检查 archive checksum、结构 decode、Expr validation 和 Geometry 引用解析。

| 被 kill checkpoint | Verifier revision | 结果 |
|---|---:|---|
| temp 中途写入 | 0 | 完整 D0 |
| temp 已 full-sync、rename 前 | 0 | 完整 D0 |
| rename 后、目录 sync 前 | 1 | 完整 D1 |

此探针杀死进程，不断电；它验证进程崩溃后的可观察 old-or-new 内容。它没有真实捕获硬件缓存刷新点，也没有模拟内核崩溃/电源丢失。该边界为 `PLATFORM_DURABILITY_UNVERIFIED`。

复跑方式：在 `03-Validation/Document-Runtime-Reopen-Slice` 执行 `swift test --scratch-path <scratch>`；Release characterization 用 `swift test -c release --scratch-path <scratch> --filter publicationTimingCharacterization`；同一次 package build 生成 `PublicationProcessProbe` 后，直接运行 `<scratch>/out/Products/Release/PublicationProcessProbe`。probe 默认使用临时目录并在完成后清理。

## Temp 与目标策略

- 临时文件是 destination 同目录唯一名 `.basename.tmp.UUID`，确保 rename 在同一文件系统范围内；临时名不是 Document identity。
- reopen 只读 destination，不扫描 temp。
- 已知属于同一 destination 前缀且修改时间早于 24 小时的 stale temp 在下一次 publication 前清理；较新的 temp 保留，可能属于仍活动的写入。
- destination 不存在时创建；存在时必须 decode 且 DocumentID 相符。已存在更高 revision 时拒绝旧 capture；相同 revision 可重复写入，测试确认 archive 内容相同。
- archive 超过现有 64 MiB 上限，在 temp publication 前拒绝；不会留下可被 reopen 当作正式 archive 的超限文件。

## 同目标并发与 saved-state

验证 adapter 在进程内对 publisher 调用串行，并在发布前 decode destination 做 DocumentID/revision fence。并发 D1/D2 时，无论哪个先取得锁，最终目标必须是 D2；D2 先完成时 D1 被 `supersededCapture` 拒绝，而不是覆盖 D2。该首片保证调用串行和 revision 不回退；如果 D2 先拿锁，D1 会拒绝而非等待后依次成功，所以这不是完整 capture-ticket 队列。没有建跨进程 writer lock，也没有验证两个独立进程同时写同一目标；它不是 distributed lock。

Document tests 覆盖：保存 D0 后提交 D1，D0 的迟到 receipt 只更新 D0 的 saved revision，当前 D1 仍 dirty；D1 publication/ack 成功后才清除该目标 dirty 标记；更旧 receipt 无法回退 saved revision。恢复后的 runtime instance token 与保存的 DocumentID/revision 分开，旧 runtime capture 不能用于新实例。

## Release 性能与内存

macOS arm64e Release，三个 publication 样本，表中为按 total publication 时间排序后的中位样本；reopen 为三次中位。使用真实已有 Notebook + Plane Expr payload，blocks 与 Expr terms 同规模。这里 archive encode 是 `SnapshotArchive` envelope 编码；领域 payload 构造/codec 时间不包含在 publication 阶段数据中。fsync 延迟受本机存储和系统负载影响，不外推为设备保证。

| Blocks / terms | Archive bytes | Envelope encode | Temp write | File flush (`fsync` + `F_FULLFSYNC`) | Rename | Directory sync | Durable total | Reopen | Process peak RSS* |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 100 | 83,400 | 0.004 ms | 0.036 ms | 4.170 ms | 0.069 ms | 0.002 ms | 4.542 ms | 0.045 ms | 43.8 MiB |
| 1,000 | 834,817 | 0.014 ms | 0.064 ms | 4.587 ms | 0.091 ms | 0.002 ms | 5.770 ms | 0.093 ms | 73.2 MiB |
| 5,000 | 4,182,245 | 0.640 ms | 0.428 ms | 4.687 ms | 0.103 ms | 0.002 ms | 11.091 ms | 0.405 ms | 203.5 MiB |

\* `ru_maxrss` 是 benchmark process 从启动起累计峰值；按 1 MiB = 1,048,576 bytes 换算。此前 5k A/B/C serialization run 峰值约 172–175 MiB；publication run 测得约 203.5 MiB。当前流程有界但会持有 encoded archive、temp 写入缓冲及 typed payload，5k 峰值更高；本轮不优化序列化或复制成本。

数据只用于表征本机单次纵切。durable total 包含 archive encode、temp create/write、file flush、rename 和 directory sync；阶段值不应相加以替代 total（计时边界和调度噪声可能产生差异）。

## 验证状态与剩余 Gate

已验证：

- `CRASH_SAFE_PUBLICATION_FIRST_SLICE_READY`（macOS validation adapter 范围）
- typed active representation B，以及 Notebook / Plane Expr / Geometry / Symbol identity 的既有 reopen
- complete D0/D1 old-or-new 进程中断结果
- Document capture、receipt matching、迟到 receipt 和 saved-state acknowledgement
- archive size limit、temp 生命周期、进程内同目标 revision 防回退
- Release 100/1,000/5,000 latency 与 peak RSS characterization

仍未验证：

- 本报告形成时，`D03_NON_APPLE_BUILD_GATE_REMAINING` 尚未完成；后续 Linux core build、tests 与 Glibc publication adapter 证据见[D03 Non-Apple Core Validation](D03-Non-Apple-Core-Validation.md)。
- `PLATFORM_DURABILITY_UNVERIFIED`：设备断电、内核崩溃、各存储硬件及其他文件系统的真实持久性
- 跨进程/多实例同目标协调；当前适配器只验证进程内串行与 revision fence
- 完整正式 Persistence prepare/publish/restore 入口及 production receipt provenance
- D04 版本/unknown-content migration、crash-safe multi-file/resource publication、最终 `.emathica` schema

本报告形成时 D03 状态保持架构决策状态表所记，本报告不修改状态事实源；后续状态以当前架构决策状态表为准。
