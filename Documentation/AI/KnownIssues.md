# Known Issues — eMathica

> 已知问题清单（截至 2026-08-24）。按模块归组；每项标注优先级与来源。
> 注意：多数条目来自 2026-06/07 的审计快照，修复状态需在动手前重新验证。

## PlaneCalculator / WorkspaceInfrastructure

| 问题 | 优先级 | 来源 | 状态 |
|------|--------|------|------|
| WorkspaceKit 测试上下文用 `PlaneGeometryStubs`（空解析器）替代真实 `PlaneGeometryResolver`，导致 11 个 `PlaneGeometryDependencyTests` 失败（IMPLEMENTATION_REGRESSION） | P1 | PlaneKnownIssues.md (2026-06-16) | 未确认修复 |
| 函数命名双路径：Path 1（WorkspaceState 计数 +1，95% 使用）与 Path 2（nextFunctionName）不一致，导数占用编号导致 `f1, f_1', f4` 跳号 | P1 | PlaneCurrentStatus.md | 未确认修复 |
| 删除源对象依赖策略未冻结（unlink vs deleteAffected 双策略、三个删除入口行为略异） | P1 | PlaneCurrentStatus.md | 未确认修复 |
| 输入栏创建/编辑模式不可区分、提交错误不可见（lastErrorMessage 无 banner） | P1 | PlaneCurrentStatus.md | 未确认修复 |
| macOS 硬件键盘捕获缺失（UIKit-only） | P1 | PlaneCurrentStatus.md | 未确认修复 |
| 紧凑窗口键盘 216pt 主导、冗余玻璃层 | P2 | PlaneKnownIssues.md | 未确认修复 |
| `isCounterClockwise` 数值不稳定（近共线弧点可能选错 sweep 方向） | P2 | PlaneKnownIssues.md | 未确认修复 |
| Plane Set Region 冷启动：iPad 打开 `x² + y² < 1` 约 2886 ms；打开后 pan / zoom 基本可用 | P1 | 2026-08-26 iPad 实机复测 | 未解决，待设备复测与阶段 trace |
| MathInput 数字编辑：package 回归测试已通过，但现有公式数字编辑仍需 iPad 实机确认 | P1 | 2026-08-26 数字编辑回归追踪 | 设备验证未完成 |

## SamplingEngine

| 问题 | 优先级 | 来源 | 状态 |
|------|--------|------|------|
| `CurveSampleResult` 是有序样本列表而非分段曲线拓扑，无法自身证明整条曲线 | — | Phase6_5SamplingReliability.md | 已记录为已知限制 |
| `sin(100x)` 8 样本预算 → Warning/conditional；`tan(x)` 奇异性不可静默标记 validated；`sqrt(x²-y²)` 无效区域不虚构 | — | Phase6_5SamplingReliability.md | 审计结论，修复策略未定 |
| 2D 采样资产仍在 MathCore 单 target 内，未提取到 SamplingEngine（Phase 2A 待做） | — | GeometryKernel/Architecture.md | 规划中 |
| 无全局默认采样策略（证据不足），Plane 存在多条采样路径待收敛 | — | plot-sampling 冻结文档 | 规划中 |

## 文档与工程一致性

| 问题 | 优先级 | 来源 | 状态 |
|------|--------|------|------|
| `EMathicaWorkspaceKit` README 列 4 个依赖，Package.swift 实际声明 9 个（含 GeometryCore、SamplingEngine、CommandKit、FormulaDisplayKit、FormulaKeyboardKit） | — | 包 README vs Package.swift | 文档未同步 |
| `EMathicaMathCore` README 所列子模块（SamplingCore/SemanticCore/SpaceMathCore/Viewport）与磁盘 Sources 目录不完全一致 | — | 包 README vs 磁盘 | 文档未同步 |
| `EMathicaMathInputUI` 是占位 target（仅 Placeholder.swift），无真实 SwiftUI 键盘 surface | — | MathInputKit README | 已知占位 |
| `Documentation/3DGeometryKernel/*` 已被 `Documentation/GeometryKernel/*` 取代，但文件仍在（历史证据） | — | 架构文档 | 保留，勿当权威 |
| 顶层 `Documentation/` 存在旧目录（Architecture/Archive/Design/GeometryKernel/3DGeometryKernel）与新的 Modules/Knowledge/AI 结构并存 | — | 本审计 | 重复记录见 AuditReport，勿删除 |

## 结构性问题（设计缺陷，非一次性 Bug）

| 问题 | 说明 |
|------|------|
| `GraphCommandBackend` 直接拥有 `GraphIntentSampler2D` | CommandKit 不应拥有采样实现；规划移入集成包 |
| `CreatedObject` 字符串元数据不能无损编码类型化几何记录 | 规划增加 versioned neutral artifact envelope |
| `MathObject` 混合数学/文档/表现状态；`GeometryDefinition` 混合 2D 锚点与数值 3D 视图值 | 规划迁移为类型化版本化工件 |
| 全局 `DependencyGraph` 是空占位；Plane 用 switch 扫描依赖 | 规划在 GeometryCore 实现真实 typed DAG |
| Space `WorldPoint3D`/`Vector3D` 数值视图类型与符号 GeometryCore 类型存在名称冲突风险 | 规划兼容性改名窗口 |
