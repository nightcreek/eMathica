# eMathica Architecture Consolidation Implementation Plan

> Phase X+1 — 基于《OpenSourceReplacementAudit.md》的架构收敛与渐进式迁移实施规划。
>
> 范围：只输出方案，不修改代码、不提交 PR、不创建新 Package。
> 日期：2026-08-19
> 前置文档：`Documentation/Archive/ArchitectureAudit/OpenSourceReplacementAudit.md`

---

## 1. Executive Summary

审计结论的落地原则是：**核心差异化继续自研，重复实现按"直接采用 / 参考重写 / Adapter 接入"三类策略收敛，且全部收敛动作都必须通过"接口层"完成，不允许算法实现直接泄漏进语义核心。**

本计划的核心决策：

1. **采用"语义核心 + 后端协议层 + 实现层"的三层结构，但只选择性落地**——只在 CAS、手写识别、导出、渲染四个有"后端可替换/可扩展"诉求的领域插入 Backend Protocol Layer；`MathInput AST → Semantic Layer → Math Object → Visualization/Notebook` 主链保持同步、纯值、无后端抽象。

2. **CAS 迁移不替换、不双轨**：以现有 `CASOperationDispatcher` 为种子，演进出 `CASBackend` 协议与能力矩阵；现有全部 CAS 代码包装为 `NativeCASBackend` 保留不动。新能力（任意精度、积分、极限、级数、更强 GCD/因式分解）以**增量后端或参考重写**方式加入，带 Shadow Test 双路径验证。

3. **BigInt 是第一个实质迁移**：`ExactRational` 从 `Int` 换到任意精度（vendored attaswift/BigInt，MIT，纯 Swift），消除精确 CAS 的静默降级。这是后续积分/级数/因式分解的数值地基，且影响面可控（集中于 CASCore 数域层）。

4. **Formula Display 是最高优先级的重构**：架构改为 `MathInput AST → Layout Engine → Box Model → Renderer`，cursor 以零宽盒进入布局系统（根治 cursor 不显示/点击定位不准确），fraction/superscript/subscript 用真实字体度量 + TeX 样式层级（根治 fraction bar 丢失），SwiftMath 从"深度 fork"退回"最小补丁"。

5. **Geometry/Sampling/Notebook 核心不动**；CSG 布尔与空间索引按"参考 libigl/CGAL 算法 + Swift 自研"推进；PDF 数学排版复用新渲染管线；DOCX 直接生成 OOXML；Jupyter/InkML 只做互操作 Translator，绝不进入内部存储。

6. **Phase 执行顺序以"低风险先行 + 高风险早做"为原则**：先立边界（Phase 1-2），再换地基（Phase 3 BigInt），随后立即做最高风险的 Formula 重构（Phase 6 提前），最后是算法扩展、导出、几何、互操作。

### 开源方案采用姿态总表

| 类别 | 方案 | 采用方式 |
| - | - | - |
| 直接采用 | attaswift/BigInt（MIT，纯 Swift） | vendored 进 MathCore |
| 直接采用 | Accelerate / vDSP / LAPACK（Apple 系统框架） | 数值求根、线性代数 fallback |
| 直接采用 | PDFKit / CoreGraphics / AVFoundation（Apple） | 导出宿主 |
| 参考重写 | SymPy 算法（积分启发式、PRS GCD、因式分解） | Swift 重写进 CAS 增量层 |
| 参考重写 | TeX box model / iosMath / SwiftMath 排版内核 | Swift 重写进 Layout Engine |
| 参考重写 | libigl / CGAL 算法（CSG 布尔、AABB） | Swift 重写（教育级） |
| Adapter | 手写识别（Mathpix/MyScript 风格服务 或 自部署模型） | RecognitionBackend 协议 |
| Adapter（远期可选） | 服务端 SymPy | ExternalCASBackend，功能开关门控 |
| 明确不采用 | Maxima/GiNaG/Pandoc（GPL）、FFmpeg（体积）、MathLive/MathQuill（JS）、CGAL/OCCT（直接依赖）、NC 数据集（MathWriting/CROHME 数据） | — |

---

## 2. Target Architecture

### 2.1 结论：是否采用三层结构

**是，但选择性落地。** eMathica 未来架构：

```
┌─────────────────────────────────────────────────────┐
│  Core Semantic Layer（不变，纯值，同步）              │
│                                                     │
│   MathInput AST ──▶ Semantic Layer ──▶ Math Object  │
│        (Expr / CanonicalExpr / MathObject /         │
│         SemanticValue / DerivationStep)             │
│                                                     │
│        ▼                                            │
│   Visualization / Notebook（消费语义，不写后端）       │
└─────────────────────────────────────────────────────┘
                        │  只在这四类领域插入
                        ▼
┌─────────────────────────────────────────────────────┐
│  Backend Protocol Layer（协议 + 能力矩阵 + 结果模型）  │
│                                                     │
│   CASBackend         RecognitionBackend             │
│   ExportBackend(已有)  RenderBackend(已有)           │
└─────────────────────────────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────┐
│  Implementation Layer                                │
│                                                     │
│   NativeCASBackend（现有全部 CAS）                    │
│   AnalysisBackend（积分/极限/级数，参考重写）           │
│   ArbitraryPrecisionBackend（BigInt 数域）            │
│   RemoteRecognitionBackend / OnDeviceRecognition     │
│   PNGBackend / SVGBackend / MOVBackend / PDFBackend  │
└─────────────────────────────────────────────────────┘
```

### 2.2 三层边界设计

| 层 | 允许 | 禁止 |
| - | - | - |
| **Core Semantic Layer** | 纯 Swift 值类型、`Sendable`、`Codable`；Expr/CanonicalExpr/集合/语义/推演步骤；教育级规则 | 依赖任何 backend；引入数值库/网络；持有 UI 状态 |
| **Backend Protocol Layer** | 协议、能力声明（Capability Matrix）、请求/结果/错误模型、调度与降级策略 | 算法实现；领域规则；步骤生成（步骤属语义层） |
| **Implementation Layer** | 具体算法（原生/参考重写/系统框架）；缓存与性能；服务端通信 | 修改语义层 AST；绕过协议直接对外 |

### 2.3 模块处置清单

**新增接口层（Backend Protocol Layer 落地点）：**
- `CASBackend`（Phase 2）——由 `CASOperationDispatcher` 演进
- `RecognitionBackend`（Phase 9）——新协议，放 `OpenMathInkDatasetCore` 或新增 target（不新建 Package）
- `ExportBackend` / `RenderBackend` —— **保持现状**，审计已确认 ExportKit 注入式架构正确，仅补 PDF backend
- `CASNumericBackend`（内部协议，可选）——数值求根/线性代数通往 Accelerate

**保持现状（不引入后端抽象）：**
- `Expr` / `CanonicalExpr` / Semantic Layer / `DerivationStep`
- MathInput AST / FormulaKeyboard / cursor / selection / undo
- GeometryCore / GeometrySolver（符号层）
- SamplingEngine / RenderingCore / PlaneRenderCore / SurfaceRenderingBridge
- NotebookCore（文档模型 / cell / Render Plan / Object Reference）
- CommandKit / DocumentKit / WorkspaceKit / ThemeKit / HomeFeature / DependencyGraphKit

**需要拆分：**
- `EMathicaMathCore`：拆出"数域/算法后端"内部子模块边界（`ArbitraryPrecision`、`AnalysisAlgorithms`、`PolynomialAdvanced`），**物理上仍在一个 Package 内**（限制：不创建新 Package），用目录与 target 内部命名空间隔离；`AlgebraCore` legacy 体系并入收敛
- `EMathicaFormulaDisplayKit`：按"Layout Engine（新）/ Box Model（新）/ Renderer（新）/ 既有 AST 与解析（保留）"重组内部结构
- `OpenMathInkDatasetCore`：样本格式统一 + `RecognitionBackend` 协议入包

---

## 3. CAS Migration Plan

### 3.1 CASBackend Interface

**协议（在 `EMathicaMathCore` 内新增，不新建 Package）：**

```swift
/// 能力声明：决定调度器能否路由、UI 能否展示入口
public struct CASCapability: OptionSet, Sendable, Hashable, Codable {
    public let rawValue: Int
    public static let simplify      = CASCapability(rawValue: 1 << 0)
    public static let expand        = CASCapability(rawValue: 1 << 1)
    public static let factor        = CASCapability(rawValue: 1 << 2)   // 基础因式分解
    public static let polynomialFactor = CASCapability(rawValue: 1 << 3) // 多元/更强因式分解
    public static let gcd           = CASCapability(rawValue: 1 << 4)
    public static let polynomialGCD = CASCapability(rawValue: 1 << 5)   // PRS 多元 GCD
    public static let solve         = CASCapability(rawValue: 1 << 6)
    public static let solveInequality = CASCapability(rawValue: 1 << 7)
    public static let differentiate = CASCapability(rawValue: 1 << 8)
    public static let integrate     = CASCapability(rawValue: 1 << 9)
    public static let limit         = CASCapability(rawValue: 1 << 10)
    public static let series        = CASCapability(rawValue: 1 << 11)
    public static let substitute    = CASCapability(rawValue: 1 << 12)
    public static let evaluate      = CASCapability(rawValue: 1 << 13)
    public static let reduceFraction = CASCapability(rawValue: 1 << 14)
}

public protocol CASBackend: Sendable {
    var identifier: String { get }
    var capabilities: CASCapability { get }
    var priority: Int { get }                       // 同能力多后端时的路由优先级
    var quality: CASBackendQuality { get }          // .native / .reference / .remote
    func canHandle(_ request: CASRequest) -> Bool
    func execute(_ request: CASRequest) async throws -> CASResult
}
```

**输入输出模型（复用并扩展现有 `CASOperationRequest` / `CASOperationResult`）：**

```swift
public struct CASRequest: Sendable, Equatable {
    public var operation: CASOperationKind      // 现有 9 种 + integrate/limit/series 扩展
    public var expression: CanonicalExpr        // 统一规范输入（不是 Expr）
    public var variable: Symbol?
    public var substitutions: [Symbol: CanonicalExpr]
    public var assumptions: AssumptionSet?
    public var budget: CASBudget                // 复用现有预算体系
    public var precisionRequirement: CASResultPrecision  // .exactPreferred/.approximateAllowed/.stepRequired
    public var requireSteps: Bool               // 教育推演开关
}

public enum CASResult: Sendable {
    case exact(CanonicalExpr, steps: [DerivationStep], conditions: DomainConditionSet)
    case approximate(Double, steps: [DerivationStep], conditions: DomainConditionSet)
    case unevaluated(diagnostic: CASDiagnostic) // 结构化、可展示
}

public enum CASError: Error, Sendable, Equatable {
    case unsupportedOperation(CASOperationKind)
    case budgetExceeded(CASBudget)
    case domainUndefined(DomainConditionFormula)
    case invalidInput(String)
}
```

**错误处理与降级：** 调度器（沿用 `CASOperationDispatcher` 语义，改为多后端路由）按 能力矩阵 → `canHandle` → priority 选后端；主后端失败时依次降级（native → reference → remote）；`unevaluated` 不是错误，是可展示的"未支持"状态（教育产品需要诚实反馈）。

**Capability 声明示例（即用户所问的形态）：**

```swift
NativeCASBackend.capabilities =
    [.simplify, .expand, .factor, .gcd, .solve, .solveInequality,
     .differentiate, .substitute, .evaluate, .reduceFraction]
AnalysisCASBackend.capabilities = [.integrate, .limit, .series, .polynomialGCD, .polynomialFactor]
ExternalCASBackend.capabilities  = [.integrate, .limit, .series, .solveSystem, .polynomialFactor]
```

### 3.2 Native CAS 保留方案

**全部保留，零删除。** `Expr`、`CanonicalExpr`、Rewrite/Simplify、一元/多元多项式、Gröbner（Buchberger + interreduction + 消去）、代数数、有理函数、集合语义、符号微分、方程/不等式求解，以及"Phase 1 边界声明"的现有代码，原样包装为 `NativeCASBackend`（默认实现）。**任何新算法都不得改写这些既有文件的行为**——只通过新增 capability 或新模块扩展。双路径（新 vs 旧）以现有 Shadow Comparison 测试模式（如 `AlgebraEvaluationShadowComparisonTests`）保证一致。

### 3.3 开源算法接入方案

#### 3.3.1 BigInt（第一个执行）

**迁移路径：`Int → ArbitraryPrecisionInteger`**

- 采用方式：vendored `attaswift/BigInt`（MIT，纯 Swift，SPM 可打包），包内命名空间隔离为 `ArbitraryPrecision`，不暴露第三方类型名到 public API（与现有 SwiftMath vendoring 治理规则一致）。
- **影响文件（均在 `CASCore/` 数域层，不触碰 `Expr`）：**
  - `ExactRational.swift`——分子/分母 `Int` → BigInt（**唯一核心改动**，其余文件经由它收敛）
  - `ExactFractionReducer.swift`——约分逻辑适配大整数
  - `AlgebraicNumber.swift` / `MinimalPolynomial.swift` / `AlgebraicNumberArithmetic.swift` / `AlgebraicNumberNormalization.swift`——系数与幂基坐标
  - `ExactPolynomial.swift` / `ExactMonomial.swift` / `ExactPolynomialExpander.swift`——系数类型
  - `PolynomialContentExtractor.swift` / `MultivariatePolynomialContentExtractor.swift`——内容提取
  - `MonomialLCM.swift` / `LeadingTerm.swift`——系数运算
  - `RationalOperationEngine.swift` / `RationalExpression.swift`——有理函数域
  - `ExactQuadraticModel.swift` / `ExactRadicalNormalizer.swift`——判别式与根式系数
- **边界纪律**：`Expr` 的 public case（`integer/rational/...`）**保持 `Int`/`Decimal` 表示不变**；BigInt 只存在于 `CanonicalExpr` 与内部数域。public API 以 `ExactRational` 形式呈现，调用方无感知。
- **预算策略**：保留 `CASBudget`（`maxDegree`/`maxTermCount`）约束，新增位数预算（如 4096 位上限）防止恶意表达式打爆内存。
- **测试**：既有 `ExactRational` 相关测试全部保留（验证行为不变）；新增"大系数不溢出、不再静默返回 nil"的回归测试；`CASMathematicalGeneralityAuditTests` 中"Int 溢出降级"相关的旧断言按新语义修订。

#### 3.3.2 Integral（如何设计 Algorithm Layer、避免污染 Expr）

- **新模块**：`CASCore/Analysis/`（`IntegrationAlgorithm`、`LimitAlgorithm`、`SeriesAlgorithm`、`AnalysisResult`、`AnalysisBudget`）。
- **纯函数、单向**：输入 `CanonicalExpr`，输出 `AntiderivativeResult { result, steps, conditions }`。**算法层只消费 `CanonicalExpr`，永不修改/扩展 `Expr`**——保持 `Expr` 作为用户/UI 语义 AST 纯净。
- **教育级算法集（参考 SymPy 启发式，Swift 重写）：**
  1. 多项式积分（含任意精度系数）；
  2. 有理函数积分（部分分式分解 + 分母因式分解，可复用 Phase 5 的 GCD/Factor）；
  3. 基本代换（线性代换、幂代换）；
  4. 分部积分（教育级：只走一阶启发）；
  5. 标准表（sin/cos/tan/exp/ln/sqrt 基础原函数）。
  - 明确**不做** Risch 完整实现——预算受限即返回 `unevaluated` + 诊断。
- **推演集成**：结果以 `DerivationStep` 链返回（与现有 `SymbolicDifferentiatorSteps` 同构），使 Notebook 的 DerivationCell 可直接消费。

#### 3.3.3 Polynomial 扩展（Factor/GCD）

- **GCD**：新增 `SubresultantPRS`（子结式多项式余项序列）多元 GCD（参考 FLINT/SymPy 算法），支持 grevlex 序；与现有"Phase 1 仅一元欧几里得"并行，通过 capability `.polynomialGCD` 暴露，**不替换** `PolynomialGCD`（一元）与 `MultivariatePolynomialGCD`（Phase 1）。
- **Factor**：新增 `KroneckerFactorization`（Kronecker 方法，多项式有限点插值）+ 平方自由（Yun 算法补全）+ 有理根定理扩展 + 系数域上 Zassenhaus（Berlekamp-Zassenhaus 简化版，教育级预算）。参考 FLINT `factor` 的实现思路。
- **验收**：`x⁴-1`、`x⁶-y⁶` 等审计中明确"返回 no-op"的用例转为通过；全部新增算法自带预算与 Phase 边界声明，延续现有工程纪律。

### 3.4 是否需要 External CAS Adapter

**结论：现阶段不做，为远期保留接口。** 判断：

| 维度 | 评估 |
| - | - |
| 是否值得 | 仅在需要"教育级难度的积分/ODE 全覆盖且自研重写成本超预算"时才值得 |
| 转换成本 | 高——`Expr` 的 piecewise/relation/set/assumptions 语义与 SymPy `Basic` 树不同构 |
| 性能 | 进程内 Python 不可行；服务端引入网络延迟、隐私与离线问题 |
| 长期维护 | Translator 双 AST 同步 + 服务运维，成本显著 |

**如果未来启动（Phase 10，功能开关门控）：**

```
CanonicalExpr
    ↓  eMathicaMathMLTranslator（结构性保真，非 LaTeX——LaTeX 字符串有歧义）
eMathica MathML 子集
    ↓  SymPy parse
SymPy AST
    ↓  CAS Backend（HTTP/gRPC，超时 + 能力矩阵 + 缓存 + 降级）
SymPy Result
    ↓  ResultTranslator（结果 → CanonicalExpr；步骤保持本地生成，不依赖 SymPy 步骤）
CanonicalExpr + DerivationStep
```

教育推演步骤**永远由本地语义层生成**，外部 backend 只贡献最终结果（其步骤输出不可控、不适合教学）。

---

## 4. Formula System Migration Plan

### 4.1 目标架构

```
MathInput AST（保留，不动）
    ↓  单向投影 FormulaDisplayBridge（保留，修复 cursor 匹配段）
FormulaDisplayNode（显示 AST，保留；cursor/placeholder token 保留）
    ↓
Layout Engine（新：TeX 风格，单一确定管线）
    ↓
Box Model（新：hbox/vbox/fraction/radical/script/fenced/largeop/cursor/placeholder）
    ↓
Renderer（新：矢量绘制；CoreText 度量 + SwiftUI/CA 绘制；可选 Metal）
```

### 4.2 代码处置明细

| 代码 | 处置 | 理由 |
| - | - | - |
| `MathInputKit`（AST/cursor/selection/undo/template） | **保留** | 审计结论：编辑模型正确 |
| `FormulaKeyboardKit` | **保留** | 成熟 |
| `FormulaDisplayParser` / `FormulaDisplayNode` / `FormulaDisplayMarkup` | **保留** | 显示 AST 是唯一语义载体，需继续演进 |
| `FormulaDisplayBridge` / `FormulaDisplayProjectionSnapshot`（cursor 匹配、token 插入） | **保留 + 修复** | 修复"空公式短路丢 cursor"与"投影精确匹配失败"两段 |
| `FormulaCursorState` / `FormulaSelectionState` / `FormulaCursorAnchor` | **保留** | 状态模型正确 |
| `FormulaLayoutEngine`（估算宽度 `estimatedCharacterFactor` 路径） | **废弃** | 非真实字体度量，fraction bar 丢失根因之一 |
| `renderPlan` 备选后端 | **废弃**（合并进新管线） | 双后端不一致 |
| SwiftMath fork 的 tokenization 三阶段管线（`MTAtomTokenizer`/`MTLineFitter`/`MTDisplayGenerator`） | **废弃** | 全仓最危险修改点，fraction 规则丢失嫌疑区 |
| SwiftMath 本体 | **保留，退回最小补丁** | 见 4.3 |
| `FormulaRenderingBaselineFixture` 体系 | **保留 + 扩展** | 作为新管线像素级验收基准 |

### 4.3 是否继续使用 SwiftMath

**继续使用，但改变使用方式：**

- SwiftMath 是唯一 vendored 的数学排版实现（MIT），其"原子（atom）→ 行（line）→ display 树"模型源自 TeX 排版算法，作为**排版内核参考与字体度量来源**仍有价值。
- **退回策略**：重新基于上游 commit 打补丁，只保留**纯增量**修改——`MTCursorAtom`/`MTPlaceholderDisplay`/`anchor 导出`（这些已是独立原子，不改变上游核心路径）；删除对 `createLineForMathList` 的整体替换。目标是**未来 `git diff` 只含新增文件与最小改动**，可随上游同步。
- **更长期的选项**（Phase 6 后期评估）：当 eMathica Layout Engine 完全接管布局后，SwiftMath 收缩为"字体度量与 TeX 语义库"（或由 CoreText MATH table 直接替代），直至移除。

### 4.4 cursor 如何进入 layout 系统

**核心：cursor 从"事后 overlay"改为"布局内零宽盒"。**

1. 投影阶段（`FormulaDisplayBridge`）在序列对应位置插入 `cursor` 原子（保留现有 path/offset 匹配逻辑，修复匹配失败分支）；
2. Layout Engine 将 cursor 排版为**零宽盒**（width = 0，但按当前样式层级给 anchorWidth 与基线），与相邻内容共享同一布局树——cursor 位置**由布局结果决定**，而非事后从位图反查；
3. 点击定位：由布局树构建**反向命中表**（point → box → `FormulaDisplayNode` 节点 → `FormulaInsertionID` → `EditorCursor`，复用现有 `FormulaInsertionHitResolver` 与 `FormulaInsertionID → EditorCursor` 反查表）；
4. 空公式：空序列天然产生一个 placeholder/cursor 盒，**不再经过 `isEffectivelyEmpty` 短路丢 cursor**。

这一设计同时根治"cursor 不显示（空态/匹配失败/锚点归一化越界）"与"点击定位不准确（盒模型命中代替位图坐标猜测）"。

### 4.5 fraction / superscript / subscript 如何保证稳定

1. **真实字体度量**：XITS Math（standard）/Euler/Asana 的 otf + plist 已随包分发。布局宽度/高度/规则线位置全部来自字体度量（`CTFont` 或 SwiftMath 的 `MathFont` 数据），**废弃 `estimatedCharacterFactor` 估算表**；
2. **TeX 样式层级**：fraction 分子/分母分别以 `script`/`scriptscript` 样式递归布局；superscript/subscript 按 TeX 规则缩放（script factor）并定位（`<subShift>`/`<supShift>` 类规则）；**样式转换是布局树的固有属性**，不存在"字符串再解析"导致的丢结构；
3. **fraction rule**：`fractionBox` 在盒模型内显式持有分子盒、分母盒与规则线几何（宽度 = max(分子宽, 分母宽) + 规则 padding），由布局器保证非零高度；空分子/分母渲染为占位符盒（placeholder token），**不再退化到不可见短线**；
4. **确定性验收**：扩展 `FormulaRenderingBaselineFixture`，对 fraction/superscript/subscript/cursor/placeholder 建立像素级黄金基准 + 布局几何断言（宽度/基线/规则线位置），杜绝回归。

### 4.6 参考架构映射

| 参考 | 借鉴点 |
| - | - |
| TeX box model（Knuth） | hbox/vbox 递归、样式层级、glue/kern、原子-盒模型 |
| iosMath（MIT） | 原子→行→display 树、字体度量表 |
| SwiftMath（MIT） | 已 vendored 的排版内核与 mathFonts 数据 |
| MathLive（MIT，架构思想） | "编辑树与渲染树分离、键盘只发语义动作"——eMathica 已具备，继续强化 |

---

## 5. Geometry/Sampling Plan

### 5.1 保持不动（核心）

- `EMathicaGeometryCore`（符号语义模型、对象依赖、域成员判定）——KEEP
- `EMathicaSamplingEngine`（V2/V3、自适应细化、网格装配、缓存）——KEEP，当前不改变
- `EMathicaRenderingCore` / `PlaneRenderCore` / `SurfaceRenderingBridge`——KEEP
- `EMathicaGeometrySolver`（符号解析解）——KEEP；可选在数值路径增加 Accelerate fallback（`CASNumericBackend`），不改变符号主路径

### 5.2 未来扩展（按 A/B/C 分类）

| 扩展 | 分类 | 说明与原因 |
| - | - | - |
| CSG Boolean 求值 | **A. Swift 自研**（参考 B） | 需求是"教育级网格布尔 + 可解释语义"，libigl 的求交/内外判定算法可作为参考；但 eMathica 需要与符号 CSG 记录（`ConstructiveRepresentation`）对齐、需要步骤可审计，C++ 桥接（libigl 本体）成本与维护风险高。**不直接引入库** |
| Spatial Index / 射线查询 | **A. Swift 自研** | 已有 V3 分块 dyadic 结构，扩展为哈希网格 + 包围盒查询即可；参考 CGAL AABB 设计。引入 CGAL 的 LGPL 静态链接复杂度不划算 |
| Mesh Processing（简化/重新网格化） | **B. 参考 libigl 算法** | 当前 canonical 装配（冲突拒绝而非焊接）够用；若未来需要 LOD 简化，参考 libigl 的 quadric 简化算法 Swift 重写 |
| 数值线性代数 / 求根 | **C. 直接引入** | 用 Apple 系统框架 Accelerate/vDSP/LAPACK，零第三方依赖、无需 vendoring |
| Delaunay / 凸包 / 曲线拟合 | **B. 参考** | 当前无需求；有需求时按参考重写处理（delaunator 类 ISC/MIT 算法亦可参考） |

**原则**：GeometryCore 永远保持"符号、无 GPU、无 mesh 库"；所有数值/网格类能力放入下游（SamplingEngine 或新建内部模块），确保核心语义不被污染。

---

## 6. Notebook/Export Plan

### 6.1 Notebook 保持

`Cell 系统 / Render Plan / Object Reference（引用而非拷贝）/ 多侧车持久化（schema v4 + 版本化迁移）` 全部保持。**以下新增均不改动这些内部机制。**

### 6.2 PDF 数学排版方案

- **现状问题**：`NotebookPDFRenderer` 用 CoreText 把 LaTeX 当纯文本绘制，公式无排版。
- **方案**：PDF 导出复用 Phase 6 的 Layout Engine / Renderer——把 formula cell 的 `FormulaDisplayNode` 排版为盒模型，再以 `CGContext` 直接绘制进 PDF 上下文（矢量，可选中）。PDFKit 仅作为页面装配宿主。**这是内部格式到 PDF 的投影，不引入任何新依赖。**
- **验收**：同一公式在屏幕渲染与 PDF 导出逐像素/逐几何一致（复用 baseline fixture）。

### 6.3 DOCX 导出方案

- **方案**：直接生成 OOXML（`document.xml` + 段落 + OMML 数学元素；公式也可降级为"排版后位图/矢量图嵌入"）。参考 Pandoc docx writer 的逻辑**概念**（如何映射结构），不引用其代码（GPL）。
- **内部 vs 互操作**：OOXML 是**互操作目标格式**（用户要 .docx 文件），不是 eMathica 内部存储。内部存储永远是 eMathica notebook JSON。
- **工作量评估**：OOXML 规范公开、结构直接；基础段落+标题+图片版约可先落地，数学 OMML 版按需分级。

### 6.4 Jupyter Translator

- **内部格式**（不暴露）：eMathica notebook JSON（v4）、canvas 侧车、layout 侧车。
- **互操作格式**（仅转换层）：Jupyter `nbformat`（v4）、Markdown、LaTeX。
- **设计**：`NotebookJupyterTranslator` 放在 NotebookCore 之外（或内部独立目录）——导出：cell 映射（formula→latex markdown、derivation→markdown 代码块、object→嵌入描述）；导入：best-effort 映射回 eMathica cell 类型。**转换层绝不写回内部存储**，始终生成新文档。
- **优先级**：低（P3）。Jupyter 互通是生态价值，不是产品主线。

---

## 7. OpenMathInk Plan

### 7.1 数据格式

- **内部格式（唯一真源）**：统一后的 eMathica 原生 ink JSON——合并 `OpenMathInkCollector` 的 `MathInkSample` 与 `OpenMathInkDatasetCore` 的 `InkSample`（当前两套模型平行），字段对齐：stroke 序列（压力/高度角/方位角，对齐 `NotebookInkStroke`）、LaTeX 标注、normalizedLabel、来源元数据、同意书引用。
- **互操作格式**：InkML（W3C 标准）——`InkMLTranslator`：内部 JSON ↔ InkML 双向。理由：生态互通（CROHME/MathWriting 均用 InkML）、工具链支持；不做为存储格式。

### 7.2 RecognitionBackend 模型接口

```swift
public protocol RecognitionBackend: Sendable {
    var identifier: String { get }
    var mode: RecognitionMode { get }          // .onDevice / .remote
    var supportedSymbols: RecognitionSymbolSet { get }
    var latencyClass: RecognitionLatencyClass { get }  // .interactive / .batch
    func recognize(_ request: RecognitionRequest) async throws -> RecognitionResult
}

public struct RecognitionRequest: Sendable {
    public var strokes: [InkStroke]            // 归一化在线墨迹（原生格式）
    public var context: RecognitionContext?    // 可选：cell 内已有公式、符号集约束
    public var maxCandidates: Int
}

public struct RecognitionResult: Sendable {
    public var candidates: [RecognitionCandidate]  // latex + confidence + 结构化建议
    public var coverage: RecognitionCoverage       // 未识别笔画报告（教育降级）
}
```

- **实现形态**：`RemoteRecognitionBackend`（商用 API 或自部署模型，Adapter）与远期 `OnDeviceRecognitionBackend`（CoreML 模型）。**数据来源只用自有数据集**（公共数据集 NC 不可商用）。
- **降级策略**：识别不可用时，Collector 保持现有"人工 LaTeX 标注"主路径，识别仅是加速标注的辅助通道。

### 7.3 与 eMathica 主链关系

- 识别结果（LaTeX）经 `latexin` 进入 MathInput AST → 语义层 → MathObject，**与现有公式链无缝衔接**。
- Collector 与主 App 共享 `OpenMathInkDatasetCore` 的统一格式（跨 Package 引用），消除双模型。

---

## 8. Phase Roadmap

> 全部阶段：不新建 Package；新代码落在既有 Package 内（允许新增 target/目录/文件）；每个阶段独立可验收、可回滚。

### Phase 1 — Architecture Boundary

| 项 | 内容 |
| - | - |
| 目标 | 确立三层边界与 Backend Protocol Layer 目录结构；修正 `SharedLibraries/README.md`/`STATUS.md` 过期清单；输出 ADR |
| 修改 Package | 无代码改动（文档 + 目录规约）；MathCore 内建立 `CASCore/Backends/` 占位规约 |
| 新增接口 | （本阶段无运行时接口） |
| 风险 | 极低 |
| 是否影响用户功能 | 否 |
| 是否需要迁移旧代码 | 否 |

### Phase 2 — CASBackend

| 项 | 内容 |
| - | - |
| 目标 | `CASBackend` 协议 + 能力矩阵 + `CASRequest/Result/Error`；`CASOperationDispatcher` 演进为多后端路由；现有 CAS 包装为 `NativeCASBackend` |
| 修改 Package | EMathicaMathCore |
| 新增接口 | `CASBackend`、`CASCapability`、`CASRequest`、`CASResult`、`CASError` |
| 风险 | 低（纯增量，dispatcher 兼容旧调用路径） |
| 是否影响用户功能 | 否（行为不变，Shadow 测试保证） |
| 是否需要迁移旧代码 | 否（包装，不迁移） |

### Phase 3 — BigInt / Arbitrary Precision

| 项 | 内容 |
| - | - |
| 目标 | vendored BigInt；`ExactRational` 内部存储换任意精度；数域层（3.3.1 清单）收敛；位数预算 |
| 修改 Package | EMathicaMathCore（CASCore 数域层） |
| 新增接口 | `ArbitraryPrecisionInteger`（内部）、`ExactRational` 行为不变 |
| 风险 | 中——数值行为变化需全量回归（现有 ExactRational 相关测试全部保留 + 新增溢出回归测试） |
| 是否影响用户功能 | 隐性改善（不再静默降级）；无 UI 变化 |
| 是否需要迁移旧代码 | 否（内部替换，public API 不变） |

### Phase 4 — CAS Analysis Algorithms（Integral / Limit / Series）

| 项 | 内容 |
| - | - |
| 目标 | `CASCore/Analysis/`：教育级积分（多项式/有理函数/代换/分部/表）、极限、级数；`CASOperationKind` 扩展 integrate/limit/series；步骤链集成 |
| 修改 Package | EMathicaMathCore |
| 新增接口 | `IntegrationAlgorithm` 等算法类型、`AnalysisResult`、capability `.integrate/.limit/.series` |
| 风险 | 中（算法正确性）；预算兜底 + Phase 1-2 边界保证不污染 Expr |
| 是否影响用户功能 | 新增能力（Notebook/Plane 可获得积分结果）；既有功能不变 |
| 是否需要迁移旧代码 | 否 |

### Phase 5 — Polynomial Expansion（GCD / Factor）

| 项 | 内容 |
| - | - |
| 目标 | `SubresultantPRS` 多元 GCD；`Kronecker + Zassenhaus 简化` 因式分解；`x⁴-1`/`x⁶-y⁶` 用例转通过 |
| 修改 Package | EMathicaMathCore（CASCore 多项式层，新增模块） |
| 新增接口 | capability `.polynomialGCD/.polynomialFactor`、新算法类型 |
| 风险 | 中高（算法正确性/性能预算）；与既有 Phase 1 并行，Shadow 测试对照 |
| 是否影响用户功能 | 是（factor/solve 结果覆盖面扩大）；既有结果路径不变 |
| 是否需要迁移旧代码 | 否（并行新增） |

### Phase 6 — Formula Display Rewrite（最高优先级技术债）

| 项 | 内容 |
| - | - |
| 目标 | 单一确定性布局管线：`Layout Engine → Box Model → Renderer`；cursor 零宽盒入布局；fraction/superscript/subscript 真实度量 + 样式层级；SwiftMath 退最小补丁 |
| 修改 Package | EMathicaFormulaDisplayKit（重组）；EMathicaMathInputKit（`FormulaDisplayBridge` cursor 修复；投影接口微调） |
| 新增接口 | `FormulaLayoutEngine`（新）、`FormulaBoxModel`、`FormulaRenderer`、`FormulaLayoutHitResolver` |
| 风险 | **高**（编辑体验可见、双后端迁移、基线需重生成） |
| 是否影响用户功能 | 是（编辑/显示体验修复：cursor、fraction bar、点击定位） |
| 是否需要迁移旧代码 | 是（renderPlan 路径废弃；`FormulaRenderingBaselineFixture` 重新生成并锁定） |

### Phase 7 — Export Quality（PDF 数学排版 + DOCX）

| 项 | 内容 |
| - | - |
| 目标 | PDF 导出复用 Phase 6 渲染管线（矢量数学排版）；DOCX 直接生成 OOXML（基础版 + 数学 OMML 分级） |
| 修改 Package | EMathicaNotebookCore（PDF/DOCX exporter）；EMathicaExportKit（若 DOCX 入口放统一导出） |
| 新增接口 | `NotebookOOXMLWriter`、`NotebookPDFMathRenderer`（复用管线） |
| 风险 | 低-中 |
| 是否影响用户功能 | 是（新增/改进导出能力）；既有导出不变 |
| 是否需要迁移旧代码 | 是（PDF 渲染路径替换，Markdown 不变） |

### Phase 8 — Geometry Extension（CSG Boolean + Spatial Index）

| 项 | 内容 |
| - | - |
| 目标 | 参考 libigl/CGAL 算法 Swift 自研：教育级网格布尔求值（接入 `ConstructiveGeometry` 符号记录）；空间索引（hash-grid + 射线查询，接入 V3 分块） |
| 修改 Package | EMathicaModelingCore（CSG 求值）；EMathicaSamplingEngine（空间查询，可选） |
| 新增接口 | `CSGBooleanEvaluator`、`SpatialIndex`、`RayQuery` |
| 风险 | 中高（网格拓扑正确性） |
| 是否影响用户功能 | 是（Modeling 从骨架变可用）；既有功能不变 |
| 是否需要迁移旧代码 | 否（补齐空白） |

### Phase 9 — Interop（Jupyter Translator + InkML + RecognitionBackend）

| 项 | 内容 |
| - | - |
| 目标 | NotebookCore 增加 Jupyter nbformat Translator（导出/导入）；OpenMathInk 统一样本格式 + `InkMLTranslator` + `RecognitionBackend` 协议 + `RemoteRecognitionBackend` Adapter |
| 修改 Package | EMathicaNotebookCore；OpenMathInkDatasetCore（格式统一、协议入包）；OpenMathInkCollector（消费统一格式） |
| 新增接口 | `NotebookJupyterTranslator`、`InkMLTranslator`、`RecognitionBackend/Request/Result` |
| 风险 | 中（格式兼容、远程服务依赖） |
| 是否影响用户功能 | 是（新互操作入口、识别辅助标注）；核心流程不变 |
| 是否需要迁移旧代码 | 是（Collector 样本模型统一为 DatasetCore 格式） |

### Phase 10 — External CAS Adapter（可选、门控）

| 项 | 内容 |
| - | - |
| 目标 | 服务端 SymPy 形态的 `ExternalCASBackend` + MathML Translator（仅在 Phase 2 接口就绪且教育覆盖确需时启动） |
| 修改 Package | EMathicaMathCore |
| 新增接口 | `ExternalCASBackend`、`eMathicaMathMLTranslator`、网络层（Feature Flag） |
| 风险 | 中（网络/隐私/服务运维） |
| 是否影响用户功能 | 可选增强；默认关闭 |
| 是否需要迁移旧代码 | 否 |

---

## 9. Risk Analysis

| # | 风险 | 等级 | 阶段 | 缓解 |
| - | - | - | - | - |
| R1 | Formula 重构破坏现有编辑体验（cursor/fraction 回归） | **高** | Phase 6 | 像素级黄金基线先行（`FormulaRenderingBaselineFixture` 扩展）、A/B 开关（新旧管线并存期）、只读渲染双后端比对 |
| R2 | BigInt 迁移引入数值行为变化 | 中 | Phase 3 | 全部现有测试保留为回归；Shadow 对比（Int 结果 vs BigInt 结果）；位数预算防爆炸 |
| R3 | 积分/级数算法正确性与性能 | 中 | Phase 4 | 教育级预算兜底、unevaluated 诚实反馈、与已知积分表 golden 用例 |
| R4 | 多元 GCD/因式分解复杂度失控 | 中高 | Phase 5 | 预算（degree/term/bits）三重约束；先 KRONECKER 教育级、Zassenhaus 简化版 |
| R5 | 多后端路由引入的语义分歧（同一表达式不同后端结果不同） | 中 | Phase 2+ | capability 矩阵显式声明；`CASOperationDispatcher` 保持"单主后端优先"；分歧统一走 unevaluated |
| R6 | SwiftMath 补丁回退引入回归 | 中 | Phase 6 | 补丁清单化（THIRD_PARTY_NOTICES + MODIFICATIONS 记录）；升级即回归测试 |
| R7 | Jupyter/InkML Translator 数据丢失 | 中 | Phase 9 | 只读导入导出（绝不回写内部存储）；导入为 best-effort 新文档 |
| R8 | 远程识别/远程 CAS 的网络与隐私 | 中 | Phase 9/10 | Adapter 抽象 + 功能开关 + 本地降级路径保留 |
| R9 | 并行阶段耦合（Phase 4/5 依赖 Phase 3 数域） | 低 | — | 严格顺序执行 3→4→5；Phase 6 与 CAS 链并行互不依赖 |
| R10 | 长期维护漂移（legacy 双体系再积累） | 中 | 全程 | 每个 Phase 附带清理任务（AlgebraCore 收敛、六缓存归一、双键盘收敛、V2/V3 收敛） |

---

## 10. Recommended Execution Order

**排序原则：低风险立边界 → 换数值地基 → 最高风险早做 → 增量能力 → 互操作。** Formula（Phase 6）虽序号靠后，但因其风险最高、与 CAS 链无依赖，**建议与 Phase 3-5 并行执行（双轨）**。

### 顺序

| 顺序 | Phase | 轨道 | 理由 |
| - | - | - | - |
| 1 | Phase 1 — Architecture Boundary | 主线 | 零风险，确立规约，后续所有阶段的前提 |
| 2 | Phase 2 — CASBackend | 主线 | 低风险增量；接口就位后新能力（积分/GCD/外部）都可插拔 |
| 3 | Phase 3 — BigInt | 主线 | 数值地基；Phase 4/5 依赖其任意精度 |
| 4 | **Phase 6 — Formula Display Rewrite** | **并行轨道 A** | 最高风险 + 最高用户可见度；趁上下文新鲜早做；与 CAS 链互不依赖 |
| 5 | Phase 4 — Integral/Limit/Series | 主线（依赖 3） | 教育核心能力补全 |
| 6 | Phase 5 — Polynomial GCD/Factor | 主线（依赖 3） | 解/分解覆盖扩大 |
| 7 | Phase 7 — Export（PDF + DOCX） | 并行轨道 A（依赖 6 的管线） | Formula 管线落地后即可投影到 PDF |
| 8 | Phase 8 — Geometry（CSG + Spatial） | 主线 | 独立可并行；补齐 Modeling 骨架 |
| 9 | Phase 9 — Interop（Jupyter/InkML/Recognition） | 主线 | 生态价值，优先级低 |
| 10 | Phase 10 — External CAS Adapter | 门控 | 默认不做；仅在覆盖缺口确需时启动 |

### 里程碑

- **M1（Phase 1-3 完成）**：架构边界 + CASBackend 接口 + 任意精度落地。eMathica 具备"语义核心不被后端污染、精确 CAS 不再静默降级"的长期扩展基础。
- **M2（Phase 6 完成）**：公式渲染单管线 + cursor/fraction 根治。用户可见体验修复里程碑。
- **M3（Phase 4-5 完成）**：积分/级数/更强因式分解能力就位，Notebook/Plane 教学链路补全。
- **M4（Phase 7-9 完成）**：导出闭环 + 互操作 + 识别辅助。
- **M5（可选）**：外部 CAS Adapter 评估通过后启动。

### 阶段验收纪律（每 Phase 通用）

1. 全部现有测试保持绿色（回归零破坏）；
2. 新能力必须带黄金用例 + 预算 + Phase 边界声明；
3. Shadow/双路径测试用于新旧行为一致性；
4. 每个 Phase 独立可回滚（不修改既有路径优先）；
5. 每个 Phase 附带对应清理任务，控制长期维护漂移。

---

*本文档为实施方案，不包含代码改动。所有 Phase 需独立立项评审；实际执行遵循"渐进式迁移、先接口后实现、先并行验证后替换"的纪律。*
