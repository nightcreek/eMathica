# CAS P0.5 — Structured Simplification Derivation Steps

## 1. Iteration Goal

本轮为已有 `Expr` 简化器增加第一个真正可消费的推导步骤接口，同时保留原有 `simplify(_:) -> Expr` API。

范围只覆盖现有简化器已经实现的局部规则：

- 加法/乘法嵌套展开；
- 加法零元、乘法一元和乘法零元；
- 整数常量折叠；
- 幂的 0/1 规则；
- 双重负号；
- 有理数约分和化为整数；
- 零分子化简。

## 2. API Contract

新增文件：

`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/DerivationStep.swift`

核心模型：

```swift
DerivationStep {
    rule: DerivationRule
    before: Expr
    after: Expr
    conditions: [String]
    verification: DerivationVerification
}

ExpressionSimplificationResult {
    expression: Expr
    steps: [DerivationStep]
}
```

`Expr` 直接作为 before/after，避免显示文本或 LaTeX 往返。所有模型均为 `Codable, Equatable, Sendable`，但没有引入 UI、Workspace 或 FormulaDisplay 依赖。

## 3. Simplifier Integration

`ExpressionSimplifier` 现在有两个入口：

```swift
simplify(_ expr: Expr) -> Expr
simplifyWithSteps(_ expr: Expr) -> ExpressionSimplificationResult
```

两者共用同一个递归实现。旧入口只返回 `result.expression`，因此现有 Graphing、EquationSolver、Canonicalizer 和 PolynomialExpander 调用者无需迁移。

步骤在规则真正改变结构时记录；如果 before 和 after 相等，不生成空步骤。

## 4. Mathematical Semantics

每一步包含成立条件：

| Rule | Example | Condition |
|---|---|---|
| `addZero` | `x + 0 → x` | `0` 是加法单位元 |
| `multiplyOne` | `x × 1 → x` | `1` 是乘法单位元 |
| `multiplyZero` | `x × 0 → 0` | `0` 是乘法吸收元 |
| `constantFold` | `2 + 3 → 5` | 整数常量可精确运算 |
| `powerZero` | `x^0 → 1` | 当前规则契约采用指数为 0 的简化约定 |
| `powerOne` | `x^1 → x` | 指数为 1 |
| `doubleNegation` | `-(-x) → x` | 两次负号抵消 |
| `rationalReduce` | `2/4 → 1/2` | 分母非零；分子分母除以最大公因数 |

本轮不声称覆盖完整定义域语义。例如 `x^0` 在 `x = 0` 时的数学定义域问题仍属于后续 exact/domain contract；当前步骤 verification 明确是结构化规则契约，而非通用实数定理证明器。

## 5. Verification Contract

当前 verification 使用：

```text
method = structuralRuleContract
passed = true
detail = 由结构化规则契约验证
```

它表示该步骤由受控 AST 规则产生，并记录了条件；不是随机数值采样，也不是形式化证明器。后续引入可能改变定义域的规则时，必须新增更精确的 verification method 或显式 side-condition 类型，不能复用本阶段的 unconditional label。

## 6. Golden Tests

`SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/CASCoreTests.swift` 新增覆盖：

- 嵌套 `x × 1` 与 `+ 0` 的多步 trace；
- 每一步 before/after 不相同；
- 每一步 conditions 非空；
- verification method/status 正确；
- `ExpressionSimplificationResult` JSON Codable round-trip；
- `2/4 → 1/2` 的 `rationalReduce` 和 `分母非零` 条件。

现有 value-only simplifier tests 继续通过，证明兼容入口输出未改变。

## 7. Explicit Non-Goals

本轮没有实现：

- 通用 `RewriteRule` 模式匹配；
- 条件规则引擎和固定点迭代；
- 规则优先级、复杂度预算和表达式膨胀控制；
- 多项式合并/因式分解步骤；
- 分式通分、定义域证明；
- 求导/积分步骤；
- Plane/Graphing/App consumer migration。

这些能力需要在本模型稳定后逐步增加，并应继续复用结构化 `Expr`，而不是以字符串步骤表示。

## 8. Compatibility and Rollback

- 保留 API：`ExpressionSimplifier.simplify(_:)`；
- 新增 API：`simplifyWithSteps(_:)`；
- 现有调用者无行为变化；
- rollback 只需移除 trace API 和内部 steps 参数，不涉及 Plane、Graphing 或 UI；
- 新增能力：可审计的局部简化过程；
- 暂缓能力：通用 rewrite 与定义域证明。

## 9. Validation Gate

本轮 focused `CASCoreTests` 共 16 tests passed。完整 MathCore、MathInputKit、WorkspaceKit 和 generic Debug build 仍需作为本轮结束门禁；App targeted tests 继续受既有 FormulaKeyboard 编译问题影响。

## 10. Recommended Next Iteration

下一步应在不改变 `Expr` 的前提下，选择一个更接近实际 CAS 的步骤族：

1. 多项式合并同类项/展开，并输出 coefficient/degree 条件；或
2. `SymbolicDifferentiator` 的求导步骤，把每条导数规则映射为同一 `DerivationStep` 模型。

优先选择前者可直接复用现有 `PolynomialExpander`，优先选择后者则能更快验证“推导过程”产品需求。无论选择哪一个，都必须先明确定义域和验证语义。
