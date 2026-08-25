# Stub / Legacy / Duplicate Audit

按风险排序。

## P1. Plane 主路径存在 legacy 与 semantic 双轨并行

所属模块：Plane / Preview / HitTest

证据：

- `eMathica/eMathica/CalculatorModules/Plane/Views/PlaneObjectRendererView.swift`
  - explicitY / explicitX 仍调用 `PlaneLegacyExplicitSampling`
- `eMathica/eMathica/CoreHome/Preview/ProjectPreviewRenderer.swift`
  - 同时保留 `legacyAlgebraSegments(...)` 与 fallback semantic sampling
- `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneFallbackSamplingService.swift`
  - 新语义路径真实存在

风险：

- 同一对象在 committed render、preview、hit test、draft preview 可能走不同采样逻辑
- bug 修复需要多处同步，容易出现“画出来了但点不中”或“主页缩略图与画布不一致”

是否阻止下一等级：

- 是。它直接阻止 Plane explicit function 从 L3 进入更稳定的 L4

## P1. DocumentKit 正式 package manager 仍是占位

所属模块：Project / Document system

证据：

- `SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/ProjectFileManagerPlaceholder.swift:3-5`

风险：

- 文档层宣称的 package 结构与实际运行存储实现分裂
- migration、损坏恢复、未知字段策略无法收口到统一基础设施

是否阻止下一等级：

- 是。它阻止 `.emathica` 文件格式从 L2/L3 进入 L4

## P1. Plugin system 只有协议和 manifest，没有真实运行时

所属模块：PluginSystem

证据：

- `PluginManifest.swift`
- `PluginProtocol.swift`
- `PluginResult.swift`
- `PluginPlaceholder.swift`

风险：

- 容易被误判为“插件系统已开工很多”，但实际上 discovery/load/unload/permission/version/install 都没有主路径

是否阻止下一等级：

- 是。当前整体只能判 L1

## P1. DefaultWorkspaceModuleProvider 为多个规划模块提供 noop 主路径

所属模块：Data / Modeling / Music / Notes

证据：

- `eMathica/eMathica/CalculatorModules/DefaultWorkspaceModuleProvider.swift`
- `NoopCommandHandler`
- 对应 placeholder views

风险：

- 有页面入口，但无真实命令链路与对象模型
- 容易被 UI 存在感误判为“已部分实现”

是否阻止下一等级：

- 是。当前这些模块最多 L1

## P2. WorkspaceKit 与数学语义桥接边界不清

所属模块：WorkspaceKit / MathInput / MathCore

证据：

- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/StructuredInput/MathNodeSemanticLowering.swift`

风险：

- structured input 到 `Expr` 的 lowering 不在 MathInputCore，也不在 MathCore
- 使 workspace 成为数学语义桥接的强依赖宿主，不利于 Notebook/Collector/未来平台复用

是否阻止下一等级：

- 部分阻止。当前不阻止 L3，可明显阻止大规模模块复用与 L4 收敛

## P2. Preview 实现集中在单大文件内且存在重复声明

所属模块：CoreHome / Preview

证据：

- `ProjectPreviewRenderer.swift` 中 `enum ProjectPreviewRenderer` 出现在两处（`rg` 命中行 9 与 919）

风险：

- 维护成本高，容易形成隐藏扩展或重复实现判断困难

是否阻止下一等级：

- 中等阻止。更偏工程可维护性问题

## P2. GeometryPresentationResolver 默认实现是 no-op fallback

所属模块：WorkspaceKit

证据：

- `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Shared/PlaneGeometryStubs.swift:17-28`

风险：

- provider 未提供 richer implementation 时，workspace 只能得到空几何解析
- 该 fallback 本身不是 bug，但它证明共享层提供的是骨架而非完整几何实现

是否阻止下一等级：

- 仅对未实现模块阻塞明显

## P2. Space provider 仍大量返回空能力

所属模块：Space

证据：

- `SpaceWorkspaceModuleProvider.swift`
  - `buildExpression` 仅包装 display text
  - `makeDraftMathObject` 返回 nil
  - `geometryDependencyService` TODO nil
  - 无 semantic adapter

风险：

- 说明 Space 目前的真实闭环只覆盖点击构造的基础几何，不覆盖表达式驱动的 3D 计算器能力

是否阻止下一等级：

- 是。直接阻止 Space 从 L2/L3 基础几何阶段进入更完整模块

## P3. HomeFeature / DocumentKit 测试接近空壳

所属模块：CoreHome / DocumentKit

证据：

- `swift test` 均通过，但只各有 1 个 test

风险：

- 当前闭环主要依赖人工阅读代码确认，缺少行为回归保护

是否阻止下一等级：

- 会阻止稳定进入 L4

## 无调用/弱调用实现清单

| 文件 / 符号 | 所属模块 | 现实判断 |
| --- | --- | --- |
| `ProjectFileManagerPlaceholder` | DocumentKit | 明确占位，无主路径 |
| `PluginPlaceholder` | PluginSystem | 明确占位，无主路径 |
| `NoopCommandHandler` | Default module provider | 仅服务占位模块 |
| `SpaceCalculatorPlaceholderView` | 旧/占位 UI | 当前 Space 已有真实 provider，此占位视图不是主路径 |
| `HomeMockProjectStore` | CoreHome mock | 仅测试/预览辅助，不算真实功能 |

## 搜索词上下文结论

本次重点人工确认后，可明确归类的典型匹配：

- `placeholder`: 多出现在规划模块或 package manager/plugin 占位
- `legacy`: Plane 采样与 preview 主路径中真实存在，属于高风险技术债
- `mock`: CoreHome mock store，仅测试/演示辅助，不算产品能力
- `sample/demo`: Collector/export 里有样本概念，但不是简单 demo；需结合调用链区分

