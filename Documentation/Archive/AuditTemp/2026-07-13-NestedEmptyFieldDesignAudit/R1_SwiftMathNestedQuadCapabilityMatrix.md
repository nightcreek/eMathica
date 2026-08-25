# SwiftMath Nested Quad Capability Matrix

日期：2026-07-13  
范围：只验证“静态 LaTeX 直送 SwiftMath”能力，完全绕过 `MathInput AST`、`MathFormulaProjection`、`FormulaDisplayDocument` 与当前 placeholder lowering。

## 结论

- 这轮静态直送的 30 个 `\quad` 公式全部 `parserSuccess = true`，并全部生成了有效 PNG、有效 width/height/baseline。
- 已测覆盖：
  - 单层结构
  - 两层嵌套
  - 三层嵌套
  - 四层及以上
  - container 结构：`matrix` / `cases` / `piecewise` / `parametric`
  - 大运算符：`sum` / `integral` / `limit`
- 当前证据支持：
  - SwiftMath 本身可以处理“多层结构 + 空字段使用标准 `\quad`”这一类输入。
  - 至少在本轮测试范围内，问题不在 “SwiftMath 无法画多层 `\quad` 结构”。

## 原始数据

- 总表：[`swiftmath_nested_quad_matrix.tsv`](/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/swiftmath_nested_quad_matrix.tsv)
- PNG 与逐项树快照目录：[`Images/`](/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images)

## 结果摘要

| 类别 | 数量 | parser 成功 | `displayTreeContainsExpected` | 结论 |
| --- | ---: | ---: | ---: | --- |
| single | 8 | 8/8 | 8/8 | 基础 `\quad` 结构稳定 |
| double | 7 | 7/7 | 7/7 | 两层嵌套稳定 |
| triple | 5 | 5/5 | 5/5 | 三层嵌套稳定 |
| quad_plus | 3 | 3/3 | 3/3 | 四层及以上稳定 |
| container | 4 | 4/4 | 4/4 | matrix/cases/piecewise/parametric 均稳定 |
| largeop | 3 | 3/3 | 3/3 | 大运算符与空字段组合稳定 |

## 关键证据

### 1. `\left|\sqrt{\quad}\right|`

- 记录文件：[`abs_sqrt_quad.md`](/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/double/abs_sqrt_quad.md)
- PNG：[`abs_sqrt_quad.png`](/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/double/abs_sqrt_quad.png)
- 结果：
  - `parserSuccess: true`
  - `mathListString: \left| \sqrt{\quad }\right|`
  - `MathList Tree` 中存在 `MTInner -> MTRadical -> MTMathSpace`
  - `Display Tree` 中存在 `MTRadicalDisplay`
  - `width = 43.00`, `height = 45.00`, `baseline = 28.14`

### 2. `\sqrt{\frac{\quad}{y}}`

- PNG：[`sqrt_frac_quad_y.png`](/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/double/sqrt_frac_quad_y.png)
- 结果：
  - `parserSuccess: true`
  - `displayTreeContainsExpected: true`
  - `width = 38.00`, `height = 46.00`, `baseline = 23.14`

### 3. `\sin\left(\sqrt{\frac{\quad}{y}}\right)`

- PNG：[`sin_sqrt_frac_quad_y.png`](/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/triple/sin_sqrt_frac_quad_y.png)
- 结果：
  - `parserSuccess: true`
  - `displayTreeContainsExpected: true`
  - `width = 107.00`, `height = 60.00`, `baseline = 35.52`

### 4. `\begin{bmatrix}\sqrt{\quad} & \frac{\quad}{y}\\x^{\quad} & \left|\quad\right|\end{bmatrix}`

- PNG：[`matrix_nested_quad.png`](/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/container/matrix_nested_quad.png)
- 结果：
  - `parserSuccess: true`
  - `displayTreeContainsExpected: true`
  - `width = 97.00`, `height = 60.00`, `baseline = 35.52`

### 5. `\sum_{i=1}^{\quad} \sqrt{\quad}`

- PNG：[`sum_nested_quad.png`](/Users/night_creek/开发/eMathica-main/Documentation/AuditTemp/2026-07-13-NestedEmptyFieldDesignAudit/Images/largeop/sum_nested_quad.png)
- 结果：
  - `parserSuccess: true`
  - `displayTreeContainsExpected: true`
  - `width = 61.00`, `height = 60.00`, `baseline = 31.19`

## 自动可确认 / 不可自动确认

自动可确认：

- parser 成功
- `MathList` 保留结构
- `Display Tree` 保留结构
- snapshot 几何有效
- 无 `NaN` / `infinity`

本轮未自动断言、需人工查看 PNG：

- 根号笔画视觉是否“理想”
- cases / matrix 在不同字号下是否“最优”
- 多层结构的观感是否需要额外 spacing 微调

## 判断

本轮结果对应用户要求中的判断分支：

- `情况 A/B/C/D` 里的关键结论是：  
  “SwiftMath 能不能画多层 `\quad` 结构”这一问，目前证据是 **可以**。
- 因此下一轮应优先检查：
  - `MathFormulaProjection`
  - `FormulaDisplayBridge`
  - `FormulaDisplayDocument`
  - 当前 production lowering

而不是先怀疑 SwiftMath parser / typesetter 本身不支持多层空字段结构。
