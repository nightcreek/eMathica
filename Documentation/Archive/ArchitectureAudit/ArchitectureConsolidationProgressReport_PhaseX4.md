# Architecture Consolidation Progress Report — Phase X+4

> Phase X+4 — Formula Activation & CAS Capability Expansion。
> 日期：2026-08-19
> 前置：`OpenSourceReplacementAudit.md` / `ArchitectureConsolidationImplementationPlan.md` / `ArchitectureConsolidationProgressReport_PhaseX3.md`
> 工作模式：Architecture Lead + 3 子 Agent（CAS Capability / Formula Runtime Integration / Validation）

---

## 1. CAS Capability 完成情况（Track A）

### 1.1 Rewrite Rule Categories（simplify 增强）✅

新增 `RewriteRuleCategory` 协议与三个类目（`CASCore/Rewrite/SimplifyRuleCategory.swift`）：

| 类目 | 能力 | 示例 |
| - | - | - |
| `CombineLikeTermsRuleCategory` | 同类项合并（系数用 BigInt 底 ExactRational 精确求和） | `x+x→2x`、`2x+3x→5x`、`a+b+a→2a+b` |
| `ConstantFoldRuleCategory` | 常数折叠（补 ExpressionSimplifier 缺失的有理数/幂折叠） | `2+3→5`、`1/2+1/3→5/6`、`2^3→8` |
| `MonomialNormalizeRuleCategory` | 同底幂归并 | `x*x→x^2`、`x^2*x^3→x^5` |

接入方式：新增 `SimplifyRulesCASBackend`（capabilities `.simplify`，priority **200** > Native 100）。**无变换时返回 `.unevaluated`，由 `CASBackendRouter` 自动降级到 `NativeCASBackend`**——原生 simplify 行为（如 x+x 保持不合并）完全不变，满足"新路径优先 + 旧路径 fallback"。每步产出 `DerivationStep`（rule 名映射 `polynomialCollectLikeTerms` / `constantFold` / `polynomialNormalize`）。

### 1.2 AnalysisCASBackend 第一能力：Integral ✅

- `CASOperationKind` 新增 `.integrate`；`CASOperationResult` 新增 `.integration(IntegrationResult)`（native dispatcher 显式拒绝，能力位路由到新后端）；
- `AnalysisAlgorithmBoundary` 升级：`execute(CanonicalExpr, variable: Symbol, budget:) -> .result(CanonicalExpr, steps: [DerivationStep]) / .unsupported(String)`；
- `PolynomialIntegralAlgorithm`（教育级）：幂法则、常数倍、常数项、`e^x`（含 exp 形态）、`sin→-cos`、`cos→sin`、和积分逐项；`x⁻¹`/多元乘积/预算超限明确 `.unsupported`（不造假步骤）；
- `AnalysisCASBackend`（`.integrate`，priority 100）：Expr→CanonicalExpr → 算法 → `CASResult.success(.integration, steps:)`；
- `CASCapability` 新增 `.ode` 保留位（1<<15）；integrate/limit/series 位沿用（**未实现** limit/series/ode）。

**支持矩阵与步骤示例**：

| 输入 | 输出 | rule 名 |
| - | - | - |
| ∫x²dx | x³/3 | power rule |
| ∫3x²dx | x³ | constant multiple + power rule |
| ∫e^xdx | e^x | exponential |
| ∫sin(x)dx | -cos(x) | trigonometric |
| ∫(x²+1)dx | x³/3+x | sum rule（汇总）+ 各单项步 |

### 1.3 测试 ✅

MathCore：**Swift Testing 704 + XCTest 372**（基线 325 + 新增 47：Simplify 27 + Integral 20）全绿。含 router 双后端 fallback 回归、步骤 rule 名断言、`x+x→2x` 核心用例、unsupported 拒绝路径、`.ode` 位互斥。

---

## 2. Formula Pipeline 接入情况（Track B）

### 2.1 FormulaDisplayView 接入 ✅

`FormulaDisplayView.Storage` 新增 `.typesetting` case：`typesettingPipelineEnabled == true` 时经 `FormulaTypesettingEngine(metrics: CoreText).layout(root, 16)` → 盒树 → `FormulaCoreGraphicsRenderer` 位图渲染（SwiftUI Image，平台门控）→ cursor 由 `cursorRect` 叠加。**默认 `false`，旧 renderPlan/SwiftMath 路径逐行保留**（fallback）。baseFontSize 由 `FormulaTypesettingViewConstants` 集中为 16（`FormulaDisplayStyle` 无字号字段，已注明）。

### 2.2 双路径验证 ✅

- `FormulaTypesettingPipelineComparison.diff(document:)`：旧 `FormulaLayoutBox` vs 新 `FormulaTypesettingBox` 的 width/height/baseline 逐维差值（前序配对、像素/单位化换算）；
- Debug 对比视图 `FormulaTypesettingComparisonView`（并排渲染 + 差值列表，不接入产品导航）；
- 样例（`\frac{x}{2}`）：Δw=-23.6 / Δh=-28.9 / Δb=-14.4（主要由旧估算字宽 vs 新 XITS 真实度量引起，结构配对正确）。

### 2.3 Cursor 正式接入 ✅

新管线启用时：`.cursor` 节点 → `cursorBox` → `cursorRect`（像素）→ 渲染，**不经旧 overlay**（旧路径保留）。`.insertionMarker` 布局为携带 `FormulaInsertionID` 的 `insertionBox`（零宽、可命中、不绘制）。嵌套验证覆盖：**空公式 / fraction 分子内 / 上标指数内 / 下标内** cursor 均正确。

### 2.4 Hit Test 用户路径 ✅

`FormulaTypesettingHitResolver`（与引擎 hitTest 同构递归 + `subLayout` 路径）：点击 fraction 分子→boxPath `[0]`、分母→`[1]`、sqrt 内部→radicand `[0]`、superscript 指数→`[1]`、插入标记→其 `insertionID`（View 命中时触发 `onTapInsertionID`）。10 个命中测试全过。

### 2.5 Formula Keyboard 联调 ✅

MathInputKit 新增 `TypesettingPipelineIntegrationTests`（4 用例）：`latexIn` → MathFormula → `FormulaDisplayBridge.document` → `FormulaTypesettingEngine.layout` 验证 `\frac{x}{2}`→fractionBox、`\sqrt{x^2}`→radicalBox、`x^2`→scriptBox(sup)、`x_2`→scriptBox(sub)，**4/4 通过**。键盘架构零修改。

### 2.6 测试 ✅

FormulaDisplayKit：**XCTest 249**（基线 217 + 新增 32）全绿。

---

## 3. 架构变化

```
CAS（MathCore）：
  SimplifyRulesCASBackend（priority 200，fallback 到 Native）← 新
  AnalysisCASBackend（integrate，priority 100）← 新
        │  经 CASOperationKind.integrate / CASOperationResult.integration
  CASBackendRouter（上一阶段）—— 路由/降级语义不变
  AnalysisAlgorithmBoundary（升级：variable + steps）
```

```
Formula：
  MathInput AST → FormulaDisplayNode（未动）
        ↓
  FormulaTypesettingEngine / Box（增强：insertionBox 携带 ID）
        ↓
  FormulaCoreTextMetricsProvider → FormulaCoreGraphicsRenderer
  FormulaTypesettingHitResolver（boxPath + insertionID）
  FormulaTypesettingView（cursor 闪烁 + 点击命中）
        ↓
  FormulaDisplayView .typesetting case（typesettingPipelineEnabled，默认 false）
  旧 renderPlan/SwiftMath/overlay —— 保留为 fallback
```

**跨包一致性修复（Lead 合并动作）**：`CASOperationResult` 新增 `.integration` 后，`EMathicaWorkspaceKit/WorkspaceFormulaKeyboardDispatcher.commandResultExpression` 的穷举 switch 补 `case .integration: return nil`（与求解类结果一致、不折叠为有损字符串）。CommandKit / NotebookCore / MathInputKit 经 Agent C 排查无同类非穷举点。

---

## 4. 测试状态

| Package | 构建 | 测试 | 状态 |
| - | - | - | - |
| EMathicaMathCore | ✅ | Swift Testing **704** + XCTest **372** | 🟢 全绿 |
| EMathicaFormulaDisplayKit | ✅ | XCTest **249** | 🟢 全绿 |
| EMathicaMathInputKit | ✅ 主 target | 测试 target 预存无法编译（3 个旧 field API 文件）；新增联调 4 测试验证通过 | 🟡 预存债 |
| EMathicaWorkspaceKit | ⚠️ 预存 SamplingEngine type-checker 超时阻塞 | — | 🟡 预存债 |

---

## 5. 用户体验验证结果

- **simplify**：`x+x→2x`、`2x+3x→5x`、`x*x→x^2` 经新 SimplifyRulesCASBackend 生效（router 注册后）；Native 路径行为不变（fallback 回归测试锁定）。
- **integrate**：`∫x²dx` 等 7 类教育级输入产出带步骤结果；不支持输入诚实返回 unsupported（教育产品友好）。
- **Formula**：`typesettingPipelineEnabled=true` 时新管线渲染（fraction 横线/根号/cursor 均来自真实 XITS 度量）；false 时与旧行为完全一致。cursor 在空公式、分数、上下标内均可见（设计级验证）。点击分子/分母/根号内部/上下标可命中对应区域与插入点。
- 说明：新管线默认关闭，**产品默认路径未变**；视觉一致性需真机截图对比（下一阶段）。

---

## 6. 下一阶段建议

### Track A（CAS）
1. **生产化接线**：建立 Composition Root，把 `SimplifyRulesCASBackend` + `AnalysisCASBackend` 正式注册进 `CASBackendRouter`（当前仅测试中接线）；
2. 公开 `CanonicalExpr → Expr` 投影，使积分结果（antiderivative）可进入编辑器/Notebook 展示（当前 WorkspaceKit 分支返回 nil）；
3. Phase 5：多元 GCD / Factor 按新 capability 位接入；limit/series/ode 保留位待后续。

### Track B（Formula）
4. **真机验证后翻默认开关**：`typesettingPipelineEnabled` 默认转 true，旧路径进入对比期 → 逐步替换（可回滚）；
5. 接入 `FormulaCursorSpacingPolicy` 精确控制插入点吸附（当前 anchorWidth 固定 0，靠 ±0.5em 容差）；
6. 渲染升级为 SwiftUI Canvas 矢量重绘（当前位图），消除 DPI 顾虑。

### 治理 / 预存债
7. 修复 MathInputKit 测试 target 3 个旧 field API 文件（`MathFormulaProjectionTests`/`FormulaDisplayBridgeTests`/`FormulaDisplayProjectionTests`），恢复其全量测试；
8. 修复 `EMathicaSamplingEngine/ImplicitSurfaceSamplingAlgorithms.swift:227` type-checker 超时（阻塞 WorkspaceKit 全量构建验证；Sampling 属禁改范围，需专项处理）；
9. 收敛后统一提交 + 更新 `SharedLibraries/README.md`/`STATUS.md` 包清单。

---

*Phase X+4 完成：CAS 用户可见能力（同类项合并 + 教育级积分）经 CASBackend 边界生效；Formula 新排版管线正式接入 FormulaDisplayView（默认关闭、旧路径 fallback 保留），cursor/hitTest/双路径对比就绪。保持"接口先行、增量迁移、双路径验证、可回滚"。*
