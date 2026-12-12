# Geometry Identity & Persistence Consumer First Slice

日期：2026-10-10。目标状态评估：`GEOMETRY_IDENTITY_PERSISTENCE_CONSUMER_FIRST_SLICE_READY`。本报告记录真实 Geometry Package、Document typed runtime 与独立进程 Persistence reopen 的首片证据；决策当前状态仅以[架构决策状态表](Architecture-Decision-Status.md)为准。本报告不冻结 D01、D03、Geometry API 或 wire schema。

## 1. 使用的正式 Geometry 类型与范围

本轮在 [Geometry Package](../02-Packages/Geometry/Package.swift) 建立了最小正式 SwiftPM library，使用 Design 中最简单的真实引用图：自由点 A、自由点 B、圆 C（center=A、through=B）。源码类型包括 `FreePointDefinition`、`GeometryPoint<Key>`、`PointReference<Key>`、`CircleThroughPointsDefinition<Key>`、`GeometryCircle<Key>` 与不可变 `GeometryContent<Key>`。

点坐标只覆盖 MathSemantics `ExactNumber` 的二维精确有理数。没有实现圆半径求值、退化分类、一般 Expr/近似坐标、三维对象或完整 Geometry 算法库。Geometry target 仅依赖 MathSemantics；Document owner mapping/codec 位于验证宿主。

## 2. Identity 与 reference

Geometry 使用宿主注入的 typed key；它不生成身份。生产集成 fixture 使用 Document 包拥有的 `EntityID`。对象 label 与身份分离，circle 内部使用 `PointReference<EntityID>`。解析只按 key，不按名称、数组位置或 runtime address。

codec 的持久引用形态是验证层的 `(PersistedGeometryOwnerReference(documentID, partitionKey), EntityID)`。owner 稳定定位 Document 分区命名空间；Geometry 只看到 EntityID。Document 不解释 Geometry，Persistence 只保存 opaque `PartitionPayload`。这不宣称 `EntityID` 是跨文档全局身份，也不冻结 Document 的最终 identity ABI。

## 3. Reference integrity 与删除

真实 fixture 中 A、B 都标记为 “P” 但使用不同 EntityID；C 仍精确解析到各自 ID。对缺失 key，不做 name fallback、first match、silent null 或自动创建。

删除政策直接来自 [Geometry Design §8](../02-Packages/Geometry/Design.md)：删除未引用对象正常；删除被 C 引用的点时，保留 C 与原引用。之后从新 GeometryContent 解析 C 得到 `missingReference`，不级联删除、不重绑同名对象。本轮对此政策有 6 项 Geometry Package 测试和 Document/Persistence 集成测试证据；没有把“被引用就拒绝删除”作为实现政策。

## 4. Copy

同文档复制接受宿主显式选中的对象子图及 ID 分配闭包。复制 A/B/C 为 A′/B′/C′ 时，宿主分配新 EntityID，Geometry 返回显式旧→新 mapping，并把 C′ 的 center/through 改写到 A′/B′；原 C 仍指向 A/B。只复制 C 时，引用未复制的 A/B 保持共享依赖。这符合 D01 原型已有的同 owner remap 思想。

此报告编写时的 **`CROSS_DOCUMENT_COPY_POLICY_GAP`** 已由后续 [Geometry Cross-Document Copy Policy Slice](Geometry-Cross-Document-Copy-Policy-Slice.md) 关闭（限当前 point/circle schema）：复制闭合子图成功并重写内部引用；复制 C 或 {A,C} 因外部引用而拒绝。跨文档 live link 未实现。

## 5. Document typed runtime 与 Persistence reopen

Document runtime 使用 `DocumentHistory<GeometryContent<EntityID>>`，即 B：活跃读取直接取不可变 typed value，不经 bytes 解码。编辑产生新 snapshot；集成测试并存 S0/S1/S2，并确认旧快照的 A/B/C 未被副本或后续变更污染。删除被引用点的 snapshot 继续保留 C 和失联引用。

Geometry codec 由验证 host 注入现有 generic `PersistenceCodec<Value>`，把点、圆及 owner-qualified reference 编成 `PartitionPayload`。Persistence 不依赖 Geometry，也不理解其结构。

跨进程 probe 由 producer 写 archive 并退出，再由 verifier 新进程读取、解码、验证和重编码。结果见 [geometry-cross-process-reopen.json](Document-Runtime-Reopen-Slice/Results/geometry-cross-process-reopen.json)：

- producer 已退出后 verifier 才运行；archive 为 2,278 bytes，保存 revision 为 2。
- 同名点 identity 保持不同；C 引用恢复到正确 A/B。
- A′/B′/C′ 均有新 ID，C′ 指向新点；原 C 仍对应原点。
- 删除后 C 的缺失引用仍在。
- typed re-encode 与本次 archive 字节相同。

最后一项是当前确定性 fixture 的回归证据，不是 schema freeze、跨版本兼容或任意 payload 的 byte equality 承诺。没有保存 Geometry derived radius 或任何 cache。

## 6. Live runtime freshness

Document 增加非持久化 `DocumentRuntimeInstanceID`，callback basis 组合它与保存的 DocumentID/revision。restore 时创建新 token；测试刻意使用同一 DocumentID 和相同 revision 还原，旧 callback 仍以 `staleRuntimeInstance` 被拒绝。Token 不进入 snapshot/archive，不替代 document/object identity。此证据验证 `DocumentHistory` 的最小同步 freshness boundary，不等于完整异步 actor/session 或原子 restore/install 协议。

## 7. D01 / D03 状态评估

### D01

本轮补强了 Document owner + local EntityID、typed reference resolution、删除后失联行为、同文档 copy rewrite 与持久化恢复证据。跨文档 policy 的后续评估见[政策首片](Geometry-Cross-Document-Copy-Policy-Slice.md)。

### D03（本报告形成时的状态快照）

Geometry typed B runtime、S0/S1/S2、host codec、真实独立进程 reopen 和 live-instance token 已补证。**本报告形成时建议保持当时状态**；其后非 Apple 与 publication 证据由[后续报告](D03-Non-Apple-Core-Validation.md)及[Crash-Safe Publication 报告](Crash-Safe-Publication-First-Slice.md)补齐。当前 D03 状态及范围以[架构决策状态表](Architecture-Decision-Status.md)为准。D04 跨版本/unknown compatibility 仍是独立决策，不由本 slice 解决。

### D02

无 friction。Notebook 仍可将 Formula 作为作者源；Plane 可将语义值作为 committed authority；本轮只加入 Geometry 领域值，不让 Formula/Expr 与 Geometry 互相重建，也没有改动 D02 authority policy。

## 8. 结果分类与下一项最小工作

- `GEOMETRY_DELETE_POLICY_GAP`：**未触发**。Design 已规定保留依赖定义并报告 missing reference，本轮按规定实现并验证。
- `CROSS_DOCUMENT_COPY_POLICY_GAP`：本报告之后已由[政策首片](Geometry-Cross-Document-Copy-Policy-Slice.md)关闭，范围限当前 point/circle schema。
- 非 Apple、crash-safe publication、D04 compatibility：未由本 slice 覆盖。

D01 的跨文档 copy 证据和建议见后续政策首片；该评估不修改状态事实源。D03 应另行补非 Apple 与 crash-safe publication 证据；不要将其并入 Geometry identity API。
