# Notebook Status

状态：**DRAFT / 2026-11-06 已在工作空间/Audio 后端上增加页面所属的通用 Canvas 值模型，并推进 Plane 嵌入资源恢复。页面可持久化统一身份/变换/层级/分组对象及文字、Formula、样式笔迹、基础图形、媒体引用、计算器实例引用、表格和思维导图载荷；页面与手写数据提供坐标变换、变换/复制/分组/擦除/结构编辑候选，支持多对象“复制并变换”与“整组复制”单一候选；z-index 可按稳定对象 ID 修改且不改变对象顺序或空间/内容状态，更大值表示更高视觉层，同值顺序由宿主决定；Notebook 另提供按变换后 unit-square frame 返回 page-order hit candidates 的几何查询，不选择 topmost 或做内容路径 hit test。Document history 与 workspace archive/file store 承载不可变画布编辑。Notebook SwiftPM 当前通过 91 项测试，其中 public-import 集成用例不使用 `@testable`，覆盖公开目录创建、加载与状态观察、画布文字编辑、笔迹局部擦除及分段身份/元数据保存恢复、DocumentHistory 提交、精确快照保存、重开及模块恢复；Scenario A 闭环测试覆盖 Formula-owned 编辑、笔迹局部擦除、文字/图形编辑、DocumentHistory 撤销/重做和文件存储重开；Scenario B 闭环测试覆盖多页内容、页面复制/重排/删除、共享资源身份、undo/redo 与重新打开；旧版工作区/快照迁移保留文档与内容身份，下一次提交保存时写出 version 2。macOS App `eMathicaTests` 的最近完整运行通过 47 项，Plane App source-identity-checked harness 本轮通过 13 项（覆盖 immutable versions、explicit/parametric/polar typed definitions、revision-coordinated insertion/update、undo/redo、conflict cleanup 与 workspace reload sampling）；iOS Simulator 编译、前端 API 覆盖、design-set 和 diff 检查亦已通过。公共 embedded-media provider 与 App byte store 已接通；App byte store 的 image、PDF、audio、video 版本化字节导入/恢复/类型校验已通过 source-identity-checked harness；linked file/webpage 的 opaque-reference 与 permission-lease contract 及 App `NotebookMediaLinkFileStore` 已接通；文件 bookmark 创建时在权限作用域内验证源文件，permission picker、解码和呈现仍由未来平台宿主负责，资源键拒绝 URL 与绝对路径；全局多工作区保留索引仍由宿主维护。Plane viewport/reference adapter 与 Audio library adapter 已在 App catalog 注册；App 默认 composition 现在使用 `PlaneNotebookFunctionFileStore` 保存 Plane typed function immutable versions，并提供 `loadPlaneModule(_:)` 恢复精确版本。独立 Plane authoring host 的 `AuthoringObjectIdentity` 尚未自动映射到 Document `EntityID`，`PlaneNotebookPersistenceCoordinator` 已协调插入/更新、exact-snapshot 发布、undo/redo 与冲突清理。Notebook loaded input 可由 App-owned sampling session 交给 PlaneFeature live sampling coordinator，采样策略与 evaluator capability 由宿主提供。**

## Current Stage

- 2026-11-07 统一线：macOS App 装配 Audio 与 Plane 后端；Notebook SwiftPM 91 项通过。旧分支的 iOS 构建记录是历史证据，当前统一 App Scheme 只有 macOS 目标。Plane v1 归档明确拒绝超出原有 wire subset 的 Expr；无 Notebook 产品导航。

- `NotebookWorkspace`、`NotebookPage`、`NotebookModuleInstance` 和数据依赖是不可变、可验证的公开值；支持结构化新建、复制、重命名、移动、排序、替换和删除候选操作；模块跨页移动会同步移动所有引用该实例的画布窗口，保持同页放置不变量；模块删除会同步删除其窗口并报告资源清理候选。`NotebookWorkspaceChangeSet` 可按稳定 ID 比较同一 Notebook 的两版工作空间；`NotebookWorkspaceChangeRecord` 将变更集绑定到已提交的 Document/Notebook 修订转换，供宿主持久化审计日志。
- `NotebookModuleCatalog` 由宿主显式提供，无全局注册表；公开能力发现、适配器创建/校验、对象与资源引用的一对一解析、逐实例与逐页异步加载/释放、带显式保留策略的页面切换、状态流和领域适配器共享引用复制/独立复制校验。页面批量加载按保存顺序返回每个实例的独立结果；页面释放按实例返回 delegated 或 ignored 状态，并区分 provider 未注册与 release capability 缺失；页面 transition 在取消时保留上一页 session，并按显式策略处理非取消目标结果。共享复制需声明 `.sharedReferenceCopy`；独立复制由适配器产生。新增依赖边前，宿主可用 catalog 确认 consumer adapter 声明 `.dependencies`；未知 provider 在校验、加载和状态流中均有显式诊断/不可用状态；缺失、未知、角色不匹配、重复或多余的对象/资源解析结果会明确返回 unavailable。加载采用合作式取消；若取消发生在适配器返回后，catalog 丢弃迟到结果并在适配器声明释放能力时释放实例。Notebook 当前 **91 项** Swift Testing 通过；其中仅使用 `import Notebook` 的 public-import 集成测试覆盖前端创建、编辑、观察、保存与恢复路径。
- **主机生命周期边界：**catalog 提供按页面加载/释放和显式策略的 transition 编排；宿主选择保留上一页或在目标加载尝试后请求释放。catalog 不改变可见 UI 页，也不管理跨转场的缓存策略。`NotebookCanvasObject` 的 transform/z-index 是嵌入窗口唯一页面几何权威；`NotebookModuleInstance.layout` 只验证、往返存储与复制，不被解释为页面几何。
- `NotebookWorkspaceArchive` 以 version-2 编码 workspace/snapshot JSON，并在解码时迁移 version-1 值（包括无 canvas 的旧页面）；下一次已提交保存写出 version 2，保留 Document/Notebook/page/object identity 和 revision 语义。Content 与 handwriting 独立 archive 仍为 version 1。`NotebookWorkspaceFileStore` 支持宿主给定 URL 下的 create-only 临时文件发布、revision 与完整 expected snapshot 一致性检查后原子替换、重载、复制和受身份/revision 保护的删除。create-only 目标碰撞不会覆盖已有 snapshot；mutating adapter calls 通过持久 BSD `flock` sidecar 在同一本地 URL 的独立 store 实例间协调，绕过 adapter 的写入、文件系统锁语义及 fsync durability 不在保证范围。
- `NotebookContentArchive` 编解码有界 version-1 committed `NotebookSnapshot`；保留 Document ID/revision、Formula 作者记法与 block ID，解码重建运行时 FormulaBasis。NotebookContent 的 Codable 解码也会校验重复 block ID。
- Notebook 生产 target 只依赖 DocumentModel/Formula；宿主使用 DocumentRuntime 的 `DocumentHistory<NotebookWorkspace>` 管理快照、revision、undo/redo。App target 链接 DocumentRuntime 并提供专用 `AudioNotebookPersistenceCoordinator`：单 Audio library 更新先发布新不可变版本，再将其引用写入准确基础快照的下一 Notebook revision；失败时清理未引用版本。其可见提交和冲突路径由 App 测试覆盖；多领域事务、崩溃 durability 和跨进程 CAS 仍由共享 host persistence service 解决。
- 手写笔迹/样本可独立编码；识别 Provider 契约含状态流、取消、候选和 unavailable 状态。当前没有识别模型；unavailable provider 的终止状态事件和无活动任务取消已测试。Provider 可返回可选 Formula 结构；候选只有绑定确认值后才能交给现有 Formula 表达式解释器。Plain expression source 不会在 Notebook 中解析成 Formula，也没有连接 MathInput 输入体验。
- 旧版 MathAnalysisAI Notebook 的恢复源码已完成只读审查：借鉴稳定块身份、结构化校验、受限编辑、revision/undo、个人副本隔离和人工确认 AI 建议等模式；没有复制旧代码，也未运行旧版测试。
- 工作空间与存储测试是本地 macOS SwiftPM 测试，不是 App 实窗或平台持久化验证。
- eMathica App target's backend-only `AudioNotebookBackendComposition(libraryRootURL:)` registers App-owned `PlaneNotebookModuleAdapter` and `AudioNotebookModuleAdapter` in a catalog backed by versioned Audio and Plane stores. Plane persists typed explicit/parametric/polar function definitions and math viewport ranges separately from host viewport size; Audio loads immutable `AudioLibrarySnapshot` versions and retains old references. Both adapters expose bounded lifecycle state streams. `AudioNotebookPersistenceCoordinator` and `PlaneNotebookPersistenceCoordinator` each commit their owning resource reference through exact workspace snapshots with undo/redo; there is no cross-domain transaction. Focused Plane host tests cover registration, viewport save/restore, typed resource/version restoration, conflict cleanup, workspace archive/load, sampling and shared-copy page identity remapping. No view consumes the environment value. Workspace save/delete coordinate independent file-store instances through a persistent BSD `flock` sidecar; a two-store actor race and separate-process lock blocking/release test pass, but a two-process `NotebookWorkspaceFileStore` revision race and fsync durability remain unverified. Data/Space adapters, general multi-domain coordination and UI remain unimplemented.
- Plane loads are tokenized per module instance: a newer load supersedes an older resolver request, and release invalidates pending loads. Deterministic regressions verify that neither stale completion can replace newer function inputs or resurrect a released session. The App default resolves typed values from its immutable Plane function resource store. The standalone Plane authoring host still needs a durable identity-to-Document-`EntityID` bridge.

## Completed

- Page-owned free canvas values for text, Formula, handwriting, shapes, embedded media references, calculator windows, tables and mind maps; stable identity, transforms, z-order, groups, backgrounds/grid, immutable edits, and mixed-canvas archive/file reopen are covered by package tests.
- Single-candidate selection duplication with page-pivot scale/rotation/translation, leaving source objects unchanged.

- Page-owned free canvas values for text, Formula, handwriting, shapes, embedded media references, calculator windows, tables and mind maps; stable identity, transforms, z-order, groups, backgrounds/grid, immutable edits, and mixed-canvas archive/file reopen are covered by package tests.
- Host-owned embedded Plane and Audio adapters are registered together. Audio uses its versioned App store; Plane defaults to an App-owned versioned typed-function store and restores exact resources through `loadPlaneModule(_:)`, with injected Document resolution still available.
- Scenario A now has one package-level regression covering Formula-owned editing, ink erase, text/shape edits, Document history undo/redo and file-backed reopen. Scenario B has a package regression for multi-page copy/reorder/delete, nested identity remapping, shared resource retention, undo/redo and persisted reopen. Scenario C's App integration regression restores both module instances from the decoded workspace snapshot, resolves their saved references, and checks the Plane input through its sampler. The current Plane adapter/persistence harness passes 13 tests, including default resource-backed insertion/update, undo/redo and exact-snapshot conflict cleanup.

- Immutable workspace/page/module instance/dependency values, identity-preserving structural edit candidates, and deterministic stable-ID change sets and follow-source dependency routing with bounded subscriber streams and resynchronization.
- Module catalog and fake-adapter coverage for creation, load, unavailable, state event, and adapter-owned independent copy.
- Cooperative catalog load cancellation, including rejection of a late success and release when the adapter supports on-demand release.
- Versioned workspace and committed-snapshot value archive; bounded local snapshot file adapter with revision conflict handling and create-only collision preservation.
- Formula-block content archive with Document identity/revision preservation, author-notation roundtrip, fresh runtime Formula bases on decode, and duplicate-block validation during direct Codable decode.
- DocumentSnapshot typed alias and tested host-side DocumentHistory<NotebookWorkspace> commit/undo/redo/stale revision behavior.
- Raw stroke archive, no-model recognition provider, and candidate-bound confirmation source.
- Read-only audit of recovered MathAnalysisAI Notebook source and sample documents; no code reuse claimed.
- Notebook frontend API contract synchronized with implemented API and explicit limitations.
- App host integration for the Audio library module type and versioned file-backed resource provider (implementation and tests reside in the App target, not the Notebook package).
- Specialized App coordinator that commits an Audio library version update through its containing Notebook snapshot and persists undo/redo revisions; exact-snapshot conflicts preserve external content and clean the unused Audio version.

## Developing

- General host composition that resolves authoritative Document entities/resources and atomically commits workspace plus domain-object candidates; Audio and Plane each have specialized revision coordinators, but no cross-domain transaction exists.
- A host page-session owner or equivalent policy coordinating catalog page-batch load/release during page activation; the catalog now provides page-scoped operations, but no eviction/retention policy is defined.
- Production adapters for Data and Space; automatic bridge from standalone Plane authoring identity into the Plane function store. The loaded Plane input already connects to PlaneFeature's live sampling coordinator through an App-owned embedded session.
- Cross-process safe file coordination, fsync-qualified save receipt, handwriting file storage, and migrations for future Content/handwriting archive schema changes.
- Actual recognition Provider implementation remains unavailable by objective; do not fabricate output or fetch/train a model.

## Blocked

- No implementation blocker. MathInput authority files and the referenced Generator schema are absent from this checkout; formula candidate parsing/integration and parser-specific status metadata cannot be asserted here.
- The recovered MathAnalysisAI Git object database is incomplete. Source-file audit evidence is available, but repository-wide history and old-version tests are not verified.

## Next

- Define the host's real Document transaction and save-publication adapter when the authoritative typed partition contract is available.
- Implement and test module adapters through the host's public package interfaces; do not import module internals into Notebook.
- Add handwriting/task-event tests when a deterministic fake Provider implementation is introduced.
