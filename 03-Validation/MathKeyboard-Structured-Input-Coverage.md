# MathKeyboard Structured Input Coverage

Date: 2026-10-14  
Scope: all 72 primary keys (24 each in function, operator, and set/logic layers), all 47 declared long-press variants, plus the fixed keypad and Latin/Greek alphabet layers. “Formula structure: complete” means a key routes to an editable Formula atom/template through `MathKeyboardFormulaUIAdapter`; it does not claim parser, CAS, or evaluator support.

## Coverage status vocabulary

| Status | Meaning |
|---|---|
| Complete structure | Typed symbol/operator atom or a branch-bearing Formula node/template; FormulaUI exposes branch positions and template layout. |
| Display-only | A visible key has no mathematical edit route. None remain in the current catalog. |
| Generic token | A key routes through legacy `.operation(String)` as its mathematical representation. None remain in current key/variant routes. |
| Unimplemented | No intent/FormulaUI route. None remain among catalog keys and variants. |

Legacy `.operation(String)` remains in Formula for historical values and text-shortcut authoring. This is outside the keyboard catalog; tests assert that no current catalog key or variant routes through that legacy command.

## Function layer — 24 primary keys

| Key | Long-press variants | Formula structure | Semantic boundary |
|---|---|---|---|
| a/b | — | `fraction(numerator, denominator)` | Existing fraction interpretation applies when both sides are supported Expr. |
| √ | ⁿ√ → `indexedRoot`; ∛ → `cubeRoot` | `squareRoot(radicand)` / typed root templates | Square root is in the existing Expr slice; indexed/cube root are notation only. |
| □² | □³ → cube power; □⁻¹ → reciprocal power | `power(base, square/cube/reciprocal)` | Square superscript uses existing Formula power notation; general interpretation remains bounded. |
| □ⁿ | — | `superscript(base, script)` | Existing Formula superscript node. |
| □ₙ | — | `subscripted(base, index)` | Not accepted by the current explicit-curve evaluator. |
| (ⁿₖ) | — | `binomial(upper, lower)` | Not a CAS capability. |
| sin | arcsin; sinh | `application(sine/arcsine/hyperbolicSine)` | `sin` has current interpretation; variants retain explicit templates. |
| cos | arccos; cosh | `application(cosine/arccosine/hyperbolicCosine)` | `cos` has current interpretation; variants retain explicit templates. |
| tan | arctan; tanh | `application(tangent/arctangent/hyperbolicTangent)` | Formula structure exists; interpretation/provider support is separate. |
| ln | — | `application(naturalLog)` | Formula structure only. |
| log | logₐ□ → `logarithmWithBase` | `application(logarithm)` / `logarithmWithBase(base, argument)` | Formula structure only. |
| exp | — | `application(exponential)` | Formula structure only. |
| `|x|` | — | `application(absoluteValue)` | Formula structure only. |
| ⌊x⌋ | — | `application(floor)` | Formula structure only. |
| ⌈x⌉ | — | `application(ceiling)` | Formula structure only. |
| min | — | `application(minimum)(component 0, component 1)` | Two editable argument branches; no evaluator claim. |
| max | — | `application(maximum)(component 0, component 1)` | Two editable argument branches; no evaluator claim. |
| sgn | — | `application(sign)` | Formula structure only. |
| (□) | [□]; {□} | `group(delimiter, content)` | Group node is editable and nested. |
| matrix | 3×3; parenthesized matrix; determinant | 2×2/3×3 indexed cell branches; distinct delimiters/determinant kind | Cells have row/column identity and 2D FormulaUI layout. |
| cases | 3 cases | `piecewise(caseCount)` with indexed value/condition pairs | Explicit row branches; no piecewise evaluator claimed. |
| x=□, y=□ | 3D x/y/z | `parametric(dimensions)` with indexed components | Structural notation only. |
| →x | — | `vector(value)` | Structural notation only. |
| □̅ | — | `overline(value)` | Structural notation only. |

## Operator layer — 24 primary keys

| Key | Long-press variants | Formula structure | Semantic boundary |
|---|---|---|---|
| < | ≤; ≪ | typed comparison; typed `.muchLess` operator | Comparison is a Condition; much-less is a notation atom. |
| > | ≥; ≫ | typed comparison; typed `.muchGreater` operator | Comparison is a Condition; much-greater is a notation atom. |
| ≠ | — | typed comparison `.notEqual` | Condition notation. |
| ≈ | — | typed `.approximatelyEqual` atom | No approximate-equality solver claim. |
| ≡ | — | typed `.equivalent` atom | Notation atom. |
| ∝ | — | typed `.proportional` atom | Notation atom. |
| ± | ∓ | typed `.plusMinus` / `.minusPlus` operators | Variant preserves operator identity; not a free symbol fallback. |
| · | — | typed `.dot` operator | Notation atom. |
| ∘ | — | typed `.composition` operator | Notation atom. |
| ! | — | typed `.factorial` operator | Not evaluated by this Formula slice. |
| mod | — | typed `.modulo` operator | Not evaluated by this Formula slice. |
| ⊗ | — | typed `.tensorProduct` operator | Notation atom. |
| ∫ | bounded; double; triple; contour | `integral(form)` with optional bounds, body, variable branches | No integration engine implied. |
| ∑□ | bare; single-limit | `summation(bounded)` with body/variable and optional bounds | No summation engine implied. |
| ∏□ | bare; single-limit | `product(bounded)` with body/variable and optional bounds | No product engine implied. |
| lim | — | `limit(variable, approach, body)` | No limit evaluator implied. |
| d/dx | second; nth | `derivative(order, partial: false)` | No symbolic differentiation implied. |
| ∂/∂x | second partial | `derivative(order, partial: true)` | No symbolic differentiation implied. |
| ∇ | — | `gradientApplication(body)` | No vector calculus backend implied. |
| ∞ | — | typed `.infinity` operator atom | Not a finite scalar constant. |
| ⊥ | — | typed `.perpendicular` operator atom | Notation atom. |
| ∥ | — | typed `.parallel` operator atom | Notation atom. |
| ∠ | — | typed `.angle` operator atom | Notation atom. |
| ° | — | typed `.degree` operator atom | No implicit angle-unit conversion. |

## Set/logic layer — 24 primary keys

| Key | Long-press variants | Formula structure | Semantic boundary |
|---|---|---|---|
| ∈ | ∉; ∋ | typed `.membership` / `.notMembership` / `.contains` operator atoms | Formula notation only. |
| ⊆ | ⊂; ⊈ | typed `.subset` / `.strictSubset` / `.notSubset` atoms | Formula notation only. |
| ⊇ | ⊃; ⊉ | typed `.superset` / `.strictSuperset` / `.notSuperset` atoms | Formula notation only. |
| ∪ | — | typed `.union` operator | Formula notation only. |
| ∩ | — | typed `.intersection` operator | Formula notation only. |
| ∖ | — | typed `.setDifference` operator | Formula notation only. |
| ∅ | — | symbol atom `FormulaNode.symbol("∅")` | Editable symbol, scope policy remains host-controlled. |
| ℝ | ℕ; ℤ; ℚ; ℂ | symbol atoms preserving exact Unicode glyph | Editable symbols, not set-domain semantics. |
| ℘ | — | `powerSet(base)` template | Editable branch; no set evaluator implied. |
| {x | P(x)} | — | `setBuilder(variable, predicate)` template | Editable branches; no predicate solver implied. |
| □̅ | — | `overline(value)` template | Same structure as function-layer overline key. |
| × | — | typed `.cartesianProduct` operator | Distinct from scalar multiplication identity. |
| ¬ | — | typed `.logicalNot` operator | Condition interpretation is separately bounded. |
| ∧ | — | typed `.logicalAnd` operator | Not a Formula-level truth solver. |
| ∨ | — | typed `.logicalOr` operator | Not a Formula-level truth solver. |
| ⇒ | — | typed `.implies` operator | Not a Formula-level truth solver. |
| ⇔ | — | typed `.iff` operator | Not a Formula-level truth solver. |
| ∴ | ∵ | typed `.therefore` / `.because` operators | Not proof checking. |
| ∀ | — | `quantifier(universal, variable, body)` | Editable quantified notation only. |
| ∃ | ∄; ∃! | `quantifier(existential/notExists/uniqueExistential, variable, body)` | Editable quantified notation only. |
| ⊤ | — | symbol atom `FormulaNode.symbol("⊤")` | No Boolean truth constant semantics claimed. |
| ⊥ | — | typed `.perpendicular` operator atom in this catalog | Current glyph has a geometry/logic overload; see open issue. |
| ⊢ | — | typed `.turnstile` operator | Not proof checking. |
| ⊨ | — | typed `.models` operator | Not model checking. |

## Fixed keypad and alphabet layers

| Visible controls | Formula route |
|---|---|
| 0–9 | Number-run input to FormulaUI; digits retain their editable numeric lexeme. |
| `.` | Typed decimal-point grapheme in a number run. |
| `+`, `−`, `×` | `FormulaOperator.add/subtract/multiply`. |
| `÷` | Fraction template, same route as slash. |
| `/` and slash long-press | Fraction template; no string parser route. |
| `x`, `y` and Latin letters | `FormulaNode.symbol` insertion; caps/shift changes the inserted Unicode symbol. |
| π | Dedicated `FormulaNode.pi`, not the text spelling `pi`. |
| `=` | Typed equality Condition with editable left/right branches. |
| `()` | Editable parenthesis group. |
| Latin alphabet | 26 independent symbol intents; shift emits uppercase Latin. |
| Greek alphabet | 25 mapped glyphs and the existing `q` punctuation mapping; shift uppercases Greek Unicode glyphs without substituting Latin characters. |
| Alphabet digits and the 8 extra math controls | Same digit/symbol/operator/template routes as the fixed keyboard; keyboard layer/handedness/shift remain UI-only state. |

## Editing, rendering, persistence evidence

- `Formula` owns immutable, Codable notation nodes and validated templates with canonical branch identities.
- Formula positions traverse nested template branches; vertical navigation targets corresponding matrix/case rows; editing a template branch preserves siblings.
- First insertion into the visible `.incomplete` scaffold of a keyboard-created template branch replaces that scaffold. Ordinary Formula incomplete nodes retain their previous behavior.
- Backspace can remove a wholly empty template; deletion/undo history remains host-owned. Keyboard intents never carry AST construction or history state.
- FormulaUI creates nested branch positions and regions for template families. Matrices, parenthesized matrices, and piecewise/cases use two-dimensional layouts; calculus and several large-operator templates still use compact typed notation layouts.
- Codable round-trip tests preserve all listed template families and branch contents. This does not yet validate a document-level archive or every deployed historical schema.
- Formula interpretation currently recognizes the existing supported expression/condition subset (including sine/cosine application templates); unsupported notation stays stored and editable. CAS, solving, and full function interpretation are explicitly outside this keyboard-input slice.

## Known gaps / open issues

1. `⊥` is visually overloaded for “perpendicular” and “false/bottom”. The operator layer maps it to typed `.perpendicular`; the set/logic layer maps it to the editable symbol atom `⊥`. Both routes preserve distinct Formula node kinds, but the set/logic symbol has no dedicated falsity semantics yet.
2. The Greek physical `q` mapping is a punctuation-like final-sigma/semicolon key rather than a Greek letter. Confirm desired keyboard convention before changing its mapping; current key behavior is explicitly tested.
3. Template layout is structural and editable, not a complete TeX-quality typesetter. Matrix rows/columns and piecewise/cases rows are laid out in 2D; calculus and several large operators still use compact notation layouts.
4. The final macOS App build showed the actual MathKeyboard matrix key producing the visible 2×2 scaffold. Keyboard digit `3` filled the first cell; the down-navigation key moved to the same column in the next row; digit `4` filled it. Keyboard Undo removed `4`, and Redo restored it. Direct coordinate clicks into the formula preview were unavailable through the computer-use adapter, so cell entry was verified through keyboard navigation.
5. Final app build succeeded against the implementation sources. Formula tests (65), FormulaUI tests (42 core + 8 Apple rendering), and MathKeyboard tests (14) passed. The test app was quit after manual interaction.
6. This verifies editable notation structure and current FormulaUI projection, not final TeX-quality typography or CAS support for every notation. Document-level archive migration for every new template family remains unverified beyond Formula Codable round-trip.


## 2026-10-14 全键位验收状态补记

本节以当前源码、当前 Package 测试和 2026-10-14 当前构建的 macOS App 窗口为准；上文设计说明中未分级的“已覆盖”不能替代下列证据级别。分类含义：

- **自动化映射通过**：每个键/变体均被 `allCatalogKeysHaveFormulaUIRoutesWhileNonEditingCapabilitiesStaySeparate` 的 catalog 遍历断言为 FormulaUI route，且 `everyCatalogKeyAndVariantAvoidsLegacyOpaqueOperationInsertion` 排除 opaque operation 路径。
- **结构编辑通过**：结构族由 Formula 的 `everyKeyboardTemplateBranchCanBeFilledIndependently`、FormulaUI 的 `keyboardTemplateFamiliesRenderAndExposeEveryNestedCaretStop` / `mathematicalTemplateCompositionsUseTwoDimensionalBranchGeometry` 覆盖；这证明结构族的分支可填、可排版及 caret stop 完整，不等于 119 个键逐个做了键盘宿主闭环。原子键另由 typed-node、position、operator 和 FormulaUI fragment tests 覆盖。
- **实际 macOS 窗口通过**：本轮新鲜 Debug 构建实际操作了 `cases` 主键、上下导航、数字键、条件符号 `x`、分式模板、分子/分母输入，以及 Undo/Redo；画面显示两行分段结构及嵌套分式。`cases` 的 `semantic rejected` 是 Plane 解释器能力边界，不是键盘/Formula 输入失败。普通长按变体菜单没有逐一进行 CUA 长按。
- **未验证**：该键/变体尚未在实际 macOS 窗口逐个输入；CUA 对长按菜单不适合作为逐项全覆盖手势工具，47 个变体的实际长按结果因此维持未验证。
- **已确认存在缺陷**：本轮未发现新的键位到 Formula 映射错误或结构编辑失败。遗留的显示/宿主边界列在文末。

2026-10-15 独立复验：MathKeyboard 14/14，Formula 71/71，FormulaUI core 50/50，FormulaUI Apple rendering 14/14，均通过；Xcode Debug Playground 的 `keyboardCreatesEditableTwoCasePiecewiseStructure` 集成测试通过，测试构建也成功。最新真实窗口证据仍来自 2026-10-14 的 Debug App 操作，验证范围是两行 cases 的代表性输入/导航/撤销重做；本轮因 macOS 锁屏未重复窗口操作。47 个长按变体仍未逐项窗口验证。

### 72 个主键逐项状态

“结构编辑通过”依赖该键映射到的原子类型或 Formula 结构族及对应测试；它不表示逐个键做了完整宿主交互。`window` 列只将本轮真实窗口操作标为通过，其余不推断。

| 层 | ID | 键帽 | 自动化映射 | 结构编辑 | 实际 macOS 窗口 |
|---|---|---|---|---|---|
| 函数层 | `fraction` | a/b | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `sqrt` | √ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `square` | □² | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `power` | □ⁿ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `subscript` | □ₙ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `binomial` | (ⁿₖ) | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `sin` | sin | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `cos` | cos | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `tan` | tan | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `ln` | ln | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `log` | log | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `exp` | exp | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `abs` | |x| | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `floor` | ⌊x⌋ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `ceil` | ⌈x⌉ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `min` | min | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `max` | max | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `sgn` | sgn | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `group-parentheses` | ( □ ) | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `matrix` | matrix | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `cases` | cases | 通过 | 通过：原子或对应结构族测试 | 通过：本轮真实窗口插入/编辑 |
| 函数层 | `parametric` | x=□, y=□ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `vector` | →x | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 函数层 | `overline` | □̅ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `lt` | < | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `gt` | > | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `ne` | ≠ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `approx` | ≈ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `equiv` | ≡ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `propto` | ∝ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `pm` | ± | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `dot` | · | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `circ` | ∘ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `factorial` | ! | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `mod` | mod | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `tensor` | ⊗ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `integral` | ∫ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `sum` | ∑□ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `product` | ∏□ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `limit` | lim | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `derivative` | d/dx | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `partial-derivative` | ∂/∂x | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `gradient` | ∇ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `infinity` | ∞ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `perpendicular` | ⊥ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `parallel` | ∥ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `angle` | ∠ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 运算符层 | `degree` | ° | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-∈` | ∈ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-⊆` | ⊆ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-⊇` | ⊇ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-∪` | ∪ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-∩` | ∩ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-∖` | ∖ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-∅` | ∅ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-ℝ` | ℝ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-℘` | ℘ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-{x | P(x)}` | {x | P(x)} | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-□̅` | □̅ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-×` | × | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-¬` | ¬ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-∧` | ∧ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-∨` | ∨ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-⇒` | ⇒ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-⇔` | ⇔ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-∴` | ∴ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-∀` | ∀ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-∃` | ∃ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-⊤` | ⊤ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-⊥` | ⊥ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-⊢` | ⊢ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |
| 集合与逻辑层 | `logic-⊨` | ⊨ | 通过 | 通过：原子或对应结构族测试 | 未逐键验证 |

### 47 个长按变体逐项状态

所有变体的 typed intent 都经完整 catalog 遍历验证为可达 FormulaUI 编辑 route，并有对应明确 Formula kind/operator/symbol；Formula/FormulaUI 族级编辑、布局测试覆盖目标结构类型。当前 CUA 未可靠验证逐个物理长按，故窗口列不误记为通过。

| 主键 ID / 变体 ID | 变体 | 自动化映射 | 结构编辑 | 实际 macOS 窗口 |
|---|---|---|---|---|
| `sqrt` / `nth-root` | ⁿ√ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `sqrt` / `cube-root` | ∛ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `square` / `cube` | □³ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `square` / `reciprocal` | □⁻¹ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `sin` / `arcsin` | arcsin | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `sin` / `sinh` | sinh | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `cos` / `arccos` | arccos | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `cos` / `cosh` | cosh | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `tan` / `arctan` | arctan | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `tan` / `tanh` | tanh | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `log` / `log-base` | logₐ□ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `group-parentheses` / `group-brackets` | [ □ ] | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `group-parentheses` / `group-braces` | { □ } | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `matrix` / `matrix-3x3` | 3×3 matrix | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `matrix` / `matrix-parenthesized` | ( ) matrix | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `matrix` / `determinant` | determinant | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `cases` / `cases-3` | 3 cases | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `parametric` / `parametric-3d` | x=□, y=□, z=□ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `lt` / `le` | ≤ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `lt` / `ll` | ≪ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `gt` / `ge` | ≥ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `gt` / `gg` | ≫ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `pm` / `mp` | ∓ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `integral` / `integral-bounded` | ∫ᵇₐ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `integral` / `double-integral` | ∬ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `integral` / `triple-integral` | ∭ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `integral` / `contour-integral` | ∮ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `sum` / `sum-bare` | ∑ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `sum` / `sum-single-limit` | ∑ₐ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `product` / `product-bare` | ∏ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `product` / `product-single-limit` | ∏ₐ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `derivative` / `derivative-second` | d²/dx² | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `derivative` / `derivative-nth` | dⁿ/dxⁿ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `partial-derivative` / `partial-derivative-second` | ∂²/∂x² | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `logic-∈` / `not-in` | ∉ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `logic-∈` / `contains` | ∋ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `logic-⊆` / `strict-subset` | ⊂ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `logic-⊆` / `not-subset` | ⊈ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `logic-⊇` / `strict-superset` | ⊃ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `logic-⊇` / `not-superset` | ⊉ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `logic-ℝ` / `natural-numbers` | ℕ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `logic-ℝ` / `integers` | ℤ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `logic-ℝ` / `rationals` | ℚ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `logic-ℝ` / `complex` | ℂ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `logic-∴` / `because` | ∵ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `logic-∃` / `not-exists` | ∄ | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |
| `logic-∃` / `exists-unique` | ∃! | 通过 | 通过：原子或对应结构族测试 | 未验证：长按菜单未逐项触发 |

### 补充键区

固定数字区、数学符号区、Latin/Greek 字母键及其 shift 展示均由 catalog route/legend tests 覆盖；数字、PI、比较符号、括号、fraction 归一化（`÷`、除法意图及 `/`）有专项映射断言。alphabet 与 shift 的窗口逐键输入未做全量人工点击；Greek `q` 是已知约定例外，保持半角分号/现有最终 sigma 行为，不擅自改布局映射。

| 键区 | 自动化映射 | 结构编辑 | 实际 macOS 窗口 |
|---|---|---|---|
| 固定数字/符号/括号/等号 | 通过 | typed atom / relation / group 对应测试通过 | 本轮未逐项窗口验收 |
| Latin 字母及 shift | 通过：legend 与 intent 一致 | Formula symbol atom 可编辑 | 未逐键窗口验收 |
| Greek 字母及 shift | 通过：大写维持 Greek Unicode（`q` 约定除外） | Formula symbol atom 可编辑 | 未逐键窗口验收 |
| keyboard state（layer/alphabet/shift/handedness/handwriting） | 通过：路由为 keyboard-only | 不修改 Formula | UI 状态未逐项窗口检查 |

### 当前结论与缺陷分级

- **输入链缺陷：未发现。** 72 主键 + 47 长按变体的映射 route 全通过；不经过字符串/LaTeX parser 或 legacy opaque operation。
- **结构编辑：族级自动化通过。** Formula 测试覆盖所有当前键盘模板分支填充、Codable round-trip、逻辑位置导航、删除/编辑路径；FormulaUI 测试覆盖模板可见性、caret stops、结构区域和二维模板几何。当前还没有对“每个键的 mapped Formula kind”逐一做独立断言，因此这类 key-to-node 映射仍有源代码核对成分。
- **FormulaUI：族级 LayoutPlan 和 Apple renderer 通过。** 不代表每个键位都在实际产品屏幕验收，也不代表完整 TeX 级质量。
- **实际窗口：代表性闭环通过，不是全目录窗口验收。** cases 两行结构、垂直导航、分支填充、嵌套 fraction、Undo/Redo 已在当前 Debug App 实际显示；删除键对嵌套分式的单次退格有实际响应。无法可靠执行的长按变体逐项标为未验证。
- **语义拒绝不计为输入失败。** tan、log、集合/逻辑、微积分、分段/参数等可作为 Formula notation 保留和编辑；Plane function graph 当前只解释有限 Expr/Condition 子集。

### 真正阻碍完整验收（按影响排序）

1. **逐键产品窗口覆盖未完成。** 119 个主键/变体没有在 macOS UI 中逐项触发；尤其 47 个长按变体只通过自动 route 与结构族测试，真实长按交互为未验证。若“完整验收”要求每个物理键/变体的实际产品闭环，这是主要验收 blocker。
2. **部分模板的产品级视觉/交互验收仍有限。** Package 级 LayoutPlan/CoreText 证明结构和 caret geometry；当前 App 窗口只代表性检查 cases + nested fraction。不能据此声称矩阵、积分、求和、极限、量词等全部窗口布局没有裁切/导航问题。
3. **App host 的语义能力小于 Formula 记法能力。** 复杂运算、集合/逻辑和许多函数会显示 `semantic rejected`，在本任务约束下属于预期未支持宿主语义，不是 Formula 输入缺陷。
4. **selection wrapping policy 对 fraction/sqrt/function/group 等没有统一定义。** 存在选区时 adapter 明确返回 unavailable 保留选区；需要后续产品决策，当前不会悄悄丢弃 selection。
5. **长按变体的窗口 UI 可访问性/自动化标识不足以逐项驱动。** 这限制了工具级完整交互验收；目前不把工具手势失败当产品故障。

