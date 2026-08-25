# HomeAndTheme — Design

## Purpose

HomeAndTheme 涵盖首页（Home）与主题（Theme）两条线：首页负责"作品即入口"的浏览与进入体验；主题负责视觉语言与组件基座（ColorToken、玻璃质感组件）。

核心意图是让用户以作品为中心、以最少的认知与操作距离进入工作，而不是面对文件列表。设计依据见 Documentation/Design/HomeGalleryUIDesign.md 与 UIInteractionLanguage.md。

## Product Goal

首页呈现作品而非文件信息：预览图、标题、元数据以内容为主角，交互遵循 Preview > Open > Manage 的优先级——先预览，再进入，管理操作退居其次。

视觉语言采用 Apple Gallery/Finder 风格 + 液态玻璃（Liquid Glass）质感，形成沉浸、连续、不突兀的空间体验。首页保持 package 收口（`EMathicaHomeFeature`），不回滚到 app target。

## Core Concept

- 作品为主角，而非文件信息：预览图主导内容呈现，标题与元数据为辅，避免文件系统式的信息堆叠。
- Preview > Open > Manage 交互优先级：单击预览、双击进入、长按管理，分层表达意图强度。
- 统一手势语义：单击预览 / 双击进入 / 长按管理 / 拖动浏览 / 双指空间调整，手势与语义一一对应，形成可学习的心智模型。
- 去卡片化：Preview Image / Title / Metadata 上下排列，无外框卡片，弱化"容器"强调"内容"。
- 空间连续动画：缩放 / 移动 / 模糊 / 透明度连续过渡，避免状态跳变。

## Architecture Idea

首页已 package-backed（`EMathicaHomeFeature`），核心组件包括 `CoreHomeView`、`HomeModuleCatalog`、`ModuleCarouselView`、`GalleryDrawerView`、`ProjectGalleryItemView`、`CoreHomeState`、`HomeFeatureActions` 等。

主题基座由 `EMathicaThemeKit` 提供：`ColorToken`、`GlassComponents`、`LiquidGlassButton/Panel` 等，首页与工作区共用同一视觉语言。

模块 Carousel 采用空间化呈现：

- `circularDistance` 计算循环距离，实现无限循环。
- scale / opacity / blur 随距离感知变化。
- spring 吸附完成落位。
- 选中作品的 Gaussian Blur 作为背景，形成沉浸层次。

## Architecture Idea (continued)

信息架构上，Category Filter 与 User Folder 分离，避免过滤与用户自定义组织互相污染。

Preview 资产采用多态设计：`preview.png` 为基座，后续规划 2x / animation / 3d 形态，预览能力随资产形态扩展。

交互优先级与动画原则记录于 UIInteractionLanguage.md 与 HomeGalleryUIDesign.md，作为长期行为约定。

## Design Constraints

- 交互必须与统一手势语义一致，不得为单次需求引入新的手势歧义。
- 动画必须空间连续（缩放/移动/模糊/透明度），避免突然跳转。
- 内容层级必须让作品占主导，文件信息退居其次。
- 主题与组件以 `EMathicaThemeKit` 为唯一基座，首页不复制主题实现。
- 首页保持 package 收口（`EMathicaHomeFeature`），不回滚到 app target。
- 本设计不涉及具体 Bug、临时实现细节或单次修改记录。
