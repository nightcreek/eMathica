# MathSemantics Symbol Identity & Scope First Slice

日期：2026-10-10  
状态：**`MATH_SEMANTICS_SYMBOL_SCOPE_FIRST_SLICE_READY`**

## 实现范围

MathSemantics 仍是一个 platform-free、无内部 Package 依赖的 SwiftPM Package。没有改写 `Expr` tree，也没有让 MathSemantics 依赖 Formula。

- `ScopeIdentity` 标记一个内存中的 scope；`DeclarationIdentity` 标记一个声明；`ScopeBasis` 标记该 scope 的一个不可变声明集版本。
- `SymbolDeclaration` 分开保存 declaration identity、scope identity 和 `name`。身份 token 是轻量 opaque 值，不是 Document EntityID、数据库键或持久化协议。
- `SymbolScope` 是不可变扁平声明集合。`addingDeclaration(named:)` 返回同一 scope identity、更新后的 ScopeBasis 和新 declaration；重复 spelling 被保留。
- `lookup(named:)` 明确返回 `.unresolved`、`.unique(Symbol)` 或 `.ambiguous([SymbolDeclaration])`，不会挑选首个同名项。
- `Symbol` 仅表示 resolved reference。相等性和 hash 只看 scope identity 与 declaration identity；display name 不参与语义身份。未解析名称留在 Formula interpretation diagnostic，不混入稳定 `Expr.symbol`。

身份在值复制和同一 scope 生命周期内稳定；不保证持久化、跨重建或跨文档恢复。没有全局 registry，也没有新增 Document identity。

## Formula strict interpretation

入口为 `Formula.interpretArithmetic(in:)`。本首片选择 strict policy：唯一声明成功；缺失名称返回 `.unresolved` / `.unresolvedSymbol(name)`；多重声明返回 `.ambiguous` / `.ambiguousSymbol(name)`。两种诊断都带精确 Formula structural source range。

`FormulaInterpretationResult` 和 `FormulaInterpretationDiagnostic` 同时记录 FormulaBasis 与 ScopeBasis。FormulaSourceMap 保留 Formula 层的 canonical FormulaSelection ranges，并额外记录所用 ScopeBasis；查询必须提供当前 Formula 与 scope，Formula 变化返回 `staleBasis`，scope 变化返回 `staleScopeBasis`。source range 不含声明身份；Expr path → Formula source 仍仅由 Formula interpretation 层维护。

scope 更新后，即使 FormulaBasis 不变，旧 result 的 `isCurrent(for:in:)` 返回 false，旧 source-map 查询被拒绝。没有跨版本 source remapping。

## 验证

MathSemantics 独立测试先于 Formula 测试运行：`swift test` 通过 6 项。随后 Formula Package `swift test` 通过 42 项，包括：

- 同一声明的多次 lookup 和 `x + x` 引用共享身份；
- 不同 scope 中同名 `x` 产生不相等的 semantic Expr；
- 缺失和多重声明有不同 failure category 与精确 Formula source；
- `x + y * x` 保持 declaration mapping 与 semantic Expr path；
- 仅改变 ScopeBasis 时旧 interpretation 与 source map 失效；
- 既有 precedence、fraction、sqrt、power、incomplete、unsupported 与 Formula stale 来源测试继续通过。

FormulaUI Package 回归 `swift test` 通过 37 项（FormulaUI core 与 Apple renderer tests）；FormulaUI 源码未修改。

新增能力留在既有 `Formula → MathSemantics` 依赖边界内；未增加 target、Package 或反向依赖。

## 未实现与限制

- `allowFreeProposal` 未实现；strict policy 已满足本轮闭环。
- scope 不支持 lexical nesting、binder、闭包、参数捕获、module/import 或 global registry。
- identity 不支持持久化或跨重建稳定恢复；若未来需要，应由明确的持久化/宿主契约定义，不可把当前 token 当数据库 ID。
- 不实现替换、alpha-equivalence、capture-avoiding rewrite、function definition、Condition、CAS 或数值求值。
- MathSemantics 其余 DRAFT 能力仍未验证；Formula interpretation 的语法范围也仍受限。

因此本轮达到 `MATH_SEMANTICS_SYMBOL_SCOPE_FIRST_SLICE_READY`，不表示完整 scope/binder 系统或持久身份方案已冻结。
