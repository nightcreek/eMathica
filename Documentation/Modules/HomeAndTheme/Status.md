---
module: HomeAndTheme
category: UI
status: Completed
progress: 90
priority: Medium
dependencies:
  - DocumentAndExport
  - WorkspaceInfrastructure
---

## Current Stage:

HomeAndTheme 处于 Completed 阶段。

progress 为估算值 90：首页已完成 package 化收口与空间化 Carousel，主题基座稳定；剩余为 HomeGallery 细化类增量，不再属于主链路建设，故标记为 Completed 而非继续推进。

首页主链路（浏览 → 预览 → 进入）已闭环，视觉语言与交互语义由文档固化。

空间化 Carousel 与统一手势语义共同构成当前首页的交互基线。

## Completed:

- Phase 0 首页基础：首页主链路可用（CoreHomeView、HomeModuleCatalog、CoreHomeState、HomeFeatureActions 等）。
- Phase 1 HomeFeature package 迁移（完成）：首页切换为 `EMathicaHomeFeature` package-backed（eMathica/STATUS.md 确认 HomeFeature package 化完成，`swift test` 通过）。
- Phase Home-Module-Carousel-1 空间化 Carousel（完成，2026-08-18）：无限循环（circularDistance）、scale/opacity/blur 距离感知、spring 吸附。
- 主题基座：`EMathicaThemeKit` 提供 `ColorToken`、`GlassComponents`、`LiquidGlassButton/Panel` 等（首页与工作区共用）。
- 设计文档：HomeGalleryUIDesign.md 与 UIInteractionLanguage.md 固化交互与视觉语言。

## Developing:

- 无主链路开发项。
- HomeGallery 细化为后续增量方向，未启动。

## Blocked:

- 无阻塞项。

## Next:

- HomeGallery 细化（Planned）：统一手势语义的打磨、空间连续动画调优。
- Preview 资产多态（Planned）：在 `preview.png` 基础上规划 2x / animation / 3d 形态。
- 保持 HomeFeature package API 收口，不回滚到 app target。
- 首页与工作区共用 `EMathicaThemeKit` 主题基座，后续主题演进需保持单源。
