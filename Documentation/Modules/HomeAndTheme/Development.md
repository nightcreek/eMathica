# HomeAndTheme — Development

按阶段整理的开发历程。阶段名以证据为准，未来计划单独列出并标记为 Planned。

## 阶段总览

- Phase 0 首页基础（Completed）
- Phase 1 HomeFeature package 迁移（Completed）
- Phase Home-Module-Carousel-1 空间化 Carousel（Completed）
- Phase HomeGallery 细化（Planned）

# Phase 0 首页基础

```yaml
roadmap:
  id: home-and-theme.home-foundation
  name: Home foundation
  order: 10
  status: Completed
  current: false
  steps:
    - id: home-and-theme.home-foundation.core-components
      name: Home core components and state
      order: 10
      status: Completed
      current: false
    - id: home-and-theme.home-foundation.interaction-language
      name: Home interaction language
      order: 20
      status: Completed
      current: false
    - id: home-and-theme.home-foundation.theme-foundation
      name: Theme foundation
      order: 30
      status: Completed
      current: false
```

Status: Completed
Goal: 建立以作品为中心的首页浏览与进入体验。
Implementation:
- 首页核心组件与状态落地：`CoreHomeView`、`HomeModuleCatalog`、`CoreHomeState`、`HomeFeatureActions` 等。
- 交互遵循单击预览 / 双击进入 / 长按管理。
- 主题基座由 `EMathicaThemeKit` 提供。
Validation:
- 首页主链路可用。
- 设计与交互依据 HomeGalleryUIDesign.md 与 UIInteractionLanguage.md 固化。
Known Issues:
- 首页仍依附 app target，尚未 package 化。
Next Step:
- HomeFeature package 迁移。

# Phase 1 HomeFeature package 迁移

```yaml
roadmap:
  id: home-and-theme.home-feature-package
  name: HomeFeature package migration
  order: 20
  status: Completed
  current: false
  steps:
    - id: home-and-theme.home-feature-package.package-boundary
      name: HomeFeature package boundary
      order: 10
      status: Completed
      current: false
    - id: home-and-theme.home-feature-package.package-backed-screen
      name: Package-backed home screen
      order: 20
      status: Completed
      current: false
```

Status: Completed
Goal: 将首页 UI、state、layout、visual shell 与 action bridge 收敛进独立包 `EMathicaHomeFeature`。
Implementation:
- `EMathicaHomeFeature` 承接 Home UI / Home state / layout / visual shell / action bridge。
- 首页切换为 package-backed 主屏幕（eMathica/STATUS.md 确认 HomeFeature package 化完成）。
Validation:
- `SharedLibraries/EMathicaHomeFeature`: `swift test` 通过。
- `eMathica`: `xcodebuild` 通过；资源冲突清理完成，App 构建恢复正常。
Known Issues:
- 无。
Next Step:
- 空间化 Module Carousel。

# Phase Home-Module-Carousel-1 空间化 Carousel

```yaml
roadmap:
  id: home-and-theme.module-carousel
  name: Home Module Carousel spatialization
  order: 30
  status: Completed
  current: false
  steps:
    - id: home-and-theme.module-carousel.infinite-loop
      name: Infinite loop and circular distance
      order: 10
      status: Completed
      current: false
    - id: home-and-theme.module-carousel.distance-effects
      name: Distance-aware scale, opacity, and blur
      order: 20
      status: Completed
      current: false
    - id: home-and-theme.module-carousel.snap-position
      name: Spring snap positioning
      order: 30
      status: Completed
      current: false
    - id: home-and-theme.module-carousel.immersive-background
      name: Immersive background treatment
      order: 40
      status: Completed
      current: false
    - id: home-and-theme.module-carousel.continuous-animation
      name: Continuous spatial animation
      order: 50
      status: Completed
      current: false
    - id: home-and-theme.module-carousel.gesture-language
      name: Unified gesture language
      order: 60
      status: Completed
      current: false
```

Status: Completed
Goal: 以空间化方式呈现模块轮播，形成沉浸、连续的浏览体验。
Implementation:
- 无限循环：`circularDistance` 计算循环距离。
- 距离感知：scale / opacity / blur 随距离变化。
- 吸附落位：spring 吸附。
- 背景沉浸：选中作品 Gaussian Blur 作背景。
- 空间连续动画：缩放/移动/模糊/透明度连续过渡，避免突然跳转。
- 统一手势语义：单击预览 / 双击进入 / 长按管理 / 拖动浏览 / 双指空间调整。
- 去卡片化布局：Preview Image / Title / Metadata 上下排列，无外框卡片。
Validation:
- Phase Home-Module-Carousel-1 于 2026-08-18 完成。
Known Issues:
- 无。
Next Step:
- HomeGallery 细化（Planned）。

# Phase HomeGallery 细化

```yaml
roadmap:
  id: home-and-theme.home-gallery
  name: HomeGallery refinement
  order: 40
  status: Planned
  current: false
  next: true
  next_action: 按产品优先级启动细化项。
  steps:
    - id: home-and-theme.home-gallery.category-folder-separation
      name: Category filter and User Folder separation
      order: 10
      status: Planned
      current: false
    - id: home-and-theme.home-gallery.preview-assets
      name: Polymorphic preview assets
      order: 20
      status: Planned
      current: false
    - id: home-and-theme.home-gallery.interaction-tuning
      name: Interaction and animation tuning
      order: 30
      status: Planned
      current: false
```

Status: Planned
Goal: 在已完成的空间化 Carousel 基础上细化首页画廊体验。
Implementation:
- 规划方向包括 Category Filter 与 User Folder 分离的落实。
- Preview 资产多态（preview.png → 2x / animation / 3d）。
- 交互与动画调优。
Validation:
- Unknown（尚未实施）。
Known Issues:
- 无（规划阶段）。
Next Step:
- 按产品优先级启动细化项。
