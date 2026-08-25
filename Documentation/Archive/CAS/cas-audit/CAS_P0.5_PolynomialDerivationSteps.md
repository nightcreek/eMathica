# eMathica CAS P0.5 — Polynomial Derivation Steps

## 1. Iteration Goal

本轮把已有 `PolynomialExpander` 的最终结果接入统一的 `DerivationStep` 模型，补足“多项式能力只能返回结果、不能解释过程”的边界。

本轮没有改变 Plane、Graphing 或 `QuadraticFormExtractor` 的旧调用路径。

## 2. API

路径：

`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/PolynomialExpander.swift`

新增：

```swift
public func expandWithSteps(
    _ expr: Expr,
    options: PolynomialExpansionOptions = .default2D
) -> Result<PolynomialExpansionResult, ExprDiagnosticList>
```

旧 API 保留：

```swift
public func expand(_ expr: Expr, options: ...) -> Result<Expr, ExprDiagnosticList>
```

`PolynomialExpansionResult` 与 `DerivationStep` 都是结构化 Codable 值，不依赖 LaTeX 或显示字符串往返。

## 3. 当前步骤语义

### `polynomialNormalize`

记录 `Expr` 输入经过已有 `ExpressionNormalizer` 与 `ExpressionSimplifier` 的规范化结果。该步骤只记录当前已存在的局部规则，不宣称实现通用 canonical form。

### `polynomialExpand`

记录规范化表达式到有限二维多项式展开结果的变换。当前实现通过 `QuadraticPolynomial2D` 的系数模型验证：

- 变量必须属于 `allowedVariables`；
- 总次数不超过 `maxDegree`；
- 非零项数不超过 `maxTermCount`；
- 系数必须为有限数值。

这一步包含了分配律、系数乘法和同类项收集在有限模型中的结果，但目前不把每一次系数乘法拆成独立步骤。

## 4. 数学与精确性边界

`PolynomialExpander` 当前的内部表示是 `QuadraticPolynomial2D`，系数为 `Double`。因此：

- 当前步骤可用于受限二维二次型；
- 结果不应被解释为完整精确多项式系统；
- 有理数和大整数可能在展开内部转换为 `Double`；
- 非有限系数和超出次数/项数预算的表达式会返回结构化诊断；
- 定义域、分母变量约束和方程条件仍由现有诊断边界负责。

后续若扩展一般多项式，必须先引入精确系数域或明确 exact/approximate contract，不能继续静默扩大 Double 模型的语义范围。

## 5. 验证

新增测试位于：

`SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/PolynomialExpanderTests.swift`

覆盖：

- `(x + 1)^2` 的结构化展开步骤；
- 展开步骤的条件和验证状态；
- `maxDegree`、`maxTermCount` 条件记录；
- `PolynomialExpansionResult` Codable round-trip；
- 旧 value-only API 继续由既有测试覆盖。

## 6. 非目标

本轮没有实现：

- 一般次数多项式；
- 精确有理系数多项式环；
- 通用模式匹配 rewrite engine；
- 完整因式分解；
- 逐次分配律的细粒度证明树；
- Plane 或 Graphing consumer migration。

## 7. 下一阶段准入

下一步可以在两个方向中选择其一：

1. 将当前有限二维模型抽象为精确系数的多项式结构，并逐步输出合并同类项步骤；
2. 将 `SymbolicDifferentiator` 接入 `DerivationStep`，形成可显示的求导规则链。

在此之前，不应把当前 `PolynomialExpansionResult` 作为通用 CAS 多项式证明结果。
