# Plot Sampling Current Architecture Audit

> 审计日期：2026-07-17  
> 范围：`SharedLibraries/EMathicaMathCore`、`eMathica/eMathica/CalculatorModules/Plane`、相关测试与既有架构文档。  
> 本文只记录代码事实、历史记录、推断和建议，不冻结新公共 API。

## 1. 结论摘要

代码事实：当前已有可复用采样核心，位于 `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SamplingCore`。它包含显式、横向显式、参数、极坐标、隐式、分段、点、圆锥曲线和部分 primitive 路径，并统一输出 `SampleSet2D`。

代码事实：Plane 还没有单一生产采样入口。已确认至少有三条路径：

1. semantic 路径：`PlaneSemanticIntentResolver` -> `GraphIntentSampler2D` -> `PlaneSampleSetAdapter`；
2. legacy 显式路径：`PlaneLegacyExplicitSampling`，被 `PlaneObjectRendererView`、draft preview、hit test 等调用；
3. renderer 内的参数曲线/圆/椭圆固定点循环，直接构造 SwiftUI `Path`。

因此当前核心可复用，但当前产品行为不是“一个采样系统”。最大的近期问题是路径分叉和评测不可比，而不是立刻选择某一种自适应算法。

## 2. 关键调用链

```text
MathExpression.editorASTData
  -> EditorState JSON decode
  -> MathNodeSemanticLowering
  -> Expr
  -> GraphClassifier
  -> GraphIntent
  -> GraphIntentSampler2D
     -> ExplicitFunctionSampler2D / ParametricCurveSampler2D
     -> PolarCurveSampler2D / ImplicitCurveSampler2D
     -> PiecewiseSampler2D / ConicSampler2D / PrimitiveSampler2D
  -> SampleSet2D
  -> PlaneSampleSetAdapter
  -> PlotSegment
  -> PlaneObjectRendererView / Canvas Path
```

证据文件：`PlaneSemanticIntentResolver.swift`、`GraphIntent.swift`、`GraphIntentSampler2D.swift`、`PlaneSampleSetAdapter.swift`、`PlaneObjectRendererView.swift`。

legacy 侧的典型链路是：

```text
AlgebraAnalysisResult / AlgebraExpression
  -> PlaneLegacyExplicitSampling.sampleExplicitY/X
  -> [PlotSegment]
  -> drawPlotSegments -> SwiftUI Path
```

`PlaneObjectRendererView.swift` 的显式函数仍使用 legacy sampler；同文件的参数曲线使用 `CalculatorModules/Plane/Rendering/ParametricCurveSampler.swift`。`PlaneDraftPreviewService.swift` 也保留 legacy preview 与 semantic comparison/override 开关。

## 3. 现有文件与职责

| 位置 | 代码事实 | 评价 |
|---|---|---|
| `EMathicaMathCore/GraphCore/GraphIntent.swift` | 表达 `explicitY`、`explicitX`、`implicit`、`parametric2D`、`polar`、`point`、`circle`、`conic`、`piecewise`、`unknown` | 已有曲线意图层；不是 Renderer API |
| `Sampling2D/ExplicitFunctionSampler2D.swift` | 均匀初始点；undefined 切段；基础/屏幕中点细分；最大点数 | 可复用基线；当前是单中点判据 |
| `Sampling2D/ParametricCurveSampler2D.swift` | 参数均匀采样；欧氏跳跃；世界/屏幕中点弦误差；递归深度和点数上限 | 与显式逻辑高度相似但未抽出共享细分协议 |
| `Sampling2D/PolarCurveSampler2D.swift` | `r(θ)` 转换成 `x=r cosθ,y=r sinθ` 后委托参数采样 | 这是参数曲线适配，不是独立极坐标 backend |
| `Sampling2D/ImplicitCurveSampler2D.swift` | equality 转 `F(x,y)=0`；规则网格；Marching Squares 类边插值；segment stitching | 独立二维网格 backend；仅 equality；不等式未支持 |
| `Sampling2D/PiecewiseSampler2D.swift` | 条件边界抽取并合并一维显式采样点；当前分支要求 explicitY | 局部语义实现，不是一般 piecewise backend |
| `Sampling2D/ConicSampler2D.swift` | 圆锥曲线语义改写为显式或参数表达式 | 复用采样器，但双曲线范围是固定参数范围 |
| `SamplePoint2D` / `SampleSegment2D` / `SampleSet2D` | 点、折线段、问题列表 | 当前 renderer-neutral 的最小几何输出 |
| `SamplingViewport2D.swift` | 世界范围、像素宽高、世界到屏幕投影 | 已有屏幕空间基础，但不等同完整屏幕误差模型 |
| `SamplingQualityProfile.swift` / `CurveSamplingOptions2D.swift` | preview/balanced/precise/exploratory 及样本/深度/阈值 | 质量与算法仍耦合，exploratory 尚未真正探索 |
| `ExprEvaluator.swift` | `Expr -> EvaluationResult`，递归解释，环境是 `[Symbol: Double]` | 当前数值求值核心；没有编译 evaluator、缓存、取消 |
| `CanvasState.swift` / `Viewport.swift` | Plane 相机中心、scale、可见世界矩形 | 视口由 Plane 文档状态管理，Sampling 通过 resolver 获得像素范围 |
| `PlaneLegacyExplicitSampling.swift` | `AlgebraExpression` 固定步长；世界跳跃阈值；越界切段 | 与 semantic 路径重复，且错误信息被压缩为无点 |
| `PlaneObjectRendererView.swift` | 直接把 samples 变为 SwiftUI `Path`，并内置固定 160/320/2600 等循环 | 采样与渲染存在耦合/重复 |

## 4. 对指定问题的逐项回答

1. 当前采样逻辑位于 `EMathicaMathCore/SamplingCore`，以及 Plane 的 legacy/renderer 文件，至少存在重复实现。
2. `GraphIntent` 支持显式、横向显式、参数、极坐标、隐式、分段、点、圆、圆锥；旧 Algebra 路径还支持若干识别出的圆锥/超椭圆形状。
3. semantic 采样输出与渲染已部分分离（`SampleSet2D` -> adapter -> `PlotSegment`），但 legacy sampler 和 renderer 内固定采样仍耦合。
4. 生产 semantic 路径不直接依赖 `MathInput` AST；Plane resolver 先把 `editorASTData` lower 到 `Expr`。但输入桥接仍由 App/Workspace 负责，且 legacy 直接消费 `AlgebraExpression`。
5. 数值接口是 `ExprEvaluator.evaluate(_:environment:) -> EvaluationResult`；环境绑定 `Symbol` 到 `Double`。
6. semantic evaluator 只有 `.value(Double)` 与 `.undefined(EvaluationIssue)`；错误 kind 包括除零、域错误、非有限、缺变量、unsupported 等。采样层再映射为 `SamplingIssue`。没有独立的 overflow、cancelled、timeout、evaluationFailure 分类。
7. semantic 采样在 undefined 或非有限点处断段，并用单次世界/屏幕跳跃阈值报 `possibleDiscontinuity`；legacy 使用可见矩形扩展和尺度相关跳跃阈值。两者都不是独立的奇异点/间断分析。
8. 固定步长、有限递归中点细分、屏幕投影中点弦误差都存在；隐式是规则网格 + Marching Squares 类算法；没有多点弦、转角上限、曲率界、区间算术或自适应四叉树。
9. 存在重复实现：MathCore semantic sampler、Plane legacy explicit sampler、Plane renderer 参数曲线/圆/椭圆循环、preview/hit-test 等调用路径。
10. 未发现采样结果缓存、表达式执行计划缓存或采样 Task cancellation。现有代码有点数、分辨率、递归深度和坐标上限；没有统一时间预算/求值预算/取消协议。
11. 交互视口由 `CanvasState`/`GraphCamera` 管理；semantic 入口通过 `PlaneSamplingViewportResolver` 或 renderer 根据可见世界矩形创建 `SamplingViewport2D`。
12. 已有屏幕坐标投影和 `screenErrorTolerance`（当前单位为投影后的像素距离），但没有完整的屏幕空间误差指标、真值参考或缩放稳定性评估。
13. `preview = ∞`、`balanced = 0.1`、`precise = 0.03`、`exploratory = 0.01` 在当前代码实际对应 `CurveSamplingOptions2D.refinementErrorThreshold` 的默认值，主要是基础模式下的世界坐标中点弦误差阈值；preview 还把算法设为 uniform，balanced 为 basic refinement，precise 为 adaptive screen space，exploratory 为 hybrid exploratory。precise/exploratory 同时有 `screenErrorTolerance` 0.75/0.5 像素。代码没有证明这些数字是正式历史规范；应标记为未冻结历史参数，并拆成质量配置与采样意图。

## 5. 现有测试与缺口

已有 `SamplingCoreTests.swift`、`GraphCoreTests.swift`、Plane 采样/诊断/语义适配测试，覆盖线性、二次、sin 峰值、`1/x`、sqrt/ln 域错误、显式 X/Y、参数、极坐标、隐式和圆锥等回归。

未见完整独立实验 runner，也未见统一记录求值次数、耗时、取消延迟、屏幕真值误差、缩放抖动、艺术复现性。`ExprEvaluator` 也没有计数器或 cancellation hook，因此这些指标必须在实验 harness 层先实现。

## 6. 尚未确认项

- 当前分支之外是否存在未纳入工作区的历史采样 RFC，无法由本地代码证明。
- Metal/自定义 GPU 曲线采样主路径未发现；当前 Plane 绘制证据是 SwiftUI `Canvas`/`Path`。
- 现有 legacy 参数和 semantic 参数的产品兼容承诺未冻结。

