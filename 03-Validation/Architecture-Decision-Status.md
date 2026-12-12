# 架构决策状态

[`architecture-decisions.json`](architecture-decisions.json) 是 D01–D07 状态值的机器事实源；本表是其供人阅读的完整视图，同时保存证据、下一门槛和未承诺范围。检查脚本要求两者逐项一致。其他设计文档可以说明决策内容、证据和待验证边界，但不得另行宣布这些决策的状态。`07-设计阶段交付核对.md` 记录设计材料完成度，不替代决策状态。

初次形成的决策沿以下门槛前进：

`PROPOSED → PROTOTYPED → VERTICAL_SLICE_VALIDATED → FROZEN`

- `PROPOSED`：问题、选项和建议有文字描述；没有可编译原型证据。
- `PROTOTYPED`：隔离原型验证了一种或多种具体候选及其局部行为；尚未证明产品调用链成立，也不代表候选已选定。
- `VERTICAL_SLICE_VALIDATED`：真实产品 Package、消费者和目标平台通过约定的架构门禁；只对已验证的切片有效。
- `FROZEN`：评审确认契约、兼容策略、支持范围与变更规则；后续修改须重新打开决策。
- `REOPENED`：已经冻结的决策因新证据或契约变更重新进入评审；必须记录触发原因和受影响消费者，之后重新经过所需门槛。
- `SUPERSEDED`：该决策被另一个明确决策取代；只保留历史引用，不再作为实现依据。

| 决策 | 当前状态 | 已有证据 | 下一道门槛 | 明确未承诺 |
|---|---|---|---|---|
| D01 稳定身份、文档作用域与跨域引用 | `VERTICAL_SLICE_VALIDATED` | [Semantic Symbol Identity Persistence Integration](Semantic-Symbol-Identity-Persistence-Integration.md)、[Geometry identity/persistence 首片](Geometry-Identity-Persistence-Consumer-First-Slice.md)、[Geometry 跨文档复制政策首片](Geometry-Cross-Document-Copy-Policy-Slice.md)及[Document/Persistence reopen 证据](Document-Runtime-Persistence-Reopen-Slice.md)：正式 Geometry/Document 类型、owner-local identity、typed reference 生命周期、copy rewrite/reject、语义声明恢复与独立进程 reopen | 明确最终 stable owner 的生产 ownership/lifecycle、身份兼容与迁移边界、变更规则；若产品需要，再评审协作冲突身份及跨文档 live reference | 最终 Document identity owner/ABI、稳定 owner-key 生产策略、wire schema、协作/冲突语义、live cross-document references、未来多层 Geometry graph、全部领域身份模型及 D04 migration |
| D02 公式源结构与语义派生权威 | `FROZEN` | [NotebookUI Formula consumer 首片](Notebook-Formula-Consumer-First-Slice.md)证明 source-first Formula 作者权威；[Plane Formula semantic consumer 首片](Plane-Formula-Semantic-Consumer-First-Slice.md)以 DocumentHistory<Expr> 证明 domain-first Expr 权威、host-confirmed 编辑投影及 stale/reject/source-map 行为；[Formula](../02-Packages/Formula/Design.md)与[FormulaUI](../02-Packages/FormulaUI/Design.md)约定后端、受控编辑和宿主所有权边界；2026-10-10 独立评审结论为 FREEZE_READY | 按下述冻结范围维护；触及 authority contract 时按重开条件重新评审。Persistence/reopen 与 FunctionDefinitions 能力不作为本决策的剩余门槛 | Swift API/ABI、最终节点形状、wire/codec/存储格式、Matrix/Cases、FunctionDefinitions/Condition 领域 schema、协作与冲突合并；不承诺 Expr 无损恢复作者 Formula |
| D03 Document 分区运行时表示及 Persistence 边界 | `VERTICAL_SLICE_VALIDATED` | [真实类型 reopen slice](Document-Runtime-Persistence-Reopen-Slice.md)、[Geometry identity/persistence 首片](Geometry-Identity-Persistence-Consumer-First-Slice.md)、[Symbol identity restore](Semantic-Symbol-Identity-Persistence-Integration.md)、[Crash-Safe Publication 首片](Crash-Safe-Publication-First-Slice.md)及[Non-Apple core validation](D03-Non-Apple-Core-Validation.md)：known-active typed B、Notebook/Plane/Geometry/Symbol reopen、snapshot coexistence/new runtime freshness、macOS 与 Linux publication/fault/process-kill 验证及 Release characterization | 在进入 freeze candidate 前，明确正式 runtime/Persistence contract、publication adapter ownership、partition admission/capability、resource transaction boundary、D04 接口、兼容变更规则与 unsupported platform/durability policy | 不冻结最终 typed partition API、wire/container schema、D04 migration/compatibility、known-field unknown preservation、多文件 resource transaction、跨进程同目标协调、Windows、ext4/XFS/硬件断电或 kernel-crash durability、正式 publication adapter API/ABI 或性能优化 |
| D04 未知内容及版本兼容 | `VERTICAL_SLICE_VALIDATED` | [D04 V1/V2 原型与兼容性验证](D04-Version-Unknown-Content-First-Slice.md)、正式 [GeometryPersistence admission](../02-Packages/Geometry/Sources/GeometryPersistence/GeometryAdmission.swift)、[Geometry admission tests](../02-Packages/Geometry/Tests/GeometryPersistenceTests/GeometryAdmissionTests.swift)、[独立进程 admission probe](Document-Runtime-Reopen-Slice/Scripts/run_geometry_admission_process_probe.sh) 与 D03 durable publication/reopen 证据：Geometry typed-known + opaque partition 准入、unknown control-metadata 保守拒绝、edit/full-resave 分离、publication/ack 与新进程 reopen | 冻结前明确 descriptor/control-metadata 版本策略、archive compatibility boundary、migration/resource ownership、版本支持政策、codec 义务、evidence completeness 与 API change rules | 最终 `.emathica` schema、普遍 future-version/unknown-field 支持、通用 migration API、multi-file resource transaction、所有 domain codecs、production publication/migration API、Windows/cloud/collaboration 兼容性 |
| D05 几何退化与删除行为 | `VERTICAL_SLICE_VALIDATED` | [D05 精确圆退化与删除首片](D05-Geometry-Degeneracy-First-Slice.md)、Geometry circle 实现与测试、GeometryPersistence history/reopen 测试、D05 独立进程 probe，以及 D01/D03/D04 已验证契约：exact-rational through-point circle 的 regular / zero-radius / missing-reference 生命周期、undo/redo、admission、durable publication 与 reopen | 扩展到近似坐标证据、其他几何对象退化、Sampling 接纳及 Plane/产品交互；这些是后续能力，不扩张本次验证范围 | 不推导其他几何构造的退化政策；不冻结近似/不确定性语义、Sampling/Canvas 接纳规则或最终公共 API |
| D06 Sampling 请求、质量与能力注入 | `VERTICAL_SLICE_VALIDATED` | [D06 显函数采样首片](D06-Explicit-Curve-Sampling-First-Slice.md)：有限域 typed Expr → 注入式标量求值 → 有界自适应采样 → PlaneFeature basis acceptance；覆盖质量、预算、取消、已观测 undefined 分段、迟到结果拒绝及本机 Release characterization | 冻结前明确最终 request/result API、质量与误差依据、拓扑/不连续保证、FunctionDefinitions/Geometry 消费、异步调度、消费者接纳及跨平台行为规则 | 本状态仅适用于 finite-domain 2D explicit real curve `y=f(x)`；不冻结最终 Sampling/NumericalComputation API/ABI、算法、误差或拓扑保证、跨平台性能及产品绘制/调度 |
| D07 Sampling 与符号计算核心边界 | `FROZEN` | 本轮接口审计后的明确决策：Sampling 通过单一公开入口隐藏包内算法；CAS 保持同步 typed 内核并由上层调度；函数定义域约束与 CAS 推理假设分离；Condition 复用 MathSemantics AST；数值观测不等于数学证明；依赖方向与 D02 数学权威边界不变 | 维护本节原则；新增算法、Condition 语义、依赖边或权威策略时按重开条件评审。具体 Swift API 与行为须按各 Package 和消费者验证后另行决定 | 不冻结完整 Sampling/CAS API/ABI、具体类型命名与字段、算法注册/替换协议、质量阈值、CAS 规则完备性、跨平台性能或 Condition 的通用证明能力 |

## D03 纵切验证范围与后续冻结门槛

2026-10-10 独立评审确认，真实 Package/consumer reopen、snapshot freshness、macOS publication 与 Linux core/publication 证据足以将 D03 推进到 `VERTICAL_SLICE_VALIDATED`。本状态验证的是下列受限架构方向，不冻结最终公共 API、存储格式或完整产品保存系统。

### 已验证范围

- **Known active partitions：** 运行时采用不可变 typed value（候选 B）；读写消费真实值，serialization 位于 runtime 外部的 Persistence/domain-codec 边界：`typed snapshot → domain codec → PartitionPayload/archive`。Persistence 不解释领域语义。
- **候选 A / C：** A 保留为 archive、transport 和 opaque payload preservation 表示，不作为 known-active partition 的默认 runtime。C 仅表示 `B + narrow opaque unknown-partition carrier`；未知 payload 不自动获得 edit capability，也不证明 known-field preservation 或 migration safety。
- **Reopen 与 freshness：** 已验证 Notebook Formula 作者内容、Plane committed Expr、Symbol declaration correspondence、Geometry typed content/reference 的独立进程恢复；S0/S1/S2 snapshot coexistence；restore 创建新的非持久化 runtime freshness identity。此范围不要求 Formula projection 必然持久化，不承诺 Expr→Formula 可逆，也不持久化或跨重启复用 runtime token。
- **Publication / saved-state acknowledgement：** 已验证高层顺序为 `committed capture → encode → platform publication → publication receipt → matching Document acknowledgeSave`。只有 receipt 与 capture、destination、revision、operation 相符且达到平台声明的 publication success level，才可确认对应提交已保存。encode、temp write 或 export 成功本身不构成保存成功。
- **macOS evidence：** validation adapter 使用同目录临时文件、`fsync` + `F_FULLFSYNC`、rename、父目录 `fsync`；故障注入及独立进程终止探针观察到完整 D0/D1。
- **Linux evidence：** Ubuntu/Swift Linux core packages 与 reopen integration 通过；Glibc adapter 使用 `fsync(file)`、rename、`fsync(parent)`；独立进程终止探针观察到完整 D0/D1。两平台共享高层 publication/acknowledgement contract，但不宣称相同硬件 durability level。Linux/Docker overlayfs 证据不代表 ext4、XFS、Windows、kernel crash 或硬件断电验证。
- **证据来源：** 主要依据为[Document Runtime / Persistence Reopen](Document-Runtime-Persistence-Reopen-Slice.md)、[Crash-Safe Publication](Crash-Safe-Publication-First-Slice.md)、[D03 Non-Apple Core Validation](D03-Non-Apple-Core-Validation.md)、[Geometry identity/persistence](Geometry-Identity-Persistence-Consumer-First-Slice.md)及[Semantic Symbol identity restore](Semantic-Symbol-Identity-Persistence-Integration.md)。早期 A/B 原型仅作为候选探索背景。

### 明确排除

`VERTICAL_SLICE_VALIDATED` 不冻结：最终 typed partition API；wire/container schema；D04 migration/compatibility；known-field unknown preservation；resource-sidecar 多文件原子事务；跨进程同目标 writer coordination；Windows adapter；ext4/XFS 与硬件断电、kernel-crash durability；production publication adapter API/ABI；serialization/RSS optimization。

### 后续 freeze blocker 与变更规则

进入 freeze review 前仍须明确正式 runtime/Persistence contract wording、production publication adapter ownership、partition admission/capability contract、resource transaction boundary、与 D04 的接口、兼容/change rules，以及 unsupported platform/durability policy。该状态不等于 `FROZEN`。

以下变化要求重新评审 D03：known-active runtime 改为 bytes-authoritative；Persistence 开始解释领域数学语义；Document runtime 保存 UI/layout/session transient state；restore 复用旧 runtime freshness token；encode success 被当作 save success；receipt 不再绑定 capture/destination/revision；publication adapter 绕过 Document acknowledgement。

通常属于兼容扩展：新增 domain codec 或 platform adapter、codec implementation change、性能优化、窄 opaque unknown-partition carrier；前提是保持本节的 runtime、语义边界、freshness 与 publication/acknowledgement contract。

## D04 兼容性纵切验证范围与后续冻结门槛

2026-10-10 的原型状态记录了隔离 V1/V2 compatibility model。随后正式 GeometryPersistence admission 纵切及 admission metadata unknown-field safety closure 完成独立评审；D04 当前状态为 `VERTICAL_SLICE_VALIDATED`。本状态只覆盖正式 Geometry 消费链与已明确的 compatibility 行为，不冻结最终 container、Swift API/ABI 或通用迁移系统。原型和正式纵切是不同层级的证据，V1/V2 fixture schema 仍仅为验证材料。

### 已验证的准入与数据保留契约

正式 Persistence admission 区分 `typedKnown`、`opaquePreserved`、`unsupportedRequired`、`incompatible`，并分别表达 decode、preserve、edit 与 full-resave eligibility。`typedKnown` 才能进入 D03 typed active runtime。`opaquePreserved` 保留 descriptor、原始 bytes 及已知闭包中的必需资源，不自动获得 typed decode、编辑能力或语义可信度。

若 codec 无法证明未知 field/node 可结构化保真，首阶段将整个 partition 降为 opaque。不得部分解码后丢字段、以默认值替代未知节点、把未知内容当作 empty，或宣称无损 typed round-trip。未来 structured unknown-field passthrough 可作为兼容扩展，但必须由 codec 明确提供。

用于授权 edit、resave、migration 或 compatibility 的 control metadata 必须由当前 reader 完整理解其 schema、字段和关系语义。正式 Geometry admission 已验证：

- 完整支持的 admission schema 可作为可信 compatibility evidence。
- 未知字段或不支持的 schema：原 bytes 可保留，但 semantic evidence 不可信；relationship 结论为 `impactUnknown`，resource closure 不完整，edit、full-resave 与 publication capture 均拒绝。
- 当前 schema 中 malformed metadata 分类为 `incompatible`，不降级成安全的 unknown metadata。

`preservable bytes ≠ interpretable evidence`。admission freshness 绑定当前 archive snapshot、payload、descriptor、relationship evidence 与 resource evidence；其中任一变化都会使旧结果不能继续授权 edit/resave/publication。Freshness 只说明 evidence 对应当前 snapshot，不证明 evidence 完整。

### Edit safety 与整档重存

Edit eligibility 针对当前 snapshot、当前 evidence 和具体 edit 判断，不是永久 `editable = true`：

- `independent`：完整关系摘要证明 opaque 内容与被编辑的 `EntityID` 无关时，允许该 Geometry edit。
- `knownAffected`：存在依赖而无 rewrite 路径时拒绝。
- `impactUnknown`：无法证明影响范围时拒绝。

Full-resave eligibility 独立于局部 edit eligibility，至少要求 modified typed partitions 可编码、opaque partitions 完整保留、必需资源存在且 resource closure 完整、相关 impact evidence 安全，并且满足 publication contract。缺失必需资源时 known content 仍可读取，但 full-resave 拒绝。

正式 Geometry consumer 纵切覆盖：

```text
archive → Persistence admission → Geometry typedKnown + future partition opaquePreserved
→ DocumentHistory → edit accept/reject → full-resave decision
→ durable publication → matching Document acknowledgement → independent-process reopen
```

重开后验证 edited Geometry、EntityID/reference correspondence、opaque descriptor/bytes 与 required resource 保持，且由新进程解码、不复用旧 runtime 对象。主证据见 [formal Geometry admission 实现](../02-Packages/Geometry/Sources/GeometryPersistence/GeometryAdmission.swift)、[admission tests](../02-Packages/Geometry/Tests/GeometryPersistenceTests/GeometryAdmissionTests.swift)、[independent-process probe](Document-Runtime-Reopen-Slice/Scripts/run_geometry_admission_process_probe.sh) 和 [D03 publication/reopen slice](Crash-Safe-Publication-First-Slice.md)。

### D01 / D03 边界与迁移

D01 保持 owner-local `EntityID`/typed reference 语义；不按名称重绑定，也不引入 global identity registry。D03 保持 known active runtime 为 typed values、opaque carrier 仅作窄范围 bytes preservation、restore 创建 fresh runtime identity，publication receipt/acknowledgement contract 不变；Persistence 不解释领域语义。D01、D03 状态不因本次提交而改变。

既有 prototype evidence 中，migration 采用 `immutable source → explicit from/to migration → new candidate → validation → publication`，且禁止 implicit downgrade 删除未来 field、node 或 partition。该证据不等同于生产 migration API；正式 migration API 与责任边界仍未冻结。

### 明确排除与后续冻结门槛

`VERTICAL_SLICE_VALIDATED` 不代表以下内容已完成或冻结：最终 `.emathica` manifest/container、最终 partition descriptor API/ABI、universal future-version compatibility、universal structured unknown-field preservation、generic migration framework、all domain codecs、production migration API、resource-sidecar multi-file atomic transaction、final cross-platform publication adapter、Windows/cloud/collaboration compatibility。

进入 freeze review 前仍须明确：production compatibility descriptor contract、control-metadata versioning、archive/container compatibility boundary、migration ownership/change rules、resource compatibility boundary、supported/unsupported version policy、domain codec obligations、relationship/resource evidence completeness contract，以及 production API evolution rules。D04 当前没有进入 `FROZEN`。

以下变化要求重新评审：静默丢弃 unknown content；opaque 自动获得 typed/edit capability；忽略未知 authorization metadata 后继续授权；把 `impactUnknown` 当 independent；缺少 required resource 仍允许 full-resave；implicit downgrade 删除未来内容；Persistence 推断领域关系；edit eligibility 变成永久静态 flag；或在新 publication 成功前覆盖 migration source。

通常可作为兼容扩展：新增 domain codec、structured unknown-field passthrough、新 migration path/platform adapter/resource type/archive encoding；前提是保持上述 validated contract。

## D05 几何退化与删除纵切验证范围

2026-10-11 独立评审确认，D05 可从 `PROPOSED` 推进至 `VERTICAL_SLICE_VALIDATED`。当前状态严格限定为**精确有理坐标下的过点圆**；它验证圆在定义与身份保持时，其派生数学状态可在 regular、零半径退化和失联引用之间变化。此状态不等于完整 Geometry 退化政策或产品 UI 验收。

### 已验证范围

- **作者定义与派生量：** 圆的作者定义只有 center point reference 与 through-point reference。radius、semantic classification、rendered path、sampled points 和 evaluation result 均为派生值，不作为第二份作者权威或 reopen 恢复依据。
- **精确状态：** `(0,0) → (3,4)` 得到 `regularCircle` 与 exact radius `5`；`(0,0) → (1,1)` 得到 `regularCircle` 与 structural `sqrt(2)`。坐标精确重合得到 `degenerateZeroRadius`、exact radius `0`，同时保留 circle EntityID、定义和引用，不删除圆，也不转换成 Point。
- **缺失引用：** 删除被引用点不 cascade-delete circle；原 typed reference 保留并产生 `missingReference`，不视为 degeneration。Same-label、new-EntityID 的点不重绑定。显式恢复 original EntityID 后，新 snapshot 可重新解析，旧 snapshot 保持原状态。
- **快照与历史：** Geometry semantic state 从当前 immutable snapshot 推导。一次 point move 形成一次内容历史；regular → degenerate → undo regular → redo degenerate 过程中 circle identity/definition 不变，状态重新计算，不依赖持久化 evaluation cache。
- **精确语义：** 零状态由 exact coordinate equality 判定；正半径由 exact coordinate difference 证明。不使用 global epsilon。
- **持久化闭环：** 已验证 regular、degenerate 和 dangling-reference reopen。degeneration edit 经 DocumentHistory、D04 admission、durable publication、receipt/acknowledge 后，由独立新进程 reopen 并重新推导状态；D04 opaque partition 和 required resource 按原契约保留。D01 identity/reference、D03 snapshot/freshness/publication 及 D04 admission/resave 边界无已知 friction。

主证据为 [D05 首片报告](D05-Geometry-Degeneracy-First-Slice.md)、[Geometry circle 实现](../02-Packages/Geometry/Sources/Geometry/GeometryObjects.swift)、[Geometry 身份测试](../02-Packages/Geometry/Tests/GeometryTests/GeometryIdentityTests.swift)、[GeometryPersistence history/reopen 测试](../02-Packages/Geometry/Tests/GeometryPersistenceTests/GeometryAdmissionTests.swift) 与 [D05 独立进程 probe](Document-Runtime-Reopen-Slice/Scripts/run_d05_circle_process_probe.sh)。本验证不声称超出既有 D03 publication contract 的硬件断电保证。

### 明确排除与后续冻结门槛

本次不验证：approximate coordinates、interval/error evidence、可触发的 `classificationUnknown`、`undefinedCoordinate` 或 operation-level `unsupported` fixture；ellipse/conic、line/ray、3D 等其他对象的退化；Canvas、Sampling、Plane integration、product UI/end-user interaction，以及通用 Geometry evaluator。上述未验证项不阻止当前精确圆纵切，但必须在相应能力进入实现或产品承诺前另行验证。

D05 仍未 `FROZEN`。后续 freeze review 至少要审查 approximate-coordinate classification 与 uncertainty evidence、其他几何退化族、消费者接纳规则、Sampling 交互、Plane/product integration，以及最终公共 result API/ABI。近似证据分类、新几何对象、新消费者和 Sampling 可作为扩展，前提是保留当前 authority、身份、缺失引用与 exact semantics 契约。

2026-11-24 已在隔离开发分支建立近似二维坐标接口原型：Geometry 保存 finite Binary64 representatives、unknown/known absolute error、numeric-editor/screen-drag/imported source、plane-Cartesian interpretation 与稳定 local slot；Geometry 通过 `GeometryScalarEvaluationCapability` 注入数值观察，Plane adapter 只消费代表值预览，圆状态仍为 `classificationUnknown`。GeometryPersistence v3 写近似载荷并继续读 v1/v2。该证据不改变上述 D05 exact-rational validated scope，也不表示误差传播、区间正/零证明、产品拖点、独立进程 reopen 或 D05 freeze 已完成。源码与测试记录见 [Geometry Design §4/§6/§7](../02-Packages/Geometry/Design.md) 与 [Plane 开发记录](../02-Packages/PlaneFeature/Development.md)。

以下变化要求重新评审 D05：自动删除 zero-radius circle；退化改变 EntityID；radius 成为独立可写 authority；renderer 决定数学状态；将 missing reference 当作 degeneration；same-name replacement 自动修复引用；或 global epsilon 改变 exact geometry semantics。

## D06 Sampling 请求、质量与能力注入纵切验证范围

2026-10-11 的显式曲线首片及独立评审支持将 D06 推进至 `VERTICAL_SLICE_VALIDATED`。本状态仅验证有限定义域二维显式实曲线 `y=f(x)`，输入为已接受的 `MathSemantics.Expr`；不表示 Sampling 的一般设计、完整数学保证或产品绘制已完成。

### 已验证范围

- **请求与依据：** `CurveSamplingRequest` 绑定 typed Expr、按 declaration identity 指定的自变量、有限定义域、调用方选择的 quality、有界 work budget 和 source identity/revision。结果 basis 另外绑定 evaluator revision。Cancellation 是 execution control，不属于数学请求身份。
- **求值能力与 Package 边界：** Sampling 通过窄 capability 执行 `Expr + identity bindings → scalar result/diagnostic`；不解析 Formula/LaTeX、不按显示名推断变量、不拥有 CAS，也不依赖 NumericalComputation 的实现。`RealScalarEvaluator` 是当前有限数值能力提供者，不冻结 NumericalComputation 的最终 contract。已验证依赖为 `NumericalComputation → MathSemantics`、`Sampling → MathSemantics`、`PlaneFeature → NumericalComputation + Sampling`；Sampling/NumericalComputation 不依赖 Formula、FormulaUI、Document、Canvas、ProductUI 或平台 UI。
- **结果与采样：** Result 保留 curve segments、terminal state、quality/provider provenance、request/evaluator basis、evaluation count、subdivision evidence 和 diagnostics。状态区分 completed、partial、cancelled、unsupported 与 evaluation failure/bounded termination，不压成单一成功/失败。确定性初始覆盖及 midpoint-deviation refinement 已验证 probe 与 emitted node 分离；在测试曲线上，更高 quality 可增加工作量。该估计不是 certified error bound、最终算法或 topology proof。
- **不连续点：** 若求值实际观测到 undefined，连接段必须断开，不跨该点连线，也不以巨大有限值伪造渐近线。`1/x` 在观测到 `x=0` 后形成两个 segment，并因最大深度返回 partial。该证据不保证发现未采样的 singularity。
- **预算、取消与新鲜度：** evaluation/subdivision/depth budget 和 cancellation 有界终止工作；预算或深度不足不会冒充 requested quality 已得到证明。PlaneFeature 对完整 basis 做 freshness 比较；source/Expr revision、source identity、variable identity、domain、quality、budget 或 evaluator revision 变化后，旧结果作为 stale 拒绝。Sampling result 不携带全局 `isCurrent`。
- **Plane 接纳与 D02：** 正式链路为 `MathSemantics.Expr → injected numerical capability → Sampling → SamplingResult → PlaneFeature basis acceptance`。Sampling 不修改 Plane state；接纳只证明 basis 匹配当前请求，不自动证明该结果适合任意绘制/导出用途，下游仍检查 terminal state 与 provenance。本切片只接收已接受 Expr；不存在 Formula string 到 Sampling 的路径，未完成 Formula 不会被自动采样，D02 权威边界保持。
- **性能证据：** 本机 Release benchmark 在 Apple Swift 6.4、macOS 27.2、arm64 上每项五次取中位数；证明已测 quality tier 的工作量、point/evaluation count 与近奇点成本可观测。它不证明跨平台性能、实时 FPS、最终延迟目标或最终采样效率。

### 已知限制与明确排除

当前 midpoint estimator 对尺度敏感；没有 certified error bound、interval/domain analysis、off-grid singularity 或窄特征发现完整性，也没有 topology guarantee。极端有限定义域还可能使插值计算溢出。这些限制不阻止上述 bounded architecture slice，但必须在未来质量承诺前处理或明确暴露。

本状态不验证 Formula realtime input、FunctionDefinitions、Canvas、background scheduling、implicit/parametric/polar curves、3D、Geometry curve Sampling、跨平台性能、最终 Sampling API/ABI 或最终 NumericalComputation API/ABI。Geometry circle Sampling 不是本次 Gate；未来 Geometry consumer 需分别定义 regular curve、degenerate single point 和 missing-reference 的接纳政策。

### 后续冻结门槛与重评条件

D06 不因此进入 `FROZEN`。Freeze review 仍须明确最终 request/result API、quality semantics、误差/证据 contract、topology/discontinuity guarantees、FunctionDefinitions 与 Geometry 集成、异步调度、消费者接纳规则、跨平台行为及公开 ABI 演进规则。

以下变化要求重新评审 D06：Sampling 开始解析 Formula/string；固定依赖某个 evaluator 实现；变量绑定改为 display-name matching；stale result 可覆盖新 request；budget/cancelled 被标为 completed；已观测 undefined 点被自动连线；quality 改变已知拓扑语义；result 移除 source/evaluator basis；或 Sampling 直接修改 Plane state。更强 estimator、interval/domain capability、新曲线类别、Geometry source、Canvas consumer 与额外 evaluator 可作为兼容扩展，前提是保持当前 request/capability/result/acceptance contract。

## D07 Sampling 与符号计算核心边界

本决策只冻结跨 Package 职责与数学语义原则。它不改变 D06 的显式曲线验证范围，不冻结 Sampling/CAS 的完整 API、ABI、字段、版本策略或全部条件求值规则。`Design.md` 中更宽的候选接口继续作为待验证设计，不能因本决策自动变成实现义务。

### 已确认原则

1. Sampling 通过少量统一公开入口提供采样能力；具体曲线算法留在 Sampling Package 内部并可替换。消费者依赖 request/result 与 facade，不依赖算法类型或插件注册表。
2. SymbolicComputation 保持同步、typed 数学内核。异步任务调度、生命周期、UI 交互与结果接纳由 PlaneFeature/App 组合层负责；内核只接受协作取消与有界计算上下文。
3. `Condition` 的唯一结构化数学表示是 `MathSemantics.Condition`。不使用 LaTeX 字符串、第二套 AST 或布尔字符串作为跨包语义协议。
4. `FunctionDefinition.condition` 表示该函数的输入域约束。CAS 的显式推理假设通过 CAS 操作上下文传入，不写入或修改函数定义域条件。
5. 函数定义域条件、表达式自身定义条件和 CAS 推导出的条件均须保留其来源。下游适配必须显式传入 Condition（包括 `nil`）；无法处理非空 Condition 时返回可观察的 unsupported/unknown/conditional 状态，不得静默删除。
6. 数值点值观察、有限采样与严格数学证明是不同证据等级。数值条件检查可以支撑数值绘图的逐点决策，但不能宣称证明整个区间连续、无奇异或具有给定拓扑。
7. 保持现有 Package 依赖方向，并遵循 D02 单一 committed mathematical authority、host-confirmed projection 与 stale-result rejection 边界。

### 当前证据与范围外事项

Sampling 现由 `SamplingEngine.sample` 作为公开执行 facade，`AdaptiveCurveSampler` 为内部实现；request（含显式 `domainCondition`, 包括 `nil`）和 evaluator revision 进入 basis，Plane 另以 FunctionDefinition identity/revision、generation 与 view basis 接纳结果。CAS 的同步 typed 内核通过 `SymbolicComputationContext` 接收函数域条件、独立调用假设、预算和协作取消；数值与符号条件结果均保留证据级别，未知条件不升级为证明。

此实现只是 D07 原则的第一阶段接口落地。完整 Sampling/CAS API/ABI、策略选择协议、质量/连续性证明、通用假设推理、CAS 求解完备性和多平台性能仍未冻结或实现。

以下内容不由本决策预先冻结：facade/API 的最终名称与完整签名、是否为每类任务增设 capability-discovery/assessment 入口、所有 CAS overload 的同步/异步桥接、全功能 Condition 定理证明、求解器完备性、采样误差/拓扑保证、策略选择 API、跨平台性能及未来后端 ABI。

### 重新评审触发条件

- Sampling 或 CAS 改为解析 Formula/LaTeX，或建立第二套数学 AST/Condition 真相。
- Sampling 直接依赖 Plane、FunctionDefinitions、NumericalComputation 或 SymbolicComputation 的实现类型，或由算法层接管 App/Plane 调度及 freshness。
- CAS 改为异步调度内核，或 Sampling/Canvas/App 被定义为数学语义权威。
- 函数域条件与调用者推理假设重新合并，或任何消费者可在不更新身份/revision 的情况下改变条件语义。
- 数值观测被升级为严格的全域定义、连续性、拓扑或等价性证明。
- 任何实现绕开 D02 的单一 committed authority、显式宿主接纳或 stale rejection 规则。

## D01 纵切验证范围与下一门槛

2026-10-10 独立评审确认，当前证据足以将 D01 推进到 `VERTICAL_SLICE_VALIDATED`。本状态只覆盖下列已验证纵切，不冻结最终 identity ABI、wire schema 或所有领域引用模型。

### 已验证范围

- **Stable owner + local identity：** Geometry 由 stable owner namespace 限定 owner-local `EntityID`；MathSemantics persistence integration 以 persisted scope owner 加 declaration-local key 建立声明对应关系。不要求全局 UUID namespace。
- **Runtime / persisted identity 分离：** opaque runtime identity、basis 与 live-instance freshness token 不进入 wire；restore 建立新的 runtime identity/basis/token。稳定的 owner-local `EntityID` 和 persisted declaration key 则按其角色编码，用于保持跨进程 correspondence。重复声明引用仍指向同一恢复后的 declaration；同名异声明不合并；missing/wrong references 明确失败。
- **Geometry reference lifecycle：** 已验证 typed reference resolution；删除目标后保留原引用并返回 `missingReference`；同文档复制显式 rewrite；跨文档闭合子图复制 rewrite；非闭合选择整体拒绝；目的文档可独立进程 reopen。
- **Ordinary cross-document copy policy：** 当前选择集必须自包含。存在选择集外的 live dependency 时拒绝整个复制。此首阶段政策不永久禁止未来 dependency closure、explicit external link 或 collaboration references；这些能力进入设计时须按其 owner、生命周期和冲突语义单独评审。
- **Evidence boundary：** Geometry 与 Document/Persistence 使用真实 Swift Package 类型；跨进程验证使用独立 producer/verifier。Semantic declaration reference codec/restore mapping 位于验证集成层，证明 correspondence 语义，不冻结生产 owner-key 生成政策或 persistence schema。

### 明确排除与后续冻结 blocker

以下不属于本次纵切已冻结内容，且保留在下一门槛评审中：

- stable owner identity 的最终生产 owner、生命周期及 owner-key 生成政策；
- identity compatibility / migration boundary 与最终 Document identity ABI；
- collaboration / conflict identity semantics（若产品需要）；
- live cross-document reference contract（若未来引入）；
- 未来多层 Geometry graph 的递归遍历、复制与缺失依赖政策；
- 全部领域 identity models 与 D04 version/unknown-content migration。

以下变化应重新评审 D01：去除 owner scope；name-based fallback binding；identity reuse 导致旧 reference 指向新对象；ordinary copy 默认建立 live cross-document reference；collaboration 改变 reference authority 或 lifecycle。

通常属于兼容扩展：新对象继续采用 owner-local typed references；新 domain 使用 stable-owner + local-key；persistence encoding 改变但 persisted correspondence semantics 保持。扩展仍须通过各自 Package、消费者及兼容性验证，不因本状态自动获得支持。

## D02 冻结契约与变更规则

冻结日期：2026-10-10。独立冻结候选评审已确认现有两类真实消费者足以固定以下 authority contract；本轮授权将评审结论写入事实源。主依据为上述 Notebook 与 Plane 正式 Package 消费者及其测试，历史 probe 只作研究背景。

### 冻结范围

1. 每个 use case 只有一个 committed mathematical authority。Formula 与 semantic/domain value 不允许长期独立双写，也不以后台双向同步维持两份权威。
2. **Source-first**：Formula 是作者源，Expr/Condition 是显式 interpretation 的派生结果；解释失败不破坏作者 Formula。Notebook 可按作者内容政策保留合法 incomplete Formula。
3. **Domain-first**：领域值是 committed authority，Formula 是 host-confirmed editing projection。semantic commit 必须通过显式 interpretation 和宿主所需的领域校验；编辑投影确认与领域提交是不同事件。
4. 合法 incomplete editing projection 可以留在活动编辑会话中，已提交领域值保持不变。这种瞬态分离不产生第二个 committed authority，也不能把尚未通过语义/领域校验的候选当作已提交领域值。
5. FormulaUI 只持有 host-confirmed Formula snapshot 及瞬态输入、选区和布局状态；它不是作者或领域 authority，不拥有内容历史，不解释数学意义。内容提交、Undo/Redo 与领域/文档历史由 host 负责。
6. Formula → Expr/Condition 是显式单向语义派生边界。Expr/Condition → Formula 不承诺恢复作者原文、分组或记法选择；future `projectNotation` 只能产生显式、可能有损的 projection，不能宣称是作者源的逆运算。

### Projection 最小政策

- Domain-first Formula projection 由 host 显式提供并确认。作为匹配投影使用时，它必须能与当前 committed domain value 在明确的解释环境下建立可验证的一致关系；当前 Plane 首片在打开及外部替换时检查 interpretation 结果与 committed Expr 的结构相等。
- 活动编辑候选可以暂时不匹配 committed value，但必须保持未提交候选身份，并按前述分离政策处理；不能冒充匹配投影或成为第二个领域权威。
- D02 不要求 projection 必须持久化，不承诺仅凭 Expr 无损重建 Formula。当前 Plane 证据仅覆盖会话内投影和显式匹配投影的安装，未覆盖进程重启。
- Persistence attachment、缺少投影时的 reopen 行为及是否使用未来 `projectNotation`，由 D03/D04 或具体 consumer 决定；这些方案必须保持本节的权威关系，具体存储格式不在本次冻结范围。

### Freshness 职责

| 依据 | 冻结的职责 | 所有者边界 |
|---|---|---|
| FormulaBasis | Formula structure、edit、position/source mapping freshness；旧结构依据不能冒充当前 Formula | Formula 提供并校验，FormulaUI 消费 |
| ScopeBasis | semantic interpretation environment freshness；作用域变化使旧解释及来源结果失效 | MathSemantics/interpretation 与 host |
| domain/document revision | host commit freshness；旧 proposal 不得覆盖新领域/文档值 | host/domain/Document；FormulaUI 不需要知道 domain revision |

这里冻结职责及 stale 拒绝语义，不冻结 token 编码或生成实现。

### 明确排除与外部决策

D02 架构冻结不冻结 Formula/FormulaUI Swift API spelling、ABI、FormulaNode enum final shape、wire schema、codec、Persistence format、Matrix/Cases、FunctionDefinitions schema、Condition domain fields，以及 collaborative editing/conflict merge。公共 API 继续保持 DRAFT；新增能力仍须经过各自 capability gate。

D03 负责 Document runtime representation、snapshot/history/persistence 边界与实际 reopen 接线；D04 负责版本、unknown content、兼容及迁移。FunctionDefinitions 的参数、Condition、range 和函数身份属于领域能力；未来将相关 Expr/Condition 作为一个领域候选原子校验、提交，不改变本决策的单一权威原则。上述能力尚未完成，不阻塞本次 authority contract 冻结，也不因本次冻结变成已验证能力。

### 要求 REOPENED 的变化

- Formula 与 semantic/domain value 同时成为独立 committed writable truth。
- 引入后台双向同步来维持 Formula 与 semantic/domain value。
- FormulaUI 成为独立 author/history authority。
- `projectNotation` 或 restore 被定义为无损恢复原作者 Formula。
- 新 consumer 引入无法归入 source-first/domain-first 的 authority policy。
- Collaborative editing 改变 single committed authority 的语义。

触发重开时须记录变化原因、受影响消费者和所需验证，重新评审后才能改变 authority contract。

### 不要求重开的兼容扩展

增加 Formula/MathSemantics node、改变 FormulaBasis 内部实现、增加显式有损 `projectNotation`、新增 persistence projection attachment，或新 consumer 使用现有两种 authority policy，本身不要求重开 D02；前提是仍保持本节的权威、freshness、投影和提交边界。它们仍需各自的 API、消费者兼容与存储迁移评审；若同时触及上述重开条件，则必须重开。

## 文档与自动检查规则

1. JSON 只保存 ID、标题和状态；本表保存状态的人类视图与门槛，详细契约仍归各 Package 的设计入口。
2. 其他文档引用 Dxx 时，写决策主题或证据链接，不复制状态标签。
3. 历史轮次中出现的“待实验/未验证”等表述仅描述当时快照；若与本表冲突，以本表为准，并应把冲突改成当前未决问题的准确范围。
4. 运行 `python3 scripts/check_architecture_decision_status.py` 检查状态枚举、决策 ID 唯一性、跨文档引用和重复状态声明。
