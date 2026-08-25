# eMathica Open Source Replacement Audit

> Phase X — eMathica Full Package Architecture & Open Source Replacement Audit
>
> 范围：只读分析，不修改任何源码、不迁移任何模块、不引入任何新依赖。
> 日期：2026-08-19
> 依据：对 `SharedLibraries/` 23 个 SwiftPM 包、`OpenMathInkCollector/`、`OpenMathInkDataset/` 与 `eMathica/` App Target 源码的逐一阅读，以及对候选开源项目的许可证与现状核实。

---

## Executive Summary

eMathica 是一个"数学语义优先、渲染中立、强验证"的工程。数学对象从符号 AST（`Expr`/`CanonicalExpr`）出发，经过语义解析、CAS 运算、集合判定、几何建模、采样、网格化，最终到达渲染与 Notebook，全程携带可审计的步骤与诊断。**这不是一个"缺开源组件"的项目，而是一个"自研浓度极高、重复轮子有选择性地存在"的项目。**

核心结论：

1. **核心竞争力全部自研且成熟度高，不建议替换。** `EMathicaMathCore`（CAS/多项式/Gröbner/集合语义）、`EMathicaSamplingEngine`（23.7K 行，V2 四叉树 + V3 分块 dyadic + 自研 marching-tetrahedra）、`EMathicaGeometryCore`、`EMathicaNotebookCore`（引用式文档模型 + Render Plan + 版本化迁移）、`EMathicaFormulaKeyboardKit`/`EMathicaMathInputKit`（结构化 MathInput AST 编辑）、`EMathicaCommandKit`（命令-后端-解析分发）、`EMathicaMathematicalBrushKit` 构成了产品护城河，**应继续投入**。

2. **真正值得借力的不是"整个 CAS"，而是"三类数学算法的公开实现"：任意精度整数、积分/级数/ODE 类分析算法、一般多元因式分解与 CSG 布尔运算。** 这些要么当前完全空白（积分、ODE、布尔求值），要么实现受 `Int` 溢出限制（精确有理数）。由于 iOS 无法嵌入 Python/Lisp 运行时，SymPy/Maxima/GiNaC 都不能作为进程内 backend；正确路径是**以开源算法为参考做 Swift 重写**，或引入 MIT/MPL 许可的纯 Swift 库（如 `attaswift/BigInt`）。

3. **公式渲染是当前唯一的"高危自研点"。** `EMathicaFormulaDisplayKit` 对 vendored SwiftMath 做了 tokenization 三阶段管线的 fork 改造——这是全仓最危险的修改点，也是 cursor 不显示、fraction bar 丢失问题的核心嫌疑区。**编辑模型（MathInput AST）是对的，不要动；渲染后端需要收敛为单一确定性排版管线。**

4. **Notebook 核心不可替换。** Jupyter 等只可作为未来导入/导出互通的 TRANSLATOR 参考，不能替代 eMathica 的文档模型。

5. **许可证边界清晰。** 与 GPL 系（Maxima、GiNaC、Pandoc、CGAL-GPL）必须保持距离；与 MIT/MPL-2/BSD/LGPL 系可以安全借鉴。公共手写数据集（MathWriting 为 CC BY-NC-SA，CROHME 仅限研究）**均不可用于商业产品**，手写识别应走自有数据集 + BACKEND ADAPTER。

6. **按建议迁移策略分布的总体判断：**
   - KEEP（继续自研）：约 18 个包
   - REIMPLEMENT FROM OPEN SOURCE REFERENCE：CAS 分析算法缺口、任意精度、公式渲染后端、PDF 数学排版、CSG 布尔、DOCX
   - BACKEND ADAPTER：手写识别、可选外部 CAS 服务
   - TRANSLATOR LAYER：InkML 互通、Jupyter nbformat 互通（未来）
   - REPLACE：无（未发现应整体替换的包）

---

## Package Inventory

实际物理仓库包含 23 个 SwiftPM 包（`SharedLibraries/`）、1 个 Ink 数据包（`OpenMathInkDatasetCore`）、2 个 App Target（`eMathica`、`OpenMathInkCollector`）与 1 个数据集目录（`OpenMathInkDataset/`）。

> 注：`SharedLibraries/README.md` 声称"6 个包"，已严重过时；`STATUS.md` 亦如此。以下清单为 2026-08-19 扫描事实。

### 包总表

| # | Package | 当前职责 | 主要技术栈 | 成熟度 | 依赖 | 核心能力 |
| - | - | - | - | - | - | - |
| 1 | EMathicaMathCore | 数学引擎：Expr AST、CAS（多项式/Gröbner/代数数/有理函数）、符号微分、求值、集合语义、图分类、2D 采样 | 纯 Swift 6，178 文件 ≈28.3K 行 | 高（77 测试文件 ≈17K 行） | 无（Foundation；3 文件 CoreGraphics） | ★ 核心 |
| 2 | EMathicaGeometryCore | 符号几何语义模型：点/向量/曲线/曲面/区域、四类表示、域成员判定 | Swift，15 文件 ≈2.8K 行 | 高 | MathCore | ★ 核心 |
| 3 | EMathicaGeometrySolver | 符号相交解析解、约束检查、尺规构造 | Swift，5 文件 ≈358 行 | 中 | GeometryCore, MathCore | ★ 核心 |
| 4 | EMathicaSamplingEngine | 曲面/曲线采样 V2+V3、网格生成/装配、缓存、LOD、调度、基准 | Swift，100 文件 ≈23.8K 行 | 高（555 测试） | GeometryCore, MathCore | ★ 核心 |
| 5 | EMathicaRenderingCore | Metal 3D 渲染：MTKView、相机/投影/视口、CPU 法线、内嵌 MSL | Swift + Metal，18 文件 ≈3.2K 行 | 高 | Geometry/Sampling/Modeling/MathCore | ★ 核心 |
| 6 | EMathicaPlaneRenderCore | 2D 渲染场景模型：stroke/marker/region（渲染器中立） | Swift，9 文件 ≈1.6K 行 | 中 | MathCore | 核心 |
| 7 | EMathicaSurfaceRenderingBridge | 采样产物 → 渲染基元单向桥接、材质、资源缓存 | Swift，13 文件 ≈2K 行 | 高 | Sampling/Rendering/Geometry/MathCore | 核心（粘合层） |
| 8 | EMathicaSurfaceRuntimeBenchmark | 端到端采样+LOD+渲染 benchmark 工具 | Swift，8 文件 ≈2.1K 行 | 高 | 多包 | 工具 |
| 9 | EMathicaModelingCore | 3D 建模骨架：场景树、4×4 仿射、符号 CSG 引用 | Swift，4 文件 ≈436 行 | 低（骨架） | GeometryCore | 核心（未成熟） |
| 10 | EMathicaArtisticSampling | 艺术化采样：切向/曲率/密度加权、正弦表面模式 | Swift，4 文件 ≈456 行 | 低 | Geometry/Sampling/Rendering | ★ 差异化 |
| 11 | EMathicaFormulaDisplayKit | 公式显示：markup/AST → 排版渲染 + cursor/placeholder 编辑感知 | Swift + SwiftMath fork + XITS/Euler/Asana 字体，≈66 文件 | 高（181 测试） | 无（vendor 内置） | ★ 差异化 |
| 12 | EMathicaFormulaKeyboardKit | 声明式公式键盘：定义→prepared 快照→预渲染→运行时状态机→命令桥 | Swift，≈126 文件 | 高（252 测试） | Command/MathCore/Display/Theme | ★ 差异化 |
| 13 | EMathicaMathInputKit | 结构化公式编辑器：MathInput AST、cursor/selection/undo、投影 | Swift，27 文件 | 高（136 测试） | Command/MathCore/Display/Theme | ★ 差异化 |
| 14 | EMathicaNotebookCore | Notebook 文档模型、4 类 cell、Canvas 侧车、Render Plan、PDF/Markdown 导出 | Swift，7 文件（135 public 类型） | 高 | MathCore/MathInput/Command | ★ 核心 |
| 15 | EMathicaMathematicalBrushKit | 数学画笔：数学表达式驱动的路径生成、undo | Swift，1 文件 | 中 | MathCore/NotebookCore | ★ 差异化 |
| 16 | EMathicaNotebookBrushCanvasKit | 画笔 Canvas 放置对象侧车 | Swift，1 文件 | 低-中 | Brush/NotebookCore | 核心 |
| 17 | EMathicaCommandKit | 命令注册、上下文/能力解析、后端分发（CAS/Geometry/Graph）、结果解析 | Swift，13 文件（64 public 类型） | 高 | MathCore | ★ 差异化 |
| 18 | EMathicaDocumentKit | 项目文档 `.emathica` 编解码、ProjectStore 协议、预览 | Swift，12 文件 | 高 | MathCore | 基础设施 |
| 19 | EMathicaWorkspaceKit | 工作区壳、对象面板、公式编辑/键盘集成、集合/序列语义引擎、建议引擎 | Swift，≈85 文件 | 高 | 9 个包 | 产品层 |
| 20 | EMathicaThemeKit | 颜色令牌、液态玻璃组件（`.glassEffect` 前瞻 API） | Swift，11 文件 | 高 | 无 | 基础设施 |
| 21 | EMathicaHomeFeature | 首页 UI：画廊、模块轮播、背景动画、启动页 | Swift，≈28 文件 | 高 | Document/Theme/Workspace | 产品 UI |
| 22 | EMathicaExportKit | 导出框架：PNG/SVG/MOV 编排，零依赖、后端注入 | Swift + AVFoundation/ImageIO，14 文件 | 高（48 测试） | 无 | 基础设施 |
| 23 | EMathicaDependencyGraphKit | 语义依赖图：索引、修订、失效传播 | Swift，1 文件 | 高 | 无 | 基础设施 |
| 24 | OpenMathInkDatasetCore | Ink 样本数据格式、校验、语料、兼容性 | Swift，1 文件 | 中 | 无 | 独立（Ink 生态） |
| 25 | OpenMathInkCollector (App) | 手写数据集采集：PencilKit 画布、LaTeX 标注、数据包导出 | SwiftUI + PencilKit | 中 | SharedLibraries | 独立（Ink 生态） |
| 26 | eMathica (App) | 主应用：Plane/Space/Notebook/Data/Notes/Music 模块、CoreHome、Plugin 占位 | SwiftUI，≈150+ 文件 | 高 | 多包 | 产品 |
| 27 | OpenMathInkDataset/ | 数据集目标目录（数据接收方） | — | 未开始 | — | 数据 |

### 依赖关系图（核心链）

```
ThemeKit / ExportKit / DependencyGraphKit       （零依赖，地基）
        │
MathCore（基石，被 7+ 包依赖）
  ├─→ CommandKit ─→ NotebookCore ─→ MathematicalBrushKit ─→ NotebookBrushCanvasKit
  ├─→ DocumentKit
  ├─→ GeometryCore ─→ GeometrySolver / ModelingCore / PlaneRenderCore
  │       └─→ SamplingEngine ─→ RenderingCore ─→ SurfaceRenderingBridge
  │               └─→ ArtisticSampling / SurfaceRuntimeBenchmark
  ├─→ FormulaDisplayKit ─→ MathInputKit ─→ WorkspaceKit ─→ HomeFeature ─→ eMathica(App)
  │       └─→ FormulaKeyboardKit ─↗
```

---

## CAS Audit

### 1. Current Responsibility

`EMathicaMathCore` 的 CAS 部分解决"符号数学计算"：表达式化简、展开、因式分解、多项式除法/GCD、Gröbner 基、多项式方程组求解、精确有理数、代数数、有理函数、集合运算、符号微分、一元方程/不等式求解。它同时承担 `Expr` 主 AST、`CanonicalExpr` 规范 AST 与语义/求值双层系统。是 Plane/Space/Notebook/CommandKit 的全部数学可信性来源。

### 2. Current Implementation Analysis

- **实现方式**：100% 纯 Swift，零第三方数学依赖。体系：`Expr`（约 25 case 的 ADT）→ `Canonicalizer` → `CanonicalExpr` → 多项式域（`Polynomial`/`ExactPolynomial` 双稀疏栈）→ 算法层（欧几里得除法、lex/grlex/grevlex 单项式序、朴素 Buchberger、interreduction、消去、代数数 Q[t]/(p)）。
- **自研程度**：完全自研。GCD、S-多项式、Buchberger、递归下降解析器全部手写。
- **复杂度**：178 文件 28.3K 行，421 个 public 声明；大文件 `GraphClassifier` 1441 行、`CASEvaluation` 935 行。工程纪律极好：错误枚举 + Budget + 步骤链（`DerivationStep`）+ Phase 1 边界声明齐全，77 个测试文件（Groebner/Polynomial/GCD/AlgebraicNumber/Set 等全覆盖）。
- **长期维护风险**：
  1. `ExactRational` 用 `Int` 实现，**无任意精度**，溢出静默返回 nil——"精确 CAS" 的硬伤；
  2. **积分/ODE/极限/级数完全空白**（`CASOperationKind` 仅 9 种操作，无 integrate/limit/series）；
  3. 一般多元 GCD（子结式 PRS）与一般因式分解（Zassenhaus/Kronecker）明确 Phase 1 未覆盖；
  4. legacy 平行体系未清理：`AlgebraExpression`（Double 数字）与 `Expr` 并存，靠影子测试维持；`ExactPolynomial` vs `Polynomial` 双栈；
  5. `GraphClassifier` 依赖形态模式匹配而非代数不变量，扩展旋转圆锥会很脆弱。

### 3. Open Source Alternatives Research

#### 候选 A：SymPy
- **License**：BSD-3-Clause（宽松，可商用、署名、无需分享改作）。
- **技术栈**：Python。完整 CAS：积分（Risch 系）、ODE、极限、级数、任意精度、一般多元 GCD/因式分解、矩阵代数。
- **覆盖范围**：远超 eMathica 需求；学术背书强（Meurer 2017, PeerJ）。
- **匹配度**：**算法参考价值极高；进程内嵌入不可行**——iOS 无法可靠嵌入 Python 解释器（体积、App Store、审核、启动延迟均不利）。

#### 候选 B：Maxima / GiNaC
- **License**：Maxima GPL-2+，GiNaC GPL-2+。**与商业闭源分发冲突**（除非整体开源）。
- **技术栈**：Common Lisp / C++。
- **匹配度**：低。除许可证外，进程内嵌入同样困难。仅可作为算法文献参考。

#### 候选 C：FLINT
- **License**：LGPL-2.1+（动态链接可用；iOS 静态链接需逐文件评估）。
- **技术栈**：C。任意精度多项式、数论算法（业界顶级，被 SageMath 使用）。
- **匹配度**：算法参考价值高；作为二进制依赖对 iOS 不友好。

#### 候选 D：attaswift/BigInt
- **License**：MIT（纯 Swift 任意精度整数，base 2^64，含 gcd/素数/分数）。
- **匹配度**：**高**——直接补上 `ExactRational` 的精度硬伤，纯 Swift 可 vendored。

#### 候选 E：Eigen / Accelerate（LAPACK）
- **License**：Eigen MPL-2.0；Accelerate 为 Apple 系统库。
- **匹配度**：为数值路径（求根、矩阵、线性系统）补位，符号层不需要。

#### 候选 F：商用（Mathematica/Wolfram Engine、Maple）
- 许可证不开放、成本高、离线不可控。不推荐。

### 4. Recommendation（A/B/C/D/E 分析）

| 选项 | 结论 |
| - | - |
| A. 完全保持当前 CAS | 部分正确——`Expr` AST、语义层、改写引擎、教育推演（步骤链）必须保持自研，这是核心差异化 |
| B. 建立 CAS Backend Interface | **推荐**。定义 `CASBackend` 协议（输入 `CanonicalExpr`，输出结果 + 步骤），让"进程内自研实现"成为默认 backend，未来可挂载服务端 CAS 或更重算法后端 |
| C. 增加 CAS Adapter | 可做，但**优先级低于 B**。只有当出现"服务端 SymPy"等实际接入需求时才需要 |
| D. 使用开源算法并 Swift 重写 | **推荐（针对缺口）**。① 任意精度：采用 attaswift/BigInt（MIT）或参考其实现；② 积分：以 SymPy/综合积分表（Risch-lite 思路）为参考实现教育级不定积分；③ 一般多元 GCD/因式分解：参考 FLINT/SymPy 算法用 Swift 重写；④ 数值求根/线性代数：走 Accelerate（Apple 原生） |
| E. 双轨运行逐步迁移 | 适用于**内部 legacy 清理**（AlgebraExpression → Expr 收敛、ExactPolynomial/Polynomial 合并），不适用于引入外部 CAS |

**明确不建议**：以外部 CAS（SymPy/Maxima/GiNaC）作为 iOS 进程内 backend。理由：

- **转换成本**：`Expr`（25 case，带语义策略/集合/分式定义域）与 SymPy 的 `Basic` 树结构不同构，Translator 需要处理 piecewise、relation、set、assumptions 语义，工作量大于自行实现缺口算法；
- **性能**：进程内 Python/Lisp 解释执行符号算法，在移动端首帧与交互场景不可接受；GRPC 服务端模式引入网络与隐私问题；
- **长期维护成本**：Python 运行时随 iOS 系统升级的兼容性、App Store 审核、二进制体积（+30MB 级）、双 AST 同步维护，均显著高于"Swift 重写缺口算法"。

**设计（如果未来接入外部 CAS，仅在服务端形态下）：**

```
eMathica Expr
    ↓  (语义保留：piecewise / relation / set / assumptions)
Translator（Expr → MathML 或 SymPy 字符串）
    ↓
External CAS AST（服务端 SymPy/Maxima）
    ↓
CAS Backend（REST/gRPC，超时/能力矩阵/降级）
    ↓
Result Translator（结果 + 步骤 → eMathica Expr / DerivationStep）
    ↓
eMathica Expr
```

评估：转换成本中高（语义层最贵）；性能取决于网络（应设缓存与降级策略）；长期维护成本主要落在 Translator 双 AST 同步上。**结论：仅当需要"积分/ODE"这类教育必需但自研过重的能力且 B 接口已就绪时才启动。**

### 专项结论

| 模块 | 判断 |
| - | - |
| Expr / CanonicalExpr / 语义层 | **必须自研**（核心） |
| Rewrite Engine / Simplifier | 必须自研（教育推演） |
| 精确有理数 | 补任意精度（参考 BigInt，MIT） |
| 一元/多元多项式、GCD、Gröbner、代数数 | 自研已扎实；多元 GCD/一般因式分解按 D 路线补 |
| 积分 / ODE / 极限 / 级数 | 按 D 路线，参考 SymPy 算法 Swift 重写（教育级子集） |
| 矩阵代数 | 符号层补行列式/逆/特征值；数值层走 Accelerate |

---

## Formula Keyboard Audit

### 1. Current Responsibility

公式输入链由三包构成：`EMathicaMathInputKit`（编辑模型）、`EMathicaFormulaDisplayKit`（显示）、`EMathicaFormulaKeyboardKit`（键盘）。共同目标是提供"结构化、可直接产生数学语义"的输入体验，而不是"敲 LaTeX 字符串"。

### 2. Current Implementation Analysis

**核心判断：编辑模型已经是正确的架构，渲染后端是问题所在。**

- **MathInputKit**：独立 `MathNode`/`TemplateNode`/`FieldID` 结构化编辑 AST，cursor（`EditorCursor(path+offset)`）、selection（同 path 线性区间）、undo（`MathInputSession` 全量值快照）、模板结构编辑（27 种模板、21 个槽位）齐备。LaTeX 只是 I/O 边界（`latexin`/`latexout`）。**没有以 LaTeX String 作为编辑核心——这条红线已经守住。**
- **FormulaKeyboardKit**：定义→prepared 不可变快照→按键内容预渲染缓存→运行时状态机→CommandKit 命令桥。语义 token（约 40+ 内置 `FormulaSemanticToken`）解耦键盘与宿主。设计质量高，252 个测试。
- **FormulaDisplayKit**：**问题集中地**。
  - 双后端分叉：默认 `swiftMath`（AST→lowerer→LaTeX 字符串→vendor SwiftMath 再解析→CoreText 位图）与备选 `renderPlan`（AST→自研 box 布局，字符宽度靠估算系数，非真实字体度量）。同一 markup 在不同后端行为不一致。
  - **最危险修改点**：对 SwiftMath fork 的 tokenization 三阶段管线（`MTAtomTokenizer`→`MTLineFitter`→`MTDisplayGenerator`）替换了上游原子级 display 构建——fraction bar 丢失的强嫌疑区。
  - cursor 不显示链路：空公式短路（`isEffectivelyEmpty` → EmptyView 丢 cursor）、投影精确匹配失败（cursorToken 不生成）、swiftMath 锚定条件（anchorWidth>0 且归一化越界被裁剪）。
  - 显示层耦合编辑感知：`FormulaDisplayDocument` 内嵌 cursor/placeholder/insertion token 与 `FormulaCursorState`，只读渲染依赖编辑器状态。

### 3. Open Source Alternatives Research

| 项目 | License | 技术栈 | 覆盖 | 匹配度 |
| - | - | - | - | - |
| MathQuill | MPL-2.0 | JS（Desmos 维护） | 结构化编辑 + 渲染 | 架构参考（不可直接嵌入） |
| MathLive | MIT | JS/Web Component | 结构化编辑 + 键盘 + 渲染，原生 iOS 版 | 架构参考价值最高 |
| KaTeX | MIT | JS | 渲染 | 渲染算法参考 |
| MathJax | Apache-2.0 | JS | 渲染 | 渲染算法参考 |
| iosMath | MIT | Swift（native iOS） | 渲染（`MTMathUILabel`，基于 TeX 算法） | **代码参考价值高** |
| SwiftMath | MIT | Swift | 渲染（已 vendored） | 已在用，需停止危险 fork 或升级管理 |

**结论**：没有可整体替换的"原生 Swift 数学编辑 backend"（MathLive/MathQuill 是 JS）。但 `iosMath`/`SwiftMath` 的排版内核都源自 TeX 数学排版算法，是可以借鉴/重写的参考实现。

### 4. Recommendation（A/B/C/D 分析）

| 选项 | 结论 |
| - | - |
| A. 继续修复当前实现 | 可短期止血，但双后端 + fork 的危险不消除，长期维护成本高 |
| B. 参考开源架构重构 | 参考 MathLive 的"AST→编辑树→布局树→渲染"分层与 iosMath 的 TeX 排版内核，收敛为**单一确定性渲染后端** |
| C. 引入开源编辑 backend | 不可行——无原生 Swift 等价物；JS 方案不满足 Apple/Pencil 生态 |
| D. 建立自己的 Math Editor Core | **已经是事实**（MathInputKit 的 AST 编辑模型）。应保留并加固 |

**结论（推荐路径）**：

```
Keyboard（保留 FormulaKeyboardKit）
    ↓  语义 token 动作
Math Editing Model（保留 MathInputKit：MathInput AST / cursor / selection / undo / 模板）
    ↓  单向投影
MathInput AST（保留）
    ↓
Formula Renderer（重构：单一确定性排版管线）
```

1. **编辑侧（KEEP）**：MathInputKit + FormulaKeyboardKit 已正确分层，继续投入。补齐跨模板 selection、undo 合并/编组。
2. **渲染侧（REIMPLEMENT FROM REFERENCE）**：以 TeX 数学排版算法为规范（参考 iosMath/SwiftMath 的原子-盒模型与字体度量），把 `FormulaDisplayKit` 收敛为单一后端：
   - 弃用/冻结 `renderPlan` 估算宽度路径；
   - 对 vendored SwiftMath 采取"锁定上游 + 最小补丁集"策略，将 cursor/placeholder 等 eMathica 需求以 `MTMathList` 原子扩展方式实现（已有 `MTCursorAtom`），避免再造 tokenization 管线；
   - 建立"lowerer 输出 → 位图像素"端到端对照测试（当前测试盲区）。
3. **cursor/selection 修复优先级**：空公式短路 → 投影匹配 → 锚点归一化，按已定位的三段链路逐一修复。

---

## Geometry Audit

### 1. Current Responsibility

`EMathicaGeometryCore` 提供数学语义几何：`GeometryPoint`/`GeometryVector` 坐标类型为符号 `Expr`、点/线/圆/面/球/柱/锥/多面体的显式/参数/隐式表示、域成员判定与 admission 预检、对象依赖。`EMathicaGeometrySolver` 提供符号相交解析解与约束检查。`EMathicaModelingCore` 提供 3D 建模骨架（场景树、4×4 仿射、符号 CSG 引用）。

### 2. Current Implementation Analysis

- 全部纯符号、渲染中立：`GeometryVector` 的 norm/dot 构造 `Expr`；相交解为行列式/克莱姆解析式 + `ExprEvaluator` 数值短路（1e-12 容差）。
- **明确未实现**：网格布尔运算（CSG 仅符号记录，求值返回 unsupported）、空间索引/射线查询、迭代数值求解、凸包/Delaunay/网格简化/曲线拟合。
- 质量信号：63+ 测试覆盖域成员/admission/相交/构造；`try!` 强制解包较多（容错偏弱）；`GeometryDomain*` 三文件职责交叉（admission/membership/adapter），`GeometryDomainStatus` 膨胀到 10 case。

### 3. Open Source Alternatives Research

| 项目 | License | 覆盖 | 匹配度 |
| - | - | - | - |
| CGAL | GPL-3 或 LGPL-2.1+（用户选择） | 计算几何全集：布尔、AABB 树、网格、Delaunay | LGPL 模式可借算法；iOS 静态链接需逐文件评估 |
| libigl | MPL-2.0 | 网格处理：布尔（外包）、简化、参数化、采样 | **推荐参考**（MPL 文件级、可静态链接） |
| OpenCascade (OCCT) | LGPL-2.1 + 例外 | 工业 B-rep 建模、布尔、倒角 | 过重，仅作算法文献 |
| Eigen | MPL-2.0 | 线性代数 | 数值求解路径可选 |
| Boost.Geometry | BSL-1.0 | 2D 计算几何 | 参考 |
| Accelerate/LAPACK | Apple 系统库 | 数值线性代数 | 无需第三方 |

### 4. Recommendation

| 模块 | 策略 | 理由 |
| - | - | - |
| GeometryCore 数学语义模型/对象依赖/交互 | **KEEP** | 差异化，符号语义不可外包 |
| GeometrySolver 解析相交 | **KEEP** | 已扎实；可选补数值迭代（Accelerate） |
| CSG 布尔求值（ModelingCore 缺口） | **REIMPLEMENT FROM REFERENCE** | libigl/CGAL 算法为参考，Swift 实现教育级布尔（网格求交+内外判定） |
| 空间索引/射线查询 | **REIMPLEMENT FROM REFERENCE** | 参考 CGAL AABB / 自研 hash-grid（已有 V3 分块基础） |
| 网格简化/优化 | **REIMPLEMENT FROM REFERENCE**（按需） | 当前 canonical 装配已够用，暂不引入 |

---

## Sampling Audit

### 1. Current Responsibility

`EMathicaSamplingEngine` 是项目最大包（23.8K 行）：V2 四叉树自适应 + V3 分块 dyadic 采样双代并行、自研 marching-tetrahedra 隐式曲面网格化、跨 tick 复用、多级 LRU 缓存、latest-wins 调度、LOD、域边界多边形网格化。`EMathicaRenderingCore` 提供 Metal 后端（CPU 生成几何 + GPU 光栅化，无 GPU compute 生成）。`EMathicaSurfaceRenderingBridge` 做单向桥接。

### 2. Current Implementation Analysis

- 完全自研零第三方：dyadic 坐标、规范边事件去重、奇偶扰动消退化、冲突拒绝而非浮点焊接——设计极为审慎，555 个测试。
- 六个缓存并存（DyadicSampleStoreV3/MeshFragmentLRUCacheV3/SurfaceEvaluationCacheV2/SurfaceRepresentationArtifactCacheV2/SurfaceRenderResourceCache/SamplingCache）；V2/V3/原型三套并存；三处 benchmark 基建——**代际叠加的治理成本**是主要维护风险。
- 无空间索引（有意为之，2 的幂分块替代）；Regular 路径块内无局部细分（只能整块提升指数）。

### 3. Open Source Alternatives Research

| 项目 | License | 覆盖 | 匹配度 |
| - | - | - | - |
| libigl | MPL-2.0 | 网格处理/简化/参数化 | 可参考（如未来需要网格简化） |
| CGAL | GPL-3/LGPL-2.1+ | 网格/布尔/求交 | 算法参考 |
| delaunator 等 | ISC/MIT | 三角剖分 | 不需要（已有 marching-tetrahedra） |
| Metal compute（Apple） | 系统 | GPU 几何生成 | 可选优化方向，无需开源 |

### 4. Recommendation

**KEEP（当前不应改变）。** 语义感知采样、自适应细化、函数可视化策略是 eMathica 核心差异化，不存在可替代的成熟 GPU/geometry backend 能同时满足"数学语义 + 教育级确定性 + 跨块拓扑一致"。可参考项仅限：
- 若未来需要网格简化/重新网格化，参考 libigl 算法（REIMPLEMENT）；
- 若需要 GPU 性能提升，用 Metal compute shader 自研（Apple 原生），不引入外部库。

---

## Notebook Audit

### 1. Current Responsibility

`EMathicaNotebookCore`：`NotebookDocument`（schema v4，双结构 orderedCellIDs+cellStorage，兼容 v0 起所有旧版）、4 类 cell（text/formula/object/derivation）、Canvas 侧车（`notebook-canvas.json` v2）、布局侧车、Render Plan（引用式中间表示，不拷贝载荷）、PDF（CoreGraphics 手写）/Markdown 导出、PencilKit 墨迹无损适配。配套 `MathematicalBrushKit`/`NotebookBrushCanvasKit`。

### 2. Current Implementation Analysis

- 设计哲学"**引用而非拷贝**"：cell/canvas 不持有 MathObject/mesh/缓存载荷，`ObjectReference` 带 expectedRevision，解析三态（missing/revisionMismatch/resolved）+ 诊断。这是高于一般 App 的差异化架构投入。
- 已知缺口：PDF 导出**无数学排版**（LaTeX 纯文本 `CTLineDraw`）；DOCX 导出未实现（仅有导入占位）。

### 3. Open Source Alternatives Research

| 项目 | License | 匹配度 |
| - | - | - |
| Jupyter / nbformat | BSD-3-Clause | 文档格式互通参考；**不可替换核心** |
| JupyterLab | BSD-3-Clause | UI 参考（web） |
| Pluto.jl / Observable | MIT / ISC | 反应式 notebook 思路参考 |
| Pandoc | GPL-2+ | 仅作转换算法参考；iOS 不可嵌入 |

### 4. Recommendation

**KEEP（必须保持自研）。** 不替换 Notebook 核心、cell 系统、Render Plan、对象投影、Canvas。可借鉴项：
- 未来互导：以 **TRANSLATOR LAYER** 接入 Jupyter nbformat（导出/导入），而非替换；
- Markdown 管线已是纯文本拼接，无需引入库；
- PDF 数学排版问题见 Export Audit。

---

## Export Audit

### 1. Current Responsibility

`EMathicaExportKit`（零依赖）：PNG/SVG/MOV 编排，渲染全部委托宿主注入的 backend（app 侧 `PlaneCoreGraphicsRenderer`/`PlaneSVGRenderer` 手写 XML；MOV 用 AVAssetWriter H.264）。`NotebookCore` 内另有 PDF（CoreGraphics 手写）/Markdown（纯文本）导出。DOCX 未实现。

### 2. 逐格式评估

| 格式 | 现状 | 自研价值 | 建议 |
| - | - | - | - |
| PNG | backend 注入 + UIGraphicsImageRenderer | 高（保真控制） | **KEEP**；无需 ImageIO 库替代 |
| SVG | 手写 XML 序列化 | 中（格式简单、可控） | **KEEP**；参考 SVG 规范即可 |
| PDF | CoreText 手写，**公式纯文本** | 中 | **REIMPLEMENT**：数学排版接入公式引擎（复用 FormulaDisplay 排版），PDFKit/CoreGraphics 仍为宿主 |
| DOCX | 未实现 | — | **REIMPLEMENT FROM REFERENCE**：直接生成 OOXML（规范公开、无版权问题），或参考 Pandoc 的 docx writer 逻辑 |
| Markdown | 纯文本拼接 | 高（简单） | **KEEP** |
| MOV | AVAssetWriter H.264 | 高 | **KEEP**；**不要换 FFmpeg**（LGPL 体积 + iOS 原生 AVFoundation 更优） |

### 3. Open Source Alternatives Research

- **Pandoc**（GPL-2+）：功能最强文档转换，但 iOS 无法嵌入（二进制 + 许可证）；仅作算法参考。
- **FFmpeg**（LGPL-2.1+）：视频编码，AVAssetWriter 已覆盖，不需要。
- **PDFKit**（Apple）：PDF 读取/注解，可作为导出宿主，公式排版仍需自研引擎。
- **OOXML/OpenDocument**：格式规范公开，无需第三方库。

### 4. Recommendation

ExportKit 架构（零依赖 + backend 注入）本身正确，**KEEP**。改进点集中在 NotebookCore 的 PDF（公式排版）与 DOCX（新实现），两者都按"自研 + 公开规范参考"处理，不引入重型第三方。

---

## OpenMathInk Audit

### 1. Current Responsibility

`OpenMathInkCollector`（App）：PencilKit 手写捕获、LaTeX 标注、样本管理、数据包导出（manifest/consent/samples）、同意书与隐私流程。`OpenMathInkDatasetCore`：Ink 样本数据格式与校验。目标是为自有数据集采集"手写墨迹 + LaTeX 标注"。

### 2. Current Implementation Analysis

- 采集/标注/打包链路完整，MVP 闭环达成；ZIP 导出、数据集集成、批量导入未开始。
- 与 eMathica 主 App 存在两套墨迹样本模型（Collector 的 `MathInkSample` vs DatasetCore 的 `InkSample`），格式未统一。
- 手写识别（ink → LaTeX）**完全未实现**，当前只有人工标注路径。

### 3. Open Source Alternatives Research

| 项目 | License | 匹配度 |
| - | - | - |
| InkML（W3C 标准） | 规范（开放） | **推荐采用**为互通交换格式 |
| MathWriting 数据集（Google） | CC BY-NC-SA 4.0（代码 Apache-2.0） | **数据不可商用**；仅参考格式与规范化方法 |
| CROHME 数据集 | 仅研究用途 | **不可商用** |
| 识别模型（如 HME-Transformer 类开源实现） | 视具体项目（多为 MIT/Apache） | 可参考架构；**训练数据仍受上两条限制** |
| Mathpix / MyScript iink API | 商业 SaaS/SDK | 识别 backend 候选（商业授权） |

### 4. Recommendation

| 模块 | 策略 | 理由 |
| - | - | - |
| 数据集格式与标注系统 | **KEEP（自研掌控）** | 数据资产是护城河；公共数据集不可商用 |
| 墨迹样本模型统一 | **TRANSLATOR LAYER** | 增加 InkML 互通转换，统一 Collector/DatasetCore 两套模型 |
| 手写识别 backend | **BACKEND ADAPTER** | OCR 模型训练成本极高；以"服务端识别（Mathpix/MyScript 或自部署开源模型）"为 Adapter 接口，本地保留人工标注降级 |
| 采集器 UI | **KEEP** | PencilKit + SwiftUI 原生最佳 |

---

## UI Audit

### 1. Current Responsibility

SwiftUI 架构（`ThemeKit` 液态玻璃、`HomeFeature` 首页与背景动画、`WorkspaceKit` 工作区、Plane/Space 交互层、Plugin 占位）。核心价值：Apple 生态集成（Metal、PencilKit、AVFoundation、SwiftUI 前瞻 API）、Pencil 交互、数学交互手势。

### 2. 是否存在值得替代的框架

**没有。** 对 iOS/iPadOS 深度产品而言，不存在可整体替代 SwiftUI/UIKit 的开源 UI 框架；跨平台框架（Flutter/KMP）会丢失 Pencil、Metal、玻璃态、系统组件与性能，属于负资产。

| 项 | 风险 | 建议 |
| - | - | - |
| ThemeKit `.glassEffect`（iOS 26 前瞻 API） | 低版本回退行为需持续验证 | KEEP，加兼容测试 |
| HomeFeature 背景动画（TimelineView 30fps） | 性能与 Reduce Motion | KEEP，已有 accessibility 尊重 |
| 双轨键盘（Legacy MathKeyboard + FormulaKeyboard） | 模型重复 | 收敛到 FormulaKeyboardKit（KEEP + 清理） |
| PluginSystem | 纯占位（仅 id/displayName） | KEEP 占位，不引入插件框架 |

---

## Migration Recommendation Matrix

| Package | Current | Alternative | Strategy | Reason | Risk |
| - | - | - | - | - | - |
| EMathicaMathCore — Expr/语义/改写/教育推演 | 自研 | — | **KEEP** | 核心差异化，测试完备 | 低 |
| EMathicaMathCore — 精确有理数 | Int 有界 | attaswift/BigInt (MIT) | **REIMPLEMENT FROM REFERENCE**（或 vendored） | 任意精度是精确 CAS 硬伤 | 低 |
| EMathicaMathCore — 积分/ODE/极限/级数 | 未实现 | SymPy 算法参考 | **REIMPLEMENT FROM REFERENCE** | 自研成本高、教育必需 | 中 |
| EMathicaMathCore — 一般多元 GCD/因式分解 | Phase 1 | FLINT/SymPy 算法参考 | **REIMPLEMENT FROM REFERENCE** | 算法公开、有预算约束 | 中 |
| EMathicaMathCore — AlgebraCore legacy | Double 平行体系 | 收敛到 Expr | **KEEP + 清理**（内部双轨迁移） | 减少双 AST 维护 | 低 |
| EMathicaFormulaDisplayKit | 自研 + SwiftMath fork | TeX/iosMath 排版参考 | **REIMPLEMENT FROM REFERENCE**（渲染后端收敛） | fork 管线危险、双后端分叉 | **高** |
| EMathicaFormulaKeyboardKit | 自研 | — | **KEEP** | 成熟、语义 token 解耦 | 低 |
| EMathicaMathInputKit | 自研 MathInput AST | MathQuill/MathLive 架构参考 | **KEEP** | 已满足"不以 LaTeX 为编辑核心" | 低 |
| EMathicaGeometryCore | 自研符号几何 | — | **KEEP** | 核心语义 | 低 |
| EMathicaGeometrySolver | 自研解析解 | Eigen/Accelerate | **KEEP**（可选数值补位） | 核心；数值路径才借 | 低 |
| EMathicaModelingCore — CSG 布尔 | 符号占位 | libigl (MPL-2) / CGAL 参考 | **REIMPLEMENT FROM REFERENCE** | 布尔自研成本高 | 中高 |
| EMathicaSamplingEngine | 自研 V2/V3 | — | **KEEP**（当前不应改变） | 核心差异化；无可替代 backend | 低 |
| EMathicaRenderingCore (Metal) | 自研 Metal | — | **KEEP** | Apple 原生 | 低 |
| EMathicaSurfaceRenderingBridge | 自研桥 | — | **KEEP** | 粘合层 | 低 |
| EMathicaSurfaceRuntimeBenchmark | 自研 | — | **KEEP**（与 SamplingEngine 治理合并） | 工具 | 低 |
| EMathicaArtisticSampling | 自研 | — | **KEEP** | 差异化 | 低 |
| EMathicaNotebookCore | 自研文档模型 | Jupyter nbformat | **KEEP**（未来 TRANSLATOR 互通） | 不可替换 | 低 |
| EMathicaMathematicalBrushKit | 自研 | — | **KEEP** | 差异化 | 低 |
| EMathicaNotebookBrushCanvasKit | 自研 | — | **KEEP** | 核心 | 低 |
| EMathicaCommandKit | 自研命令分发 | — | **KEEP** | 差异化 | 低 |
| EMathicaDocumentKit | 自研 | — | **KEEP** | 基础设施 | 低 |
| EMathicaWorkspaceKit | 自研 | — | **KEEP**（收敛 Legacy 键盘） | 产品层 | 中 |
| EMathicaThemeKit | 自研玻璃态 | — | **KEEP** | 设计语言 | 低 |
| EMathicaHomeFeature | 自研 UI | — | **KEEP** | 产品 UI | 低 |
| EMathicaExportKit (PNG/SVG/MOV) | AVAssetWriter + 注入后端 | FFmpeg | **KEEP** | 原生更优，零依赖架构正确 | 低 |
| PDF 导出（NotebookCore） | CoreText 无数学排版 | PDFKit + 公式引擎 | **REIMPLEMENT** | 目前公式无法排版 | 中 |
| DOCX 导出 | 未实现 | OOXML 公开规范 / Pandoc 参考 | **REIMPLEMENT FROM REFERENCE** | 需求明确、规范公开 | 中 |
| Markdown 导出 | 自研 | — | **KEEP** | 简单 | 低 |
| OpenMathInkDatasetCore / Collector 格式 | 自研 | InkML (W3C) | **TRANSLATOR LAYER**（互通） | 生态互操作 | 低 |
| 手写识别 backend | 未实现 | Mathpix/MyScript 或开源模型 | **BACKEND ADAPTER** | 训练成本极高；数据受 NC 限制 | 中 |
| eMathica App / Plane / Space 模块 | 自研 | — | **KEEP** | 产品层 | 低 |

---

## License Analysis

> 前提假设：eMathica 以宽松协议（MIT 风格）分发（现有 vendored SwiftMath 为 MIT、字体为 OFL 1.1，均兼容商业）。若采用 copyleft 协议需重新评估本表。**数据集的许可证独立于代码。**

| 项目 | License | 商业使用 | 需署名 | 需公开改作 | 适合 eMathica |
| - | - | - | - | - | - |
| SwiftMath / iosMath | MIT | ✅ | ✅ | ❌ | ✅ 可 vendored |
| MathLive | MIT | ✅ | ✅ | ❌ | ✅ 架构参考 |
| MathQuill | MPL-2.0 | ✅ | ✅ | 修改文件需开源 | ✅ 架构参考 |
| KaTeX / MathJax | MIT / Apache-2.0 | ✅ | ✅ | ❌ | ✅ 渲染算法参考 |
| SymPy | BSD-3-Clause | ✅ | ✅ | ❌ | ✅ 算法参考/服务端候选 |
| Maxima / GiNaC | GPL-2+ | ⚠️ 衍生须开源 | ✅ | ✅ | ❌ 协议冲突 |
| FLINT | LGPL-2.1+ | ✅（动态链接） | ✅ | 修改需 LGPL | ⚠️ iOS 静态链接需评估 |
| attaswift/BigInt | MIT | ✅ | ✅ | ❌ | ✅ 可直接引入 |
| Eigen | MPL-2.0 | ✅ | ✅ | 修改文件需开源 | ✅ |
| libigl | MPL-2.0 | ✅ | ✅ | 修改文件需开源 | ✅ 文件级引用安全 |
| CGAL | GPL-3 / LGPL-2.1+ | ⚠️ 按 LGPL 条款 | ✅ | 修改需 LGPL | ⚠️ 需逐文件评估 |
| OpenCascade | LGPL-2.1 + 例外 | ✅ | ✅ | 修改需 LGPL | ⚠️ 过重 |
| Jupyter / nbformat | BSD-3-Clause | ✅ | ✅ | ❌ | ✅ 互通参考 |
| Pandoc | GPL-2+ | ⚠️ 衍生须开源 | ✅ | ✅ | ❌ iOS 不可嵌入 |
| FFmpeg | LGPL-2.1+（可选 GPL） | ✅ | ✅ | 修改需 LGPL | ❌ 不需要 |
| MathWriting 数据集 | CC BY-NC-SA 4.0 | ❌ 非商业 | ✅ | ✅ SA | ❌ 商业产品不可用 |
| CROHME 数据集 | 仅研究用途 | ❌ | — | — | ❌ 商业产品不可用 |
| InkML (W3C) | 开放标准 | ✅ | ✅ 引用规范 | — | ✅ |
| XITS / Euler / Asana Math 字体 | SIL OFL 1.1 | ✅ | ✅ | 改字体须同名约束 | ✅ 已在用 |

---

## Final Architecture Recommendation

### 总体策略：五条主线

1. **核心差异化全部 KEEP，且集中资源继续投入**：数学交互（MathInput AST + FormulaKeyboard）、数学可视化（Sampling V2/V3 + Rendering + Geometry）、Notebook（引用式文档模型）、Geometry 语义、Animation/Creative（ArtisticSampling + MathematicalBrushKit）。这些包不引入任何替换性依赖。

2. **为 CAS 建立 `CASBackend` 协议接口（B），并对三个缺口执行"开源算法 Swift 重写"（D）**：
   - 任意精度整数/有理数（参考/引入 attaswift/BigInt）；
   - 分析数学（积分、级数，参考 SymPy 算法）；
   - 一般多元 GCD/因式分解（参考 FLINT/SymPy）。
   外部 CAS（SymPy/Maxima）只保留"服务端 + TRANSLATOR"的远期形态，不作为进程内 backend。

3. **公式渲染后端收敛为单一确定性管线（最高优先级技术债）**：冻结 `renderPlan` 估算路径，SwiftMath fork 改为"锁定上游 + 原子扩展"的最小补丁策略，补齐"lowerer→位图"端到端测试。编辑模型与键盘保持 KEEP。这是 cursor 不显示 / fraction bar 丢失问题能否根治的关键。

4. **Notebook/Geometry/Sampling 不动核心**；仅在"导出质量"与"网格算法缺口"上按需做自研 + 公开规范/算法参考：
   - PDF 接入公式引擎排版（复用 FormulaDisplay）；
   - DOCX 按 OOXML 公开规范实现；
   - CSG 布尔/空间索引按 libigl 算法参考 Swift 重写（教育级）。

5. **Ink 生态：格式自研掌控 + 识别走 BACKEND ADAPTER**。采用 InkML 互通（TRANSLATOR），手写识别以服务端 Adapter 形态接入（自有数据训练或商用 API），不触碰 NC 许可的公共数据集。

### 不该做的事（红线）

- 不整体替换 CAS 为外部 backend；
- 不把 Notebook 核心换成 Jupyter 类架构；
- 不用 LaTeX String 作为编辑核心（已守住，继续守住）；
- 不引入 GPL 系依赖（Maxima/GiNaC/Pandoc）；
- 不引入跨平台 UI 框架替换 SwiftUI；
- 不引入 FFmpeg 替换 AVAssetWriter。

### 资源投放建议（按性价比排序）

| 优先级 | 事项 | 预期收益 |
| - | - | - |
| P0 | 公式渲染后端收敛（单管线 + fork 最小化 + 像素级测试） | 根治 cursor/fraction bar 问题，降低最高维护风险 |
| P0 | CASBackend 接口 + 任意精度（BigInt） | 消除精确 CAS 的静默降级 |
| P1 | 分析数学（积分/级数）教育级实现 | 补齐 Plane/Space/Notebook 教学核心能力 |
| P1 | PDF 数学排版 + DOCX 导出 | 补齐导出闭环 |
| P2 | CSG 布尔/空间索引（libigl 参考） | 使 ModelingCore 从骨架变可用 |
| P2 | Legacy 清理：AlgebraCore 收敛、V2/V3/原型收敛、六缓存归一、双键盘收敛 | 降低治理成本 |
| P3 | InkML 互通 + 识别 BACKEND ADAPTER | 打开手写识别产品线 |

---

*本文档为只读审计结论。所有推荐均需独立立项评审后执行；任何迁移都应以独立计划推进，且保持"不破坏现有实现"的渐进式迁移纪律。*
