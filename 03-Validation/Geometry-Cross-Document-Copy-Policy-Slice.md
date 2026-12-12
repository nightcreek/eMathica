# Geometry Cross-Document Copy Policy Slice

日期：2026-10-10。目标：`GEOMETRY_CROSS_DOCUMENT_COPY_POLICY_FIRST_SLICE_READY`。本报告仅对当前正式 Geometry point/circle schema 明确跨文档复制的 external-reference 政策；决策状态见[架构状态表](Architecture-Decision-Status.md)。不实现 clipboard、live links、协作或通用图复制框架，不修改 D02 或 D01 状态值。

## 1. 候选比较与选择

选择 **Option A — Reject copy when the selected subset is not self-contained**。

| 候选 | 评估 | 首阶段结论 |
|---|---|---|
| A. Reject external dependency | 对 selection 的 typed references 做完整性检查；任一 live target 在复制集合外即返回明确 external-reference 诊断。保持目的文档自包含，不需要跨文档 live lookup。 | **采用** |
| B. Dependency closure | 当前 C → A/B 可将 `{C}` 扩成 `{A,B,C}`。未来若依赖链加深，必须迭代求递归 closure、检测缺失/循环、设置 node/depth budget，并让 UI 明确告知 selection 被扩大。自动扩大用户选择会改变 copy 操作范围；当前没有产品契约需要它。 | 不采用；测试记录当前小图的扩展结果，仅作对照 |
| C. Preserve cross-document reference | 要求 Geometry reference 持有 source owner，且 D2 每次解析依赖 D1 生命周期/恢复。当前 `PointReference<Key>` 是 owner-local typed key，D01 没有 live cross-document graph 契约。 | 不采用 |
| D. Explicit external link | 即便调用方显式授权，也需要持久 owner-qualified link、source unavailable/deleted 行为及 restore resolution 契约。 | 作为未来单独能力候选，不实现 |

Option A 是当前最保守的已验证政策。用户可显式扩大 selection 后再复制；本 API 不替用户改变选择，也不创建跨 Document link。

## 2. 实现与结果类型

Geometry 新增 `copyingClosedSubgraph(_:avoiding:assigning:)`。调用方提供选择集合、新 key 分配器和目的地已占用 ID 集。Geometry：

1. 校验选择中的对象存在；
2. 对选择内圆的每个 point reference，确认 target 存在于本次 source snapshot；缺失引用报告 `missingReference`；
3. 若 target 存在但未选择，整次复制以 `externalReferences([...])` 原子拒绝；
4. 对闭合选择生成新 IDs，检查不与 source 或 destination ID 冲突；
5. 只返回复制 fragment 与明确的 old→new mapping，圆的内部 references 按 mapping 重写。

host 组合层返回 typed `GeometryCrossDocumentCopyOutcome`：成功携带目的 GeometryContent、mapping、source owner 与 destination owner；拒绝携带 stale/source-owner/destination-owner/external/missing/collision 诊断。Geometry 本身不知道 Document 或 owner。destination IDs 由 destination host 分配。

## 3. Selection cases

正式 Geometry 当前对象集合为 FreePoint 与 CircleThroughPoints；圆依赖点，点不引用其他对象。因此当前引用图最大依赖深度为一条边，point/circle 的 transitive closure 可由一次完整 circle-reference 检查穷尽。不存在可用的多层 Geometry 引用 fixture；本轮不为测试增加生产节点。

- **`{A}`**：成功，单独复制点，无 external dependency。
- **`{A,B,C}`**：成功，C→A/B 全部属于 selection；新 C′ 重写到新 A′/B′。
- **`{C}`**：拒绝，诊断列出 A、B 两个外部引用。
- **`{A,C}`**：拒绝，诊断只列出外部 B。
- **Option B 对照**：当前单层候选 closure 会把 `{C}` 扩为 `{A,B,C}`；若采用，未来还需产品确认、递归预算和循环/缺失处理。
- **多层依赖**：当前 schema 无法表达；尚未验证未来新增的“derived object references derived object”递归 closure。新增这类节点时，必须扩展 reference enumeration/copy validation 并补多层 fixture，否则不能继承本结论。

测试还验证 source stale basis 会在读取闭包/分配新 ID 前拒绝；source owner 必须匹配 DocumentHistory，destination DocumentID 与 owner namespace 必须不同。没有根据名称查找或使用旧 mapping。

## 4. D1 → D2 与持久化恢复

producer 在 D1 建立 A、B、C，使用显式选择 `{A,B,C}`，经 host 分配 D2 的新 EntityID 并调用 Geometry copy。D1 owner 和 D2 owner 都是 `(DocumentID, partitionKey)` 复合值，测试中 DocumentID 与 partitionKey 均不同。目的图另放一个同 label 的 decoy 点，确保删除目标不能按名称重绑。

producer 只将 D2 typed GeometryContent 通过 host 注入 codec 写入 D2 archive，然后进程退出。独立 verifier 仅从 D2 archive 恢复，不提供 D1 runtime 或 source archive；它验证 destination IDs、C′→A′/B′、D1 对象 key 未进入 destination、删除 A′ 后 C′ 保留并报告 `missingReference(A′)`，即使仍有 label 相同的目的点也不重绑。verifier re-encode 与本 fixture archive 字节一致。数据见 [geometry-cross-document-copy.json](Document-Runtime-Reopen-Slice/Results/geometry-cross-document-copy.json)；这不是 wire schema 或跨版本稳定性承诺。

`EntityID` 仍只在 owner namespace 内解释；本 slice 不把它升级为全局唯一身份。自包含目标图只持 destination owner + destination EntityID。没有保存 source owner reference，因此 D2 reopen 不需要 D1。

## 5. 验证证据

- Geometry Package tests：9 项通过，覆盖闭合子图、单点复制、external refs 拒绝、破损 source、碰撞及原有 identity/delete 行为。
- Document Runtime Reopen integration：20 项通过，覆盖 host outcome、owner mismatch、same-document copy 拒绝、stale source basis、A/B/C cases 和原有 reopen/identity tests。
- 独立进程 D1→D2 producer/verifier：通过，D2 archive 1,458 bytes、revision 1，目的 owner 与引用恢复成功，source runtime 不参与 verifier。
- Architecture status check 与 design-set/link check：通过；D01 状态值保持原样，D02 未改。

## 6. D01 review

本轮与上一 Geometry identity/persistence slice 合并后，已有实证覆盖：stable owner + owner-local identity、typed reference resolution、delete-after-reference、same-document rewrite、cross-document internal rewrite/external reject、semantic declaration persistence，以及 Notebook/Plane/Geometry reopen 中相应载荷恢复。**就 D01 所定义的身份、引用与恢复纵切而言，证据已达到“纵切已验证”阶段门槛，建议进入该状态的独立评审。** 本轮只给出建议，不修改 canonical status value。

本建议不表示协作 identity/conflict merge、全产品 Document identity ABI、D04 migration、未知领域 payload 或所有 Geometry 引用图均已验证。当前未来多层引用 closure 仍是明确能力边界。
