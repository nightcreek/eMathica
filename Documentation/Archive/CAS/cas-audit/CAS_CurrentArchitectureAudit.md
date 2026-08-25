# eMathica CAS Current Architecture Audit

审计日期：2026-07-17  
范围：`SharedLibraries`、`eMathica`  ���
方法：代码搜索、符号与调用点追踪、测试执行、Debug build；本轮不修改生产代码。

## 1. Executive Summary

当前 eMathica 已经存在一组实际可运行的计算机代数基础能力，但还不是一个完整 CAS。最准确的定位是：

> `EMathicaMathCore` 中以 `Expr` 为语义表达式树的“局部 CAS 原型 + 数值求值/绘图执行核心”。

已经存在的能力包括：递归语义表达式模型、整数/有理数/小数/实数/符号/常量、四则运算、幂、函数调用、方程/关系/分段/向量/矩阵等节点；局部规范化和简化；有限范围的多项式展开；二次型提取；一元一次/二次方程求解；Newton 数值求根；符号求导；GraphIntent 分类和多种二维采样器。

尚不具备的主要能力包括：统一输入到语义 AST 的生产桥接、统一精确/近似值模型、正式可扩展 rewrite engine、通用方程/不等式求解、因式分解/通分/约分等完整代数变换、积分/极限/级数、复数执行、矩阵运算、计算预算与取消机制。

代码事实还显示两个并行表达式系统：

1. 旧的 `AlgebraExpression` + LaTeX lexer/parser + `AlgebraEvaluator`，主要服务 Plane 的字符串输入和图形分类。
2. 新的 `Expr` + `MathInput AST` lowering + `ExprEvaluator`/`CASCore`，承担更稳定的语义、求值、简化、求导和求解能力。

其中 `MathInput` 到 `FormulaDisplay` 的桥接已经清晰解耦，但 Plane 的主入口仍从字符串进入 `AlgebraCore`，之后又通过持久化的 `editorASTData` 进入 `Expr` lowering。这个双路径是当前 CAS 首阶段的主要架构风险。

## 2. Workspace Status

状态命令：

```text
git status --short --branch
git branch --show-current
git rev-parse HEAD
git remote -v
git status --porcelain=v1 --untracked-files=all
```

| Repository | Branch | HEAD | Upstream | Working tree | CAS-related untracked files |
|---|---|---|---|---|---|
| `SharedLibraries` | `main` | 审计起点：`78f61c63d31cab722dbe85a2af100608596d97df`；最终复核：`1c344c7ed588c2cf1592b15c7fc38856609ecc38` | `origin/main`, `git@github.com:nightcreek/SharedLibraries.git` | 起点不干净；最终复核显示工作树干净、`ahead 1` | 起点和最终复核均未发现 CAS/Algebra/Expression/Evaluator/Graph/Sampling/Solver 等关键词相关未跟踪文件 |
| `eMathica` | `main` | 审计起点：`0d766e096306394d9ce0aa0eb8ddd20c5a8cfa46`；最终复核：`0cebc5456599ab0b5fcc342d32828a54e72a61d1` | `origin/main`，`git@github.com:nightcreek/eMathica-Core.git` | 起点干净；最终复核仅有本审计目录未跟踪、分支 `ahead 1` | 未发现 |

审计过程中未清理、覆盖或提交 `SharedLibraries` 的既有修改。审计运行期间检测到外部并发提交：`SharedLibraries` 新增提交 `1c344c7 Define Formula Keyboard action and behavior contracts`，`eMathica` 新增提交 `0cebc54 Merge Formula Keyboard v1.0 architecture specification`；本审计未执行 commit 或 push。起点 `SharedLibraries` 的未提交内容与 CAS 核心实现无直接关键词关联。

## 3. Search Scope

搜索了以下类别：

- CAS、Algebra、Symbolic、Simplification、Rewrite、Canonical、Normalization
- `Expr`、`MathExpression`、`AlgebraExpression`、`MathNode`、AST、Parser、Serializer
- Evaluator、EvaluationEnvironment、ConditionEvaluator、Substitution、Variable、Binding
- Polynomial、coefficient、degree、quadratic、EquationSolver、root、Newton
- Derivative、Differentiation、Integral、Limit、Taylor、Series
- `GraphIntent`、`GraphClassifier`、`GraphIntentSampler2D`、explicit/implicit/parametric/polar
- MathInput、FormulaDisplay、WorkspaceCommand、ModuleCommandHandler、DocumentCommand
- README、Architecture、Status、ADR、audit、Golden Fixture、Preview/Demo
- Swift Numerics、BigInt、SymEngine、SymPy、Accelerate、Surge、PythonKit、WebAssembly 等外部依赖

构建目录 `.build`、`.swiftpm`、`xcuserdata` 未作为源码事实统计。

## 4. Relevant Files

| Path | Symbol / Type | Role | Current status | CAS relevance |
|---|---|---|---|---|
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/Expr.swift` | `Expr` | 主语义表达式树 | 生产代码 | 最高；当前最接近 CAS Core AST |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/Symbol.swift` | `Symbol`, `SymbolRole`, `SymbolNamespace` | 变量、参数、函数和命名空间 | 生产代码 | 提供稳定符号身份，但环境查找仍兼容 name-only |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/MathFunction.swift` | `MathFunction` | 内建函数标识 | 生产代码 | 函数 identity；名称和 arity 由 registry 提供 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/MathFunctionRegistry.swift` | `MathFunctionRegistry`, `MathFunctionDescriptor` | 函数名称、别名和 arity 契约 | 本轮新增 | 统一函数元数据；不拥有数值实现 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/EvaluationCore/ExprEvaluator.swift` | `ExprEvaluator` | `Expr -> EvaluationResult` 数值求值 | 生产代码 | 主数值执行器；结果核心是 `Double` |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/EvaluationCore/EvaluationEnvironment.swift` | `EvaluationEnvironment` | `Symbol -> Double` 变量环境 | 生产代码 | 旧数值环境；保留兼容，不表达精确值 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASEvaluationEnvironment.swift` | `CASEvaluationEnvironment`, `CASValueResolution` | `Symbol -> CASValue` 运行时环境 | 本轮新增 | CAS exact/approximate/unevaluated 绑定与歧义解析 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/EvaluationCore/ConditionEvaluator.swift` | `ConditionEvaluator` | 方程/关系的数值条件判断 | 生产代码 | 布尔条件执行，不是方程求解器 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/EvaluationCore/EvaluationResult.swift` | `EvaluationResult`, `EvaluationIssue` | 求值成功/未定义错误 | 生产代码 | 已有可传播错误，但覆盖面有限 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/ExpressionNormalizer.swift` | `ExpressionNormalizer` | 加法/乘法扁平化、单元素收缩 | 生产代码 | 局部规范化，不是规则引擎 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/ExpressionSimplifier.swift` | `ExpressionSimplifier` | 常量折叠、零/一规则、双重负号、有理数约分 | 生产代码 | 局部符号简化 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/Canonicalizer.swift` | `Canonicalizer`, `CanonicalExpr` | 将部分 `Expr` 转为规范表示 | 生产代码 | 有 CAS 方向的原型；部分节点降为 `unknown` |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/PolynomialExpander.swift` | `PolynomialExpander` | 有限变量集合、次数和项数内的展开 | 生产代码 | 受限多项式变换 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/QuadraticFormExtractor.swift` | `QuadraticFormExtractor` | 二次型提取 | 生产代码 | Plane 圆锥曲线识别/方程求解基础 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/EquationSolver.swift` | `EquationSolver` | 一元线性/二次、Newton 数值根 | 生产代码 | 局部方程求解；不是通用 solver |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/SymbolicDifferentiator.swift` | `SymbolicDifferentiator` | 局部符号求导 | 生产代码 | 已有微积分原型，仅支持导数 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraExpression.swift` | `AlgebraExpression`, `AlgebraEquation` | 旧的字符串/LaTeX 代数 AST | 生产代码且仍在 Plane 主入口使用 | 与 `Expr` 重复表达代数概念 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/Parsing/AlgebraLatexParser.swift` | `AlgebraLatexParser` | LaTeX -> `AlgebraExpression` | 生产代码 | 旧输入解析路径；有隐式乘法、函数和方程支持 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraEvaluator.swift` | `AlgebraEvaluator` | `AlgebraExpression -> Double?` | 生产代码 | 第二套数值求值器；错误压缩为 `nil` |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraCore.swift` | `AlgebraCore.analyzePlaneLatex` | Plane 解析、简化、变量分析、图形分类 | 生产代码且主链路使用 | 图形分析 facade，不是通用 CAS facade |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/MathExpressionLowering.swift` | `MathNodeSemanticLowering` | MathInput `MathNode` -> `Expr` | 生产代码 | 关键编辑模型到语义模型桥接 |
| `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift` | `MathNode`, `TemplateNode`, `EditorState` | 结构化编辑 AST 与 cursor/selection | 生产代码 | 编辑模型，不应直接等同 CAS AST |
| `SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/Projection/FormulaDisplayBridge.swift` | `FormulaDisplayBridge` | `MathFormula` -> `FormulaDisplayDocument` | 生产代码 | 显示桥接；未承担计算语义 |
| `SharedLibraries/EMathicaFormulaDisplayKit/Sources/EMathicaFormulaDisplayCore/Model/FormulaDisplayDocument.swift` | `FormulaDisplayDocument` | 结构化显示文档 | 生产代码 | 显示模型，不是 CAS 输入模型 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/GraphCore/GraphIntent.swift` | `GraphIntent` | 显式、隐式、参数、极坐标、点、圆锥等绘图意图 | 生产代码 | CAS/Graphing 边界类型 |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SamplingCore/Sampling2D/GraphIntentSampler2D.swift` | `GraphIntentSampler2D` | GraphIntent -> SampleSet2D | 生产代码 | 直接消费 `ExprEvaluator` |
| `eMathica/CalculatorModules/Plane/Services/PlaneExpressionService.swift` | `PlaneExpressionService` | 用户字符串 -> `AlgebraCore` | 生产代码且主链路使用 | 当前 Plane 字符串入口 |
| `eMathica/CalculatorModules/Plane/Services/PlaneSemanticIntentResolver.swift` | `PlaneSemanticIntentResolver` | `editorASTData` -> EditorState -> `Expr` -> GraphIntent | 生产代码且预览/绘图链路使用 | 新语义路径 |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Commands/WorkspaceCommand.swift` | `WorkspaceCommand` | UI/工具到 workspace 的命令 | 生产代码 | CAS 操作命令尚未成为结构化请求 |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/Commands/ModuleCommandHandling.swift` | `ModuleCommandHandler` | 模块命令处理协议 | 生产代码 | 可作为未来 CAS 操作入口 |
| `SharedLibraries/EMathicaDocumentKit/Sources/EMathicaDocumentKit/EMathicaDocument.swift` | `EMathicaDocument.apply` | `DocumentCommand` 应用 | 生产代码 | 持久化/文档状态边界，不拥有 CAS 运算 |

## 5. Current CAS Definition

### A. 当前实现定位

选择：**已有初步 CAS 原型，同时包含成熟度较高的数值计算/绘图执行核心**。

理由：

- `Expr` 有递归结构、符号、常量、方程、关系、函数定义、向量、矩阵和 `unknown` 节点。
- `ExpressionSimplifier`、`ExpressionNormalizer`、`Canonicalizer` 和 `PolynomialExpander` 明确承担符号变换职责。
- `EquationSolver` 返回 `.exact(value: Expr)` 或 `.numeric(value: Double, tolerance: Double)`，说明代码已经区分部分精确/近似求解结果。
- `SymbolicDifferentiator` 实际构造导数表达式。
- 但 `ExprEvaluator` 主要把结果变成 `Double`，`AlgebraEvaluator` 进一步把所有失败压成 `nil`；方程求解只覆盖一元线性/二次和 Newton；没有通用 rewrite、积分、极限或高阶 solver。

因此不能称为“完整 CAS”，也不准确称为“仅有数值求值器”。

### B. 历史事实逐项验证

| 历史说法 | 当前事实 | 主链路/遗留判断 |
|---|---|---|
| MathInput 使用 AST | 是。`MathNode`/`EditorState` 为 `Hashable, Codable`，含 sequence、character、symbol、operator、placeholder、template | 生产使用；`PlaneSemanticIntentResolver` 从 `editorASTData` 解码 |
| FormulaDisplay 与 MathInput 解耦 | 是。`FormulaDisplayBridge` 只把 `MathFormula` 投影为 `FormulaDisplayDocument`/Markup | 生产使用；没有发现 CAS 依赖 DisplayDocument |
| Evaluator 支持 `sqrt`, `ln`, `lg`, `logBase` | 是。`ExprEvaluator` 有全部分支，并有错误处理；`AlgebraEvaluator` 只覆盖 `log/ln`，无 `lg/logBase` | 两套实现，能力不一致 |
| `explicitY` | 是。`GraphIntent` 与 `GraphClassifier` 存在，采样器有对应路径 | 生产使用 |
| `explicitX` | 是。存在并有采样测试 | 生产使用 |
| `parametric2D` | 是。含 x/y/parameter/range | 生产使用 |
| `polar2D` | 当前名称是 `.polar`，不是 `.polar2D` | 生产使用；旧术语需避免误导 |
| `implicit2D` | 当前名称是 `.implicit(relation:)` | 生产使用；`ImplicitCurveSampler2D` 仅支持 equality |
| `WorkspaceCommand -> ModuleCommandHandler -> DocumentCommand.apply` | 是。`WorkspaceState.dispatch`、模块 handler 输出 `DocumentCommand`，`EMathicaDocument.apply` 执行 | 生产使用；尚无专门 CAS operation request |

## 6. Expression Model Inventory

### 6.1 `Expr`：当前主语义模型

路径：`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/SemanticCore/Expr.swift`  
所属 target：`EMathicaMathCore`  
协议：`Codable, Equatable, Sendable`；**没有 `Hashable`**。

节点：

- 数值：`integer(Int)`、`rational(Int, Int)`、`decimal(String)`、`real(Double)`
- 名称：`symbol(Symbol)`、`constant(MathConstant)`
- 运算：`add`、`multiply`、`power`、`negate`、`divide`
- 函数：`function(MathFunction, arguments: [Expr])`
- 关系：`equation`、`relation`、`chainedRelation`
- 高级结构：`piecewise`、`tuple`、`vector`、`matrix`
- 定义：`assignment`、`functionDefinition`
- 扩展：`unknown(String)`

能力判断：支持递归、变量、常量、一元/二元运算、函数调用、方程、不等式关系、列表/向量/矩阵节点和未知节点；不包含专门的微积分节点，但可通过 `function` 与后端操作表达微积分结果。它是语义模型，不承担 cursor/selection，也不包含显示布局。

### 6.2 `CanonicalExpr`：规范化输出模型

路径：`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CanonicalExpr.swift`  
协议：`Codable, Hashable, Equatable, Sendable`。

它将 `add`/`multiply` 改名为 `sum`/`product`，保留数值、符号、常量、幂、函数、关系、分段和 `unknown`。`Canonicalizer.toCanonical` 对 tuple/vector/matrix/assignment/functionDefinition/chainedRelation 直接生成 `unknown`，因此不是无损语义 AST。

### 6.3 `AlgebraExpression`：旧代数 AST

路径：`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/AlgebraCore/AlgebraExpression.swift`  
协议：`Hashable, Codable`，但**不是 `Sendable`**。

节点只有 `number(Double)`、`symbol(String)`、`add`、`multiply`、`divide`、`power`、单参数 `function(String, AlgebraExpression)`；方程另由 `AlgebraEquation` 包装。没有直接的 relation、不等式、vector、matrix、piecewise、assignment 或未知节点。

它通过 `AlgebraExpression.toSemanticExpr()` 转为 `Expr`，转换会把所有数字转换为 `integer` 或 `real`，丢失原始小数文本和有理数精确结构；未知函数转为 `.custom(name)`。

### 6.4 MathInput 编辑 AST

路径：`SharedLibraries/EMathicaMathInputKit/Sources/EMathicaMathInputCore/AST/MathEditorAST.swift`  
类型：`MathNode`、`TemplateNode`、`TemplateField`、`EditorState`。

它明确承担编辑状态：`placeholder`、`EditorCursor`、`EditorSelection`、路径和模板 field。模板覆盖 fraction、sqrt、superscript、absolute value、limit、sum、integral、matrix、piecewise、parametric 等编辑结构。它是编辑模型，不是完整语义模型；`MathNodeSemanticLowering` 才把它转换成 `Expr`。

### 6.5 `MathExpression`：持久化/应用包装模型

路径：`SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/MathExpression.swift`。

它同时保存 `displayText`、`rawInput`、`normalizedExpression`、`simplifiedExpression`、多个 LaTeX 字段、`AlgebraAnalysisResult`、图形元数据、`editorASTData`、`sourceExpression` 和 `computeExpression`。它是应用/文档包装类型，不是单一 CAS AST。其大量字符串字段说明当前持久化仍保留兼容和派生文本，而不是只保存语义树。

### 6.6 模型转换链

当前主要生产路径有两条：

```text
KeyboardAction / input token
  -> MathEditorEngine
  -> MathNode / EditorState
  -> MathFormula
  -> FormulaDisplayBridge
  -> FormulaDisplayDocument / Markup
```

Plane 的旧/主输入路径：

```text
用户字符串
  -> PlaneExpressionService
  -> AlgebraCore.analyzePlaneLatex
  -> AlgebraLatexParser
  -> AlgebraExpression / AlgebraEquation
  -> AlgebraSimplifier + PlaneAlgebraClassifier
  -> AlgebraAnalysisResult / MathExpression.algebra
```

Plane 的语义绘图路径：

```text
MathExpression.editorASTData
  -> JSONDecoder(EditorState)
  -> MathNodeSemanticLowering
  -> Expr
  -> GraphClassifier
  -> GraphIntent
  -> GraphIntentSampler2D
  -> ExprEvaluator / specialized samplers
  -> SampleSet2D
```

当前风险：字符串和 LaTeX 仍是 Plane 输入入口；`AlgebraExpression` 与 `Expr` 重复表示相同的加法、乘法、幂、函数概念；`MathExpression` 同时承担输入、显示、分析、绘图元数据和持久化兼容字段。

## 7. Evaluator Inventory

### 7.1 `ExprEvaluator`

路径：`EMathicaMathCore/EvaluationCore/ExprEvaluator.swift`。  
输入：`Expr` + `EvaluationEnvironment`。  
输出：`EvaluationResult.value(Double)` 或 `.undefined(EvaluationIssue)`。  
纯度：值类型、无 UI/Workspace 依赖，调用层面可视为纯函数；`options` 是值类型，适合并发只读使用。

支持：整数、有理数、小数、实数、pi/e、符号环境、add/multiply/negate/divide/power、piecewise 条件分支、sin/cos/tan、exp、ln、lg、二参数 log/logBase、sqrt、abs、floor、ceil、min/max、sinh/cosh/tanh。

不支持直接求值：imaginaryUnit、infinity、equation、relation、chainedRelation、tuple、vector、matrix、assignment、functionDefinition、unknown。`asin/acos/atan/custom` 在当前实现中返回 unsupported，尽管 `MathFunction` 枚举包含它们。

错误：missing variable、division by zero、negative sqrt、non-positive log、tan undefined、invalid power、ambiguous log base、invalid log base、unsupported expression、non-finite result。

精度和域策略：所有成功值最终是 `Double`；有理数在求值时转 Double；`epsilon = 1e-12` 用于除零、log base 1、整数幂判断；`finiteResult` 拦截 NaN/Infinity；角度按弧度处理，代码没有 angle-unit 参数。

### 7.2 `AlgebraEvaluator`

路径：`EMathicaMathCore/AlgebraCore/AlgebraEvaluator.swift`。  
输入：`AlgebraExpression` + `[String: Double]`。  
输出：`Double?`。

支持：number、pi/e、变量、加乘除幂、sin/cos/tan/sqrt/abs/log/ln/exp。未知变量、除零、非法 sqrt、未知函数等全部返回 `nil`，没有结构化错误类型，没有非有限值分类，没有参数数量模型。

它是重复且较弱的数值执行器。Plane 测试仍直接调用它，例如 `eMathica/eMathicaTests/eMathicaTests.swift` 中的 `AlgebraEvaluator.evaluate(...)`。

### 7.3 `ConditionEvaluator`

路径：`EMathicaMathCore/EvaluationCore/ConditionEvaluator.swift`。  
输入：`Expr` relation/equation/chainedRelation + 数值环境。  
输出：`ConditionEvaluationResult`：satisfied、unsatisfied、undefined。

它是布尔条件判断器，不是符号不等式求解器，也不是一般方程求解器。

### 7.4 `EquationSolver`

路径：`EMathicaMathCore/SemanticCore/EquationSolver.swift`。  
输入：`Expr` 或 equation/relation + `Symbol`。  
输出：`EquationSolutionSet`，包含 exact `Expr` 或 numeric `Double` 解。

支持：一元线性、一元二次、判别式、无实解、无限解，以及依赖 `SymbolicDifferentiator` + `ExprEvaluator` 的 Newton 单根搜索。没有多项式通用求解、方程组、不等式、多解条件集或复数解。

### 7.5 `SymbolicDifferentiator`

路径：`EMathicaMathCore/SemanticCore/SymbolicDifferentiator.swift`。  
输入/输出：`Expr -> Expr?`。

支持常数、符号、加法、乘法、幂、商、部分三角/双曲/指数/对数/根式链式法则。对 abs、floor、ceil、min、max、custom、关系、分段、向量、矩阵等返回 nil。它没有独立的 derivative node，也没有后续自动简化保证。

## 8. Data Flow

### Plane 绘图主链路

```text
Plane input string
  -> PlaneExpressionService / AlgebraCore.analyzePlaneLatex
  -> AlgebraAnalysisResult / MathExpression

MathExpression.editorASTData
  -> EditorState
  -> MathNodeSemanticLowering
  -> Expr
  -> GraphClassifier
  -> GraphIntent
  -> GraphIntentSampler2D
     ├── ExplicitFunctionSampler2D -> ExprEvaluator per sample
     ├── ParametricCurveSampler2D  -> ExprEvaluator per sample
     ├── PolarCurveSampler2D      -> ExprEvaluator per sample
     ├── ImplicitCurveSampler2D   -> ExprEvaluator per grid cell
     └── Conic/Primitive/Piecewise samplers
  -> SampleSet2D / SamplingIssue
  -> Plane renderer
```

`GraphIntent` 当前实际存在：`.explicitY`、`.explicitX`、`.implicit`、`.parametric2D`、`.polar`、`.point`、`.circle`、`.conic`、`.piecewise`、`.unknown`。用户历史名称 `polar2D`/`implicit2D` 对应当前枚举的 `.polar`/`.implicit`。

绘图没有发现另一套 `FunctionEvaluator`。显式、参数、极坐标和隐式采样器都持有 `ExprEvaluator`，并在采样点/网格点重复解释完整 `Expr`；没有 compiled evaluator、memoization 或表达式执行计划。采样器自身包含绘图算法逻辑（细分、断点检测、marching-squares 类隐式插值），这部分不应全部下沉到 CAS。

Workspace 命令链为：

```text
WorkspaceCommand
  -> WorkspaceState.dispatch
  -> ModuleCommandHandler.handle
  -> ModuleCommandOutput.documentCommands
  -> EMathicaDocument.apply(DocumentCommand)
```

当前 `WorkspaceCommand.createFunction(expression: String)` 仍是字符串入口，尚无结构化 `CASOperationRequest`。

## 9. Capability Matrix

状态：已实现并有测试 / 已实现但测试不足 / 局部实现 / 仅有模型或接口 / 仅规划 / 未实现 / 无法确认。

| Capability | Status | Evidence |
|---|---|---|
| 整数、浮点数、小数 | 已实现并有测试 | `Expr`；`EvaluationCoreTests` |
| 有理数 | 局部实现 | `Expr.rational` 和简化约分有测试；求值立即转 Double |
| 常量 pi/e | 已实现并有测试 | `MathConstant`、`ExprEvaluator` |
| 变量和环境 | 已实现并有测试 | `Symbol`、`EvaluationEnvironment` |
| 一元正负号 | 已实现并有测试 | `Expr.negate`、简化双重负号 |
| 加减乘除 | 已实现并有测试 | `ExprEvaluator`、`CASCoreTests` |
| 幂 | 已实现并有测试 | 幂求值、幂简化、求导测试 |
| 括号/嵌套表达式 | 局部实现 | Parser 和递归 `Expr` 支持；MathInput lowering 受模板覆盖范围约束 |
| 函数调用 | 局部实现 | `MathFunction` 和两套 evaluator；函数 arity/命名不一致 |
| 基本数值求值 | 已实现并有测试 | `ExprEvaluator`、`EvaluationCoreTests` |
| sqrt、ln、lg、logBase | 局部实现 | `ExprEvaluator` 支持；旧 `AlgebraEvaluator` 不一致 |
| 三角/指数 | 已实现并有测试 | `ExprEvaluator`、Sampling tests |
| 反三角函数 | 仅有模型或接口 | `MathFunction` 和 differentiator 有部分公式，`ExprEvaluator` 返回 unsupported |
| abs/floor/ceil | 已实现并有测试 | `ExprEvaluator` |
| 分段函数 | 局部实现 | `Expr.piecewise`、`ConditionEvaluator`、piecewise sampler；无通用符号变换 |
| 多变量环境 | 局部实现 | `EvaluationEnvironment` 仍为 `[Symbol: Double]`；`CASEvaluationEnvironment` 已支持结构化值，尚无函数绑定 |
| 常量折叠 | 已实现并有测试 | `ExpressionSimplifier` |
| x+0、x-0、x*1、x*0、x/1 | 局部实现 | add/multiply/部分 divide 规则；没有完整语义等价测试矩阵 |
| 双重负号 | 已实现并有测试 | `CASCoreTests` |
| 同类项合并 | 局部实现 | `ExpressionSimplifier.simplifyAdd` 只合并有限整数/同类结构，非通用 |
| 幂规则 | 局部实现 | x^0/x^1 等；无一般幂恒等式安全域策略 |
| 分数约分 | 局部实现 | 整数分子/分母 gcd 约分；无符号分母通用化之外的分式算法 |
| 扁平化 | 已实现并有测试 | `ExpressionNormalizer` |
| 交换/结合律规范化 | 未实现 | 无排序/稳定项序策略 |
| 表达式标准形 | 局部实现 | `Canonicalizer`；部分节点降 unknown，标准形未完整定义 |
| 展开 | 局部实现 | `PolynomialExpander`，有次数/项数/变量限制 |
| 因式分解 | 仅有模型或接口 | `ExprDiagnosticCode.unsupportedPolynomialFactor`；未发现通用 factor engine |
| 通分、约分、配方、指定变量收集 | 未实现 | 未发现对应生产 API |
| 代入/变量替换 | 已实现并有测试 | `ExpressionSubstituter`、`CASOperationKind.substitute`、Workspace CAS request；支持精确结构替换、同时语义和函数参数遮蔽 |
| 一元一次方程 | 已实现并有测试 | `EquationSolverTests` |
| 一元二次方程 | 已实现并有测试 | `EquationSolverTests`；numeric roots 用 Double |
| 多项式方程/方程组/不等式 | 未实现 | `EquationSolver` 明确仅 univariate linear/quadratic |
| 数值求根 | 局部实现 | Newton 单根；无区间扫描/多根保证 |
| 精确解/近似解区分 | 局部实现 | 新增 `CASValue.exact/approximate/unevaluated` 与 `CASEvaluator`；旧 `ExprEvaluator` 和方程旧路径仍输出 Double |
| 符号求导 | 局部实现 | `SymbolicDifferentiator`；有单元测试 |
| 高阶导数 | 仅可组合调用 | 没有高阶 API、化简保证或专门测试 |
| 不定积分/定积分/极限/Taylor/级数 | 未实现 | 未发现对应生产实现 |
| 向量/矩阵模型 | 仅有模型或接口 | `Expr.vector/matrix`、`MatrixExpr`；evaluator、canonicalizer 和 differentiator 不完整 |
| 复数 | 仅有模型或接口 | `MathConstant.imaginaryUnit`；无 complex value/evaluator |
| 集合/区间/单位量纲 | 未实现 | 未发现 CAS 语义模型 |
| GraphIntent 显式/隐式/参数/极坐标 | 已实现并有测试 | `GraphIntent`、`GraphCoreTests`、`SamplingCoreTests` |
| 通用 rewrite engine | 未实现 | 未发现 `RewriteRule`、pattern matcher 或规则注册器 |

## 10. Simplification and Rewrite Audit

没有正式的 `RewriteRule`、模式变量、条件规则、规则优先级、固定点迭代、最大变换次数、复杂度度量或膨胀防护系统。

现有机制分为：

1. `ExpressionNormalizer`：递归 normalize，加法/乘法扁平化和空/单元素防御。
2. `ExpressionSimplifier`：递归 switch，局部常量折叠、零/一规则、双重负号、有理数约分、有限的整数项合并。
3. `Canonicalizer`：先 normalize，再 simplify，再把部分节点映射到 `CanonicalExpr`。
4. `PolynomialExpander`：专门的受限多项式展开，使用 `maxDegree`、`maxTermCount` 和允许变量集合。
5. Plane 的 `AlgebraSimplifier`：针对旧 `AlgebraExpression` 的局部代数简化。
6. `ConicParametricRewriter`/`SuperellipseRecognizer`：图形识别专用重写，不是通用 CAS 规则系统。

当前没有无限重写循环风险，因为没有固定点规则循环；但这也意味着没有正式的终止性、等价性和规范化顺序契约。`ExpressionSimplifier` 的递归深度和节点数量没有通用预算，`PolynomialExpander` 的限制只保护该功能。

## 11. Numeric Precision Audit

当前数值类型：`Int`、`Double`、`String` decimal；没有 BigInt、BigRational、自定义 complex value 或统一 CAS Value。

- `Expr.rational` 可以保留 `1/3` 的语法结构，`ExpressionSimplifier` 可约分；但 `ExprEvaluator` 将其转换为 `Double`。
- `sqrt(2)` 可以在 `Expr` 中保留为 `.function(.sqrt, ...)` 或 power，但数值求值返回 Double；没有符号根式 Value。
- `sin(pi)` 的 `MathConstant.pi` 求值为 `Double.pi`，不会保留精确零；没有 exact transcendental evaluation。
- `EquationSolution.exact` 只说明结果仍是 `Expr`，但二次求解实际使用 `Double` 系数和判别式，很多结果会进入 `.numeric`。
- `AlgebraExpression.number` 从一开始就是 Double；其到 `Expr` bridge 会丢失 exact rational/decimal 信息。
- NaN/Infinity 在 `ExprEvaluator` 通过 `finiteResult` 转为 `nonFiniteResult`；旧 `AlgebraEvaluator` 没有等价的结构化策略。

这意味着未来 CAS 若要支持 exact/approximate/unevaluated 三态，必须先建立统一值模型或明确“表达式保持 exact、数值执行单独 approximate”的边界。

## 12. Parser and Serialization Audit

### Parser

- `AlgebraLatexLexer` + `AlgebraLatexParser`：LaTeX/混合表达式字符串 -> `AlgebraExpression`，支持隐式乘法、`\frac`、`\sqrt`、函数、绝对值和等式；幂解析使用循环，结合性和函数幂边界需要继续补测试。
- `MathEditorSerialization.SimpleMathParser`：MathInput 自己的文本/LaTeX 兼容解析路径，目标是编辑 AST，不是 CAS 语义解析。
- `MathNodeSemanticLowering`：不是字符串 parser，而是 `MathNode` -> `Expr` 的语义 lowering；可报告 source path/location 和 unsupported node。
- `FormulaDisplayParser`：FormulaDisplay 内部显示文档解析器，职责是显示，不应成为 CAS parser。

当前存在字符串往返：Plane 用户字符串 -> Algebra AST；持久化保存 `editorASTData` 字符串 JSON；`ExprSerializer` 可把部分 `Expr` 变成可重新解析字符串，但明确对 piecewise/vector/matrix/assignment/functionDefinition 等返回 nil。

### Serialization

- `MathNode`、`EditorState`、`Expr`、`MathExpression` 都是 Codable 相关模型。
- `Expr` 的 Codable 依赖 Swift enum case 编码形态，没有显式 schema version 或 unknown-case 保留机制。
- `MathExpression` 保存很多版本兼容字符串字段，但没有统一 semantic AST schema 字段。
- `EMathicaPackageCodec` 只配置 JSONEncoder/Decoder，没有 CAS schema migration 层。

因此旧文档/项目兼容当前主要依赖 `MathExpression` 的冗余字段和 `editorASTData`，而非稳定、版本化的 CAS expression document。

## 13. Error Model Audit

### 已有结构化错误

- `ExprDiagnostic`：severity、code、message、`ExprSourceLocation`，支持 editor node/path。
- `EvaluationIssue`：kind、message，但没有 source path。
- `SolveDiagnostic`：noRealSolution、infiniteSolutions、unsupported、notAUnivariateEquation、extractionFailed、numericDidNotConverge。
- `SamplingIssue`：绘图采样范围、未定义、非有限、断点等问题。
- `AlgebraDiagnostic`：旧 parser/analyzer 诊断。
- `WorkspaceModuleBuildError`/`FormulaPlotDiagnostic`：App/Plane 层包装和展示。

### 覆盖缺口

可区分语法错误、unsupported node、缺变量、除零、定义域错误和非有限值；但未发现统一的 unknown function、通用 function arity、overflow、no closed form、timeout/complexity budget、cancellation 或 internal invariant 错误模型。旧 `AlgebraEvaluator` 将错误全部压缩为 `nil`。

错误在 Plane 语义路径可转换为 `FormulaPlotDiagnostic` 并展示来源阶段；求值器本身不能定位 AST 源位置。未发现求值错误被统一转换为 `Double.nan`，但旧 evaluator 的 `nil` 会丢失具体原因；`ExprEvaluator` 则保留 issue。

## 14. Graphing Integration

Graphing 已经复用通用 `ExprEvaluator`，方向总体合理：数学核心拥有 `Expr`、`GraphIntent`、采样器，App Plane 只负责输入、分类结果包装和渲染。

实际边界：

- `GraphClassifier` 使用 `Expr` 识别 explicit/implicit/parametric/polar/conic/piecewise。
- `GraphIntent` 保存语义表达式而非 LaTeX 字符串。
- `GraphIntentSampler2D` 派发到专项 sampler；显式/参数/极坐标通过 evaluator 求值，隐式将 equality 化为 scalar field 后网格求值。
- `ImplicitCurveSampler2D` 当前只接受 equality，不支持一般 inequality。
- 采样阶段每个点/网格格点递归解释 AST；没有编译计划或缓存。
- 采样器自己拥有范围、细分、断点、segment stitching、marching-squares 类算法；这些属于 Graph/Sampling，而非全部 CAS。

未来建议是“统一语义 AST + 分离 CAS symbolic 与高性能 numeric evaluator”，并为绘图增加从 `Expr` 到可缓存执行计划的适配层。不要让 GraphIntent 反向成为 CAS 语义模型，也不要让 CAS 依赖 SwiftUI/FormulaDisplay。

## 15. MathInput and FormulaDisplay Boundaries

### MathInput

边界基本清晰：MathInput 编辑 `MathNode`，拥有 cursor/selection/placeholder/template；不直接编辑 LaTeX、不拥有 CAS、不拥有 graph sampling、不拥有 FormulaRender layout。该边界在 `EMathicaMathInputKit/Architecture.md` 中有代码事实支撑，且 `FormulaDisplayBridgeTests` 验证了显示投影。

但 CAS 消费 MathInput 仍经过 App/持久化字符串 `editorASTData`，没有一个公开、直接、稳定的 `MathNode -> Expr` product API 被 Plane 之外统一复用。`MathNodeSemanticLowering` 是正确的桥接基础，应成为后续 CAS input bridge 的中心。

### FormulaDisplay

`FormulaDisplayDocument`、`FormulaDisplayNode`、`FormulaDisplayBridge`、`FormulaDisplayParser` 负责结构化显示、光标/占位符和布局。没有证据表明 CAS 依赖显示文档计算；这是合理方向。未来 CAS 输出应通过 `Expr -> semantic display adapter -> MathFormula/FormulaDisplayDocument`，而不是序列化成显示字符串后再计算。

### FormulaKeyboard

当前键盘 action/intent 主要进入 MathInput 编辑流程。`WorkspaceCommand` 仍以字符串 `createFunction(expression:)` 为重要命令形态。未来“展开、化简、求导、解方程”应分成：键盘 action（用户意图）→ Workspace/CAS operation request（结构化操作）→ CAS result；不应把 CAS 运算塞进 FormulaDisplay 或直接修改显示文档。

## 16. Dependency Graph

当前 package 依赖：

```text
EMathicaThemeKit
EMathicaMathCore
    └── EMathicaDocumentKit
            └── EMathicaWorkspaceKit
                ├── EMathicaMathInputKit
                │   └── EMathicaFormulaDisplayKit
                └── EMathicaFormulaDisplayKit
                    └── EMathicaFormulaDisplayVendor

EMathicaHomeFeature
    └── EMathicaWorkspaceKit

eMathica App
    ├── EMathicaMathCore
    ├── EMathicaDocumentKit
    ├── EMathicaThemeKit
    ├── EMathicaMathInputKit
    ├── EMathicaWorkspaceKit
    └── EMathicaHomeFeature
```

CAS 相关实际归属：

- 表达式语义：`EMathicaMathCore/SemanticCore` 的 `Expr`。
- 局部简化/规范化/展开：`EMathicaMathCore/CASCore`。
- 数值求值：`EvaluationCore/ExprEvaluator`，另有 `AlgebraCore/AlgebraEvaluator` 重复实现。
- 方程求解：`SemanticCore/EquationSolver`。
- 符号求导：`SemanticCore/SymbolicDifferentiator`。
- 绘图专用执行：`SamplingCore` + `ExprEvaluator`。
- 输入语义转换：`MathNodeSemanticLowering` 和 Plane 的 `PlaneSemanticIntentResolver`。

没有发现 CAS Core 反向依赖 SwiftUI/UIKit/FormulaDisplay。`EMathicaMathCore` 无外部依赖。当前主要问题不是循环依赖，而是同一 package 内同时放置新 `Expr` CAS 路径、旧 `AlgebraExpression` 路径和 Graph-specific algebra recognizer，语义 ownership 尚未完全收口。

`EMathicaCASKit` 候选包可以成立，但不应立即拆成六个空 target。第一步更适合先在现有 `EMathicaMathCore` 内冻结 `Expr`/Numeric/CAS 边界，再依据 API 稳定性抽出 `EMathicaCASCore`；FormulaDisplay、MathInput 和 Graphing 只通过 bridge/protocol 依赖它。

## 17. Test Coverage

实际执行的命令与结果：

| Command | Result |
|---|---|
| `swift test` in `SharedLibraries/EMathicaMathCore` | 335 tests / 8 suites passed |
| `swift test` in `SharedLibraries/EMathicaMathInputKit` | 118 tests passed |
| `swift test` in `SharedLibraries/EMathicaFormulaDisplayKit` | 178 tests passed |
| `swift test` in `SharedLibraries/EMathicaWorkspaceKit` | 92 tests passed |
| `swift test` in `SharedLibraries/EMathicaDocumentKit` | 1 test passed |
| `xcodebuild -project eMathica.xcodeproj -scheme eMathica -destination 'generic/platform=iOS Simulator' -derivedDataPath /private/tmp/eMathicaCASAuditDD CODE_SIGNING_ALLOWED=NO build` | `BUILD SUCCEEDED` |

第一次未提升权限的 package/build 尝试因无法写入 `/Users/night_creek/.cache/clang/ModuleCache` 和 SwiftPM 用户缓存而失败；不是源码编译失败。提升权限后全部上述 package 测试和 app build 通过。Xcode 日志包含 CoreSimulator 服务失效、AppIntents metadata skipped 等环境/非 CAS warning；最终 build 成功。

相关测试覆盖：

- `CASCoreTests.swift`：normalize、局部简化、整数折叠、有理数约分、canonicalizer 基础。
- `EvaluationCoreTests.swift`：数值节点、变量、四则、幂、函数、除零和定义域错误。
- `EquationSolverTests.swift`：一元一次/二次、无解/无限解、Newton。
- `ConditionEvaluatorTests.swift`：关系和分段条件。
- `SamplingCoreTests.swift`/`GraphCoreTests.swift`：explicitY/X、implicit、parametric、polar、piecewise、conic 和采样错误。
- `MathInput` 测试：AST Codable、编辑 session、FormulaDisplay bridge/projection；没有 CAS semantic lowering 的跨 package 完整 round-trip 矩阵。
- `FormulaDisplay` 测试：Parser、render plan、布局和 vendor 兼容；不验证 CAS 语义。
- `Workspace` 测试：命令、对象面板、输入预览和显示 backend；不验证 CAS operation command。

测试缺口：精确值、`sin(pi)`、简化幂等性/语义等价、完整函数 arity、AST schema migration、rewrite termination、统一 evaluator 一致性、缓存/性能、深层 AST、复杂度预算、取消、矩阵/复数和跨模块表达式 round-trip。

## 18. Performance and Safety Risks

已存在的保护：

- `PolynomialExpansionOptions` 有 `maxDegree`、`maxTermCount`、allowed variables。
- 采样器有初始样本数、最大样本数、最大坐标、resolution 和部分 refinement 限制。
- `ExprEvaluator` 拦截 non-finite result。
- Newton 有 `maxIterations` 和 tolerance。

未发现通用 AST 节点数上限、递归深度上限、CAS 总计算预算、超时、Task cancellation、memoization、compiled evaluator、expression hash cache 或 rewrite transformation budget。深层/超大 `Expr` 可能触发递归成本；高频绘图会重复解释表达式；未来因式分解和 rewrite 若没有复杂度策略，存在表达式膨胀风险。

这些是扩展风险，不等于当前测试已证明存在崩溃缺陷。当前采样路径有实际上限，且测试覆盖了部分 undefined/non-finite/discontinuity 场景。

## 19. Reusable Assets

### 可直接复用

- `Expr`、`Symbol`、`MathFunction`、`RelationOperator`：作为语义基础，但需补 Hashable/schema 设计决策。
- `ExprEvaluator` 的结构化 `EvaluationResult`/`EvaluationIssue`：作为 Numeric Evaluator 基础。
- `MathNodeSemanticLowering`：作为 MathInput -> semantic AST bridge 基础。
- `GraphIntent`、`GraphIntentSampler2D`：作为绘图执行边界和回归基线。
- `ExprDiagnostic`、`SolveDiagnostic`、`SamplingIssue` 的分层思想。
- `EquationSolver`、`SymbolicDifferentiator`、`PolynomialExpander` 的局部算法和测试。

### 需要适配

- `AlgebraExpression`/LaTeX parser：可作为兼容入口，但应最终直接输出 `Expr` 或通过唯一 bridge。
- `AlgebraEvaluator`：应适配/淘汰，避免第二套 Double 语义。
- `CanonicalExpr`：需要扩展节点覆盖、规范顺序和 exact semantics 后再作为公共输出。
- `MathExpression`：应从“字符串/分析/显示/语义混合包装”逐步改为明确的 persistence/application DTO。
- `WorkspaceCommand`：增加结构化 CAS operation request，而不是继续扩展字符串 payload。

### 只适合作为参考

- `FormulaDisplayDocument`/Markup：适合显示 adapter，不适合 CAS AST。
- `AlgebraDisplayFormatter`/`AlgebraLatexFormatter`：适合兼容显示，不应成为计算链路。
- `PlaneAlgebraClassifier`、`ConicParametricRewriter`：适合 Graphing recognition，不是通用 CAS rewrite。

### 应淘汰或隔离

- 让 `AlgebraEvaluator` 与 `ExprEvaluator` 并行承担主数值语义。
- 让 Plane 通过 LaTeX/字符串作为唯一 CAS 连接方式。
- 将 `MathExpression` 中的 `simplifiedExpression`/`computeExpression` 字符串当作未来 CAS 的唯一事实来源。

## 20. Architectural Problems

### P0 — 架构阻塞

| Problem | Evidence | Impact / trigger | Suggested phase |
|---|---|---|---|
| P0-1：存在两套表达式 AST 和兼容性入口 | `AlgebraExpression` 仍与 `Expr` 并行；`AlgebraEvaluator` 已委托 `AlgebraEvaluationFacade -> ExprEvaluator`，但旧调用契约仍存在 | 输入转换、函数能力和错误投影仍可能在 legacy 边界产生差异 | Phase 0/1 |
| P0-2：Plane 主输入仍以字符串/LaTeX 分析为入口 | `PlaneExpressionService -> AlgebraCore.analyzePlaneLatex`；另一路才从 `editorASTData` lowering 到 `Expr` | CAS 操作若选择不同入口会产生不同语义；复杂模板可能在 round-trip 丢失 | Phase 0/1 |
| P0-3：没有统一 exact/approximate/unevaluated Value 语义 | `Expr` 有 rational/constant，但 evaluator 统一输出 Double；AlgebraExpression 从 Double 开始 | 1/3、sqrt(2)、sin(pi) 无法形成可靠精确计算契约 | Phase 0/1 |

### P1 — 首阶段必须解决

| Problem | Evidence | Impact / trigger | Suggested phase |
|---|---|---|---|
| P1-1：旧变量环境只有 `Symbol -> Double`，CAS 运行时环境尚未覆盖函数绑定 | `EvaluationEnvironment.values`；`CASEvaluationEnvironment.values: [Symbol: CASValue]`；`MathFunctionRegistry` 已统一名称/arity | 结构化值和函数元数据已可传递，但函数定义、参数作用域和全链路环境统一仍未完成 | Phase 1 |
| P1-2：错误模型分裂，legacy projection 仍压缩为 nil | `AlgebraEvaluator -> Double?`；`ExprEvaluator -> EvaluationIssue`；CAS arity 映射到 `ExprDiagnostic` | Plane/旧 API 仍无法向调用者暴露完整未知函数、arity、定义域信息 | Phase 1 |
| P1-3：canonical/简化不是正式 rewrite 系统 | 只有递归 switch 和有限 PolynomialExpander | 不能承诺固定点、幂等性、规则优先级和语义等价 | Phase 2 |
| P1-4：`Expr` 不 Hashable，`CanonicalExpr` 对多种节点降 unknown | `Expr: Codable, Equatable, Sendable`；`Canonicalizer.toCanonical` 显式降级 | 缓存、稳定规范键、完整持久化和模块间 hash identity 受限 | Phase 0/2 |

### P2 — 后续扩展风险

| Problem | Evidence | Impact / trigger | Suggested phase |
|---|---|---|---|
| P2-1：Expr/MathNode/MathExpression 没有统一版本化语义 schema | Codable enum + `editorASTData` 字符串；无 CAS schema version | 新增节点可能破坏旧文档或只能依赖兼容字符串 | Phase 0/2 |
| P2-2：采样每点解释完整 AST，无 compile/cache | `ExplicitFunctionSampler2D`、`ImplicitCurveSampler2D` 持有 evaluator 并循环 evaluate | 高分辨率/复杂函数绘图成本上升 | Phase 1/Graph execution |
| P2-3：微积分/求解能力只有局部算法 | `SymbolicDifferentiator`、`EquationSolver` 对 unsupported 返回 nil/diagnostic | 高级 CAS 功能扩展时会出现不一致 API | Phase 3/4 |
| P2-4：矩阵/复数等节点模型先于执行语义存在 | `Expr.matrix/vector`、imaginaryUnit，但 evaluator/transformer 不支持 | UI 可能可以编辑/持久化却无法计算 | Phase 4 |

### P3 — 一般维护问题

| Problem | Evidence | Impact / trigger | Suggested phase |
|---|---|---|---|
| P3-1：文档把 `CASCore` 作为 package 职责，但未区分原型与完整能力 | `EMathicaMathCore/README.md`、Plane status 的 CAS 百分比 | 容易把规划/局部实现误读为完整 CAS | 文档治理，Phase 0 |
| P3-2：枚举术语不完全一致 | 规划称 `polar2D`/`implicit2D`，代码为 `.polar`/`.implicit` | 审计、测试和未来 API 讨论易产生名称漂移 | Phase 0 |
| P3-3：`MathExpression` 包含大量并行派生字符串字段 | `MathExpression.swift` | 状态来源不明确，维护成本高 | 后续 persistence cleanup |

## 21. Recommended Target Architecture

推荐目标不是立即创建多个空 package，而是先收口现有 `EMathicaMathCore`：

```text
EMathicaMathCore
├── SemanticCore / CASCore
│   ├── Expr / Symbol / Relation / Function signatures
│   ├── diagnostics / source locations
│   └── normalization / rewrite contracts
├── NumericCore
│   ├── CASValue exact/approximate/unevaluated decision
│   ├── EvaluationEnvironment
│   └── NumericEvaluator
├── SymbolicCore
│   ├── Simplifier / canonicalizer
│   ├── substitution
│   ├── differentiation
│   └── polynomial operations
├── SolverCore
└── GraphExecutionAdapter
```

之后再评估抽出：

```text
EMathicaCASKit
├── EMathicaCASCore
├── EMathicaCASNumeric
├── EMathicaCASSymbolic
├── EMathicaCASPolynomial
├── EMathicaCASSolver
└── EMathicaCASBridge
```

抽出条件应是 API/测试边界稳定，而不是目录名称先行。`MathInputKit` 只提供 editor-to-semantic bridge；`FormulaDisplayKit` 只提供 semantic-to-display adapter；`Graphing/Sampling` 只消费 compiled/numeric execution interface；App/Workspace 只发起操作请求和呈现结果。

## 22. Recommended First Development Phase

首个真正应该做的是：**先统一现有 Numeric Evaluator，并同时冻结 MathInput -> semantic `Expr` 的 CAS bridge 契约**。这对应候选 1 + 6 的最小组合，不建议先做简化器、因式分解或方程求解。

理由：

1. 当前已有 `ExprEvaluator`、`AlgebraEvaluator` 两套实现；不先统一，任何新符号功能都无法确定其数值语义和绘图语义。
2. Graphing 已经直接依赖 `ExprEvaluator`，统一它可以立即改善普通求值与采样的一致性。
3. Plane 当前仍从字符串进入 `AlgebraCore`，而语义绘图又从 `editorASTData` 进入 `Expr`；不先冻结 bridge，后续 CAS API 会继续被两个输入模型牵引。
4. 当前 exact/approximate 尚未定义；简化器若在没有 Value/precision 契约时扩展，会把 Double 语义固化到更多代码。
5. `EquationSolver` 和 `SymbolicDifferentiator` 已经可以作为局部能力保留，暂时不需要先扩大功能面。

Phase 1 完成判据应包括：所有主链路只使用一个 Numeric Evaluator；统一变量环境和函数注册/arity；结构化错误可跨 Plane/Graphing 传递；MathInput semantic lowering 有稳定公开入口；Graphing 与普通求值共享同一执行语义；为四则、幂、函数、定义域、除零、变量和采样一致性建立测试矩阵。

## 23. Proposed Phase Plan

### Phase 0：语义与边界冻结

- 目标：确定 `Expr` 是唯一语义输入，明确 editor AST、semantic AST、display document、persistence DTO 的边界。
- 输入：当前 `MathNode`、`AlgebraExpression`、`Expr`、`MathExpression`。
- 输出：bridge 协议、exact/approximate/unevaluated 决策、错误模型、函数签名规则、schema version 决策。
- 风险：需要处理旧项目和字符串字段兼容。
- 完成判据：任何新 CAS 操作不再依赖 FormulaDisplayDocument 或裸 LaTeX；Plane 两条路径的语义差异有明确迁移计划。
- 非目标：不实现积分、因式分解或新 UI。

### Phase 1：数值核心收口

- 目标：移除/隔离 `AlgebraEvaluator` 的主链路角色，统一 `NumericEvaluator`、环境、函数和错误传播。
- 输入：`Expr`、MathInput lowering、GraphIntent。
- 输出：可供 App 和 Sampling 复用的 numeric execution API。
- 依赖：Phase 0 的语义和值模型决策。
- 风险：旧 Plane 测试和字符串路径兼容。
- 完成判据：普通求值与 Graphing 结果一致；函数 arity/域/非有限值有结构化错误；测试覆盖基础矩阵和高频采样边界。
- 非目标：完整符号化简、通用求解。

### Phase 2：符号表达式与规范化

- 目标：把现有局部 switch 逻辑提升为可测试、有限预算的 rewrite/normalization 系统。
- 输入：语义 `Expr`。
- 输出：幂等、确定、可解释的简化/规范化结果和诊断。
- 依赖：Phase 0 的 canonical/value 规则。
- 风险：表达式膨胀、恒等式域条件、规则终止。
- 完成判据：规则优先级、递归/局部范围、复杂度预算、幂等性、语义等价测试明确。
- 非目标：通用积分和全方程求解。

### Phase 3：多项式能力

- 目标：在明确变量域和精确系数后扩展多项式识别、系数提取、合并、展开、有限因式分解和一元一次/二次求解。
- 输入：规范化 `Expr`。
- 输出：polynomial IR/结果和结构化 solver 结果。
- 依赖：Phase 1/2。
- 风险：Double 系数误差和次数/项数爆炸。
- 完成判据：exact/approximate 明确，系数、次数、根的测试完整。
- 非目标：方程组和任意超越方程闭式解。

### Phase 4：微积分与高级能力

- 目标：高阶导数、基础积分、极限、级数、方程组、矩阵和复数。
- 输入：稳定 semantic/CAS value 模型。
- 输出：符号结果、条件解、未求值表达式或明确失败诊断。
- 依赖：前述所有阶段。
- 风险：复杂度、条件域、表达式膨胀、用户可解释性。
- 完成判据：每项能力有域条件、失败类型、预算和回归测试。
- 非目标：一次性覆盖所有数学领域。

## 24. Open Questions

1. `Expr` 是否成为长期持久化 AST，还是仅作为运行时语义树？
2. exact value 是否需要 `BigInt`/`BigRational`，还是第一阶段只保持 rational expression 而不做 exact transcendental？
3. `MathFunction` 是否要改为带 arity/domain/derivative metadata 的函数注册表？
4. `Symbol` 的 namespace/role 是否足以支持局部函数参数、对象属性和用户定义函数？
5. 旧 `AlgebraExpression` parser 是否直接改写为 `Expr` parser，还是保留兼容 adapter？
6. `MathExpression` 的字符串派生字段如何与 semantic AST 共存以及何时迁移？
7. Graphing 是否需要显式 compiled execution plan，还是第一阶段只统一 evaluator？
8. `Expr` 是否应获得 `Hashable`，还是通过 `CanonicalExpr`/stable serialization 提供缓存 key？
9. 不等式、分段函数和定义域条件是否属于 CAS Core，还是由 Solver/Graphing 分层拥有？
10. CAS 操作的结果是否需要包含步骤树，以支持未来 UI 展示求解/变换过程？

## 25. Final Verdict

eMathica 当前**不是完整 CAS**，但也**不只是一个 Double 数值计算器**。代码中已经有真实的局部符号系统：`Expr` 语义 AST、递归简化/规范化、受限多项式展开、方程求解和符号求导；同时有可用于 Plane Graphing 的数值 evaluator 和采样执行链。

当前最大事实是：新 `Expr` CAS 路径与旧 `AlgebraExpression`/LaTeX 路径并存，且有两个 evaluator。下一步不应直接添加更多 CAS 算法，而应先完成语义入口、Numeric Evaluator、exact/approximate 契约和错误模型收口。这样才能保证 MathInput、Graphing、Workspace 和未来的 CAS 操作共享同一套可验证语义。

## Appendix A. External Dependencies

未发现项目实际引入 Swift Numerics、BigInt、BigNumber、Surge、SymEngine、GiNaC、Maxima、Python/SymPy、PythonKit、JavaScript CAS、WebAssembly CAS 或 `Accelerate` 作为 CAS 依赖。`EMathicaMathCore/Package.swift` 的 dependencies 为空；当前 CAS 完全使用 Swift `Int`/`Double`/Foundation 数学函数。

## Appendix B. Commands and Validation Log

```text
git status --short --branch                         # SharedLibraries / eMathica
git branch --show-current                           # SharedLibraries / eMathica
git rev-parse HEAD                                  # SharedLibraries / eMathica
git remote -v                                       # SharedLibraries / eMathica
git status --porcelain=v1 --untracked-files=all    # CAS-related untracked check

swift test                                         # EMathicaMathCore
swift test                                         # EMathicaMathInputKit
swift test                                         # EMathicaFormulaDisplayKit
swift test                                         # EMathicaWorkspaceKit
swift test                                         # EMathicaDocumentKit

xcodebuild -project eMathica.xcodeproj \
  -scheme eMathica \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /private/tmp/eMathicaCASAuditDD \
  CODE_SIGNING_ALLOWED=NO build
```

最终验证状态：本审计未修改生产代码；本轮仅创建本审计文档；本审计未执行提交或推送。审计期间检测到的两个仓库 HEAD 变化属于外部并发提交，详见 Workspace Status。
