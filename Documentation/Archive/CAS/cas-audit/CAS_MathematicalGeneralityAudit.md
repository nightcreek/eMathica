# CAS Mathematical Generality and Hard-Coded Capability Audit

## 1. Workspace Baseline

审计范围为当前工作树中的两个仓库：`SharedLibraries` 与 `eMathica`。两者均在 `main` 分支，且均存在审计前的未提交修改；本轮没有清理、覆盖、提交或推送这些修改。

| Repository | Branch | HEAD | Upstream | Worktree |
|---|---|---|---|---|
| SharedLibraries | `main` | `16b2af582b8e3cc51d1dc8a3dc230eb50850c881` | `origin/git@github.com:nightcreek/SharedLibraries.git` | dirty；已有 CAS、Algebra、WorkspaceKit、FormulaKeyboard 修改及未跟踪文件 |
| eMathica | `main` | `288677d182062523d061b4bd586a3c5d042e90b2` | `origin/git@github.com:nightcreek/eMathica-Core.git` | dirty；已有 Plane 修改及 `Documentation/cas-audit/` |

基线命令：`git status --short`、`git branch --show-current`、`git rev-parse HEAD`、`git remote -v`、`git rev-list --left-right --count @{upstream}...HEAD`。SharedLibraries 相对 upstream 为 ahead 17，eMathica 为 ahead 5；这些数字反映既有本地历史，不代表本轮提交。

## 2. Audit Scope

本轮检查了 `Expr`、`Symbol`、`SymbolicDifferentiator`、`ExpressionSimplifier`、`ExpressionNormalizer`、`PolynomialExpander`、`ExactPolynomial`、`ExactFactorizer`、`EquationSolver`、`LinearRelationSolver`、`PolynomialInequalitySolver`、`CASOperation`、Workspace CAS adapter/service、Graph classifier/sampler，以及相关 XCTest/Swift Testing 文件和既有 CAS audit 文档。

审计方法包括源码调用链阅读、结构化 AST 反例、任意变量名/参数测试、边界输入测试、既有 package 测试和新增审计测试。没有使用 LaTeX 或显示字符串判断数学结构。

## 3. Capability Inventory

当前核心语义模型是 `Expr`，变量由 `Symbol` 表示。`CASOperation` 已将 simplify、expand、factor、reduceFraction、solve、solveInequality、substitute、evaluate、differentiate 接入统一请求/结果边界。实际算法仍是多个明确范围的局部算法，而不是一个完备符号引擎。

## 4. Claimed vs Actual Support

| Capability | Claimed support | Actual supported mathematical domain | Algorithm type | Hard-coded limitations | Counterexamples | Verdict |
|---|---|---|---|---|---|---|
| Differentiation | symbolic differentiation | 递归处理常量、任意 `Symbol`、加乘除、幂、有限内建函数；变量指数通过 `exp(v ln u)` 重写 | 通用递归规则，但域受限 | `abs/floor/ceil/min/max/custom`、关系、piecewise 等返回 nil；变量底 logBase 被拒绝；复数/分支未建模 | `d/dx log_x(x)` 不再给出伪结果；绝对值仍 unsupported | Domain-Limited but Valid（实现域内）；不是完整微积分 |
| Simplification | expression simplifier | 常量整数折叠、单位元、零元、扁平化、整数有理数约分、`u^1/u^0` | 有限规则集合 | 不合并一般同类项，不做交换/结合规范序，不处理变量分式和一般幂 | `x + x`、`x^2*x^3` 不形成统一多项式标准形；`x^0` 未携带 `x != 0` 条件 | Domain-Limited but Valid；`u^0` 在未声明约定下 Incorrect or Unsafe |
| Expansion / like-term collection | polynomial expansion | `ExactPolynomial` 对整数/有理/有限 decimal 系数、非负整数幂、允许变量集合做精确稀疏多项式展开 | 有明确适用域的完整算法 | `maxDegree`、`maxTermCount`；默认变量是 x/y；符号系数和变量分母不支持 | `x^3` 默认拒绝；参数系数 `a*x` 拒绝；任意新 Symbol 需显式放入 options | Domain-Limited but Valid |
| Factorization | exact factorization | 差平方；一元二次且有理根的因式分解 | 固定模板 + 有明确域的有限算法 | 默认最多二次，默认变量域 x/y；符号系数、一般高次、不可约表达式不处理；返回 unchanged/no steps | `x^4-1`、`x^6-y^6`、`a*x+a*y` 无因式分解 | Pattern-Only（差平方）；Domain-Limited but Valid（二次有理根）；不得称完整 factorization |
| Equation solving | equation solver | 旧 `EquationSolver` 主要为 Double 一元一次/二次和 Newton；新 linear/exact quadratic 边界为 exact rational、实数域 | 有明确适用域的有限算法 + 数值启发式 | 二次只看 `a,b,c`；高阶/三角/一般参数方程不支持；Newton 依初值 | `sin(x)=0` 无符号通解；高阶根只在有理根路径可证时返回 | Domain-Limited but Valid；Newton 单独为 Heuristic |
| Inequality | polynomial/linear relation | 精确一元一次关系及部分实多项式符号区间 | 有明确适用域的算法 | 变量、次数、系数域和根求解范围受限；条件组合有限 | 非有理根或高阶未完整覆盖 | Domain-Limited but Valid |
| Substitution/evaluation | semantic substitution and numeric evaluation | AST 递归替换；数值 evaluator 使用 Double/环境 | 通用递归替换；数值解释器 | 不是符号求值；exact/approximate 是不同路径；定义域错误由 evaluator 返回 | `1/3` 的数值路径近似；显示层不能作为 CAS 语义 | Domain-Limited but Valid |
| Trigonometric identities | symbolic trig transformation | 仅导数规则中生成 sin/cos/tan 结构 | 有限规则集合 | 无恒等式规范化、周期/分支/化简系统 | `sin(x)^2+cos(x)^2` 不证明为 1 | 未实现 |

## 5. Derivative Generality Audit

`SymbolicDifferentiator.differentiate` 与 `differentiateWithSteps` 都按 `Expr` 递归，不依赖变量名 `x`。新增审计测试覆盖 `q`、`theta`、`u` 和 2、3、5、-3 等整数指数；也覆盖 `x^n`（n 为独立参数）、`x^x`、以及对另一个变量求导。

支持边界：

- 常整数、有理/decimal/real 节点被视为常量；指数只要不包含求导变量即可使用形式 `n*u^(n-1)*u'`。
- `u(x)^n` 通过递归链式乘积规则支持。
- `x^a` 中 `a` 为独立 Symbol 时可生成形式导数。
- `x^(1/2)` 与 `x^(-3)` 可表达为对应 `Expr.power` 并递归处理。
- `x^x`、`f(x)^g(x)` 只有在 `f/g` 可由当前内建规则求导时才会工作；其一般变换依赖 `u^v = exp(v ln u)`，因此只在实数正底数等定义域内成立。
- `d/dy(x^n)` 返回 0，依靠 Symbol 身份比较，而非名称分支。
- `d/dx(a^x)` 可处理 `a` 为独立符号，但结果携带的域假设没有独立的语义 assumption AST。
- `logBase` 仅在底数与变量无关时使用常底公式。此前旧实现错误地接受变量底数；本轮已改为返回 nil，并增加回归测试。

因此求导是当前最接近通用递归规则的能力，但不是 General：定义域、复数分支、不可导点、分支切割和条件结果没有进入结构化结果模型。步骤中的 condition 目前是字符串说明，不是可计算条件树。

## 6. Factorization Generality Audit

`ExactFactorizer` 的代码和文档明确表明它是首个 exact slice。第一条路径只识别两个平方项的差，第二条路径调用 `ExactQuadraticModel`，要求一元二次并能得到有理根。其系数域是整数/有理数精确系数，不能把一般符号参数当作系数域元素。

实际反例：

- `x^n-y^n`、`x^n+y^n`：没有一般 n 的因式分解算法。
- `a*x+a*y`：符号系数未进入 `ExactPolynomial` 的 exact coefficient 域。
- `x^4-1`、`x^6-1`：默认二次边界拒绝，返回 unchanged/no steps。
- `x^4+2*x^2+1`：没有一般高次多项式因式分解入口。
- `x^2+(a+b)x+ab`：参数系数不支持。
- 多变量多项式：`ExactPolynomial` 可作为展开模型保留多个 Symbol，但 `ExactFactorizer` 的默认因式分解路径并不提供多变量因式分解算法。

因此差平方应标记为 Pattern-Only；二次有理根是 Domain-Limited but Valid。不能将其对外称为完整 factorization。

## 7. Simplification and Rewrite Audit

没有发现 `RewriteRule`、模式变量、条件规则、规则优先级、固定点循环、复杂度预算或统一重写引擎。当前简化主要是 `ExpressionSimplifier` 内部的递归 `switch` 和若干局部构造规则；`ExpressionNormalizer` 只做递归扁平化，不做完整 canonical form。

已实现的规则在普通代数恒等元域内是有限、可审计的，但存在两个边界：

1. `u^0 -> 1` 没有记录 `u != 0` 或定义域约定；对 `0^0` 或未定义表达式，结果可能过度断言。
2. `x*0 -> 0`、单位元和否定规则没有统一的“表达式定义域/非有限值”语义；它们适合作为受限 formal-expression simplifier，不应被包装成全域实函数等价变换。

没有固定点迭代，因此当前主要风险不是重写死循环，而是能力不完备、规则边界和条件丢失。

## 8. Equation Solving Audit

旧 `EquationSolver` 的一元二次路径使用 Double 判别式和 tolerance，Newton 路径使用初值、迭代次数和 Double evaluator，属于 numeric solver / heuristic，而不是精确符号方程系统。新 `LinearRelationSolver` 与 `ExactQuadraticEquationSolver` 使用 exact rational 系数和实数解集合，具备显式 unsupported/overflow/非有理根诊断，但仍只覆盖一元低阶域。

当前没有可证明完备的多项式根、一般方程组、不等式全域求解或条件解合成。返回解的代回验证在 exact quadratic/linear 局部存在；旧 Double solver 的结果不能被解释为精确解，也没有统一表达无解、多解、参数退化和条件解的完整语义。

## 9. Symbol and Variable Independence

求导的 `Symbol` 比较是结构身份比较，已通过非 x 变量测试。`ExactMonomial` 也保留 `[Symbol: Int]`，理论上不只支持 x；但默认 `PolynomialExpansionOptions.default2D` 明确只含 x/y，且 `ExactPolynomialExpander` 的变量检查按 `symbol.name` 集合判断，存在 namespace/role 同名冲突风险。因式分解和图形分类更明显地依赖默认 x/y 约定；GraphClassifier 还存在针对 x²/y² 的几何识别分支，这属于图形分类特例，不是 CAS 因式分解算法。

## 10. Parameter and Exponent Generality

求导没有把指数枚举为 2、3；任意 `Expr` 指数可进入常指数或一般指数分支。但“指数不含变量”只是结构判断，未携带实数域、底数非零/正数等假设。多项式展开则有真实的 `maxDegree` 与 `maxTermCount` 限制，并要求非负整数幂；这属于明确有效域，而不是隐藏缺陷。

因式分解当前的次数限制来自 `default2D.maxDegree = 2` 和 `ExactQuadraticModel`，不是通用任意次数算法。

## 11. Assumptions and Domain Conditions

`DerivationStep.conditions` 和 `DomainConditionFormula` 能表达部分文本/实区间条件，但求导结果本身仍是 `Expr` 加字符串步骤；没有统一的可组合 assumption context。幂、根、log、反三角、tan、变量底 logBase 的定义域和分支信息不完整。

## 12. Hard-Coded Pattern Findings

主要发现：

- P0/P1 风险已修复一项：变量底 `logBase` 不再错误应用常底导数规则。
- P1：`ExactFactorizer` 的差平方检测是明确固定模板，应标记 Pattern-Only。
- P1：`ExactQuadraticModel` 是低次数有限算法，不能推导为一般 factorization/solver。
- P2：默认展开变量集合 x/y 和按名称检查 Symbol，限制通用 Symbol 身份。
- P1：`ExpressionSimplifier` 的 `powerZero` 无条件返回 1，可能丢失定义域条件。
- P2：GraphClassifier 的 x²/y² 几何分类特例不能替代 CAS 多项式语义。

## 13. Counterexample Corpus

本轮新增 `CASMathematicalGeneralityAuditTests.swift`，覆盖：任意变量名、多个正负整数指数、独立符号指数、变量指数、对其他变量求导、高次差式、多变量差式、符号系数因式分解。重点反例包括 `d/dx log_x(x)`、`x^4-1`、`x^6-y^6`、`a*x+a*y`。

## 14. Property-Based Validation

新增测试使用参数数组而不是仅固定 x²/x³ 样例，验证求导分支的变量独立性和指数参数化，并验证受限因式分解对超出声明域的表达式返回无步骤结果。现有 exact polynomial tests 已覆盖展开后的精确系数、同类单项式合并、round-trip 输入。

仍缺少真正随机 AST 生成器、独立 symbolic oracle、统一 `expand(factor(e))` property harness 和系统数值抽样差分。现阶段不能把现有测试数量当作完备性证明。

## 15. Unsafe or Incorrect Behaviors

已修复：变量底 logBase 的错误导数公式。修复策略是结构化拒绝（nil），而不是生成未经证明的结果。

仍存在：`powerZero` 可能在没有 `base != 0` 假设时把未定义表达式化为 1；factorizer 对有限模板之外的输入返回成功 no-op，虽然没有伪造步骤，但调用者必须读取 steps/能力边界，不能把成功解释为完成分解；旧 Newton 结果是近似启发式，不能作为精确解。

## 16. Capability Reclassification

- General：在递归 AST 意义上，变量替换和部分求导规则；但求导整体因函数域/条件模型不足，不能称全域 General。
- Domain-Limited but Valid：exact rational 多项式展开/同类项收集、exact 一元一次关系、部分 exact 二次有理根求解、有限内建函数数值求值。
- Heuristic：Newton 数值求根、Double 判别式路径。
- Pattern-Only：差平方因式分解、GraphClassifier 的 x²/y² 几何识别。
- Incorrect or Unsafe：无条件 `u^0 -> 1` 的全域语义；已修复的变量底 logBase 不再属于此类。

## 17. Required Architecture Changes

继续扩展前需要冻结能力声明，建立：

1. 语义 `AssumptionSet`/可计算 DomainCondition，而非仅字符串条件。
2. 明确 exact / approximate / unevaluated / unsupported 结果类型。
3. 将 polynomial coefficient domain、variable identity 和 degree/term budget 作为正式 contract。
4. 用通用稀疏多项式算法替代因式分解模板，或公开命名为 `DifferenceOfSquaresRewriter`。
5. 让简化器在域条件不足时保留表达式或返回条件结果，不直接断言全域等价。
6. 为求解器增加代回、增根排除、遗漏范围和退化参数的结构化验证。

## 18. Priority Fixes

- P0：无当前证据表明 CAS 必须依赖显示字符串；语义 AST 路径成立。
- P1：冻结“完整 factorization/完整 solver”声明；将差平方明确降级为 Pattern-Only。
- P1：修复/重命名 `powerZero`，引入非零假设或保持 unevaluated。
- P1：完成变量身份（role/namespace）一致性，避免仅按 name 白名单。
- P2：补充 property-based AST 生成、独立数值抽样和 factorization round-trip harness。
- P2：把求导条件从字符串升级为可组合语义条件。

## 19. Ready / Not Ready to Continue Feature Expansion

结论：**Not Ready for further CAS feature expansion**。原因不是当前所有规则都错误，而是仍存在 Pattern-Only 因式分解、无条件幂零次化简和条件模型不完整；继续增加更多模板会放大“样例通过即能力完备”的风险。下一步应先完成最高风险边界收口和能力重分类，再决定是否进入更一般的多项式算法。

## 20. Files Changed

本轮生产代码最小修复：

- `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SymbolicDifferentiator.swift`：拒绝变量底 `logBase` 的错误常底求导路径。

本轮测试：

- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/SymbolicDifferentiatorTests.swift`：变量底回归测试。
- `SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/CASMathematicalGeneralityAuditTests.swift`：参数化变量/指数和因式分解反例测试。

本审计文档：

- `eMathica/Documentation/cas-audit/CAS_MathematicalGeneralityAudit.md`

## 21. Validation

已执行的验证：

- MathCore targeted differentiation and CAS tests：通过；新增泛化审计 3/3，SymbolicDifferentiator 20/20，CAS dispatcher 21/21，intent bridge 12/12，presentation 7/7。
- MathCore full `swift test`：425/425 通过，覆盖 CAS、evaluator、equation、sampling 等现有测试。
- MathInputKit full `swift test`：118/118 通过。
- WorkspaceKit full `swift test`：119/119 通过，其中 `WorkspaceCASOperationServiceTests` 9/9。
- eMathica generic iOS Simulator Debug build：成功；报告既有 Swift warning，包括 `ProjectPreviewRenderer.swift` 的可改 let、Plane 既有 unused/redundant pattern/optional interpolation 等。
- `git diff --check`：SharedLibraries 与 eMathica 均通过。

本轮未把 App targeted XCTest 作为通过依据；此前同一工作树的 targeted App 测试曾在 XCTest 运行前因既有 `FormulaDisplaySwiftUI` undefined symbols 链接问题失败，该问题不属于本轮 Core 修复范围。

## 22. Repository Changes

生产代码确实有一处最小安全修复；没有修改 Plane、UI、显示层或字符串解析路径。新增了审计文档和审计测试；没有提交、没有推送，也没有清理任何既有未提交修改。由于仍有未解决的安全边界，未开始新增 CAS 功能。
