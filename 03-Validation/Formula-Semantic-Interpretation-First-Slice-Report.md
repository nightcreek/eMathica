# Formula → MathSemantics Interpretation First Slice

日期：2026-10-09  
状态：**M1 `MATH_SEMANTICS_MINIMAL_CORE_READY`；M2 `FORMULA_SEMANTIC_INTERPRETATION_FIRST_SLICE_READY`**

2026-10-10 更新：本文记录 10-09 首次 M1/M2 的验证快照。Symbol scope 相关的未解析名限制已由 [MathSemantics Symbol Identity & Scope 首片报告](MathSemantics-Symbol-Scope-First-Slice-Report.md) 中的新验证结果替代；后续以该报告及 Formula §17.10 的 scope-aware 状态为准。

## 范围与 target 选择

MathSemantics 此轮只建立解释首片需要的最小值模型。M1 先在 `02-Packages/MathSemantics` 独立编译和测试通过，之后才修改 Formula manifest。Formula DRAFT §3 允许一个 Formula target；因此 interpretation 放在既有 `Formula` target 的内部文件中，由 Formula 直接依赖 MathSemantics，不另建 interpretation target。

```text
Formula → MathSemantics
FormulaUI → Formula
MathSemantics → (no internal package)
```

MathSemantics 不依赖 Formula，也不接触 FormulaBasis、FormulaPosition 或 source mapping。所有平台、UI 和 Document 边界保持不变。

## M1 — 最小 MathSemantics core

实现于 [Expr.swift](../02-Packages/MathSemantics/Sources/MathSemantics/Expr.swift)：

- `ExactNumber`：Int64 分子与正分母，构造时约分；整数字面和最多 18 位小数精确转为有理数，不使用浮点。
- `Symbol`：非空、未解析的名字值。
- `Expr`：number、symbol、typed unary 与 binary expression。
- unary：positive、negate、squareRoot；binary：add、subtract、multiply、divide、power。
- 必要构造错误：零分母、无效/不完整数字词面、范围超出、空符号名。

没有求值、化简、CAS、scope/binding、function definition、Condition、pi/trigonometric constant、微积分、持久化或 codec。M1 在 Formula 依赖变更之前，以独立 `swift test` 通过 **5 项测试**。

## M2 — 记法解释与映射

Formula 实现位于 [Interpretation.swift](../02-Packages/Formula/Sources/Formula/Interpretation.swift)，公开入口 `Formula.interpretArithmetic()` 直接读取 typed Formula tree，不序列化字符串。

| Formula 记法 | 解释 |
|---|---|
| number / symbol | ExactNumber / unresolved Symbol |
| `+ - * /` | typed binary operation；operand 位置的 `+/-` 是 unary |
| sequence precedence | `* /` 高于 `+ -`；同优先级左结合 |
| explicit group | 以嵌套解释控制 precedence；语义树不保留排版分组节点，source map 保留 group wrapper 来源 |
| structural fraction | binary divide |
| square root | unary squareRoot |
| superscript | binary power |

不推断隐式乘法。结构 subscript、不支持 operation、empty/nonempty slot wrapper 都返回明确 failure；slot 不会被静默丢弃。`operation("sin")` / `operation("cos")` 不生成函数调用：没有显式应用记法时返回 ambiguous。裸 `symbol("sin")` 保持普通 unresolved symbol。

`FormulaSourceMap` 与每条 `FormulaExpressionSource` 均在 Formula 层维护。语义树路径标识 Expr 节点；来源是绑定 FormulaBasis 的 canonical FormulaPosition 范围。结构 fraction 与操作节点映射到实际参与的完整记法；diagnostic 同样带精确 structural range。对不同 FormulaBasis 查询旧 mapping 返回 staleBasis，不执行自动 remap。

失败分类包括 `incomplete`、`ambiguous`、`unsupported`、`invalidSyntax`、`constructionFailure`。测试覆盖缺少右操作数、`+ *`、空 slot、explicit incomplete、相邻 symbol、named operator、unsupported subscript/filled slot、畸形数字与超出精确表示范围；每类断言 category、reason 和 Formula source range。

Formula Package `swift test`：**37 项通过**（既有编辑/虚拟输入测试与解释测试合计）。依赖图为 Formula target → MathSemantics product；MathSemantics 无反向边。FormulaUI 本轮未修改。

`validate_design_set.py` 通过（25 Packages、765 个有效本地链接、依赖无环）。`check_architecture_decision_status.py` 仍报告两个既有问题，均位于未修改的 `Formula-Editor-Core-Feasibility.md`：缺少 canonical status table 链接，以及第 403 行重复决策状态；不属于本次实现范围。额外运行的 `swift package show-dependencies` 被当前 sandbox 的 `sandbox_apply: Operation not permitted` 阻断；依赖方向仍由 manifest 审核且 Formula/FormulaUI 实际 Package 测试构建验证。

## DESIGN_FRICTION 与限制

- **Symbol identity**：MathSemantics DRAFT 要求 stable scope/declaration identity；本轮明确不实现 scope，因此 `Symbol` 暂为未解析名字，不能声称相同拼写在不同作用域内绑定同一声明，也不具备跨作用域身份模型。
- **ExactNumber bounds**：使用 Int64/有界小数精度是首片实现限制，不是完整数字词法政策。范围外合法数字会返回 `constructionFailure`。
- **Notation/semantic distinction**：Formula group 保留为作者记法；MathSemantics 不增加 group node，mapping 可把同一 semantic node 关联到内容与 wrapper 范围。
- **No named application**：Formula 当前没有已验证的 function application structure，MathSemantics 也未有首片调用节点，因此 `sin(x)` spelling 不会在解释阶段转成调用。

## 验证边界

已验证仅为本报告所列 Formula 子集、M1 独立 Package 与 M2 Formula Package 测试。未验证完整数学 grammar、混合优先级极端输入的性能/深度预算、跨作用域符号绑定、Condition/函数调用、所有 Formula node 的语义、持久化或真实产品消费者接线。公共 API 及 Swift 命名均保持 DRAFT。
