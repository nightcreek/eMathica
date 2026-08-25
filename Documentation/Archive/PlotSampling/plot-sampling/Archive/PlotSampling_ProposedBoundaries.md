# Plot Sampling Proposed Boundaries

## 1. 当前是否新建 `EMathicaPlotSamplingKit`

建议：现在先不立即新建 production package；先在现有 `EMathicaMathCore` 内建立实验 harness 和协议草案。理由是当前采样代码已经在 MathCore、无 UI 依赖，且 `Expr`/`GraphIntent`/`SampleSet2D` 仍在快速变化。立即拆包会增加 Package.swift、App 工程、跨 package public API 和迁移成本，反而把未验证抽象冻结。

中期建议保留 `EMathicaPlotSamplingKit` 作为候选 extraction target，触发条件是：协议稳定、实验 runner 有独立测试、renderer-neutral output 同时被 Plane/preview/hit-test 复用，且不再需要 legacy `AlgebraExpression` 作为输入。

## 2. 候选 package 职责

### 负责

- Sampling request/budget/quality/intent；
- evaluator adapter 协议；
- domain/singularity/continuity result；
- 一维数学采样策略；
- 隐式二维 backend；
- exploratory result 和 artistic primitive model；
- diagnostics、metrics、deterministic seed；
- renderer-neutral cache key。

### 不负责

- MathInput 编辑状态、cursor、template、公共 AST；
- FormulaDisplay layout 或 glyph rendering；
- Workspace command protocol；
- SwiftUI `Canvas`、Metal command encoding、颜色/线宽；
- CAS symbolic simplification/solver 的整体职责；
- 文档持久化和 Plane 对象命名。

## 3. 依赖方向

```text
MathInput / Workspace
  -> semantic lowering bridge
  -> Expr / GraphIntent adapter
  -> PlotSamplingKit
     -> NumericEvaluator protocol
     -> viewport/coordinate value types
  -> renderer-neutral primitives
  -> Plane renderer / preview / hit-test
```

Sampling 不应依赖 SwiftUI、FormulaDisplay、Workspace 或 MathInput。`GraphIntent` 当前在 MathCore，可作为过渡输入；长期可考虑 `PlotExpression`/`CurveDefinition` adapter，避免新 package 反向绑定完整 GraphCore。

## 4. 协议需求示意

```swift
public protocol ScalarFunctionEvaluator: Sendable {
    func evaluate(at input: Double) -> ScalarEvaluationResult
}

public protocol ParametricFunctionEvaluator: Sendable {
    func evaluate(at parameter: Double) -> PointEvaluationResult
}
```

建议结果区分 `value`、`undefined`、`nonFinite`、`domainError`、`overflow`、`evaluationFailure`、`cancelled`；不必第一轮一次性冻结所有名称，但不能继续只用 `Double?`。

准确输出至少需要 `SampledCurve`、`SampledSegment`、`IntervalContinuity`、`SamplingDiagnostics`；艺术输出可独立拥有 `ArtisticSample`、`ArtisticPrimitive`、`SampleCluster`、`ArtStroke`、`ArtParticle` 以及 tangent/normal/weight/phase/groupID/seed/attributes。

## 5. 迁移成本和风险

成本包括把 `SampleSet2D`/`PlotSegment` 的转换稳定下来、消除 Plane legacy 调用、为 Xcode target 增加 package 依赖、把 `ExprEvaluator` 变成可注入协议、处理 public API 的 Sendable/Hashable 和测试 fixture。风险包括过早抽象、GraphIntent 与 CAS 互相绑死、实验 API 被 renderer 需求污染，以及为艺术 primitive 过早设计大而全的类型体系。

结论不是“永远不拆包”，而是先用实验验证边界，再 extraction。

