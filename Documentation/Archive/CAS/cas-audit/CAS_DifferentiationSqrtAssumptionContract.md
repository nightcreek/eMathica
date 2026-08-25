# CAS Differentiation — Structured `sqrt` Assumption Contract

## 1. Workspace Status

审计基线来自当前工作区。`SharedLibraries` 位于 `/Users/night_creek/开发/eMathica-main/SharedLibraries`，当前分支为 `main`，HEAD 为 `16b2af582b8e3cc51d1dc8a3dc230eb50850c881`。工作树在本阶段开始前已经不干净，存在此前 CAS、MathCore、FormulaKeyboard 和其他模块的未提交修改；本阶段未清理、覆盖或提交这些修改。

`eMathica` 位于 `/Users/night_creek/开发/eMathica-main/eMathica`，当前分支为 `main`，HEAD 为 `288677d182062523d061b4bd586a3c5d042e90b2`。该工作树同样保留既有修改。本阶段未执行 commit 或 push。

## 2. Existing sqrt Audit

旧规则位于 `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SymbolicDifferentiator.swift` 的 `differentiateFunction(_:args:variable:)`，原实现直接构造：

```text
d sqrt(u) = u' / (2 * sqrt(u))
```

该路径没有结构化的 `nonnegative(u)` 或 `positive(u)` 条件。通过旧 `differentiate(_:withRespectTo:)` 和旧 step facade 时，`sqrt(x)` 可能直接得到导数表达式，因而会丢失导函数定义域。这属于条件不安全的 legacy 行为。

本阶段在 `CASCore/DifferentiationContract.swift` 的递归结构化入口拦截 `.function(.sqrt, ...)`，并在两个 legacy 投影入口中只投影已证明的 `.success`。旧 sqrt 公式本身没有扩展为新公式；它不再作为顶层 sqrt 的无条件语义出口。

## 3. Function Domain vs Derivative Domain

在默认的实值初等函数域内，sqrt 需要区分两个条件：

| 语义 | 结构化条件 | 说明 |
|---|---|---|
| 原函数定义域 | `nonnegative(argument)` | `sqrt(u)` 在 `u >= 0` 时有实值 |
| 导函数定义域 | `positive(argument)` | `u' / (2 sqrt(u))` 的分母要求 `u > 0` |

两者均作为 `requiredAssumptions` 保留，不能把 `u >= 0` 自动升级为 `u > 0`。当前假设系统允许安全的 `positive(u) -> nonnegative(u)`，并识别 `exp(u)` 为正；没有加入 `x² > 0` 或 `sqrt(x²)=x` 之类不安全推理。

## 4. Structured Condition Migration

新增 `differentiateSquareRoot`，输入为 `DifferentiationAssumptionContext`，不读取字符串条件，也不使用全局状态。它：

1. 检查 sqrt 参数个数；
2. 递归求导参数；
3. 建立 `AssumptionSet([.nonnegative(argument), .positive(argument)])`；
4. 对每个谓词执行 `proving`；
5. 构造 `u' / (2 sqrt(u))`；
6. 将结构化条件写入 `DerivationStep.requiredAssumptions`；
7. 通过聚合上下文返回 `success`、`successWithConditions` 或 `invalid`。

展示用 `conditions` 仍保留中文说明，但它不再承担数学语义。

## 5. Assumption Propagation

sqrt 使用现有递归聚合协议：内层 derivative 结果先通过 `including` 合并，sqrt 自身条件再通过 `addingRequired` 加入。重复条件由 `AssumptionSet` 去重，完整 Symbol identity（包括 namespace/role）参与条件比较。

验证结果：

- `sqrt(x)` 无假设：返回 `successWithConditions`，同时保留 `nonnegative(x)` 和 `positive(x)`；
- `sqrt(exp(x))`：现有安全规则证明 `exp(x) > 0`，因此两个 sqrt 条件均已证明，返回 `success`；
- `sqrt(x) / x`：聚合 `nonnegative(x)`、`positive(x)` 和 division 的 `nonzero(x)`；正性已知时，`nonzero(x)` 可由现有安全蕴含证明；
- `sqrt(exp(x)) / exp(x)`：sqrt 与 division 条件均可由 `exp` 的正性证明。

## 6. Boundary Handling

- `sqrt(0)` 作为函数值是有定义的，但本求导规则的导函数公式在分母处要求严格正值，因此结构化求导返回 `invalid`，不返回一个看似可用的导数；
- `sqrt(x)` 输入 `zero(x)` 或 `negative(x)`：返回 `invalid`；
- 只有 `nonnegative(x)`：原函数定义域已满足，但导函数定义域未满足，返回 `successWithConditions`；
- `positive(x)`：现有假设模型安全地证明 `nonnegative(x)`，因此可返回 `success`；
- `sqrt(x²)`：不会自动证明 `x² > 0`，仍返回带条件结果；
- 不进行 `sqrt(x²)=x`、`sqrt(x)^2=x` 等变换。

## 7. Derivation Integration

`DerivationStep.requiredAssumptions` 保存：

```text
nonnegative(argument)
positive(argument)
```

`conditions` 仅用于展示，例如“原函数参数非负”和“导函数要求原函数参数为正”。因此后续 UI 可以展示条件，而 CAS 仍通过 `AssumptionSet` 进行判断。

## 8. Legacy Projection

旧 `differentiate(...) -> Expr?` 和 `differentiateWithSteps(...) -> ...?` 均通过结构化 sqrt 结果投影：

- `.success`：返回表达式或带步骤结果；
- `.successWithConditions`：返回 `nil`；
- `.invalid`、`.unsupported`、`.assumptionsInsufficient`：返回 `nil`。

所以 `sqrt(x)` 无假设不会再静默丢弃条件；提供足够的 `nonnegative(x)` 与 `positive(x)` 时可以得到旧表达式投影。

## 9. Tests

新增测试位于 `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorStepTests.swift`，覆盖：

- 结构化 domain conditions；
- `sqrt(exp(x))` 的正性证明；
- `positive` 与 `nonnegative` 边界；
- 零值、负值和 `sqrt(0)`；
- `sqrt(4)` 与 legacy projection；
- `sqrt(x²)` 的保守行为；
- `sqrt(x)/x` 与 `sqrt(exp(x))/exp(x)` 的递归条件传播；
- 同名不同 namespace 的 Symbol identity；
- `DifferentiationResult` Codable round-trip。

`SymbolicDifferentiatorTests.testSqrtX` 同步验证：无假设返回 `nil`，显式满足导函数条件时返回表达式。

## 10. Remaining Rules

本阶段没有迁移 power、积分或其他新求导公式。ln、division、logBase 及其已有结构化契约未修改。sqrt 仍只覆盖当前明确的实值初等函数域；复杂复值分支、分段条件、参数化可导性证明和更强的 theorem proving 不在本阶段范围内。

## 11. Ready / Not Ready

对于下一个“单规则、结构化条件、保守 legacy 投影”的迁移切片，当前基础设施为 **Ready**：sqrt 的条件可表达、可聚合、可序列化并有测试。

对于无边界审计的广泛 CAS 功能扩展，仍为 **Not Ready**。原因是未迁移规则仍可能通过 legacy fallback 产生未携带完整条件的结果，且当前假设系统不是完整定理证明器。

## 12. Files Changed

本阶段实际修改或新增：

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/DifferentiationContract.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/MathematicalAssumptions.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/SymbolicDifferentiatorSteps.swift`
- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SymbolicDifferentiator.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorStepTests.swift`
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorTests.swift`
- `eMathica/Documentation/cas-audit/CAS_DifferentiationSqrtAssumptionContract.md`

没有修改 fraction reducer、canonicalizer、solver、Plane、Graphing 或 UI。

## 13. Validation

已执行：

```text
cd SharedLibraries/EMathicaMathCore && swift test --quiet
```

结果：232 XCTest 通过，425 Swift Testing 通过，0 failures。输出中的 warning 为已有的 public extension 冗余 `public` 修饰符警告；本阶段未引入新的失败。

MathInputKit、WorkspaceKit 和最终 `git diff --check` 应在本阶段交付前继续执行并记录在最终报告中。

## 14. Repository Changes

- 生产代码：仅增加 sqrt 的结构化求导契约及安全的非负性证明；未修改既有 ln/division/logBase 实现；
- 测试：新增 sqrt 条件、递归传播、边界、identity、Codable 与 legacy projection 覆盖；
- 文档：新增本审计文档；
- commit：未执行；
- push：未执行；
- 既有未提交修改：保留，未清理或覆盖。
