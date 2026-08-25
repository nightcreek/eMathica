# CAS P0.5 — Shared Real Function Domain Policy

## 1. Scope

本轮把实数函数的定义域判断从 `ExprEvaluator` 的函数分支中抽出到 `MathFunctionRegistry` 的 descriptor metadata。

实现位置：

```text
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/MathFunctionRegistry.swift
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/EvaluationCore/ExprEvaluator.swift
```

本轮只覆盖数值实数域，不声称完成符号定义域推理。

## 2. Domain Contract

新增：

```swift
MathFunctionDomainRule
MathFunctionDomainValidation
MathFunctionDescriptor.validateDomain(numericArguments:epsilon:)
```

当前规则：

| Rule | Functions | Condition |
|---|---|---|
| `nonNegative` | `sqrt` | argument >= 0 |
| `positive` | `ln`, `lg` | argument > 0 |
| `tangent` | `tan` | abs(cos(argument)) > epsilon |
| `logarithmBase` | `logBase`, two-argument `log` | base > 0, base != 1, argument > 0 |

其他已注册函数当前使用 `unrestricted`，具体实现仍负责 finite-result 检查。

## 3. Evaluation Flow

```text
Expr function
  -> registry arity validation
  -> evaluate arguments once
  -> registry domain validation
  -> existing numeric implementation
  -> EvaluationResult / EvaluationIssue
```

这消除了 `tan`、`ln`、`lg`、`sqrt`、`logBase` 在 `ExprEvaluator` 中重复的局部域判断。

`CASEvaluator` 的 exact path 仍优先处理可证明的 exact 结果。无法 exact 化时进入 `ExprEvaluator` numeric fallback；负有理数 `sqrt(-1)` 特别避免被错误地保留为 unevaluated。

## 4. Error Mapping

共享 policy 只返回 domain validation，不依赖 UI。`ExprEvaluator` 负责映射到既有 `EvaluationIssueKind`：

- `sqrt` → `squareRootOfNegative`；
- `ln` / `lg` → `logarithmOfNonPositive`；
- `tan` → `tangentUndefined`；
- `logBase` → `invalidLogBase` 或 `logarithmOfNonPositive`。

CAS facade 再将这些 issue 映射为 `ExprDiagnostic.evaluationDomainError`。

## 5. Tests

覆盖：

- registry domain metadata；
- `sqrt(-1)`；
- `ln(0)`；
- `logBase(1, 8)`；
- `tan(pi/2)`；
- CAS domain diagnostic；
- 既有 Plane / Graphing domain golden cases。

验证结果：

```text
MathCore full suite: 425 tests passed
Selected domain/function/CAS suites: 43 tests passed
WorkspaceKit full suite: 118 tests passed
```

## 6. Limits and Next Gate

仍未实现：

- 符号不等式形式的定义域条件；
- 分支函数的条件域；
- 复数域；
- exact 根式、对数和三角恒等式的全面域证明；
- 用户自定义函数域声明。

本轮已为 `CASEvaluationResult` 增加 `domainConditions`，并将有效但未求值的符号函数条件投影到 `CASOperationPresentation`。下一阶段应把 domain rule 与函数实现 capability 进一步组合，并扩展到符号化简、方程和不等式结果。
