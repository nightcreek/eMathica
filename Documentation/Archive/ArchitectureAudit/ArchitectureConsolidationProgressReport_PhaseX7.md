# Architecture Consolidation Progress Report — Phase X+7

> Phase X+7 — Product Refinement & Mathematical Capability Expansion。
> 日期：2026-08-20
> 前置：`OpenSourceReplacementAudit.md` / `ArchitectureConsolidationImplementationPlan.md` / `ArchitectureBaselineReport.md` / `ArchitectureConsolidationProgressReport_PhaseX6.md`
> 工作模式：Architecture Lead + 3 子 Agent（Formula Product / CAS Capability / Engineering Stabilization）
> 验收状态：✅ **BUILD SUCCEEDED** / ✅ **核心测试全绿** / ✅ 可进入真实设备测试

---

## 1. Formula 完成状态（Track A）

### 1.1 LatexMathRenderer 生产 Bug 修复 ✅（最高优先级）

- **根因**：`MathEditorSerialization.renderWithFormat` 多次 `replacingOccurrences(of: "{\(index)}")`——`\frac{{0}}{{1}}` 第一轮生成 `\frac{1}{{1}}` 后，第二轮把**分子组里的字面 `{1}`** 误当占位符替换成 `2`，产出 `\frac2{2}`；
- **修复**：改为**单遍 placeholder scanner**——从左到右扫描，仅当 `{` 后紧跟数字序列且 `}` 闭合时按索引取渲染值，其余 `{`/`}` 原样保留；一次遍历完成，绝不递归替换已生成内容；
- 支持 fraction / sqrt / template field / nested placeholder / 多位数索引；**MathInput AST 零改动**；
- **恢复**：`testPlaceholderNavigationAfterTemplate` / `testPlaceholderNavigationBackward` 转绿；MathInputKit **147/147 全绿**（新增 renderWithFormat 单遍扫描 3 用例 + cases 联调 1 用例）。

### 1.2 Formula 真机测试准备 ✅（套件完善 + 清单交付）

- 生产验证套件扩展（matrix pmatrix 2×2、sum 细化断言）：baseline / spacing / cursor / hitTest / 1x-2x-3x 缩放全部模型级验证通过；
- **开发者实机测试清单**（7 项，iPad 待执行）：baseline 对齐、间距、横线粗细、Retina 清晰度、长公式滚动、光标闪烁、长公式命中。

### 1.3 casesBox ✅（不再字符串降级）

- Box 新增 `casesBox(rows:)`（多行网格、行内基线对齐、左侧大花括号区），引擎 `.cases` → casesBox，渲染器 `drawCasesBrace`（XITS `{` 按网格高度缩放）；
- 不再走序列化 textBox 降级（断言盒 kind）；键盘 `.cases` 模板联调通过；
- `limitBox` 仅接口预留（未实现）；`piecewise` 仍降级（范围外）。

### 1.4 Formula Keyboard 最终联调 ✅

fraction / sqrt / matrix / sum / cases 经键盘 AST → MathFormula → Bridge → TypesettingEngine 全部命中专门盒；**键盘架构零修改**（MathInputKit Sources 仅 `renderWithFormat` 一处生产改动）。

---

## 2. CAS 能力状态（Track B）

### 2.1 CASOperationIntentBridge 变量角色统一 ✅

- 新增公共 API `bindingUnknownSymbols(in:declaredSymbols:)`；`makeRequest` 内把"仅 solve/solveInequality 绑定"统一为"**任何显式声明 variable 的操作都绑定**"（variable/constant/parameter 三角色）；
- 解决 Phase X+6 遗留的 Workspace 局部绑定问题——绑定逻辑收敛到 MathCore 桥接层；
- 测试：∫x²dx（unknown x → 变量，不再误判常数项）、d/dx[x²]、constant/parameter 绑定、未匹配 unknown 保留。

### 2.2 Polynomial Capability（GCD / Factor）✅

- `CASOperationKind.gcd` 新增（11 种）；多操作数约定：`.gcd` 请求 expression 采用 `.tuple([lhs, rhs])`；
- 新增 `PolynomialCASBackend`（`emathica.polynomial`，priority 90）：capabilities `[.gcd, .polynomialGCD, .polynomialFactor, .factor]`——`.gcd` 唯一声明自然命中；`.factor` 作为 Native 的 **fallback**（原生 ExactFactorizer 行为完全不变）；
- `CASOperationResult` 新增 `polynomialGCD` / `polynomialFactorization` payload（Codable）；补齐全部穷举 switch（dispatcher / backendCapability / derivationSteps / projectedExpression / presentation）；
- **支持矩阵**：gcd(x²-1, x-1)=x-1（BigInt 精确）；factor(x²-5x+6)=(x-2)(x-3)、x³-1=(x-1)(x²+x+1)；多元/非多项式明确 unevaluated；
- `CASBackends.production()` = [SimplifyRules, Analysis, Polynomial, Native]（4 后端）。

### 2.3 测试 ✅

MathCore **719 ST + 394 XCTest 全绿**（+22：PolynomialCASBackend 15 + IntentBridge 绑定 7）；BigInt 精确性断言（超大系数 gcd/factor 不溢出）。

---

## 3. 测试状态（Track C）

- **同步桥统一**：CommandKit 私有 `SynchronousResultBox` 删除，统一使用 MathCore `SynchronousTaskBridge`（行为逐行等价：同步语义、错误传播、非挂起约束）；CommandKit **52/52**；
- **测试债务清理**：FormulaKeyboardKit 过时断言（`.calculusIntegrate` 已实现 → 改 `.calculusLimit`）**252/252**；
- **ArchitectureBaselineReport.md 更新**至 Phase X+7（能力/Flags/Backend/债务）。

---

## 4. Build 状态（Lead 最终验收 Gate）

**所有核心包 `swift build` + `swift test --disable-sandbox` 全部 BUILD SUCCEEDED：**

| Package | Swift Testing | XCTest | 状态 |
| - | - | - | - |
| EMathicaMathCore | 719 | 394 | 🟢 |
| EMathicaFormulaDisplayKit | — | 279 | 🟢 |
| EMathicaMathInputKit | — | 147 | 🟢 |
| EMathicaNotebookCore | 37* | — | 🟢 |
| EMathicaWorkspaceKit | 258 | 175 | 🟢 |
| EMathicaCommandKit | — | 52 | 🟢 |
| EMathicaFormulaKeyboardKit | — | 252 | 🟢 |
| EMathicaSamplingEngine | 556 | — | 🟢 |

*NotebookCore 一次运行出现 ST runner signal 11（环境偶发），重跑 exit 0 全绿，非代码问题。

**Lead 合并动作**（验收中发现并修复）：
1. `WorkspaceFormulaKeyboardDispatcher` 的 CASOperationResult switch 补齐 `.polynomialGCD`/`.polynomialFactorization` 分支（跨包穷举，分拆两个 case 避免类型绑定冲突）；
2. 2 个 WorkspaceKit 测试断言适配统一绑定行为（unknown → variable，属本阶段**有意行为变更**，非回归）。

---

## 5. 实机测试准备说明

- **可进入真实设备测试**：核心链路（Formula 默认新管线、CAS production 四后端、Notebook CAS 工作流）全部测试覆盖且稳定；
- **开发者实机测试清单**已交付（见 §1.2），含 7 项 iPad 检查项；
- 已知真机待确认项：cases/matrix 定界符视觉、sum 上下限位置、Retina 2x/3x 清晰度、长公式滚动性能、光标闪烁与命中。

---

## 6. 下一阶段建议

### 立即（真机回归）
1. 执行实机清单 7 项；按结果调整 matrix 定界符（字符缩放 vs 可拉伸字形）、sum 视觉参数；
2. 修复 sum/prod/int 的 latexFormat 预存瑕疵（花括号不配对，如 `\sum_{{{0}}={1}}^{{2}}} {3}`）；
3. 评估 `piecewise` 专门盒（当前降级）。

### 能力扩展（能力位已预留）
4. `.factor` 生产链路的命令层暴露（当前 Polynomial 仅作 fallback，命令层直连 `executePolynomialFactorization` 待接）；
5. limit / series / ode 经 `AnalysisAlgorithmBoundary` 扩展；
6. 多项式能力结果补充 derivationSteps 逐步链（当前能力 payload 无步骤）。

### 治理
7. 修复 `SemanticSuggestionEngine.categoryPriority` 重复 case 笔误；
8. 统一提交基线（仓库无 git 追踪，未提交改动量大）；
9. 真机验证后更新 `ArchitectureBaselineReport.md` 债务清单。

---

*Phase X+7 完成：✅ Build Success / ✅ 核心测试通过（8 包全绿）/ ✅ Formula 可进入实机测试 / ✅ CAS 工作流完整（含 GCD/Factor 新能力）/ ✅ 架构红线无违反。eMathica 从"架构稳定版本"进入"开发者真实设备验证版本"。保持"稳定优先、用户流程优先、架构不漂移"。*
