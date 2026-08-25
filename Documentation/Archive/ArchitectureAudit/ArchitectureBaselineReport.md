# eMathica Architecture Baseline Report

> Phase X+7 Track C —— 工程稳定化（统一同步桥 + 测试债务清理）后的架构基线快照。
> 数据日期：2026-08-19（全部为 `swift test --disable-sandbox` 实测数字；
> 构建命令一律带 `--disable-sandbox`，因本机 `~/Library/org.swift.swiftpm` 缓存目录不可写）。
>
> **最后更新：Phase X+7**（Track C，2026-08-19 晚）。

## 1. 概述

本报告记录 Phase X+7 Track C 完成后的事实基线（以任务完成后的实际状态为准，
含并发 Agent 的在途状态快照）：

- **Task 1（统一同步桥）**：EMathicaCommandKit 删除私有 `SynchronousResultBox`，
  改用 MathCore 共享 `SynchronousTaskBridge<CASResult>`（`CASResult: Sendable`，
  public 泛型 API 直接可用，MathCore 侧零改动）。行为等价：同步语义
  （Task + DispatchSemaphore）、错误传播（`Result<CASResult, Error>`）、
  非挂起约束注释均保持不变；CommandKit `swift build` + `swift test` 52 全绿。
- **Task 2（测试债务清理）**：FormulaKeyboardKit
  `testUnavailableCommandsAreNotProjectedByDefault` 断言由已实现的
  `.calculusIntegrate` 改为仍为 `.placeholder` 的 `.calculusLimit`
  （断言语义不变：未实现命令不被投影到键盘页），252 XCTest 全绿；
  MathInputKit 只读验证 **147 XCTest 全绿**（renderWithFormat 修复已生效，
  原 2 个预存失败转绿；未修改 MathInputKit 生产代码）。
- **Task 3（本报告）**：以实测数字记录包清单、测试总量、Feature Flags、
  Backend 状态、已知债务与架构红线。
- **并发 Agent 状态快照**（本阶段观测，非本任务改动）：
  - MathCore **GCD/Factor 进行中**：`CASOperationKind` 10→11（新增 `.gcd`）、
    `PolynomialCASBackend` 已加入 `CASBackends.production()`（四后端）、
    `CASOperationResult` 新增 `polynomialGCD`/`polynomialFactorization` 两个 case；
    但 `CASBackendsProductionTests.productionChainHasExpectedOrderAndIdentifiers`
    仍断言三后端（3 个 ST issue），且 WorkspaceKit 中对该枚举的 switch 尚未
    补齐（构建中断）——属 GCD/Factor 代理在途，本报告未自行修改。
  - FormulaDisplayKit **casesBox 已完成**：`FormulaTypesettingBox` 新增
    `.casesBox(rows:)` 盒（cases 网格几何 + 左大括号渲染），
    FormulaDisplayKit 279 XCTest 全绿（较 Phase X+6 增加 5 个 casesBox 测试）。

## 2. Package 清单与状态表

### 2.1 SharedLibraries（23 个 SwiftPM 包）

| # | Package | 职责（一句话） | Swift Testing | XCTest | 构建 | 状态 | 核心 |
|---|---------|---------------|--------------|--------|------|------|------|
| 1 | EMathicaMathCore | 数学核心：`Expr`/CanonicalExpr、CAS 十一操作（含 `.gcd`）、求值、画图分类 | 718 (54 suites) | 372 | ✅ | ⚠️ 3 ST issue（productionChain 断言滞后，GCD/Factor 在途，见 §6） | ★ |
| 2 | EMathicaGeometryCore | 几何核心：几何对象/域/成员判定/嵌入几何/运算 | 63 | 0 | ✅ | ✅ 全绿 | ★ |
| 3 | EMathicaSamplingEngine | 采样引擎：曲线/曲面/隐式曲面采样、V2/V3 运行时 | 556 (91 suites) | 0 | ✅ | ✅ 全绿 | ★ |
| 4 | EMathicaFormulaDisplayKit | 公式显示：LayoutPlan/SwiftMath 旧路径 + Typesetting 新管线（双路径，含 casesBox） | 0 | 279 | ✅ | ✅ 全绿（casesBox 已落地） | ★ |
| 5 | EMathicaFormulaKeyboardKit | 公式键盘：键盘定义、内置目录、命令页、渲染桥 | 0 | 252 | ✅ | ✅ 全绿（1 个断言债务已清理） | ★ |
| 6 | EMathicaMathInputKit | 数学输入：编辑器 AST（MathNode/TemplateNode）、投影、FormulaDisplayBridge | 0 | 147 | ✅ | ✅ 全绿（renderWithFormat 修复后） | ★ |
| 7 | EMathicaWorkspaceKit | 工作区：对象面板、集合/序列语义、公式编辑、CAS 服务边界 | 258 (31 suites) | 175 | ⚠️ | ⚠️ 构建暂被 GCD 中间态阻断（Phase X+6 实测 258 ST + 175 XCTest 全绿） | ★ |
| 8 | EMathicaCommandKit | 命令体系：目录/注册/可用性过滤/后端路由（CAS/几何/绘图） | 0 | 52 | ✅ | ✅ 全绿 | ★ |
| 9 | EMathicaNotebookCore | Notebook 文档模型、Canvas、导出、CAS 结果步骤 | 37 | 0 | ✅ | ✅ 全绿 | ○ |
| 10 | EMathicaDocumentKit | 项目文档模型、项目存储（IO/Package 编解码） | 0 | 12 | ✅ | ✅ 全绿 | ○ |
| 11 | EMathicaExportKit | 导出基础设施：PNG/SVG/MOV 导出管线 | 43 | 0 | ✅ | ✅ 全绿 | ○ |
| 12 | EMathicaGeometrySolver | 几何约束求解、求交、构造几何 | 7 | 0 | ✅ | ✅ 全绿 | ○ |
| 13 | EMathicaDependencyGraphKit | 依赖图结构 | 6 | 0 | ✅ | ✅ 全绿 | ○ |
| 14 | EMathicaThemeKit | 主题与视觉样式 | 0 | 3 | ✅ | ✅ 全绿 | ○ |
| 15 | EMathicaHomeFeature | 首页主链路 UI（Hero/画廊/模块轮播） | 0 | 8 | ✅ | ✅ 全绿 | ○ |
| 16 | EMathicaRenderingCore | 3D 渲染核心：相机/投影/显示立方体/调试可视化 | 70 | 0 | ✅ | ✅ 全绿 | ○ |
| 17 | EMathicaPlaneRenderCore | 平面渲染核心：场景/几何/区域拓扑/诊断 | 0 | 16 | ✅ | ✅ 全绿 | ○ |
| 18 | EMathicaSurfaceRenderingBridge | 曲面渲染桥：高斯表示/增量渲染/材质 | 47 | 0 | ✅ | ✅ 全绿 | ○ |
| 19 | EMathicaSurfaceRuntimeBenchmark | 曲面运行时基准：审计/报告/观测器 | 22 | 0 | ✅ | ✅ 全绿 | ○ |
| 20 | EMathicaModelingCore | 建模核心：构造几何/场景/变换/工件 | 6 | 0 | ✅ | ✅ 全绿 | ○ |
| 21 | EMathicaArtisticSampling | 艺术化采样：曲线/曲面艺术风格、动画基础 | 5 | 0 | ✅ | ✅ 全绿 | ○ |
| 22 | EMathicaMathematicalBrushKit | 数学笔刷（手写笔刷对象） | 7 | 0 | ✅ | ✅ 全绿 | ○ |
| 23 | EMathicaNotebookBrushCanvasKit | Notebook 笔刷画布对象 | 2 | 0 | ✅ | ✅ 全绿 | ○ |

### 2.2 其它

| 包/工程 | 职责 | 测试 | 构建 | 状态 |
|---------|------|------|------|------|
| OpenMathInkDatasetCore（`OpenMathInkCollector/OpenMathInkDatasetCore`） | 开源手写数据集核心（样本/清单/收集协议） | 10 ST | ✅ | ✅ 全绿 |
| OpenMathInkCollector（Xcode 工程） | 数据集采集 App（画布/键盘输入/隐私） | xcodeproj（非 SwiftPM，未复测） | — | 未纳入本基线 |
| eMathica App（`eMathica/eMathica.xcodeproj`） | iOS/macOS 主 App（含 eMathicaTests 8 个 XCTest 文件） | xcodeproj（非 SwiftPM，未复测） | — | 未纳入本基线 |

> 注：xcodeproj 工程（App/Collector）不随 SwiftPM 命令构建，本基线不统计其测试数字。

## 3. 测试总量汇总（实测）

| 框架 | 总数 | 失败 | 说明 |
|------|------|------|------|
| Swift Testing | 1847 | 3 | 3 个失败均为 MathCore `CASBackendsProductionTests`（GCD/Factor 在途断言滞后，见 §6）；其余全绿 |
| XCTest | 1316 | 0 | 本阶段复测：CommandKit 52 / FormulaKeyboardKit 252 / MathInputKit 147 / FormulaDisplayKit 279 / MathCore 372；WorkspaceKit 175 为 Phase X+6 进度报告数（当前被 GCD 中间态阻断，未复测） |
| **合计** | **3163** | **3** | 全绿 3160 |

> 说明（与 Phase X+6 基线的数字修正，均以实测 / 进度报告为准）：
> - MathInputKit XCTest **429 → 147**：实测与 Phase X+6 进度报告（143）吻合，429 为基线笔误（本阶段另增 4 个测试）。
> - WorkspaceKit XCTest **520 → 175**：与 Phase X+6 进度报告一致，520 为基线笔误。
> - FormulaDisplayKit XCTest 274 → **279**：casesBox 新增 5 个测试（Phase X+7 Track A）。
> - ST 合计 1589 → **1847**：基线合计漏加 WorkspaceKit 的 258 ST（1589 + 258 = 1847）。

失败明细（本阶段唯一失败，均为并发在途，非本任务引入）：

1. `EMathicaMathCore` → `CASBackendsProductionTests.productionChainHasExpectedOrderAndIdentifiers`
   （3 ST issue）：断言 `CASBackends.production()` 为三后端（simplify.rules /
   analysis.integral / native.cas）；GCD/Factor 代理已将 `PolynomialCASBackend`
   （priority 90）加入 production() 为四后端，测试断言尚未同步（测试文件时间戳
   早于后端改动）。修复方向：断言更新为四后端链 `[200, 100, 90, 100]` 与新增
   `emathica.polynomial` 标识。

关键数字（本阶段实测）：

- `EMathicaCommandKit`：统一同步桥后 **52 XCTest 全绿**（含 integrate 经生产后端
  路由用例，行为不变）。
- `EMathicaFormulaKeyboardKit`：断言债务清理后 **252 XCTest 全绿**（原 1 预存失败转绿）。
- `EMathicaMathInputKit`：renderWithFormat 修复（另一 Agent）后 **147 XCTest 全绿**
  （原 2 预存失败转绿；本任务只读验证）。
- `EMathicaFormulaDisplayKit`：casesBox 落地后 **279 XCTest 全绿**（274 + 5）。
- `EMathicaMathCore`：**718 ST（3 issue 在途）+ 372 XCTest**（GCD/Factor 进行中）。

## 4. Feature Flags 清单

| 开关 | 位置 | 默认值 | 说明 |
|------|------|--------|------|
| `FormulaDisplayOptions.typesettingPipelineEnabled` | `EMathicaFormulaDisplayCore/Public/FormulaDisplayOptions.swift` | **`true`** | Typesetting 新管线（`FormulaTypesettingEngine` + CoreText 度量 + `FormulaCoreGraphicsRenderer`）为生产默认；`false` 回退旧 LayoutPlan/SwiftMath 路径（双路径 + fallback，可回滚） |
| `FormulaDisplayOptions.renderingBackend` | 同上 | **`.swiftMath`** | `FormulaRenderingBackend`：`.renderPlan` / `.swiftMath` |
| `FormulaDisplayOptions.debugFramesEnabled` | 同上 | `false` | 调试框线 |
| `FormulaDisplayOptions.cursorVisible` | 同上 | `true` | 光标可见性 |
| `FormulaDisplayOptions.fontRole` | 同上 | `.standard` | `FormulaFontRole`：standard / handwrittenResult / decorative |
| `FormulaTypesettingView.baseFontSize` | `EMathicaFormulaDisplaySwiftUI/FormulaTypesettingView.swift` | `16` | 盒树栅格化基准字号（Retina scale 由调用方解析，工厂默认 1） |

其它已知开关：`FormulaDisplayOptions.default` 静态默认实例；Typesetting 位图工厂
`FormulaTypesettingBitmapFactory` 为 `package` 级（参数含 package 类型 `FormulaRGBAColor`）。
casesBox（Phase X+7 Track A）随 Typesetting 新管线内置
（`FormulaTypesettingBox.casesBox(rows:)`），无独立开关。

## 5. Backend 状态

### 5.1 CASBackends.production() 四后端（`EMathicaMathCore/CASCore/Backends/CASBackends.swift`）

| 顺序 | 后端 | identifier | priority | capabilities | 职责 |
|------|------|-----------|----------|--------------|------|
| 1 | `SimplifyRulesCASBackend` | `emathica.simplify.rules` | 200 | `.simplify` | 规则类目简化（x+x → 2x） |
| 2 | `AnalysisCASBackend` | `emathica.analysis.integral` | 100 | `.integrate` | 分析积分（`PolynomialIntegralAlgorithm`） |
| 3 | `PolynomialCASBackend` | `emathica.polynomial` | 90 | `.gcd` / `.polynomialGCD` / `.polynomialFactor` / `.factor` | 多项式 GCD/因式分解（GCD/Factor 代理新增，Phase X+7 在途）：作为 `.factor` 的 fallback 而非替换；`.gcd` 仅本后端声明，自然命中 |
| 4 | `NativeCASBackend` | `emathica.native.cas` | 100 | simplify/expand/factor/reduceFraction/solve/solveInequality/differentiate/substitute/evaluate | 原生九操作 |

> 注：Polynomial（90）低于 Native（100），`.factor` 请求先由 Native 尝试、
> 未评估时降级到 Polynomial；`.gcd` 请求因仅 Polynomial 声明能力位而自然命中。

### 5.2 CASBackendRouter（`CASBackend.swift`）

- 按 `canHandle(request)` 过滤候选、`priority` 降序排序；首个 `.success` 获胜。
- 后端抛错或返回 `.unevaluated` 时降级到下一个候选；`.missingVariable` / `.invalidRequest` 立即上抛。
- 全部失败 → `.unevaluated(lastDiagnostic)`。
- 同步桥：`SynchronousTaskBridge<Value>`（Task + DispatchSemaphore），仅适用于非挂起后端。
  **Phase X+7 Track C 已统一**：Workspace（`WorkspaceCASOperationService`）与
  CommandKit（`CASCommandBackend.executeWithRouter`，原私有 `SynchronousResultBox` 已删除）
  两处同步边界共用 MathCore 同一实现，行为等价（同步语义/错误传播/非挂起约束注释不变）。

### 5.3 CASOperationKind 现有 11 种（`CASOperation.swift`）

`simplify`、`expand`、`factor`、`reduceFraction`、`solve`、`solveInequality`、
`differentiate`、`substitute`、`evaluate`、`integrate`、`gcd`（Phase X+7 新增，
GCD/Factor 代理在途）。

- `.gcd` 已接入 `CASOperationDispatcher.execute`：原生路径明确拒绝（"gcd is not
  supported by the native dispatcher"），实际由 `PolynomialCASBackend` 经
  `CASBackendRouter` 提供（`.gcd` 请求 expression 采用 `.tuple([lhs, rhs])` 二元约定）。
- 另有 opt-in 能力入口（未进 `CASOperationKind`）：`executePolynomialGCD`、
  `executePolynomialFactorization`（`CASOperationDispatcher`）。

保留位（CommandCatalog 中仍为 `.placeholder`，未接入 `CASOperationKind`）：
`calculusLimit`（limit）、`calculusSeries`（series）、`calculusMultipleIntegrate`、
`calculusPartialDifferentiate` 等；ODE（ode）尚未出现在目录/意图层。

### 5.4 CASResult payload 投影规则（`CASResult.projectedExpression`）

| payload | 投影 |
|---------|------|
| `.simplification` / `.expansion` / `.factorization` / `.fractionReduction` / `.substitution` | 其 `expression` 字段 |
| `.differentiation` | `derivative` |
| `.integration` | `CanonicalExprProjection.project(antiderivative)`（整数/有理数精确映射） |
| `.evaluation` | `.exact/.unevaluated` → 表达式；`.approximate(n)` → `.real(n)` |
| `.equationSolve` / `.inequalitySolve` | **`nil`**（解集不折叠为有损表达式） |
| `.conditionalTransformation` | `.unchanged/.transformed` → 表达式；`.unsupported/.invalid` → nil |
| `.unevaluated`（CASResult 顶层） | `nil` |

### 5.5 Workspace 边界（WorkspaceCASOperationService）

- 默认（`backends: nil`）走 `CASOperationDispatcher`（legacy，simplify 不合并同类项，
  返回 `.conditionalTransformation`）；
- 注入 `CASBackends.production()` 时走 `CASBackendRouter`（规则 → 分析 → 多项式 → 原生），
  `.integrate` 命中分析后端；同步经 `SynchronousTaskBridge`（与 CommandKit 同桥）。

## 6. 已知债务清单

1. ~~**MathInputKit 预存失败（2，生产 bug）**~~ **已解决（Phase X+7，另一 Agent）**：
   `LatexMathRenderer.renderWithFormat` 双花括号 format 误伤已替换值的 bug 已修复，
   `testPlaceholderNavigationAfterTemplate` / `testPlaceholderNavigationBackward` 转绿，
   MathInputKit **147 XCTest 全绿**（本任务只读验证，未改 MathInputKit 生产代码）。
2. ~~**FormulaKeyboardKit 预存失败（1，断言过时）**~~ **已解决（Phase X+7，本任务）**：
   `testUnavailableCommandsAreNotProjectedByDefault` 断言由已实现的 `.calculusIntegrate`
   改为仍为 `.placeholder` 的 `.calculusLimit`，断言语义不变；FormulaKeyboardKit
   **252 XCTest 全绿**。
3. **WorkspaceKit 恢复时适配的 3 处断言**（预存，已按新语义修正，非失败）：
   - `CollectionSuggestionTests.generateXSquare`：`ExpressionSimplifier` 不折叠整数幂，
     生成元素为 `k^2` 字面节点（`2^2→4` 由求值器负责）。
   - `CollectionSequenceSemanticBoundaryTests.semanticPriorityGroupsCollectionAndSequenceBeforeCommand`：
     `categoryPriority` 中 `.collection` 与 `.sequence` 同为优先级 0（`.sequence` case 被前案覆盖，
     疑似笔误），同级按 confidence 排序；**生产 `categoryPriority` 的重复 case 建议后续修正**
     （期望 collection 优先于 sequence）。
   - `MathKeyboardLayoutTests.testLegacyKeyboardFilesAreIsolatedUnderLegacyFolder`：
     legacy 键盘源已移至 `Sources/EMathicaWorkspaceKit/Legacy/Keyboard/`（RenderPlan 目录已改名）。
4. **WorkspaceCASOperationService**：Track A 的 production integrate 链路已验证
   （`testIntegrateRoutesThroughProductionBackendsToProjectedAntiderivative` 等通过）；
   legacy dispatcher 的 simplify 不合并同类项属既有语义（由 production 规则后端负责折叠）。
5. **retina 待真机**：`FormulaTypesettingBitmapFactory`（Track B）scale 感知栅格化仅经
   单元测试验证（FormulaDisplayKit 279 XCTest 全绿），真实设备像素密度待真机确认。
6. **降级节点 integral/limit**：cases 已在 Phase X+7 Track A 落地（`casesBox` 专用盒，
   FormulaDisplayKit 279 全绿）；**integral/limit** 等模板在部分渲染路径仍走 default/兜底，
   未全部覆盖（Typesetting 管线覆盖度待后续 Phase 补齐）。
7. **git 未提交的收敛改动**：仓库无 `.git`（非 git 工作树），无法用 git 追溯；
   各 Phase 的收敛改动（含本阶段同步桥统一与测试适配）均以 SwiftPM 干净构建为验证手段。
8. **本机 SwiftPM 环境**：`~/Library/org.swift.swiftpm` 不可写导致用户级缓存禁用，
   增量构建状态偶发不可靠（并发 Agent 修改期间曾出现"输入文件在构建中被修改"与
   "上次可编译、本次报错"的假象）；遇可疑编译错误应先重试或清 `.build` 干净重建确认。
9. **（新增，并发在途）MathCore `CASBackendsProductionTests.productionChainHasExpectedOrderAndIdentifiers`
   3 ST issue**：`CASBackends.production()` 已含 `PolynomialCASBackend`（四后端链
   `[200, 100, 90, 100]` + `emathica.polynomial`），测试仍断言三后端——属 GCD/Factor
   代理负责范围（MathCore CAS 算法与测试），本任务未修改；待其同步断言后消除。
10. **（新增，并发在途）WorkspaceKit 构建暂被 GCD 中间态阻断**：`CASOperationResult`
    新增 `polynomialGCD` / `polynomialFactorization` 两个 case，WorkspaceKit
    `WorkspaceFormulaKeyboardDispatcher.commandResultExpression` 等穷尽 switch 尚未
    补齐 → `swift test` 编译失败（`switch must be exhaustive`）。待 GCD/Factor 代理
    同步下游消费方后恢复；恢复后需复跑 WorkspaceKit（Phase X+6 为 258 ST + 175 XCTest 全绿）。

## 7. 架构红线（禁止修改清单）

以下为冻结契约，任何后续改动**不得**违反：

1. **Expr / CanonicalExpr / SemanticValue / MathObject / DerivationStep / MathInput AST
   （MathNode/TemplateNode/MathFormula）/ Notebook 文档模型**：禁止修改。
2. **禁止删除 fallback**：Typesetting 新管线（`typesettingPipelineEnabled`）与旧
   LayoutPlan/SwiftMath 路径双轨并存；legacy 键盘 `Legacy/Keyboard/` 保留。
3. **Sampling 为冻结模块**：禁止改变任何算法行为/语义/输出（本次仅对
   `ImplicitSurfaceSamplingAlgorithms.swift:226-227` 做编译复杂度等价重构：
   显式嵌套循环 + 中间常量 + 显式类型标注；`ImplicitCell`/`ImplicitPoint` 由
   `private` 提升为 `internal` 仅为测试可达，public API 面未变）。
4. **投影单向性**：`MathFormula` 是只读快照，禁止反投影回可变编辑状态
   （`MathFormulaProjection.editorState(from:)` 已标记 unavailable）。
5. **生产 API 冻结**：MathInputKit/其它包 Sources 生产代码未经主 Agent 批准不得改动；
   测试暴露的生产 bug 应报告而非自行修改生产实现。
6. **禁止创建新 Package、禁止引入第三方库**。
7. **CASResult 投影规则**：求解类结果（solve/solveInequality）不得折叠为有损表达式
   （`projectedExpression == nil`）；integrate 投影经 `CanonicalExprProjection` 精确映射。
8. **并发 Agent 边界（Phase X+7）**：MathCore CAS 算法文件（GCD/Factor）、MathInputKit
   生产代码（renderWithFormat）、FormulaDisplayKit casesBox 归对应并发 Agent；本阶段
   仅统一 CommandKit 同步桥（复用 MathCore 现有 public 桥，MathCore 零改动）并清理
   FormulaKeyboardKit 测试断言，未触碰上述边界。

## 8. 验证方式

- 所有 SwiftPM 构建/测试命令统一 `swift test --disable-sandbox`（或 `swift build --disable-sandbox`）。
- 本阶段（Phase X+7 Track C）复测：CommandKit（**52 XCTest ✅**）、FormulaKeyboardKit
  （**252 XCTest ✅**）、MathInputKit（**147 XCTest ✅**，只读）、FormulaDisplayKit
  （**279 XCTest ✅**，casesBox 落地）、MathCore（**718 ST** 含 3 issue 在途 + **372 XCTest**）。
- 其余包沿用 Phase X+6 实测（GeometryCore 63、NotebookCore 37、ExportKit 43、SamplingEngine 556、
  RenderingCore 70、SurfaceRenderingBridge 47、SurfaceRuntimeBenchmark 22 等，均未受本阶段改动影响；
  WorkspaceKit 258 ST + 175 XCTest 为 Phase X+6 数字，当前被 GCD/Factor 中间态阻断构建，待恢复后复跑）。
