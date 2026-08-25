# Architecture Consolidation Progress Report — Phase X+3

> Phase X+3 — BigInt Migration & Formula Rendering Pipeline Integration。
> 日期：2026-08-19
> 前置：`OpenSourceReplacementAudit.md` / `ArchitectureConsolidationImplementationPlan.md` / `ArchitectureConsolidationProgressReport.md`
> 工作模式：Architecture Lead + 3 子 Agent（CAS Migration / Formula Pipeline / Validation）

---

## 1. BigInt Migration 状态（Track A — Agent A）

### 1.1 ExactRational 核心迁移 ✅

`CASCore/ExactRational.swift` 存储由 `Int` 迁移为 `ArbitraryPrecisionInteger`：

- **public API 保留**：`init?(numerator: Int, denominator: Int)`、`init(integer: Int)`、`isZero/isInteger`、`adding/subtracting/multiplied(by:)/divided(by:)/negated -> ExactRational?`、`expr`、`fromDecimal` 签名全部不变；
- **溢出语义改进**：failable 方法不再因溢出返回 nil（BigInt 永不溢出），仅除零返回 nil；`Int.min` 边界检查移除；
- `numerator/denominator` 类型变为 `ArbitraryPrecisionInteger`（迁移的固有 API 变化，已在报告说明）；
- **expr 溢出策略**：Int 可表示 → 保持精确 `.integer/.rational`；超界 → 降级 `.real(Double)`（Expr 的 integer/rational case 是 Int 边界，禁止修改 Expr，策略已注释+测试）；
- **Codable 向后兼容**：decode 优先 Int、回退 String；encode 在可表示时输出 Int（保持旧 JSON 格式），超界输出 String；
- 新增 `init?(numerator:denominator:)`/`init(integer:)` BigInt 重载与 `doubleValue`。

### 1.2 依赖访问点迁移 ✅

约 14 个文件的 `.numerator/.denominator` 直接 Int 运算改为 BigInt API（`multipliedReportingOverflow→multipliedBy`、`<0→isNegative`、LCM/divisors/gcd/整数平方根 BigInt 化），**只做类型适配、算法语义不变**：SemanticCore（ExactRationalPolynomialRoots / RealSolutionSet / PolynomialInequalitySolver）、CASCore（RealIntervalSetOperations / RealSolutionSetConditionBridge / MultivariatePolynomialGCD / PolynomialContentExtractor / MultivariatePolynomialContentExtractor / ExactQuadraticModel / CASEvaluation / ExactRadicalNormalizer / PolynomialFactorization / DifferentiationContract）。

### 1.3 Shadow Validation ✅

`ExactRationalBigIntShadowTests.swift`（18 测试）：
- Int 范围随机 1,000~2,000 轮/用例与测试内 `LegacyExactRationalReference`（旧 Int checked 语义）逐一对照（加减乘除/gcd 约分/fromDecimal/比较）；
- 新能力：2^100 级分数、40! 分子分母、超长小数、expr 溢出降级、Codable 新旧格式混读。

### 1.4 额外收获：修复上一阶段乘法内核 bug

`ArbitraryPrecisionInteger.multiplyMagnitudes` 多 limb 进位错位（误差形如 `(2^64-1)·2^128`），由 40! 级测试暴露，已修正进位传播与 `compareMagnitudes` 前导零处理（Agent C 代码级复核通过）。

### 1.5 行为语义变化清单（预期改进，已测试）

| 旧行为 | 新行为 |
| - | - |
| 算术溢出返回 nil | 永不失败（精确） |
| `init` 拒绝 `Int.min` | 合法 |
| `fromDecimal` Int 溢出返回 nil | 支持任意长度小数 |
| 整数平方根依赖 Double 近似 | 精确 BigInt 平方根+回代 |

### 1.6 未实现（按约束）

Integral / Limit / Series / Factor / GCD 新算法均未开发；`CASCore/Backends/` 边界未动。

---

## 2. Formula Pipeline 状态（Track B — Agent B）

### 2.1 真实字体度量 ✅

新增 `FormulaCoreTextMetricsProvider`（CoreText 系统框架，XITS Math 来自 vendor `MathFont.xitsFont.ctFont`）：宽度按 `CTFontGetAdvancesForGlyphs` 逐字形累加、高度 = ascent+descent、基线 = ascent，全部按**每 em 归一化**（ascent=0.75em、descent=0.25em、'M'≈0.889em）再乘 `style.scaleFactor`，与引擎"单位化几何 × baseFontSize"约定一致。度量协议方法增加 `fontSize` 参数（占位实现行为等价保留，供确定性单测）。`FormulaCoreTextMetricsTests` 验证真实度量与缩放。

### 2.2 Box Model / hitTest 完善 ✅

- 新增 `vbox`；`textBox` 携带真实几何；fraction 新增 `fractionRuleY`/`fractionRuleFrame`（横线几何可查询，高度=分子高+分母深+ruleGap），空分子/分母产出 `placeholderBox`；
- 新增 `subLayout`（子盒+origin），统一驱动 hitTest / cursorRect / 渲染器三处定位；
- hitTest 升级为递归子盒命中：fraction 内命中 numerator/denominator、scriptBox 命中 base/sub/sup、radicalBox 命中 radicand/index、cursor/placeholder 可命中。新增 8 个命中测试。

### 2.3 Cursor 集成（新路径，保留旧 overlay）✅

- `FormulaTypesettingCursorGeometry.cursorRect(in:baseFontSize:)`：从盒树定位 cursorBox，宽度 `max(anchorWidth×size, 1)`px——**空公式（仅 cursorBox）返回可见矩形，设计级修复"cursor 不显示"**；
- `FormulaTypesettingRenderer` 协议 + `FormulaCoreGraphicsRenderer`（CoreGraphics 绘制：文本/分数横线/根号/cursor 竖线/placeholder 虚线）；
- 接线点：`FormulaDisplayOptions.typesettingPipelineEnabled`（默认 false，纯增量配置），**View 未改动、旧 overlay 完整保留**，符合"新路径产物 + 保留 fallback + 可回滚"。

### 2.4 测试债务修复 ✅

3 个预存坏测试全部修复并参与全量测试（`--filter` 单独运行 47 tests 0 failures）：
- `FormulaLayoutPlanTests.swift`：移除引用已删除 `.radical` 元素 case 的过时断言；
- `FormulaInsertionHitResolverTests.swift`：4 处改用当前 API `layout.canvasLayout`；
- `FormulaLayoutPlanViewTests.swift`：旧 `.radical` 元素改为新模型的 `.text(.radicalGlyph)` + `.line(.radical)` 组合。

---

## 3. 架构变化

```
MathCore：
  Expr/CanonicalExpr/SemanticValue/MathObject/DerivationStep —— 零污染（Agent C 验证 0 引用泄漏）
        │
        ▼
  ExactRational（Int → ArbitraryPrecisionInteger）← 本阶段核心
        │  （expr 在 Int 边界降级 .real，Codable 兼容旧数据）
        ▼
  Polynomial / AlgebraicNumber / Factor·GCD 依赖 —— 自动传播，无需改类型
        │
  CASBackend（上阶段）—— 边界未动
```

```
FormulaDisplay：
  MathInput AST → FormulaDisplayNode（未动）
        ↓
  FormulaTypesettingEngine（自建，增强：vbox/fractionRule/subLayout）
        ↓
  FormulaTypesettingBox（自建，增强：真实几何）
        ↓
  FormulaCoreTextMetricsProvider（新：XITS/CoreText 真实度量）
  FormulaTypesettingCursorGeometry（新：cursorRect + Renderer）
        ↓
  接线点 FormulaDisplayOptions.typesettingPipelineEnabled（默认 false，未接线 View）
```

---

## 4. 测试状态

| Package | 构建 | 测试 | 状态 |
| - | - | - | - |
| EMathicaMathCore | ✅ | Swift Testing **704** + XCTest **325**（含新增 shadow 18）= 1029 | 🟢 全绿 |
| EMathicaFormulaDisplayKit | ✅ | XCTest **217**（含修复的 3 个坏测试 + 新增 ~65） | 🟢 全绿 |

- MathCore 全绿恢复并超越基线（686→704 Swift Testing）；FormulaDisplayKit 从"3 个坏测试导致全量失败"恢复到**全量 217 全绿**；
- Agent C 独立复核：受保护文件零污染（git + grep 双重验证）、乘法修复代码正确、License 无新增（THIRD_PARTY_NOTICES 未动、无新增依赖）。

---

## 5. 遗留问题

| # | 问题 | 等级 | 建议 |
| - | - | - | - |
| 1 | `expr` 溢出降级 `.real(Double)` 丢失精度（Expr Int 边界固有取舍） | 已知取舍 | 保持，注释已明示；教育级展示可接受 |
| 2 | 新渲染器尚未接线 View（`typesettingPipelineEnabled` 默认 false） | 设计如此 | 下一阶段接线 + 真机/截图验证视觉 |
| 3 | `ExactRadicalNormalizer` 对 >1,000,000 输入仍返回 nil；除数搜索有预算上限 | 既有边界 | 保持（教育级预算纪律） |
| 4 | XITS 度量对 BMP 之外代理对退化为 `.notdef` 宽度 | 低 | 常规公式不受影响，可后续按 unicodeScalar 扩展 |
| 5 | 工作区仍有大量预存未提交半迁移改动 | 治理 | 收敛到稳定点后统一提交（不建议现在提交） |

---

## 6. 下一阶段建议

### Track A（CAS）
1. **Phase 4**：按 `AnalysisAlgorithmBoundary` 契约实现教育级积分/极限/级数，注册为 `AnalysisCASBackend`（能力位已预留）；
2. **Phase 5**：多元 GCD（PRS）/因式分解（Kronecker 基础版），以 `.polynomialGCD/.polynomialFactor` 位接入；
3. 让 `simplify` 接入 RewriteEngine 支持同类项合并（`x+x→2x`，需保持基线兼容的双路径）。

### Track B（Formula）
4. **接线**：`FormulaDisplayView` 在 `typesettingPipelineEnabled=true` 时用新渲染器绘制盒树（含 cursorBox），旧路径保留对比期；真机验证视觉一致性；
5. 补齐 `FormulaDisplayBridge` cursor 投影与 cursorBox 锚宽的最终对接（当前 cursor 已入布局树，锚宽策略待定）；
6. 复算 `'M'` 宽度绝对断言（0.889em）以加强字体度量测试。

### 治理
7. 修复 `ArbitraryPrecisionInteger.swift` 头注释过时问题（本报告已顺手完成）；
8. 待两 Track 稳定后统一收敛提交 + 更新 `SharedLibraries/README.md`/`STATUS.md` 包清单。

---

*Phase X+3 完成：BigInt 真正接入 CAS 数域（ExactRational 任意精度化 + Shadow 验证），Formula 新排版管线接入真实字体度量并完成 cursor/hitTest 基础（View 接线待下阶段）。保持"接口先行、增量迁移、双路径验证、可回滚"。*
