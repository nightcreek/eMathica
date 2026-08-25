# MathEngine — Development

# Phase 0 — 仓库/能力审计

```yaml
roadmap:
  id: math-engine.capability-audit
  name: Repository and capability audit
  order: 10
  status: Completed
  current: false
  steps:
    - id: math-engine.capability-audit.inventory
      name: MathCore capability inventory
      order: 10
      status: Completed
      current: false
```

Status: Completed
Goal: 盘点 MathCore 现有能力与仓库结构，为迁移与稳定化建立基线，
避免在未知能力上做架构假设。
Implementation: 完成仓库与能力审计：
- 精确算术（整数/有理数/小数）；
- CAS 能力（求值/化简/求解/微分）；
- GraphIntent 与 2D SamplingCore；
- CoordinateTransform 等资产清单与代码归属。
Validation: 审计结论形成后续 Phase 的输入依据；审计期间未变更生产源码。
Known Issues: Unknown。
Next Step: 依据审计基线进入 Phase 1 HomeFeature 迁移。

# Phase 1 — HomeFeature 迁移

```yaml
roadmap:
  id: math-engine.home-feature-migration
  name: HomeFeature migration
  order: 20
  status: Completed
  current: false
  next: true
  steps:
    - id: math-engine.home-feature-migration.stability
      name: MathCore-backed HomeFeature stability
      order: 10
      status: Completed
      current: false
```

Status: Completed
Goal: 将 HomeFeature 依赖迁移/稳定于 MathCore 之上，验证包可被上层独立消费。
Implementation: 完成 HomeFeature 迁移，确认 MathCore 作为基础包的可消费性与构建稳定性。
Validation: 迁移后构建与既有回归测试通过。
Known Issues: Unknown。
Next Step: 进入 Phase 2 Plane 稳定化。

# Phase 2 — Plane 稳定化

```yaml
roadmap:
  id: math-engine.plane-stabilization
  name: Plane stabilization
  order: 30
  status: Implementing
  current: true
  steps:
    - id: math-engine.plane-stabilization.graph-intent
      name: GraphIntent classification paths
      order: 10
      status: Implementing
      current: true
    - id: math-engine.plane-stabilization.cas
      name: CAS evaluation and exact arithmetic paths
      order: 20
      status: Implementing
      current: true
    - id: math-engine.plane-stabilization.assumptions
      name: Assumptions and conditional results
      order: 30
      status: Implementing
      current: true
```

Status: Implementing（Active）
Goal: 稳定 Plane 计算路径，使 GraphIntent 分类、CAS 求值与精确算术
在 Plane 场景下可靠一致。
Implementation: 进行中，覆盖：
- GraphIntent 各类：显式/隐式/参数/极坐标/点/圆/圆锥/分段；
- CAS 求值/化简/求解/微分路径；
- assumptions 与条件结果处理。
Validation: 以 Plane 行为回归与精确性校验为准；具体度量阈值 Unknown。
Known Issues: Unknown。
Next Step: 完成 Plane 稳定化后冻结 Math Analysis 契约（Phase 1.5）。

# Phase 1.5 — Math Analysis 契约

```yaml
roadmap:
  id: math-engine.math-analysis-contract
  name: Math Analysis contract
  order: 40
  status: Planned
  current: false
  next: true
  steps:
    - id: math-engine.math-analysis-contract.freeze
      name: ExpressionAnalysisProvider contract freeze
      order: 10
      status: Planned
      current: false
    - id: math-engine.math-analysis-contract.domain-preservation
      name: Domain-preserving analysis adapter
      order: 20
      status: Planned
      current: false
    - id: math-engine.math-analysis-contract.fixtures
      name: Contract fixtures and mock provider validation
      order: 30
      status: Planned
      current: false
```

Status: Planned
Goal: 将 MathCore 现有有界能力封装为面向采样的受控分析服务
（ExpressionAnalysisProvider），不新增 Geometry/Sampling 知识到 MathCore。
Implementation: 规划中；依据 GeometryKernel/Roadmap.md：
- 1.5A 契约冻结：请求变量/假设/能力与预算、取消、prepared 表达式与等价证据、
  源域证据与完整性状态、导数证据（带条件）、奇异性与正则性证据、
  proven/conditional/partial/unchanged/unsupported/invalid 状态、
  provider ID/版本与确定性 provenance；
- 1.5B 域保持适配：源表达式保持权威，优化后的求值表达式
  仅在记录的等价范围内使用；
- 1.5C 契约校验：域保持 fixture 与 mock provider 确定性驱动 SamplingEngine 测试。
Validation: 计划以域保持 fixture（如 `(x²-1)/(x-1)` 保留 `x≠1`、
`sqrt(x-1)` 保留 `x≥1`）、几何无关性检查与 mock provider 测试为准。
Known Issues: 规划阶段，风险未定。
Next Step: 契约冻结后供 SamplingEngine 消费；
随后推进 MathObject 混合模型迁移与 2D SamplingCore 提取（Phase 2A）。
