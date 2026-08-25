# PlaneCalculator — Development

按 Phase 整理的开发记录；仅记录有证据的阶段。未来计划单独列出并标 Planned。

# Phase 0 仓库/能力审计

```yaml
roadmap:
  id: plane-calculator.repository-audit
  name: Repository and capability audit
  order: 10
  status: Completed
  current: false
  steps:
    - id: plane-calculator.repository-audit.baseline
      name: Plane repository and capability baseline
      order: 10
      status: Completed
      current: false
```

Status: Completed
Goal: 审计 Plane 仓库结构与既有能力边界，为后续迁移建立基线。
Implementation: 完成仓库/能力审计，产出架构审计依据，作为 PlaneRenderScene 等后续设计的基础。
Validation: Unknown（审计文档为设计与迁移决策提供依据）。
Known Issues: Unknown
Next Step: 进入 Phase 1 HomeFeature 迁移。

# Phase 1 HomeFeature 迁移

```yaml
roadmap:
  id: plane-calculator.home-feature-migration
  name: HomeFeature migration
  order: 20
  status: Completed
  current: false
  next: true
  steps:
    - id: plane-calculator.home-feature-migration.package
      name: HomeFeature migration
      order: 10
      status: Completed
      current: false
```

Status: Completed
Goal: 完成 Home 相关功能迁移，为 Plane 主开发铺路。
Implementation: 完成 HomeFeature 迁移。
Validation: Unknown
Known Issues: Unknown
Next Step: 进入 Phase 2 Plane 稳定化与回归覆盖。

# Phase 2 Plane 稳定化与回归覆盖

```yaml
roadmap:
  id: plane-calculator.plane-stabilization
  name: Plane stabilization and regression coverage
  order: 30
  status: Implementing
  current: true
  next_action: 修复上述 P1 问题；推进 PlaneRenderScene 阶段化落地。
  steps:
    - id: plane-calculator.plane-stabilization.main-loop
      name: Plane MVP main loop stabilization
      order: 10
      status: Implementing
      current: true
```

Status: Implementing
Goal: 稳定化 Plane 主闭环并建立回归覆盖；当前主开发模块。
Implementation: 围绕 MVP 主闭环（输入 → 草稿预览 → 提交对象 → 几何对象点/线/圆/弧 → 构造（交点/中点/平行/垂直）→ 选择/拖动/删除 → 保存 preview.png → 首页缩略图 → 重开恢复）开展稳定化与回归覆盖。
Validation: MVP 主闭环测试通过（2026-06 文档）。WorkspaceKit 测试上下文使用 PlaneGeometryStubs 导致 11 个测试失败（详见 Workspace 模块文档）。
Known Issues:
- 函数命名双路径（Path 1/Path 2）未统一，P1。
- 删除源对象依赖策略未冻结，P1。
- 输入栏创建/编辑模式不可区分，P1。
- 提交错误不可见，P1。
- macOS 键盘捕获缺失，P1。
Next Step: 修复上述 P1 问题；推进 PlaneRenderScene 阶段化落地。

# 2026-06 能力差距审计（历史快照）

```yaml
roadmap:
  # Historical snapshot; current remains false by explicit document label.
  id: plane-calculator.2026-06-capability-audit
  name: 2026-06 capability gap audit snapshot
  order: 40
  status: Completed
  current: false
  steps:
    - id: plane-calculator.2026-06-capability-audit.baseline
      name: GeoGebra comparison and regression baseline
      order: 10
      status: Completed
      current: false
```

Status: Completed
Goal: 记录 2026-06 与 GeoGebra 对标的能力完成度基线，作为后续扩展优先级依据。
Implementation: 2026-06-16 合并审计（PlaneMVPRegressionReport / PlaneUIPolishAudit / PlaneCompactLayoutAudit / PlaneCalculatorGapAudit / FunctionNamingIsolatedAudit / DeleteSourceObjectDependencyPolicy），完成 Plane vs GeoGebra 能力对标与主闭环回归验证。
Validation: 主闭环回归通过（PlaneFunctionPreviewConsistencyTests、PlaneObjectNamingServiceTests、ProjectPreviewRendererTests、PlaneToolingTests、eMathicaUITestsLaunchTests）。
Known Issues: 该快照完成度估算（vs GeoGebra 整体约 50%）：几何对象 ~55%、几何构造 ~45%、动态几何 ~60%、函数绘图 ~70%、CAS/代数 ~30%、输入系统 ~65%、对象面板 ~35%、导出 ~25%。数据为 2026-06 快照，可能已过时。
Next Step: 快照已归档（`Documentation/Archive/Plane/`）；后续扩展按该基线优先级推进。

# PlaneRenderScene 迁移（未来计划）

```yaml
roadmap:
  id: plane-calculator.plane-render-scene
  name: PlaneRenderScene migration
  order: 50
  status: Planned
  current: false
  next: true
  steps:
    - id: plane-calculator.plane-render-scene.adapter
      name: Renderer-independent scene adapter
      order: 10
      status: Planned
      current: false
    - id: plane-calculator.plane-render-scene.output-parity
      name: Canvas and export parity stages
      order: 20
      status: Planned
      current: false
```

Status: Planned
Goal: 引入渲染器无关的 PlaneRenderScene，收敛采样输出到统一场景。
Implementation: 按 Phase 0 契约冻结 → 1 适配器双轨 → 2 Canvas 消费 → 3 预览/PNG 对等 → 4 SVG → 5 动画帧推进；任何阶段不引入新采样算法。
Validation: 各阶段设 parity 验收门（同一场景在 live Canvas 与 Core Graphics 等目标输出等价；语义与遗留公式无几何回归、无陈旧对象复用、无视口不匹配）。
Known Issues: Unknown
Next Step: 待 Phase 2 稳定化取得进展后启动。

# 功能扩展（未来计划）

```yaml
roadmap:
  id: plane-calculator.feature-expansion
  name: Feature expansion
  order: 60
  status: Planned
  current: false
  steps:
    - id: plane-calculator.feature-expansion.geometry-tools
      name: Additional geometry and region tools
      order: 10
      status: Planned
      current: false
    - id: plane-calculator.feature-expansion.styles-animation-export
      name: Styles, animation, and export expansion
      order: 20
      status: Planned
      current: false
```

Status: Planned
Goal: 补齐 GeoGebra 对标差距与长期能力。
Implementation: 椭圆/抛物线/双曲线/向量/多边形工具、区域填色、样式、动画、导出。
Validation: Unknown
Known Issues: Unknown
Next Step: 依据 2026-06 差距审计的优先级推进。
