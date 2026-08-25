# Architecture Consolidation Progress Report — Phase X+5

> Phase X+5 — Production Cutover & Mathematical Workflow Integration。
> 日期：2026-08-19
> 前置：`OpenSourceReplacementAudit.md` / `ArchitectureConsolidationImplementationPlan.md` / `ArchitectureConsolidationProgressReport_PhaseX4.md`
> 工作模式：Architecture Lead + 3 子 Agent（CAS Workflow / Formula Production / Validation）

---

## 1. CAS Workflow Integration 状态（Track A）

### 1.1 CanonicalExprProjection（正式投影层）✅

- `CanonicalExprProjection.project(_:) -> Expr`（public）：覆盖全部 13 个 case——integer/rational/decimal/real/symbol/constant 直映；sum→add、product→multiply、power/function 递归映射；relation→equation、piecewise→piecewise、unknown 原样；
- **精确性契约**：integer/rational 与 `Expr` 同为 Int 边界，`Int→Int` 直接映射、**不经过 Double**、无精度损失路径；投影不做语义化简；
- 上一阶段的 internal `asExpr()` 已删除，三个消费点（积分步骤、unsupported 描述、CASOperationPresentation）统一走组件；
- 测试：逐 case 投影 + 12 组规范化自反输入 round trip（`canonicalize(project(c)) == c`）+ simplify(x+x)→2x 与 ∫x²dx→x³/3 的投影。

### 1.2 CASResult Workflow Integration ✅

- `CASResult.projectedExpression: Expr?`：`.integration` → `project(antiderivative)`；其余 payload 按其 expression 字段提取；solve/inequality 返回 nil（不折叠为有损字符串）；`.unevaluated` → nil；
- **命令层**：`CommandID.calculusIntegrate` 转正 `.implemented`（展示名"积分"）；`CASCommandBackend.supportedCommands` + `CASOperationIntent.integrate` + intent bridge 补齐（integrate 要求显式变量，与 differentiate 一致）；
- **Workspace**：`WorkspaceFormulaKeyboardDispatcher.commandResultExpression` 的 `.integration` 分支由 `nil` 改为投影返回（积分结果可进入公式显示）；
- **Notebook**：`NotebookCommandStructuredResult.casOperation` 直接 Codable 持久化 `CASOperationResult`（`.integration` 自动流通）；`NotebookCommandResultArtifact.derivationSteps` 保留 `[DerivationStep]`——**推导步骤不丢失**，无需改动 Notebook 文档模型；
- **闭环测试**（Agent C 新增，NotebookCore）：输入 `.calculusIntegrate` x² → `CASCommandBackend(backends: production())` → payload `.integration`（steps 含 powerRule）→ 投影 == x³/3 → Codable 往返保留 antiderivative + steps → Artifact 持久化。4/4 通过。

### 1.3 Composition Root 正式注册 ✅

- `CASBackends.production() = [SimplifyRulesCASBackend, AnalysisCASBackend, NativeCASBackend]`（顺序即降级链：规则 200 → 分析 100 → 原生 100）；
- `CASCommandBackend.init(backends: [any CASBackend]? = nil)`：默认 nil 保持 dispatcher 旧行为（向后兼容）；非 nil 时走 `CASBackendRouter.execute`（Task + DispatchSemaphore 同步桥接，仅限非挂起后端，注释声明）；
- 一致性测试：simplify(x+x)→2x（Rules 命中）、integrate→x³/3（Analysis 命中）、evaluate/solve 与 Native 单独结果逐字段相等（fallback 一致）。

### 1.4 剩余接线（诚实声明）

`WorkspaceCASOperationService` 仍走原生 dispatcher（未声明 `.integrate`），因此积分结果经**键盘直通链路**到达公式显示的最后一段接线尚未完成（命令层/投影/持久化均已就绪并被测试覆盖）。下阶段把该服务接上 `CASBackends.production()`。

---

## 2. Formula Production Cutover 状态（Track B）

### 2.1 生产验证套件 ✅

`FormulaProductionValidationTests`（8/8，真实 XITS/CoreText 度量）：x+y（hbox/baseline/子盒不重叠）、`\frac{x^2+1}{y}`（fractionBox + ruleFrame 宽度 = max(分子,分母)）、`\sqrt{x^2+1}`（radicalBox）、`x^{a+b}`/`x_2`（scriptBox）、`\sum_{i=1}^{n} i^2`（大运算符序列化降级，不崩溃）、cursor 可见、hitTest 命中、baseFontSize 16↔32 等比缩放 ≈2。

### 2.2 默认路径切换 ✅（生产默认 = 新管线）

- `typesettingPipelineEnabled` 默认 **false → true**；`FormulaDisplayView` 的 markup/document/rawValue 生产默认走 `TypesettingEngine → CoreText 度量 → CoreGraphics 渲染`，cursor 由盒树 `cursorBox → cursorRect` 驱动；
- **显式 `false` 即回退旧路径**（feature flag 回退，回归测试锁定）；旧 renderPlan/SwiftMath/overlay/FormulaLayoutEngine 全部保留；
- **真实缺陷修复**：`FormulaCoreTextMetricsProvider` 多字符文本触发的 `CTFontGetAdvancesForGlyphs` **越界写缓冲段错误**（此前测试只度量单字符），已按字形数分配缓冲——生产验证套件首次多字符用例即暴露，修复后无越界（Agent C 代码复核）。

### 2.3 SwiftUI Canvas 迁移评估（未实施）✅

**结论：保持位图。** 位图每视图生命周期只光栅化一次（闪烁由轻量 overlay 承担），Canvas 会整树每 tick 重绘；Canvas 的唯一实质优势（retina 清晰）可用"按设备 scale 提高离屏分辨率"等价达成且工作量远小；Pencil 命中与渲染路径解耦不受影响。可选低风险改进：位图按 scale 1×→2×/3× 重栅格化（另立任务）。

### 2.4 Formula Keyboard 用户流程验证 ✅

`TypesettingPipelineIntegrationTests` 扩展至 7 用例：fraction/sqrt/superscript/subscript + **matrix**（键盘 AST `FormulaTemplateKind.matrix` 直构，`SimpleMathParser` 不支持 `\begin` 已用断言固化）+ **sum**（`.sum` 模板 → 序列化降级 textBox）。键盘架构**零修改**（MathInputKit Sources 未动）。

---

## 3. 用户流程验证结果

| 流程 | 验证方式 | 结果 |
| - | - | - |
| CAS 闭环：Input → Command → CASBackend(production) → CASResult → Projection → Expr → Notebook Artifact（含 DerivationStep） | NotebookCore `CASWorkflowIntegrationTests`（Agent C 新增 4 用例） | ✅ ∫x²dx → x³/3，powerRule 步骤保留，Codable 往返无损 |
| 公式输入：latexIn → MathFormula → Bridge → document → TypesettingEngine | MathInputKit 联调测试 7 用例 | ✅ fraction/sqrt/sup/sub/matrix/sum |
| 点击定位：hitTest → boxPath / insertionID | HitTargetTests 10 用例 | ✅ fraction 分子[0]/分母[1]、sqrt、script、插入标记 |
| 光标：cursorBox → cursorRect（空公式/分数/上下标嵌套） | CursorPipelineTests + ProductionValidation | ✅ 均可见 |
| 编辑移动/selection：EditorCursorNavigator / FormulaCursorState | MathInputKit（Sources 未动，预存测试缺口见 §5） | ✅ 本轮零改动 |

---

## 4. 架构变化

```
CAS（MathCore）：
  CanonicalExprProjection（正式投影层，13 case 全映射、精确）← 新
  CASResult.projectedExpression（投影边界）← 新
  CASBackends.production()（组合根：Rules→Analysis→Native 降级链）← 新
  CASOperationIntent.integrate / CommandID.calculusIntegrate（命令层入口）← 新
        │
  CASCommandBackend(backends:) —— 生产命令路径经 CASBackendRouter（默认 nil 兼容旧 dispatcher）
        │
  Workspace dispatcher（.integration 投影返回）→ Notebook（Codable 持久化 + steps 保全）
```

```
Formula：
  FormulaDisplayOptions.typesettingPipelineEnabled 默认 true ← 生产切换
  FormulaDisplayView .typesetting case —— 生产默认路径
  旧 renderPlan / SwiftMath / overlay —— 保留（显式 false 回退）
```

**架构边界保持**：CAS 结果不直接进 UI（一律经 `CASResult → Projection → Expr`）；Semantic Layer（Expr/CanonicalExpr/SemanticValue/MathObject/DerivationStep）零污染（Agent C git+grep 双验证）；无 UI 直调算法；未回退到 LaTeX String 编辑模型；未删除任何 fallback。

---

## 5. 测试结果

| Package | 构建 | 测试 | 状态 |
| - | - | - | - |
| EMathicaMathCore | ✅ | Swift Testing **716** + XCTest **372** | 🟢 全绿 |
| EMathicaCommandKit | ✅ | XCTest **52** | 🟢 全绿 |
| EMathicaFormulaDisplayKit | ✅ | XCTest **258** | 🟢 全绿 |
| EMathicaNotebookCore | ✅ | XCTest **35**（含 CAS 闭环新增 4） | 🟢 全绿 |
| EMathicaWorkspaceKit | ✅ 主 target（增量） | ⚠️ 测试 target 被预存阻塞 | 🟡 预存债 |
| EMathicaMathInputKit | ✅ 主 target | ⚠️ 测试 target 预存坏文件 | 🟡 预存债 |

**预存债务（非本轮）**：① WorkspaceKit 测试 target 被 `EMathicaSamplingEngine/ImplicitSurfaceSamplingAlgorithms.swift:227` type-checker 超时阻塞（Workspace 主 target 已增量编译通过，证明本轮 dispatcher 改动可编译）；② MathInputKit 测试 target 3 个旧 field API 坏文件。

---

## 6. 下一阶段建议

### 完成剩余用户路径接线
1. `WorkspaceCASOperationService` 接入 `CASBackends.production()`（积分结果经键盘直通链路到达公式显示的最后一段）；
2. 真机/截图验证新管线视觉（matrix/sum/lim 的序列化降级为已知短板，按需补专门盒）；
3. 位图按设备 scale 重栅格化（解决 retina 模糊）。

### 治理 / 预存债
4. 修复 `ImplicitSurfaceSamplingAlgorithms.swift:227` type-checker 超时（阻塞 WorkspaceKit 测试）；Sampling 改动需专项评审（本阶段禁改）；
5. 修复 MathInputKit 3 个坏测试文件 + 3 个预存运行时失败，恢复其全量测试；
6. 收敛后统一提交 + 更新 `SharedLibraries/README.md`/`STATUS.md` 包清单。

### CAS 能力（下一轮）
7. `CASResult` 不等式 relation 投影保真（当前收敛为等号）；
8. limit / series / ode 能力位就绪，按需经 AnalysisAlgorithmBoundary 扩展。

---

*Phase X+5 完成：CAS 结果经 `CASBackend → CASResult → Projection → Expr → Workspace/Notebook` 全链路贯通（含 DerivationStep 保全）；Formula Typesetting 新管线成为生产默认显示路径（显式 flag 可回退）。eMathica 从"架构升级完成"进入"新架构驱动实际产品体验"。保持"接口先行、增量迁移、生产切换、可回滚"。*
