# Architecture Consolidation Progress Report

> Phase X+2 — Multi-Agent Execution 第一轮进度报告。
> 日期：2026-08-19
> 依据：`OpenSourceReplacementAudit.md` + `ArchitectureConsolidationImplementationPlan.md`
> 工作模式：Architecture Lead（主 Agent）+ 3 个子 Agent（CAS Migration / Formula Display Migration / Validation）

---

## 1. 已完成内容

本轮完成 **3 项优先交付**（按执行优先级）：

| # | 交付 | Package | 状态 |
| - | - | - | - |
| 1 | **CASBackend 基础架构**（Phase 2） | EMathicaMathCore | ✅ 合并 |
| 2 | **BigInt 数值地基**（Phase 3 基础） | EMathicaMathCore | ✅ 合并 |
| 3 | **Formula Typesetting Layout Engine 基础框架**（Phase 6 基础） | EMathicaFormulaDisplayKit | ✅ 合并 |

另完成：Phase 4/5 分析算法边界声明（最小代码）、构建/测试基线建立、双包回归验证、架构约束审查。

### 1.1 CASBackend 基础架构

新增 `CASCore/Backends/`：

- `CASBackend.swift`：`CASCapability`（15 位 OptionSet，含 integrate/limit/series 等 Phase 4/5 保留位）、`CASBackend` 协议（identifier / capabilities / priority / canHandle / execute）、`CASRequest`（**包装现有 `CASOperationRequest`**，追加 precisionRequirement/requireSteps）、`CASResult`（`.success(CASOperationResult, steps:)` / `.unevaluated(diagnostic:)`）、`CASDiagnostic`、`CASError`（5 种结构化错误）、`CASBackendRouter`（按 priority 路由 + 降级执行：请求级错误直接传播，其余失败降级到最后一个诊断）。
- `NativeCASBackend.swift`：仅包装 `CASOperationDispatcher`，capabilities 恰声明 9 种现有操作，identifier `emathica.native.cas`，priority 100。
- 测试 `CASBackendTests.swift`：20 个用例（能力矩阵、9 操作 canHandle、协议执行 simplify/expand/factor/differentiate/evaluate/solve、router 路由与降级、缺 variable 错误映射）。

### 1.2 BigInt 数值地基（Phase 3 基础）

新增 `CASCore/ArbitraryPrecision/`：

- `ArbitraryPrecisionInteger.swift`：**纯自研**任意精度有符号整数（`[UInt64]` limbs、乘法用 `multipliedFullWidth` 防溢出、二进制恢复式长除法、欧几里得 gcd、平方乘幂、十进制往返、Codable）。零第三方依赖。
- `ArbitraryPrecisionRational.swift`：规范化分数（分母恒正 + gcd 约分），四则不可失败、`compared(to:)`、`doubleValue`。
- 测试：`ArbitraryPrecisionIntegerTests`（17）+ `ArbitraryPrecisionRationalTests`（12）：2^100、40!、跨 limb 进位/借位、`(2^64-1)²`、`gcd(2^64·3, 2^64·5)=2^64`、十进制往返、约分 `24/36→2/3` 等。

> **范围说明（Lead 决策）**：`ExactRational` 全量换底（55 文件 / 360 引用）属于大爆炸改动，违反"每一步可回滚"。本轮只落地**数值地基 + 边界**，`ArbitraryPrecisionRational` 与现有 `ExactRational` 零耦合并存；全量换底列入下一阶段（Phase 3b），需在本地基验证稳定后进行。

### 1.3 Formula Typesetting Layout Engine 基础框架

新增 `EMathicaFormulaDisplayCore/Typesetting/`（纯增量，未触碰任何现有文件）：

- `FormulaTypesettingStyle.swift`：display/text/script/scriptscript 样式层级 + scaleFactor（1.0/1.0/0.7/0.5）+ 单向 script 样式传递。
- `FormulaTypesettingBox.swift`：TeX 风格 `indirect enum` 盒模型——hbox / fractionBox / radicalBox / scriptBox / fencedBox / textBox / **cursorBox（零宽盒）** / placeholderBox / kernBox，含递归测量（measuredWidth/Height/Baseline）。
- `FormulaTypesettingEngine.swift`：`FormulaTypesettingMetricsProviding` 协议（占位度量，明确标注后续替换 XITS 字体度量）+ `FormulaSystemMetricsProvider`（默认占位实现）+ `layout(_:baseFontSize:style:)` 完整递归规则 + `hitTest` 纯函数命中（返回最深盒，cursor/placeholder 可命中）。
- 测试 `FormulaTypesettingEngineTests.swift`：15 个用例（fraction 盒、**cursor 零宽**、空公式、上下标缩放、确定性、hitTest、sqrt→radicalBox、降级路径等）。

### 1.4 Phase 4/5 边界声明

`CASCore/Analysis/AnalysisAlgorithmBoundary.swift`：`AnalysisAlgorithm` 协议（`execute(CanonicalExpr, budget:) -> AnalysisAlgorithmOutcome`）+ 最小 `CASBudget` + 占位 outcome。仅边界契约，无具体算法。

---

## 2. 当前架构变化

```
MathCore Semantic（Expr/CanonicalExpr/…）—— 未污染，未修改
        │
        ▼
CASBackend Protocol Layer（新）← 本阶段新增
   CASCapability / CASRequest / CASResult / CASError / CASBackendRouter
        │
        ▼
Implementation Layer
   NativeCASBackend（包装现有 CASOperationDispatcher）← 本阶段新增
   ArbitraryPrecision 数值地基（ArbitraryPrecisionInteger/Rational）← 本阶段新增
   Analysis 边界（Phase 4/5 预留）← 本阶段新增
```

Formula 侧：

```
MathInput AST（未改动）
   ↓
FormulaDisplayNode（未改动）
   ↓
FormulaTypesettingEngine（新）→ FormulaTypesettingBox（新，cursor 零宽盒进入布局树）
   ↓
Renderer（后续阶段接真实字体度量与绘制）
```

关键架构声明已落地：

1. **Semantic Layer 零污染**——12 个新文件全部独立新增（git `??` 未跟踪），未修改任何现有文件；`CASRequest` 包装现有 `CASOperationRequest`，无平行 AST。
2. **后端可插拔**——未来任意精度/分析/外部 CAS 只需实现 `CASBackend` 并注册到 `CASBackendRouter`，调用方零改动。
3. **cursor 进布局系统**——`cursorBox(anchorWidth:)` 零宽盒进入布局树（根治 cursor 缺失）；`hitTest` 为后续"点击定位"提供纯函数基础。
4. **不引入第三方**——BigInt 为纯自研，THIRD_PARTY_NOTICES.md 未被动过。

---

## 3. 子 Agent 工作结果

### Agent A — CAS Migration（✅ 完成）

| 项 | 结果 |
| - | - |
| 交付 | CASBackend.swift / NativeCASBackend.swift / ArbitraryPrecisionInteger.swift / ArbitraryPrecisionRational.swift / AnalysisAlgorithmBoundary.swift + 3 个测试文件 |
| 测试 | 新增 XCTest 49 全绿；现有 686（Swift Testing）+ 其余 XCTest 全绿 |
| 影响 | 建立统一后端抽象层；数值地基与现有 Int 系 checked 算术零耦合 |
| 遗留 | ① `simplify(x+x)` 基线不合并同类项（由 expand 覆盖），未破坏基线；② `NativeCASBackend` 因 dispatcher 未声明 Sendable 采用 `@unchecked Sendable`（注释说明）；③ `CASBudget` 为新定义最小类型（包内原无此名）；④ 除零/负指数 precondition 约定 |

### Agent B — Formula Display Migration（✅ 完成）

| 项 | 结果 |
| - | - |
| 交付 | FormulaTypesettingStyle.swift / FormulaTypesettingBox.swift / FormulaTypesettingEngine.swift + 1 个测试文件 |
| 测试 | 新增 15 全绿；排除 3 个预存坏测试文件后全量 149 全绿 |
| 影响 | 新引擎与旧 `FormulaLayoutEngine` 平行共存零侵入；布局树为字号无关单位化几何 |
| 遗留 | ① 度量仍为占位公式（0.5×字符），待 XITS 字体度量替换；② hitTest 对复合盒仅返回一层（子偏移待 Phase 6）；③ scriptBox 上标样式按任务约定用 `nextScriptStyle.nextScriptStyle`（与 TeX 标准上下标同级略有差异，已注释可调） |

### Agent C — Validation / Architecture Review（✅ 结论：MERGE）

- 12/12 新增文件存在且为 `??` 未跟踪（无任何 M 违规）；
- 双包 `swift build` 全绿；MathCore 全绿；FormulaDisplayKit 3 个预存坏文件经核实与本次改动零关联（临时移出后 149 全绿，已原样恢复）；
- 架构约束 a–g 逐条通过（无 UI/第三方/平行 AST/现有文件污染；cursor 零宽；metrics 占位标注；THIRD_PARTY_NOTICES 未动；Package.swift 未改）；
- 数学正确性抽查通过（乘法 `multipliedFullWidth` 防溢出、欧几里得 gcd、长除法商余）；
- **无阻塞发现，建议 MERGE。**

---

## 4. 测试状态

| Package | 构建 | 测试 | 状态 |
| - | - | - | - |
| EMathicaMathCore | ✅ Build complete | Swift Testing 686/686 + XCTest 325/325（含新增 49） | 🟢 全绿 |
| EMathicaFormulaDisplayKit | ✅ Build complete | 新增 15/15 通过；全量 149/149（**排除 3 个预存坏文件后**） | 🟡 见下 |

> 命令：`swift build/test --disable-sandbox`（环境沙箱被禁用，必须带该 flag）。

**已知预存债务（非本次引入）**：FormulaDisplayKit 有 3 个测试文件在本次工作开始前即处于半迁移破损状态，编译失败：
1. `Tests/EMathicaFormulaDisplayCoreTests/FormulaLayoutPlanTests.swift:161`（引用 `FormulaLayoutElement`，类型推断失败）
2. `Tests/EMathicaFormulaDisplaySwiftUITests/FormulaInsertionHitResolverTests.swift`（`FormulaInsertionHitResolver`/`FormulaCanvasLayout` 类型不匹配）
3. `Tests/EMathicaFormulaDisplaySwiftUITests/FormulaLayoutPlanViewTests.swift`（`FormulaDisplayEngine`/`FormulaLayoutPlan` 相关）

工作区整体处于**半迁移状态**（git 仓库位于 `SharedLibraries/`，存在大量预存未提交改动，包括 RenderPlan 系列删除）。这 3 个文件属于既有迁移债，建议在下一阶段修复（不属于本轮范围）。

---

## 5. 下一阶段建议

### 立即（Phase 3b — BigInt 全量换底）
1. 以已验证的 `ArbitraryPrecisionInteger/Rational` 为地基，将 `ExactRational` 内部存储换为任意精度（保持 public API，重写 `expr`/`fromDecimal`），随后按依赖链收敛 Polynomial 系数与 AlgebraicNumber。
2. 全部现有 ExactRational 测试保留为回归 + 新增"大系数不溢出"测试；Shadow 对比 Int 结果 vs BigInt 结果。

### 高优先级（Phase 6 — Formula 渲染管线收敛）
3. 修复 3 个预存坏测试文件（FormulaLayoutPlan / FormulaInsertionHitResolver / FormulaLayoutPlanView 相关），恢复 FormulaDisplayKit 全量测试绿。
4. 将 `FormulaTypesettingMetricsProviding` 接真实字体度量（XITS Math），替换占位公式。
5. hitTest 下沉到复合盒子坐标（fraction/radical/script 内部偏移），接通"点击定位"。
6. 评估 cursor 锚宽策略（`cursorBox(anchorWidth:)`），接入 `FormulaDisplayBridge` 投影，替换旧 cursor overlay 路径（保留双路径对比期）。

### 中优先级（Phase 4/5 — CAS 能力扩展）
7. 按 `AnalysisAlgorithmBoundary` 契约实现教育级积分/极限/级数（参考 SymPy 算法 Swift 重写），经 `CASBackend` 注册为 `AnalysisCASBackend`。
8. 多元 GCD（PRS）/因式分解（Kronecker 基础版）以新 capability 位接入。

### 治理
9. 更新 `SharedLibraries/README.md`/`STATUS.md` 过期包清单（23 包事实）。
10. 待工作区收敛到稳定点后提交（当前大量预存未提交改动 + 半迁移测试，不建议现在提交）。

---

*本轮为 Multi-Agent 执行的第一轮，聚焦 3 项优先交付并全部合入；后续轮次按上述建议推进，保持"增量、可编译、可回滚"纪律。*
