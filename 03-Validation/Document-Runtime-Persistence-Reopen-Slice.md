# Document Runtime / Persistence Reopen 首片

日期：2026-10-10。范围：真实载荷 reopen、运行时表示比较与最小 Persistence 边界。决策事实源仍为[架构决策状态表](Architecture-Decision-Status.md)；本轮不修改决策状态或 D02 authority contract，不冻结 wire schema。

## 1. 结论与证据边界

**推荐已知活跃分区使用 B：不可变 typed value；在 Persistence 边界编解码。** A 的 encoded partition 适合 archive/transport，但每次活跃读取都解码，会重复支付序列化成本并重新创建 FormulaBasis。C 仅在需要携带 unknown 分区时，为 B 增加 opaque payload；本轮没有理由建立 inactive cache 或通用 lazy runtime。

真实 NotebookContent / FormulaBlock / Formula 已完成磁盘 reopen、重新 layout、编辑与快照并存。真实 PlaneExpressionHost 的 committed Expr 已作为载荷恢复；本报告最初只覆盖无 Symbol 子集。此后新增的[语义 Symbol identity persistence integration 首片](Semantic-Symbol-Identity-Persistence-Integration.md)已用明确的 persisted reference 和 restore context 完成带 Symbol Expr/Condition 的独立进程恢复验证；该实验 codec 仍不是生产 wire schema。

| 级别 | 本轮事实 |
|---|---|
| VERIFIED | 正式 Document/Persistence 最小入口；真实 Notebook 和 symbol-free Expr encode → 临时文件 → 原 runtime 离开作用域 → decode；独立 producer/verifier 进程；结构及原始身份字段比较；重新编码完整 archive 字节相等；re-layout；S0/S1/S2；A/B/C Release 延迟与内存 |
| VERIFIED FAILURE / LIMIT | 初始 D03 slice 的 Symbol codec 路径曾拒绝持久化；后续有界恢复见[identity integration 报告](Semantic-Symbol-Identity-Persistence-Integration.md)。strict B 拒绝 unknown partition；C 保留 unknown bytes 但拒绝编辑；未知必需 payload type/version 拒绝安装；未知 envelope version 拒绝 |
| UNVERIFIED at initial slice | Linux/其他非 Apple 实际编译；当时尚无 Geometry 正式消费者；任意领域载荷的深度不可变性；当时未验证的 live-instance freshness（后续 Geometry slice 已验证最小 runtime token）；崩溃安全发布；恶意领域 JSON 的递归安全；known payload 的未知字段保真；跨版本迁移 |

**本报告初始形成时的建议：remain `PROTOTYPED`。** 这是当时基于 Geometry、非 Apple 与 publication 证据尚缺所作的历史评审建议，不是当前状态。本报告后续补记及独立 Linux publication 验证已关闭该纵切 Gate；当前状态以[架构决策状态表](Architecture-Decision-Status.md)为准。

## 2. 先审计：正式实现、原型与伪接口

| 来源 | 真实情况与使用方式 |
|---|---|
| [DocumentModel](../02-Packages/Document/Sources/DocumentModel/DocumentSnapshot.swift) / [DocumentRuntime](../02-Packages/Document/Sources/DocumentRuntime/DocumentHistory.swift) | 正式泛型 immutable snapshot 与同步 committed history；不是 DRAFT 中完整 DocumentSession、partition catalog 或 actor 事务系统 |
| [Notebook](../02-Packages/Notebook/Sources/Notebook/NotebookContent.swift) / [NotebookUI](../02-Packages/NotebookUI/Sources/NotebookUI/NotebookFormulaSession.swift) | 正式 FormulaBlock 作者内容与受控宿主；本轮直接复用内容及 replacement，不另造 Notebook DTO |
| [Plane Expr 宿主](../02-Packages/PlaneFeature/Sources/PlaneFeature/PlaneExpressionHost.swift) | 正式 `DocumentHistory<Expr>` committed authority；编辑 projection 必须显式提供；本轮取实际 committedExpression 验证，不要求持久化 editor |
| [Formula](../02-Packages/Formula/Sources/Formula/Formula.swift) / [Expr](../02-Packages/MathSemantics/Sources/MathSemantics/Expr.swift) / [Scope](../02-Packages/MathSemantics/Sources/MathSemantics/Scope.swift) | 正式 canonical notation、精确数值与有限 typed semantics；FormulaBasis 和语义 declaration/scope token 不能当作已有 wire identity |
| [A 原型](../05-Prototypes/document-partition-prototype/README.md)、[B 基础契约原型报告](Document-Foundation-Prototype-Report.md) | 原型 target、typed keys/type erasure/capability catalog、fixture Geometry/Notebook 和 JSON 均非正式 Package 契约；本轮不导入或迁移这些 struct |
| [Document DRAFT](../02-Packages/Document/Design.md)、[Persistence DRAFT](../02-Packages/Persistence/Design.md) | 完整 capture/restore candidate/install、save publication/receipt、资源闭包等仍是设计；不能把本次低层 archive 称为全部实现 |
| [依赖文档](../01-Architecture/Package-and-Target-Dependencies.md) | 正式 Persistence 只依赖 DocumentModel；领域 codec 与 host composition 在隔离验证 target，Formula/MathSemantics/FormulaUI 无反向依赖变化 |

在本报告最初编写时，Geometry、FunctionDefinitions、NumericalComputation 尚无可用正式 Swift target；Plane Expr 不能替代 Geometry Gate 证据。2026-10-10 的 Geometry 正式 consumer 与 reopen 补充见本报告末尾及[独立报告](Geometry-Identity-Persistence-Consumer-First-Slice.md)。

## 3. 最小正式改动与隔离实验

### 3.1 Document

只增加 `DocumentHistory.init(restoring:)`：接收已恢复的真实 DocumentSnapshot，保留 document ID 与保存 revision，建立空 Undo/Redo 历史。下一次非 no-op commit 使 revision 加一。调用方承担 decoded domain content 的准入校验。

这不是 DRAFT 的完整 restore/install 能力。**初始 reopen slice 当时**没有独立 live-document-instance token，因此 `DocumentID + revision` 跨重开重复时的旧异步 callback 隔离尚未证明；后续 Geometry consumer slice 增加并验证了新的 runtime token，详见本报告第 43 节。saved revision 本身不构成新会话资格。

### 3.2 Persistence

新建最小单 target [Persistence Package](../02-Packages/Persistence/Package.swift)，公开 DRAFT 能力：

- `PartitionPayload`：identifier/contentType/version/bytes，不承载数学意义。
- `PersistenceCodec<Value>`：integration owner 注入的 typed encode/decode；descriptor 不匹配先拒绝。
- `SnapshotArchive.encode/decode`：length-framed experimental envelope，保存 document ID、revision 和分区 payload。
- 窄 archive failure；64 MiB archive、32 MiB payload、1,024 partitions、512 UTF-8 bytes identifier/type 的上限。

[源码](../02-Packages/Persistence/Sources/Persistence/SnapshotArchive.swift)只依赖 DocumentModel 和可跨平台的 Foundation。此层不能证明传入 snapshot 的 committed provenance，不提供发布回执、fsync、checksum、资源 manifest、原子覆盖或最终 `.emathica` 格式。临时文件 I/O 位于验证宿主。

### 3.3 隔离比较

[运行说明](Document-Runtime-Reopen-Slice/README.md)及[最小 host composition](Document-Runtime-Reopen-Slice/Sources/ReopenSupport/RuntimeComparison.swift)使用同一正式 DocumentSnapshot/DocumentHistory：

- A：`[PartitionPayload]` 为 runtime content；读时 decode；编辑时只解码/重编码被修改分区。
- B：两个真实不可变值 `NotebookContent` 与 `Expr`；runtime edit 不序列化；save/reopen 才编解码。
- C：B + extra unknown opaque payload。A 的重复 decode 和 strict B 的 unknown 安装失败复现后才加入。含 unknown 时 `impactUnknown` 拒绝全部编辑；没有依赖/资源推断。

`TypedPartitions`/`HybridPartitions` 只在验证 Package 中，是两种已知真实载荷的宿主组合，不是通用数学 DTO、生产 type-erasure registry 或最终 Document 分区 API。

[FixtureCodecs](Document-Runtime-Reopen-Slice/Sources/ReopenSupport/FixtureCodecs.swift)的 tagged JSON 是 A/B/C 共用的实验 codec，不用于选择最终 Formula 格式；显式 eMathica LaTeX-like 研究方向不变。Formula/Expr 内部树不增加 Codable 或 persistence 类型。codec 使用正式构造和 MathSemantics validation；不保证恶意 JSON 在递归解码前已被领域 depth budget 保护。

## 4. Reopen 正确性

### Notebook：source-first

每个块使用真实 FormulaBlock 与作者 Formula，包含 symbol、operation、number、π、fraction、root/slot、group、单一 super/subscript、sine、cosine、incomplete、comparison、allOf、isDefined。重点包括空 denominator、空 sine argument、raw `1.` 与 incomplete marker。

实际验证：

1. 保存后原 history 和载荷离开作用域，再从临时文件 decode；document/block raw UUID 值与作者 notation structure 保持。
2. Formula 重建得到新 FormulaBasis；旧 caret 被拒绝，不序列化 basis、FormulaPosition、LayoutPlan、session 或 transient input。
3. FixedLayoutMetrics 重新 layout，canonical stops 数与真实 `logicalPositions()` 一致，空 branch/wrapper 保留。
4. 修改第一个 block，再修改 Plane Expr，形成 S0/S1/S2；旧快照和未修改 block 不变；reopened history 可以 Undo 本次新提交，但不恢复旧 runtime 的 Undo 栈。

“结构相同”比较 Formula.content；Formula 整值含不同 basis，因此没有用跨重开 Formula == Formula 冒充作者内容判断。document/block 当前 UUID 字段可由公开 rawValue 构造恢复，已跨进程实测；这不冻结 D01 的全产品身份或 ABI。

### Plane：domain-first

正式 PlaneExpressionHost 的 committed expression 进入 archive。symbol-free fixtures 结构相等覆盖精确有理数、π、sin/cos、基础运算嵌套、power，以及不求值的 `1/0` Expr、`sqrt(-1)` Expr；ExactNumber 仍按自身 invariant 构造。

**没有保存 Formula projection attachment，也没有调用 Expr → Formula。** 本轮只恢复 committed Expr；没有 projection 时重新打开 Plane Formula editor 不支持。后续宿主可以显式提供匹配 attachment 或未来有损 projectNotation，但都不是 D03 默认持久化要求。

### 独立进程与真实 archive

[测量 runner](Document-Runtime-Reopen-Slice/run_measurements.py)先启动 producer，commit 两次得到 revision 2 后写磁盘；producer 完全退出后启动 verifier。verifier 真正 decode 成 typed values，再重新 encode 写另一文件；runner 对两份完整 archive 逐字节比较，并比较 document/block identity、revision 与内容 fingerprint。

[三种规模证明记录](Document-Runtime-Reopen-Slice/Results/cross-process-reopen.json)均通过。fingerprint 只是附加记录，完整字节相等是主要回归依据；它不是加密完整性或兼容性协议证明。单元测试另外直接比较正式 notation/Expr 结构。最终只增加 verifier 重新编码输出及 `--proof-only` 复核，未改变计时代码路径。

## 5. Symbol identity：初始限制与后续有界恢复验证

当前 ScopeIdentity / DeclarationIdentity 的 token 构造和内部 UUID 不公开持久化接口。resolved Symbol 携带 scope/declaration 身份；只有显示名不能恢复引用关系，也不能重建同名异声明的区分。

本轮最初的 D03 reopen slice 行为：

- `Expr.symbol` 的 encode 明确抛出 `symbolIdentityNotPersistable`；不会输出缺失绑定的值。
- 独立 scope 中重建同名 `x` 得到不同 scope/declaration identity；测试明确不等。
- 不序列化私有内存布局，不静默造新 Symbol，不通过名字重绑定，不把符号擦成字符串。

该结果只描述当时没有 stable mapping 的旧路径，不能代表当前带 Symbol 恢复能力。后续集成通过外部稳定引用映射恢复了真实 MathSemantics Symbol 关系，具体证据和限制见[语义 Symbol identity persistence integration 首片](Semantic-Symbol-Identity-Persistence-Integration.md)。该能力仍未确定全产品稳定 owner key 的最终 owner，也未覆盖跨文档复制、Geometry 引用删除策略或协作身份；原报告的 A/B/C 运行时表示比较和 symbol-free reopen 结果不变。

早期所列最小需求已由后续集成 slice 覆盖；全局 owner 和跨域引用政策仍需在其各自消费者场景中验证，不应由这条 semantic restore 试验推定完成。

## 6. Release 方法与规模

环境：Apple Swift 6.4，macOS 27.2，arm64；optimized build，`-c release -debug-info-format none`。硬件型号/内存容量未取得可靠信息，不填推测值。

| Blocks / Expr terms | Notebook FormulaNode 数（seed 后） | Expr node 数（seed 后） | Notebook payload bytes | Expr payload bytes | Archive bytes |
|---:|---:|---:|---:|---:|---:|
| 100 | 2,701 | 501 | 70,515 | 12,793 | 83,466 |
| 1,000 | 27,001 | 5,001 | 705,916 | 128,809 | 834,883 |
| 5,000 | 135,001 | 25,001 | 3,533,916 | 648,237 | 4,182,311 |

每个 Formula 独立满足 Formula budget；Notebook 总载荷与 archive 有各自边界。Expr 用平衡加法树，不能把结果外推至任意深树。相同 A/B/C 输入使用完全相同 codec/bytes。时间顺序运行，3 warmups、21 samples，median/p95；小 getter/publication 批量 50/100 次，batch/checksum 保存在 JSON。内存每候选/规模 5 个全新 Release 进程。

下表是 median，单位 ms；[完整汇总含 p95](Document-Runtime-Reopen-Slice/Results/summary.md)，[原始数据](Document-Runtime-Reopen-Slice/Results/timing-5000-B.json)保留拆分值。

| Blocks | Mode | Notebook active read | Formula block edit | Expr replacement | Snapshot publication | Archive save | Typed-ready reopen |
|---:|---|---:|---:|---:|---:|---:|---:|
| 100 | A | 4.706 | 9.401 | 1.386 | 0.000260 | 0.001792 | 5.494 |
| 100 | B | 0.000022 | 0.060875 | 0.000315 | 0.000276 | 5.218 | 5.470 |
| 100 | C | 0.000023 | 0.061667 | 0.000308 | 0.000287 | 5.163 | 5.514 |
| 1,000 | A | 48.113 | 95.379 | 14.501 | 0.000243 | 0.012084 | 55.209 |
| 1,000 | B | 0.000024 | 0.156417 | 0.000322 | 0.000267 | 53.912 | 55.562 |
| 1,000 | C | 0.000022 | 0.160167 | 0.000340 | 0.000278 | 53.762 | 56.025 |
| 5,000 | A | 242.825 | 484.983 | 73.404 | 0.000248 | 0.212958 | 279.948 |
| 5,000 | B | 0.000022 | 0.562833 | 0.000328 | 0.000259 | 277.003 | 278.909 |
| 5,000 | C | 0.000022 | 0.577792 | 0.000341 | 0.000271 | 282.211 | 280.002 |

### 公平口径与成本归属

- A “runtime open” 只 decode envelope，5k 为 0.193 ms；它尚不能供 typed 消费者使用。三者同口径的 typed-ready reopen 为约 279–280 ms，必须分开报告。
- A 编辑列含被编辑分区 decode →真实 edit →encode →commit。B/C 编辑列只有 typed edit 与 commit；这正是运行时表示差异，不能把 A 数字叫作纯 Document 发布成本。
- 5k B 单独 Formula transform 为 0.585 ms，Notebook encode 239.621 ms、Expr encode 36.442 ms、envelope encode 0.203 ms、envelope decode 0.188 ms。serialization 占 archive/reopen 主成本。
- A 已在编辑时重编码，save 只 frame 现有 bytes。B/C 当前 save 重编码两个已知分区；runtime edit 不编码。未引入 dirty-partition cache，未声称增量磁盘写入。A 修改 Notebook 时未修改 Expr payload；反向亦然。
- typed active read 是取得已有值并做常量工作；纳秒级数字只是 getter 基线，不是遍历整个 Expr、UI latency 或最终事务响应时间。
- Expr edit 是现有 Expr 外包一层 add/pi，复用旧 immutable subtree；不能推广到任意内部 substitution。Formula block replacement 会复制 Notebook block 数组容器并复用未改变内容，随 blocks 增长。
- publication 只测现有同步 DocumentHistory 的候选比较与历史更新；没有 actor hop、整文档资源/引用检查或产品通知。
- 100 → 1,000 → 5,000 的 decode/encode 与 A 活跃成本接近随载荷线性增长。B/C 读取为常量工作，快照发布在本次差异早期可判定的 fixture 中没有增长；没有证明任意 Equatable 内容比较都是 O(1)。C 5k save 的 p95 波动（343.880 ms）保留在原始数据，不据此引入优化。

## 7. Snapshot coexistence 与内存

验证 S0/S1/S2 同时可读。一次 Notebook 编辑不污染 S0，后续 Expr 编辑不改变 S1 Notebook。测试还观察到 S1/S2 未修改的 Notebook block array 共享同一 buffer；这是本次 Swift 值实现证据，不作为未来 ABI/存储指针保证。

live heap 使用 `malloc_zone_statistics`，减去每个全新进程的预热 baseline；单位 MiB，5 次 median。它是进程整体 live allocation，不是精确的 typed-value allocation attribution。原始 RSS、input/envelope coexist 与所有阶段均保留在 JSON。内存会受临时对象释放和 allocator 行为影响，阶段之间小幅下降不能解释为修改减少了内容。

| Blocks | Mode | Initial live heap | Retain S0 + S1 | Retain S0/S1/S2 | With output archive | Decode/read peak RSS delta | Whole-run peak RSS delta |
|---:|---|---:|---:|---:|---:|---:|---:|
| 100 | A | 0.201 | 0.326 | 0.379 | 0.472 | 1.078 | 3.891 |
| 100 | B | 0.282 | 0.297 | 0.297 | 0.494 | 1.188 | 3.703 |
| 100 | C | 0.282 | 0.297 | 0.297 | 0.494 | 1.156 | 3.750 |
| 1,000 | A | 1.625 | 2.490 | 2.720 | 3.532 | 10.906 | 39.312 |
| 1,000 | B | 2.096 | 2.097 | 2.097 | 4.258 | 11.719 | 36.328 |
| 1,000 | C | 2.098 | 2.216 | 2.216 | 3.678 | 11.891 | 36.359 |
| 5,000 | A | 8.000 | 11.414 | 10.438 | 14.438 | 48.906 | 171.609 |
| 5,000 | B | 9.720 | 9.979 | 9.979 | 17.420 | 52.328 | 173.391 |
| 5,000 | C | 10.167 | 10.077 | 10.077 | 17.912 | 54.672 | 174.781 |

5k resident delta（非 live heap）：A 初开 12.047 MiB、三快照 56.750；B 初开 51.156、三快照 51.672；C 初开 54.172、三快照 54.375。A 初开尚未 typed decode；第一次 active read 后 transient 峰值也显著，不能只拿它的 encoded-only baseline 与 B typed-ready 比较。

结论：A 初始 encoded 留存更小；修改会保留不同版本的分区 buffers。B/C 在本次局部替换下利用 immutable value/COW/subtree sharing，三快照增量较小，未出现全文深复制。B/C archive 时 typed values、临时 encoded domain buffers、输出 bytes 同时存在；所有候选 JSON encode/decode 的 whole-run RSS peak 都明显高于 retained live heap。5k 的约 172–175 MiB 峰值应继续关注，不能宣称 typed runtime 消除了临时内存成本。本轮没有优化 codec 或建立缓存。

额外 1 MiB unknown payload 的 C read-only run：archive 5,230,924 bytes，initial live heap 11.222 MiB、typed/input/envelope coexist 19.753 MiB、with archive 20.004 MiB。它证明本地 opaque 留存可行，没有证明 unknown resource/reference closure 安全。

## 8. Unknown 与 D04 压力

| 情况 | A | Strict B | 本轮 C |
|---|---|---|---|
| 额外 unknown partition/type/version | envelope 原样保留 payload；不授予 decode/edit capability | 明确拒绝安装完整 typed snapshot；原 archive 仍在 | 已知值 decode，extra unknown payload 原样留存；全部编辑拒绝 |
| 必需已知分区的未知 type/version | 可离线保留 bytes，typed read 拒绝 | codecMismatch，安装拒绝 | codecMismatch，安装拒绝；不伪造缺失 known value |
| 未知 envelope version | 明确拒绝 | 明确拒绝 | 明确拒绝 |
| known payload 内未知 node tag | raw bytes 可留存，typed decode 拒绝 | decode 拒绝 | known decode 拒绝 |
| known payload 未知字段、未来资源闭包/引用影响 | raw bytes 保留不等于可安全编辑 | UNVERIFIED；实验 Codable 不提供 unknown-field passthrough | UNVERIFIED；opaque 只在分区边界，不能保护重编码的 known fields |

unknown 测试覆盖追加的 extra partition，payload exact equality；不声称 C 重新组织 known/opaque 分区后的全 envelope 顺序在任意输入中保持。D04 仍需决定兼容、资源闭包、impactUnknown、原样保留/只读/拒绝和 migration；本轮没有 migration framework。低层 raw preservation 与产品可编辑资格是不同能力。

## 9. 候选综合比较

| Concern | A bytes | B typed value | C minimal hybrid |
|---|---|---|---|
| active read | 重复 decode；当前实现每次产生新 FormulaBasis | 直接取得 accepted value/basis | 与 B 相同 |
| single edit | 变更分区 decode/edit/encode | typed edit，边界外不序列化 | 无 unknown 时与 B 相同；有 unknown 时拒绝 |
| snapshot coexistence | 未改 payload 保持；已改 payload buffers 多版本留存 | 值语义、COW；未改树/数组复用已实测 | 同 B，额外 opaque bytes |
| memory | encoded-only 初开较小；active decode 仍有峰值 | typed 留存略高；本次 retained snapshots 增量小 | 无 unknown 基线接近 B；unknown 留存增加 |
| reopen | 可以先打开 envelope；typed-ready 仍需 domain decode | 边界恢复 typed value | known decode + opaque retain |
| unknown preservation | 分区边界自然保留原 bytes；编辑资格另判 | 当前严格关闭输入集合，安全拒绝 | 本轮最小 opaque carrier 可保留；资源/依赖仍未证明 |
| type safety | domain read 经 codec 检查；字节本身不提供 typed 保证 | runtime typed compiler 检查 | known typed、unknown opaque，不假装可解码 |
| consumer complexity | 需管理 decode、basis 连续性与失败；若留 decoded 编辑值已引入 hybrid 生命周期 | 消费者直接使用真实值，codec 集中在边界 | 仅增加 unknown 能力准入；inactive cache UNVERIFIED |

推荐：**B 作为已知活跃运行时基础；需要保留 unknown 时添加本轮 C 的窄 opaque carrier。** 不建议所有 active reads 以 A 为唯一 runtime authority；也不建议将已解码 accepted Formula 与每次读取新 decode 的 FormulaBasis 混用。对 unknown 的读取/编辑能力必须显式，不因“bytes 留住了”就推断操作安全。

Persistence 边界负责 envelope 与 injected domain codec；领域 owns notation/semantic codec 含义，宿主负责集成与准入。Document runtime 不解释数学，不保存 LayoutPlan/输入状态；本轮不冻结最终 codec owner target、partition API 命名或 wire。

## 10. 验证、未通过项与下一步

| 验证 | 结果 |
|---|---|
| Document tests | 4 passed；新增 restored snapshot / empty history / saved revision |
| Persistence tests | 3 passed；unknown payload、descriptor mismatch、资源限制、损坏/截断/trailing/重复 ID/unknown envelope |
| 隔离 reopen tests | 8 passed；真实树/身份/basis/layout/edit/Plane authority/Symbol rejection/unknown/COW |
| NotebookUI regression | 14 passed |
| PlaneFeature regression | 10 passed |
| Release build / runner | 100/1,000/5,000；A/B/C 21 samples、5 fresh memory processes；独立进程 proof 全通过 |
| MathSemantics / Formula / FormulaUI | 正式代码未改；本轮 integration 编译和消费，不把它们的独立 suite 写成本轮全量重跑 |
| architecture status / design-set links | 6 项结构化决策一致、无重复状态声明；25 Packages / 66 allowed edges / acyclic / 822 local links 通过；决策状态文件不修改 |

非 Apple 编译：`UNVERIFIED`。当前仅 Apple toolchain 实际运行；Swift SDK inventory 因访问问题无法可靠确认，Docker daemon/socket 不可用，未发现可用的本地非 Apple 运行环境。C memory sampler 的 Linux 分支存在但未编译执行；平台无关 imports 不是跨平台通过证据。

该 D03 slice 当时的最小后续顺序（第 1 项现已有有界后续证据）：

1. **D01 semantic identity persistence integration**：stable declaration/scope reference + controlled restore/mapping；见下方后续验证记录。该首片只关闭受控 scope/archive 的 Symbol 对应关系恢复。
2. **Geometry consumer evidence**：已由后续 slice 完成最小 point/circle typed runtime 与真实进程 reopen；详见末尾记录。
3. **非 Apple build 与完整恢复/发布边界**：本轮只加入 DocumentHistory 级 live-instance token；跨平台编译、崩溃安全 publication 与完整 restore/install 仍未验证。
4. 之后才收敛生产分区准入 API，并由 D04 决定 unknown/版本/资源兼容；不以本次 fixture JSON 或 envelope 冻结格式。

D02 的 source-first/domain-first 权威关系保持：Notebook 持作者 Formula；Plane 恢复 committed Expr；FormulaUI 的 transient state 不持久化。projection attachment 仍由具体 consumer 显式决定，不进入本轮默认要求。

初始 reopen slice 不冻结 D03；后续 Geometry 补充也不冻结 D03，不进入 codec 产品化、FunctionDefinitions 或产品文件 UI。

## 后续验证记录：semantic Symbol identity restore

2026-10-10 后续 slice 在独立 integration harness 增加 scope/declaration persisted references，并以单次 immutable restore context 重建 runtime identities。见[完整报告](Semantic-Symbol-Identity-Persistence-Integration.md)。更新后的 reopen Package 共 11 项测试通过；独立 producer/verifier 进程验证带 Symbol 的 Expr/Condition 恢复和完整 archive byte-equal re-encode。该证据解决上文最初的“Symbol 无法 round-trip”限制，但不是正式领域 owner identity policy 或跨文档 copy/deletion 验证。末句只记录该 reopen 报告形成时的 D03 建议；当前状态以[架构决策状态表](Architecture-Decision-Status.md)为准。

## 后续验证记录：Geometry identity / persistence consumer（2026-10-10）

[Geometry Identity & Persistence Consumer 首片](Geometry-Identity-Persistence-Consumer-First-Slice.md)新增正式 `Geometry` SwiftPM Package，并以 Document-owned `EntityID` 实际连接 A/B 两个同名自由点与 C 圆定义。Geometry 只依赖 MathSemantics；owner-qualified key/reference transport 由验证宿主 codec 处理，Persistence 仍只保存 `PartitionPayload`。

已验证 B typed runtime 上的 Geometry 读取与局部 immutable replacement、S0/S1/S2 共存；copy 子图将 A/B/C 映射为新 A′/B′/C′，C′ 指向新点，原 C 保持旧引用。独立 producer 退出后，verifier 新进程从 archive 恢复并检查对象键、引用、同名异对象、copy 与 delete/missing-reference 信息；重新编码后本次 fixture archive 字节相同。该结果是实现一致性证据，不是最终 schema 或任意版本 byte-stability 承诺。

同步增加非持久化 live runtime instance token。相同 saved DocumentID/revision 被重新打开后，旧 callback basis 不匹配并明确拒绝。**当时的 D03 状态建议**是：非 Apple 编译、崩溃安全发布及跨版本/unknown compatibility 仍未证明。2026-10-10 的后续[Crash-Safe Publication First Slice](Crash-Safe-Publication-First-Slice.md)和[D03 Non-Apple Core Validation](D03-Non-Apple-Core-Validation.md)补上了 macOS/Linux validation-adapter 发布、故障注入、子进程终止、core build/test 和受控延迟/RSS 证据；这些不验证断电 durability 或 D04。此段保留历史快照；当前决策状态以[架构决策状态表](Architecture-Decision-Status.md)为准。D04 仍为独立决策范围。

## 后续验证记录：crash-safe publication（2026-10-10）

DocumentRuntime 当前有 committed save capture 与匹配 receipt 的 saved-state acknowledgement；隔离的 macOS publisher 在同目录临时文件上完成 write、`fsync`/`F_FULLFSYNC`、atomic rename、父目录 `fsync` 后才返回 durable receipt。故障注入和独立 writer/verifier `SIGKILL` 探针只观察到完整 D0 或完整 D1。后续 Linux core/publication slice 也完成其受限 non-Apple gate。上述 Release 100/1,000/5,000 数据及 crash 语义限制见[macOS 报告](Crash-Safe-Publication-First-Slice.md)与[Linux 报告](D03-Non-Apple-Core-Validation.md)。本段先前记录的 `D03_NON_APPLE_BUILD_GATE_REMAINING` 已由后续 Linux 验证关闭；仍未验证断电/kernel-crash durability、跨进程并发写入或 D04 compatibility，当前 D03 状态以[架构决策状态表](Architecture-Decision-Status.md)为准。
