# ArtisticModeling — Development

本文件按 Phase 整理 ArtisticModeling 模块的发展历程与计划。当前证据显示：模块处于初期包骨架与契约阶段（Developing），目标阶段（Phase 4 Artistic Sampling）依赖前置阶段通过。仅记录证据支持的阶段事实，证据未覆盖处标注 Unknown。

# Phase 初期包骨架与契约

```yaml
roadmap:
  # Source status is Developing; no normalization is applied.
  id: artistic-modeling.package-contract
  name: ArtisticSampling package skeleton and contract
  order: 10
  status: Developing
  current: true
  next_action: 对现有包骨架与契约进行成熟度审计，补齐与验证采样、溯源契约的衔接。
  steps:
    - id: artistic-modeling.package-contract.skeleton
      name: ArtisticSampling package skeleton and core contracts
      order: 10
      status: Developing
      current: true
```

Status: Developing
Goal: 建立 ArtisticSampling 独立包的骨架与核心契约，为后续艺术采样能力提供稳定的接口边界。
Implementation:
- EMathicaArtisticSampling 包已建立：ArtisticContracts（艺术契约）、CurveArtisticSampling（风格化曲线采样）、AnimationFoundation（动画基础）。
- 测试目录已建立：CurveArtisticTests、SurfacePatternTests。
- EMathicaMathematicalBrushKit 与 EMathicaModelingCore 包亦存在（成熟度待审计）。
Validation:
- 包与测试目录存在，结构已落地。
- 包成熟度与契约完备性尚未经完整审计（Unknown）。
Known Issues:
- 暂无已确认的缺陷记录（Unknown）。
- "消费 validated samples、输出可溯源"的完整契约是否已满足，尚未验证（Unknown）。
Next Step: 对现有包骨架与契约进行成熟度审计，补齐与验证采样、溯源契约的衔接。

# Phase 2 生产门

```yaml
roadmap:
  id: artistic-modeling.production-gate
  name: Mathematical sampling and artifact production gate
  order: 20
  status: Planned
  current: false
  next_action: 规划生产门的具体验收标准，作为 Phase 4 的前提之一。
  steps:
    - id: artistic-modeling.production-gate.acceptance-criteria
      name: Production gate acceptance criteria
      order: 10
      status: Planned
      current: false
```

Status: Planned
Goal: 建立数学采样/工件生产的质量门（Production Gate），作为后续阶段的前置条件。
Implementation: 尚未开展（Unknown）。
Validation: 未开展（Unknown）。
Known Issues: 无（Unknown）。
Next Step: 规划生产门的具体验收标准，作为 Phase 4 的前提之一。

# Phase 3 标准渲染

```yaml
roadmap:
  id: artistic-modeling.standard-rendering
  name: Standard rendering
  order: 30
  status: Planned
  current: false
  steps:
    - id: artistic-modeling.standard-rendering.pipeline
      name: Standard rendering pipeline
      order: 10
      status: Planned
      current: false
```

Status: Planned
Goal: 标准渲染（Standard Rendering）链路通过，为艺术变换提供可靠的基准呈现。
Implementation: 尚未开展（Unknown）。
Validation: 未开展（Unknown）。
Known Issues: 无（Unknown）。
Next Step: 标准渲染链路验证通过后，进入 Phase 4 规划。

# Phase 4 Artistic Sampling

```yaml
roadmap:
  id: artistic-modeling.artistic-sampling
  name: Artistic Sampling
  order: 40
  status: Planned
  current: false
  steps:
    - id: artistic-modeling.artistic-sampling.artistic-primitives
      name: Validated-sample artistic primitives
      order: 10
      status: Planned
      current: false
    - id: artistic-modeling.artistic-sampling.traceability-contract
      name: Source artifact and sampling certificate traceability
      order: 20
      status: Planned
      current: false
```

Status: Planned
Goal: 实现艺术采样：消费 validated mathematical samples，产生带属性艺术基元（粒子分布、风格化曲线、曲率驱动放置等），并保证数学视图/艺术视图可区分、可逆、可溯源。
Implementation:
- 尚未开始；前提是 Phase 2 生产门与 Phase 3 标准渲染通过。
Validation: 未开展（Unknown）。
Known Issues: 无（Unknown）。
Next Step:
- 在 Phase 2、Phase 3 通过后启动。
- 明确"每个输出记录源工件与 revision、源采样证书、艺术策略 ID/版本、seed、参数、是否艺术变换过"的契约落地。
