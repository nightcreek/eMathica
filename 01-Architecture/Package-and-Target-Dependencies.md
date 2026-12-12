# Package 与 Target 依赖图

状态：DRAFT。现有清单为 26 项（含 DataFeature 与 MathKeyboard 前端）；15 包为旧工作基线；下表是允许直接依赖的候选上限，不要求每个包实际导入全部列项。新增边必须补充消费者、公开类型和替代方案。实际 SwiftPM/build 验证现覆盖 MathSemantics、Formula、FormulaUI/FormulaUIApple、MathKeyboard，以及 Document、Notebook、NotebookUI、PlaneFeature 和 Persistence 的受限首片；其余候选依赖仍未验证。

2026-10-23 Data 首片已在 macOS App host 接入 DataFeature、DataAnalysis、DocumentModel、DocumentRuntime 与 Persistence；DataFeature Package 自身只依赖 DataAnalysis。App 宿主持有 DataDocumentStore，负责 DocumentHistory、`.emathica` 文件面板和发布候选。此为纵切候选实现，不代表全平台文件类型注册、通用保存 API 或 Data 功能完成。

箭头 `A → B` 表示 A 可以导入 B 的指定公开 product；不表示 B 调用 A，也不表示数据只能单向流动。

| Package | 允许的直接内部源码依赖 |
|---|---|
| MathSemantics | 无内部 Package 依赖 |
| Formula | MathSemantics |
| FormulaUI | Formula |
| MathKeyboard | FormulaUI |
| Geometry | MathSemantics |
| FunctionDefinitions | MathSemantics |
| Modeling | MathSemantics |
| DataAnalysis | MathSemantics |
| DataFeature | Document, DataAnalysis, MathSemantics, FunctionDefinitions, NumericalComputation, Formula, FormulaUI, Canvas, ProductUI |
| ModelingFeature | Document, Modeling, Geometry, FunctionDefinitions, NumericalComputation, Sampling, Canvas, ProductUI |
| AudioCreation | FunctionDefinitions |
| AudioPlayback | 无内部 Package 依赖；宿主适配固定PCM |
| AudioFeature | Document, AudioCreation, AudioPlayback, FunctionDefinitions, Geometry, NumericalComputation, Canvas, ProductUI |
| SymbolicComputation | MathSemantics |
| NumericalComputation | MathSemantics |
| Sampling | MathSemantics, Geometry |
| Document | 无内部 Package 依赖 |
| Canvas | 无内部 Package 依赖；由宿主适配后端数据 |
| Persistence | Document |
| Export | Document |
| Notebook | Document（仅Model）, Formula |
| NotebookUI | Notebook, FormulaUI, Canvas, ProductUI |
| Recognition | Formula |
| PlaneFeature | Document, MathSemantics, FunctionDefinitions, Formula, FormulaUI, Geometry, SymbolicComputation, NumericalComputation, Sampling, Canvas, ProductUI |
| SpaceFeature | Document, MathSemantics, FunctionDefinitions, Formula, FormulaUI, MathKeyboard (Apple input integration only), Geometry, NumericalComputation, Sampling, Canvas, ProductUI |
| ProductUI | 无内部 Package 依赖 |

2026-10-26 implementation alignment: SpaceFeature's core target now directly depends on Sampling to reuse its public `SamplingCancellation` primitive for Space's existing synchronous preview loops. This dependency does not imply adoption of the two-dimensional curve sampling API for Space's three-dimensional objects; curve and surface result contracts remain as recorded in SpaceFeature Status.

上表是逻辑 Package 级依赖上限，不表示 Feature 内每个 target 都可导入全部依赖。首个高扇出验证候选为 Plane：

实际 target 依赖已局部验证：MathSemantics 为无内部依赖的独立 SwiftPM Package；Formula `Formula` target → MathSemantics；FormulaUI `FormulaUI` core target → Formula；同一 Package 的 `FormulaUIApple` product/target → FormulaUI core target；Geometry `Geometry` target → MathSemantics。Geometry 的 Document `EntityID` 特化、owner mapping 与 codec 组合只存在于验证宿主；Geometry 不依赖 Document，Persistence 不依赖 Geometry。FormulaUIAppleTests 与 FormulaTests 的额外直接依赖用于构造 fixture/断言公开语义值。Apple adapter target 不新增第 26 个逻辑 Package；FormulaUI core 与 Formula 中没有 CoreText、CoreGraphics 或 AppKit/UIKit import。该证据只覆盖这些 Package，不改变其余候选上限。

Notebook 首片的真实 target 依赖为 `Notebook → DocumentModel + Formula`；DocumentRuntime 的 commit/history 不进入 Notebook。NotebookUI 生产 target 仅依赖 `Notebook + FormulaUI`，没有 DocumentRuntime 写入口；其 integration test target 额外依赖 DocumentModel/DocumentRuntime、Formula 与 MathSemantics，以 test-only host 验证 Notebook candidate → Document commit → FormulaUI reply 的纵切。NotebookUI 内没有平台 SDK 或 Document write capability。

PlaneFeature has a real SwiftPM target with direct dependencies on `DocumentModel`, `DocumentRuntime`, `Formula`, `FormulaUI`, `FunctionDefinitions`, `MathSemantics`, `NumericalComputation`, `Sampling`, and `CanvasCore`. Its bounded consumers include Formula→Expr, Formula→accepted single-parameter FunctionDefinition→D06 explicit-curve Sampling→Plane result acceptance, and Plane-selected curve state→CanvasCore read-only presentation. `NumericalComputation` and `Sampling` are independent SwiftPM packages, each depending only on `MathSemantics`; Sampling receives evaluator capability by injection and does not import NumericalComputation, Document, Formula, FormulaUI, or Canvas. PlaneFeature composes Formula host resolutions with D06 requests and accepts only results whose source, Expr, binding, domain, quality, budget, and evaluator revision match before creating Canvas presentation values. `PlaneFeatureApple` additionally composes the `MathKeyboard` and `MathKeyboardApple` products as a UI/input frontend; the keyboard emits typed user intents through FormulaUI and owns no Formula, history, or Plane state. SpaceFeature follows the same direction: only its Apple integration target imports `MathKeyboard` / `MathKeyboardApple`, routes intents through its FormulaUI authoring host, and uses `FormulaUIApple` for formula layout and drawing. Core SpaceFeature and math packages remain platform and keyboard independent. CanvasCore has no product package dependency; CanvasApple depends only on CanvasCore and Apple CoreGraphics/CoreText system frameworks. Neither Canvas target imports PlaneFeature, Sampling, Formula, Document, nor domain packages. The proposed future `PlaneFeatureCore` / `PlaneFeatureIntegration` target split remains unvalidated.

Persistence 首片已有正式 `Persistence` target → `DocumentModel`，提供低层 archive 与 injected typed codec，不依赖 DocumentRuntime 或领域包。真实 Notebook/Expr codecs、A/B/C host compositions 和磁盘 reopen/性能驱动位于 `03-Validation/Document-Runtime-Reopen-Slice`；它们不是新的产品 Package 或冻结的存储 schema。DocumentRuntime 仅新增从恢复 snapshot 启动空历史的入口。

| Target | 允许的依赖 | 禁止边界 |
|---|---|---|
| `PlaneFeatureCore` | 本 Feature 的 use-case/capability contracts，以及实际用例签名不可避免的 provider-owned 窄 model/contract products（例如只读 Document model、Geometry definition）；逐项声明 | 不依赖 provider runtime/algorithm/device implementation，不复制一套影子数学 DTO，也不依赖 Integration |
| `PlaneFeatureIntegration` | `PlaneFeatureCore`、Document runtime 与首个切片实际需要的 MathSemantics、FunctionDefinitions、Formula、Geometry、SymbolicComputation、NumericalComputation、Sampling、Canvas、ProductUI implementation targets | 不暴露动态 service locator，不把完整 provider 或任意文档写能力泄漏给 Core |

由 SwiftPM `Package.swift` 为每个 target 声明最小依赖，让 Core 中对 GeometryAlgorithms、SamplingRuntime 等实现 target 的直接 import 无法编译；若用例必须传播 provider 的权威值，应依赖其窄 model/contract target，不能为追求“零 import”复制第二套表达。仅在开发模型指令里写禁止依赖不构成门禁。该拆分是 target 候选，须在真实源码仓库中实测依赖闭包、编译时间和调用复杂度。

## 首批三包

```mermaid
flowchart TD
  FU[FormulaUI Package] --> F[Formula Package public contract]
  F --> MS[MathSemantics Package]
  GA[Geometry / Algorithms] --> GD[Geometry / Definitions]
  GD --> MS
  GA --> MS
```

图表示 Package 源码依赖方向：FormulaUI 只依赖 Formula 的公开 typed value、结构位置/编辑契约；Formula 依赖 MathSemantics 的公开语义值。Formula 内的 Notation、Editing、Interpretation，以及 FormulaUI 内的 Layout、Presentation、Input，是包内逻辑职责候选，不因此成为跨 Package target/product 依赖。它们不要求现在拆建 targets。Geometry 的 Definitions/Algorithms 同样可以先是内部模块；点、线、圆在包内细分，仍通过 `geo.*` 使用。

MathSemantics 内 Model 不依赖 Validation/Traversal；后两者依赖 Model。Formula 仅提供 Notation/Editing/Interpretation；布局和平台输入归独立 FormulaUI，FormulaUI 消费 Formula 的公开包级契约，接口见[FormulaUI设计](../02-Packages/FormulaUI/Design.md)。

## 首批其余十二包的历史约束

- Document 的 Model 是只读值及记录边界；Transactions/Sessions/History 可以依赖 Model，不反向。D03 已通过真实 typed payload reopen、快照共存、macOS/Linux core 与 publication validation，确认 known-active runtime 采用 immutable typed values、Persistence/domain codec 负责序列化的受限纵切方向；正式 partition API、wire schema、生产 publication adapter 和全平台 durability 仍未冻结。状态与范围以[架构决策状态表](../03-Validation/Architecture-Decision-Status.md)为准，不能用任意字典代替设计。
- Canvas 是独立前端显示包，Model/Presentation/平台targets均不导入产品算法或Document。宿主组合目标负责后端到Canvas的只读适配；显示投影不等于数学投影或几何求解。详见[Canvas详细设计](../02-Packages/Canvas/Design.md)。
- Notebook 是独立内容后端，前端已移出为独立 NotebookUI。Notebook → DocumentModel/Formula，不导入计算或显示包；Document 不反向依赖 Notebook。
- Persistence → Document 的快照模型。领域编码能力由宿主显式注入；Persistence 不必导入每个领域包。Export 同样消费一致快照与导出能力，不从屏幕缓存推断数学内容。
- Recognition → Formula 仅用于书写候选的语义适配目标；推理核心与平台后端分开，输出不自动提交 Formula 或 Document。
- ProductUI 仅拥有产品样式与通用交互控件。领域专用视图归 Feature；FormulaUI 的样式由宿主值配置接入，不能把平台显示放回 Formula。
- Sampling 直接依赖 MathSemantics；几何采样适配目标可依赖 Geometry。通过自身端口取得外部计算能力，不导入两个计算包。

包内 target 可见性、公开签名引用类型、实际传递闭包都需要单独检查。把反向依赖藏在全局对象、回调或启动时注册里，仍属于边界违规。

## App 组合边界

App 是最外层启动与平台装配入口，不计入现行 26 个 Package。每个高扇出产品场景的 provider 选择和 adapter 集中在对应 Feature Integration target；App 只选择这些已组合入口，并连接文件选择、窗口/导航和平台生命周期。这样可避免 App 随全部领域增长为新的 God composition root。App 内不得保存数学、文档或结果选择的第二份业务状态，也不得提供可动态查询任意服务的全局容器。

**2026-10-12 macOS App 首次 package 接入实况：** 当时 `eMathica/eMathica.xcodeproj` 的 App target 仅直接依赖本地 SwiftPM product `PlaneFeatureApple`；这是历史快照。2026-10-14 的当前 Xcode 配置还直接链接 `PlaneFeature`、`MathSemantics` 和 `SymbolicComputation`，以提供带来源依据的 CAS 候选动作；`MathKeyboard` 直接依赖支持 App-owned Debug playground 的模块导入。Sampling 仍经 `PlaneFeature` 的真实 Plane 消费链调用。`PlaneCompositionView` 保有 `PlaneRealtimePlotModel` 生命周期并挂载 `PlaneRealtimePlotView`；CAS helper 接收已接受的 `PlaneFunctionDownstreamInput`，返回绑定到 FunctionDefinition identity/revision 的 typed candidate，不回写 Formula。Sampling 定义由 `Sampling` 消费，视口质量依据是平台无关值，再由 Plane 转为 Canvas presentation。App 没有 Validation package/source 边，也没有复制 package 实现。当前 `ProductUI` 只有 Design 文档、没有可消费 SwiftPM product，因此未接入。macOS App 与 Plane Apple consumer deployment target 均为 macOS 14.0。自动化及运行边界见 [macOS App composition](../eMathica/README.md) 与[集成报告](../03-Validation/Sampling-and-CAS-Integration-2026-10-14.md)。

运行时回调不等于源码反向依赖：例如 Sampling 声明求值端口，App 适配器实现端口并调用 NumericalComputation。注入的是有范围和生命周期的能力，不是可访问整个文档与全部服务的万能上下文。

Document 的两 target 边界与实际消费方式见 [Document 详细设计](../02-Packages/Document/Design.md)。文中的 DocumentModel/DocumentRuntime 是同一 Package 内部目标，不是恢复旧版双包结构。


**2026-10-26 Space document host target evidence:** `SpaceFeatureApple` depends on `DocumentModel`, `DocumentRuntime`, `GeometryPersistence`, Canvas and its math/UI packages, but no longer imports `Persistence` or `PersistenceFileSystem`. `eMathica` directly links `Persistence` and `PersistenceFileSystem` for `MacSpaceDocumentHost`; the host maps `DocumentPartitionPayload` to the archive-facing Persistence payload and delegates to the existing durable publisher. Save receipt ownership remains DocumentRuntime; no reverse dependency was introduced. See [Space host-port proposal and implementation record](../03-Validation/Space-Document-Host-Port-Proposal.md) and [App composition](../eMathica/README.md). This bounded integration does not change D03 status or freeze the archive schema.
