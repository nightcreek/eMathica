# CAS P0.5 — Structured Symbolic Differentiation Steps

## 1. Iteration Goal

本轮把已有 `SymbolicDifferentiator` 从“只返回一个 `Expr?`”扩展为可审计的结构化求导结果，同时保留旧 API。目标是让 CAS 推导过程具备统一的 `DerivationStep` 形状，而不是把求导结果重新格式化成字符串。

本轮不实现积分、极限、通用 rewrite engine、自动化定义域证明，也不迁移 Plane/Graphing/UI。

## 2. Current Baseline

当前 canonical semantic 输入仍是：

```text
Expr -> SymbolicDifferentiator -> Expr?
```

已有 `DerivationStep` 模型位于 `CASCore/DerivationStep.swift`，此前主要由简化、展开、因式分解、代入和求解使用。本轮将同一模型扩展到微分规则。

旧入口保持不变：

```swift
SymbolicDifferentiator.differentiate(_:withRespectTo:) -> Expr?
```

新增入口：

```swift
SymbolicDifferentiator.differentiateWithSteps(
    _:withRespectTo:
) -> SymbolicDifferentiationResult?
```

## 3. Files and API Changes

| Path | Symbol | Role |
|---|---|---|
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/DerivationStep.swift` | `DerivationRule` | 增加 constant/variable/sum/product/quotient/power/chain/elementary derivative rule 名称 |
| 同上 | `SymbolicDifferentiationResult` | `derivative: Expr` + `steps: [DerivationStep]` |
| `.../CASCore/SymbolicDifferentiatorSteps.swift` | `differentiateWithSteps` | 纯 Core、无 UI 依赖的步骤投影入口 |
| `.../Tests/.../SymbolicDifferentiatorStepTests.swift` | golden tests | 验证规则、条件、Codable 和失败边界 |

没有修改 `AlgebraEvaluator`、`ExprEvaluator`、Plane、Graphing、MathInput 或 FormulaDisplay。

## 4. Step Contract

每个成功的局部求导规则生成一个 `DerivationStep`：

- `rule`：稳定的 `DerivationRule` 枚举值；
- `before`：原始结构化 `Expr` 节点；
- `after`：该规则产生的导数 `Expr` 节点；
- `conditions`：规则成立所需的语义条件；
- `verification`：当前使用 `structuralRuleContract`，表示由受控 AST 规则生成，不冒充形式化定理证明。

步骤按后序顺序产生：先记录内层导数，再记录外层规则。例如 `sin(x^2)` 的 trace 先包含 `x^2` 的 power rule，最后包含 `sin` 的 elementary function rule。

## 5. Mathematical Semantics

当前步骤入口覆盖已有 differentiator 的主要规则：

| Rule | Result shape | Conditions |
|---|---|---|
| `constantDerivative` | 常量 → `0` | 节点与求导变量无关 |
| `variableDerivative` | `x → 1`，其他符号 → `0` | 符号身份比较 |
| `sumRule` | 对每个加法项求导 | 所有项可导 |
| `productRule` | `u'v + uv'` | 乘积因子可导 |
| `quotientRule` | `(u'v - uv') / v²` | 分母在定义域内非零 |
| `powerRule` | `n·u^(n-1)·u'` | 指数与变量无关 |
| `generalPowerRewrite` | `u^v → exp(v·ln(u))` | 底数位于相应定义域 |
| `negateRule` | `(-u)' → -u'` | 负号线性 |
| `elementaryFunctionRule` | 三角、指数、对数、根式链式法则 | 按函数加入域条件 |

支持的 elementary function 与旧实现一致，包括 sin、cos、tan、asin、acos、atan、sinh、cosh、tanh、exp、ln、log、lg、sqrt 和 logBase 的常底数形式。

## 6. Domain and Invalid-Rule Policy

本轮对“旧实现能返回结果”与“数学规则确实成立”做了一个必要收紧：

- `logBase(u, b)` 只有在底数表达式不含求导变量时才生成步骤；可变底数会返回 `nil`，避免错误地使用只适用于常底数的公式；
- `logBase` 要求二参数；其他 elementary function 要求一参数；
- `abs`、`floor`、`ceil`、`min`、`max`、custom 仍返回 `nil`；
- equation、relation、piecewise、vector、matrix、assignment、function definition 和 unknown 仍不在本轮求导范围内；
- `ln`、`sqrt`、`asin`、`acos` 和 `tan` 的条件被记录在步骤中，但当前不是可执行的完整域证明器。

旧 `differentiate` API 没有被替换，因此旧调用方行为未被本轮直接改变；新步骤入口不对不满足条件的表达式伪造导数。

## 7. Compatibility and Migration

兼容关系：

```text
differentiate(expr, x)
    == differentiateWithSteps(expr, x)?.derivative
```

对于已有合法样本，测试验证新入口的 derivative 与旧入口一致。现有 EquationSolver、Serializer 和其他调用者继续使用旧 `Expr?` API；未来需要展示推导过程的 CAS/Workspace 命令可以消费 `SymbolicDifferentiationResult`，无需依赖 FormulaDisplay 或解析 LaTeX。

回滚边界是新增文件和新增枚举 case；不需要回退 Plane、Graphing 或数值 evaluator。若后续发现规则条件不足，可以停用新入口而保留旧 differentiator。

## 8. Tests and Golden Validation

新增 `SymbolicDifferentiatorStepTests`，共 5 项：

1. `x²` 生成 `powerRule`，包含 before/after、条件和通过的 verification；
2. `sin(x²)` 生成有序的内层 power rule 与外层 elementary rule；
3. `ln(x)` 记录 `内层函数大于 0` 条件；
4. 可变底数 `logBase` 被拒绝，不产生错误公式；
5. `SymbolicDifferentiationResult` 通过 Codable round-trip。

既有 `SymbolicDifferentiatorTests` 保持不变，用于验证旧 API 的基础、乘积、商、幂、三角、链式、指数、对数和不支持节点行为。

## 9. Architecture and API Boundary

本轮保持以下依赖方向：

```text
Expr
  -> SymbolicDifferentiatorSteps
  -> SymbolicDifferentiationResult
  -> DerivationStep / FormulaDisplay adapter (future)
```

求导 Core 不依赖 SwiftUI、FormulaDisplay、MathInput、Workspace 或 Plane。`before`/`after` 是 `Expr`，展示层未来只需建立一次结构化 bridge，不应通过字符串往返计算。

## 10. Risks and Non-Goals

- verification 目前是规则契约，不是形式化证明；
- steps 记录局部节点变换，没有 source path，因此未来 MathInput bridge 仍需补 source map；
- derivative 结果尚未自动经过 canonical simplifier；例如 `x²` 仍可能产生包含 `x^1` 与 `1` 的结构；
- 没有高阶导数专用 API，但可以组合调用；
- 没有积分、极限、级数、分段求导或矩阵微分；
- 没有 rewrite termination、复杂度预算或 expression growth guard。

## 11. Validation Gate

本轮 focused gate：

```text
swift test --filter SymbolicDifferentiatorStepTests
```

结果：5/5 passed。该测试先完成了完整 MathCore test target 的编译，未引入新的编译错误；完整 package、MathInputKit、WorkspaceKit 和 generic App build 仍需作为本轮最终门禁执行。

## 12. Recommended Next Iteration

下一阶段应把 `SymbolicDifferentiationResult` 接入统一 `CASOperation` 边界，新增一个明确的 `differentiate` operation request/result，而不是让 Workspace 直接调用 differentiator。准入条件：

1. operation result 能携带 derivative 与 steps；
2. unsupported differentiation 能携带结构化 diagnostic；
3. 旧 `Expr?` 调用保持兼容；
4. 简化后的 derivative 与原始 derivative 都能区分；
5. MathInput/Workspace 只负责 lowering 和 command routing，FormulaDisplay 只负责显示。

## 13. Repository Changes

- 新增 Core 步骤投影 API、规则枚举 case 和 MathCore 测试；
- 新增本审计文档；
- 未修改并行 dirty 文件；
- 未执行 reset、stash、restore、checkout；
- 未 commit；
- 未 push。
