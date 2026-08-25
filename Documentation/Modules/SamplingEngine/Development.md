# SamplingEngine — Development

# Phase 6.5 — 采样可靠性审计

```yaml
roadmap:
  id: sampling-engine.phase-6-5-reliability-audit
  name: Phase 6.5 sampling reliability audit
  order: 10
  status: Completed
  current: false
  steps:
    - id: sampling-engine.phase-6-5-reliability-audit.quality-gate
      name: SamplingQualityGate and evidence certificates
      order: 10
      status: Completed
      current: false
```

Status: Completed
Goal: 审计采样输出的数学诚实性：不得伪造成功、不得虚构样本、不得跨无效区域。
Implementation: 强化/落地 SamplingQualityGate——未解决/无效/拓扑/超预算一律判 failed；
输出携带证据与证书（策略版本、预算、分析状态），使失败与降级可追溯。
Validation:
- sin(100x) 在 8 样本预算下 → Warning/conditional，不静默通过；
- tan(x) 奇异性 → 不静默 validated（不声称已验证）；
- sqrt(x²-y²) 无效区域 → 不虚构样本。
Known Issues: CurveSampleResult 目前是有序样本列表而非分段曲线拓扑，为已知限制
（拓扑信息缺失，不冒充已解决）。
Next Step: 完成架构级 Phase 2 提取与契约（Phase 2A）。

# Phase 2A — 包提取与契约

```yaml
roadmap:
  id: sampling-engine.phase-2a-package-contract
  name: Phase 2A package extraction and contract
  order: 20
  status: Planned
  current: false
  steps:
    - id: sampling-engine.phase-2a-package-contract.extraction
      name: History-preserving 2D asset extraction
      order: 10
      status: Planned
      current: false
    - id: sampling-engine.phase-2a-package-contract.contract
      name: Sampling engine contract surface
      order: 20
      status: Planned
      current: false
    - id: sampling-engine.phase-2a-package-contract.quality-gate
      name: Production gate and deterministic validation
      order: 30
      status: Planned
      current: false
```

Status: Planned（架构主线）
Goal: 建立 `EMathicaSamplingEngine` 完整契约面：
- PreparedSamplingProblem、SamplingRequest；
- profiles 与预算、取消；
- 策略标识与版本、样本有效性；
- 曲线与曲面样本属性、SamplingCertificate；
- 分析状态/provenance 与保留域证据、确定性哈希；
- 当前 SampleSet2D 兼容适配器。
Implementation: 规划中；
- 从 MathCore 以保留历史的文件移动提取 2D SamplingCore 资产，不复制算法体；
- legacy 兼容移出 MathCore 与 SamplingEngine；
- 生产默认行为不变直至质量门通过；MathCore 不得反向委托 SamplingEngine。
Validation: 按 Roadmap.md Phase 2 生产门（Gate C 曲线）：
- 无跨已知排除区的连接；
- prepared 表达式不能抹掉源域空洞或条件；
- 部分/不支持分析显式降级证据；
- 固定 feature-recall 与 branch-error 阈值；
- 预算/取消确定性；
- Plane 关键回归通过；未解析区间被报告。
Known Issues: 规划阶段。
Next Step: Phase 2B（曲线采样）→ 2C（曲面）→ 2D（隐式）→ 2E（传统几何采样）→ 2F（验证框架）。

# Phase 2B–2F — 采样能力与验证

```yaml
roadmap:
  id: sampling-engine.phase-2b-2f-capabilities-validation
  name: Phase 2B–2F sampling capabilities and validation
  order: 30
  status: Planned
  current: false
  next: true
  steps:
    - id: sampling-engine.phase-2b-2f-capabilities-validation.curves
      name: Curve sampling capability families
      order: 10
      status: Planned
      current: false
    - id: sampling-engine.phase-2b-2f-capabilities-validation.surfaces
      name: Surface and implicit geometry sampling
      order: 20
      status: Planned
      current: false
    - id: sampling-engine.phase-2b-2f-capabilities-validation.validation
      name: Sampling validation framework
      order: 30
      status: Planned
      current: false
```

Status: Planned
Goal: 曲线（显式/参数/极坐标/圆锥/分段）、参数与显式曲面、隐式几何、
传统几何采样器（无限线/面裁剪、圆/圆锥细分、多边形/多面体三角化、球/柱/锥、Bezier 细分）
与验证框架（版本化 case、版本化分析 provider/provenance、源 vs prepared 表达式 fixture、
保留域与排除检查、参考/oracle 版本、确定性 JSONL、feature recall、分支感知误差、
不连续性安全、求值计数、缩放稳定、拓扑与接缝度量、时间稳定、内存与取消、未解析域报告）。
Implementation: 规划中；策略族包括 uniform baseline、screen-initial baseline、
adaptive chord error、多信号细化、解析奇异性/域提示、导数/曲率证据、分支分段、
周期闭合、确定性预算调度等；不宣称通用有限探测能检测所有高频特征。
Validation: 按 Roadmap.md 各子阶段退出门与 Gate P（曲面：无裂纹/T 型接缝、
解析导数记录条件与数值回退、退化 patch 不得伪造有效三角形）、Gate I（隐式：
参考 marching 行为确定性、不确定单元不得声明为空）。
Known Issues: 规划阶段。
Next Step: Phase 2 退出门（每表示至少一个生产批准策略族；证据与局限文档化；
Artistic Sampling 保持未交付）后进入 Phase 3 渲染集成。
