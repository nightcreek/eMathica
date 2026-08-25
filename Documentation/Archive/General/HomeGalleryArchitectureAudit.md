# eMathica Home Gallery 架构审计

> 纯代码架构审计，不涉及 UI 实现。
> 目标：梳理当前 Home 模块架构，对照 `HomeGalleryUIDesign.md` 与 `UIInteractionLanguage.md`，给出迁移规划。

审计日期：2026-08-16

---

## 0. 结论摘要

| 审计项 | 现状 | 结论 |
| - | - | - |
| Gallery 展示 | 网格卡片（带外框/背景） | 与设计 5.1「去除卡片」冲突 |
| 单击行为 | 直接打开计算器 | 与设计 9「单击预览」冲突 |
| Preview Mode | 不存在 | 需要新增状态 + 视图 + 交互 |
| Management Mode | 有「选择」模式（按钮入口），无长按 | 半满足，需长按入口与文件夹操作 |
| Project Preview Asset | 已有 `preview.png`（单文件，无抽象层） | 已具备基础，缺抽象与锁定封面 |
| User Folder / Tags | 不存在 | 需要数据模型扩展 |
| Module Carousel | 横向卡片轮播 + `1/7` 分页提示 | 与设计 13「禁止分页提示 / Cover Flow」冲突 |

---

## 1. 当前架构图

### 1.1 包/层结构

```
┌──────────────────────────────────────────────────────────┐
│  App Shell  (eMathica/eMathica)                          │
│  ├─ App/AppRootView.swift        主页/工作区切换宿主        │
│  ├─ App/AppNavigationState.swift 全局路由 + notebook session│
│  ├─ App/AppRoute.swift           .home | .workspace        │
│  ├─ Services/LocalProjectStore.swift   磁盘持久化 + preview│
│  ├─ Services/NotebookProjectStore.swift                    │
│  ├─ CoreHome/Preview/ProjectPreviewRenderer.swift 预览渲染  │
│  ├─ CoreHome/Preview/*            导出/渲染基础设施         │
│  ├─ CoreHome/Mocks/HomeMockProjectStore.swift              │
│  └─ CalculatorModules/CalculatorModuleRegistry.swift 模块目录│
├──────────────────────────────────────────────────────────┤
│  EMathicaHomeFeature (SharedLibraries)   ← 主页主体         │
│  ├─ CoreHomeView.swift            主页入口                 │
│  ├─ State/CoreHomeState.swift     ViewModel                 │
│  ├─ State/CoreHomeUIState.swift   UI 状态（可 Codable）     │
│  ├─ Bridge/HomeFeatureActions.swift  AppShell 动作桥        │
│  ├─ Layout/*                      响应式布局                 │
│  ├─ Components/*                  Gallery/创建组件           │
│  ├─ Preview/*                     缩略图展示层               │
│  └─ Hero|Background|Launch/*      视觉外壳                  │
├──────────────────────────────────────────────────────────┤
│  EMathicaDocumentKit    项目模型 / Store 协议 / 包结构        │
│  EMathicaThemeKit       玻璃组件 / ColorToken               │
│  EMathicaWorkspaceKit   CalculatorModuleType / ModuleIconView│
└──────────────────────────────────────────────────────────┘
```

### 1.2 主页渲染树

```
CoreHomeView
 └─ CoreHomeResponsiveContainer (按 sizeClass 分发)
    ├─ PadCoreHomeLayout
    │  ├─ CoreHeroBackgroundView
    │  ├─ CoreHeroHeaderView (标题 + 创建作品按钮)
    │  └─ GalleryDrawerView
    │     ├─ GalleryTopBar (GalleryTabBar 筛选 + 选择/搜索)
    │     ├─ [CalculatorModuleSidebarView]  (Pad 当前 showsSidebar=false)
    │     └─ RecentProjectsGridView → ProjectCardView → ProjectThumbnailView
    └─ PhoneCoreHomeLayout
       ├─ CoreHeroBackgroundView
       ├─ 标题 / 创建按钮 / 筛选 chips
       └─ LiquidGlassPanel「最近使用」→ ProjectCardView 网格
```

### 1.3 数据链路（问题 1 的回答）

```text
Project Model                     磁盘端
├─ ProjectMetadata (metadata.json, EMathicaDocumentKit/ProjectMetadata.swift)
├─ EMathicaDocument (document.json, 内容)
└─ preview.png (EMathicaPackageLayout.previewFileName)

        ↓ LocalProjectStore.listProjects()
        ↓ (扫描 Projects/*.emathica，按 updatedAt 倒序)

RecentProject  (EMathicaDocumentKit/RecentProject.swift)  展示模型
        ↓ CoreHomeState.reloadProjects()

CoreHomeState.projects   (@Observable ViewModel, EMathicaHomeFeature/State/CoreHomeState.swift)
        ↓ filteredProjects(): 模块过滤 + 标题搜索 + prefix(10)

CoreHomeView → CoreHomeResponsiveContainer
        ↓
PadCoreHomeLayout / PhoneCoreHomeLayout
        ↓
GalleryDrawerView → RecentProjectsGridView / phone 网格
        ↓
ProjectCardView
        ↓
ProjectThumbnailView (preview.png 异步加载，无图回退 ThumbnailShape)
```

**关键类/文件清单**

| 职责 | 文件 | 类型 |
| - | - | - |
| 主页入口 | `EMathicaHomeFeature/Sources/EMathicaHomeFeature/CoreHomeView.swift` | View |
| ViewModel | `.../State/CoreHomeState.swift` | @Observable class |
| UI 状态 | `.../State/CoreHomeUIState.swift` | struct (Codable) |
| 布局分派 | `.../Layout/CoreHomeResponsiveContainer.swift` | View |
| Pad 布局 | `.../Layout/PadCoreHomeLayout.swift` | View |
| Phone 布局 | `.../Layout/PhoneCoreHomeLayout.swift` | View |
| 抽屉画廊 | `.../Components/GalleryDrawerView.swift` | View |
| 卡片网格 | `.../Components/RecentProjectsGridView.swift` | View |
| 作品卡片 | `.../Components/ProjectCardView.swift` | View |
| 缩略图 | `.../Preview/ProjectThumbnailView.swift` | View |
| 缩略图种类 | `.../Preview/ProjectThumbnailKind.swift` | enum |
| 模块选择 | `.../Components/NewProjectTypePickerView.swift` | View (sheet) |
| 模块卡片 | `.../Components/NewProjectModuleCard.swift` | View |
| 动作桥 | `.../Bridge/HomeFeatureActions.swift` | struct |
| Store 协议 | `EMathicaDocumentKit/Sources/.../IO/ProjectStore.swift` | protocol |
| 磁盘实现 | `eMathica/eMathica/Services/LocalProjectStore.swift` | struct |
| 预览渲染 | `eMathica/eMathica/CoreHome/Preview/ProjectPreviewRenderer.swift` | enum |
| 全局路由 | `eMathica/eMathica/App/AppNavigationState.swift` + `AppRoute.swift` | class/enum |
| 模块目录 | `eMathica/eMathica/CalculatorModules/CalculatorModuleRegistry.swift` | enum |

---

## 2. 当前文件结构（问题 2、3 的回答）

### 2.1 `.emathica` 包结构

由 `EMathicaDocumentKit/Sources/EMathicaDocumentKit/Package/EMathicaPackageLayout.swift` 定义：

```
<UUID>.emathica/
├── metadata.json       项目元数据 (ProjectMetadata)
├── document.json       作品内容 (EMathicaDocument / MathObject 列表)
├── preview.png         预览图（有则显示，无则回退形状）
├── notebook.json       仅 Notebook 模块（可选）
├── assets/             Notebook 导入媒体（可选）
├── graphs/             预留
└── plugins/            预留
```

说明：

- 设计文档 6.1 提到 `project.json`，当前实现拆分为 `metadata.json` + `document.json`。命名不一致，不影响能力，但迁移时可考虑对齐或明确等价关系。
- `ProjectPackageStructure`（EMathicaDocumentKit）已声明 `projectJSONPath / assetsPath / previewPNGPath / notebookJSONPath / graphsPath / pluginsPath`，与实际包结构一致。

### 2.2 ProjectMetadata（EMathicaDocumentKit/ProjectMetadata.swift）

```text
id / title / moduleID / calculatorType
createdAt / updatedAt / version
previewImageName (默认 "preview.png")
```

### 2.3 RecentProject（展示模型，EMathicaDocumentKit/RecentProject.swift）

```text
id / title / moduleID / modifiedDateText
thumbnailKindRawValue / fileExtension / isSelected
```

注意：

- `modifiedDateText` 是预格式化的本地化字符串（DateTextFormatter），不适合做排序/比较。
- `thumbnailKindRawValue` 由 `LocalProjectStore.makeRecentProject` 恒为 `"formulaNotes"`，真实项目实际靠 preview.png。
- `isSelected` 是 UI 状态泄漏进模型（首页选择态应只在 UI 层）。

### 2.4 能力矩阵（问题 3 的回答）

| 能力 | 是否支持 | 现状 |
| - | - | - |
| 用户文件夹 | ❌ | 无任何 folder 概念（Home 侧 grep 无 folder/tag 代码） |
| 项目分类（Category） | ✅ | `GalleryFilter` enum 硬编码 + `moduleID` 过滤 |
| 标签 | ❌ | 无 tag 字段/索引 |
| 最近使用 | ✅ | `listProjects()` 按 updatedAt 倒序；`openProject` 会刷新 updatedAt |
| 更新时间 | ✅ | `ProjectMetadata.updatedAt` → `modifiedDateText` |

**Category Filter 与 User Folder 是否需要分离数据模型：是。**

- 当前 `GalleryFilter`（`CoreHomeModels.swift`）是编译期 enum：`recent/plane/space/modeling/music/data/notes`，每个 case 映射一个 `moduleID` 做过滤。
- `CalculatorModuleRegistry`（App 侧）是模块唯一真相源，已含 `notebook`，但 `GalleryFilter` 没有 `notebook` 分类 → 两处维护、已出现不一致。
- User Folder 是用户自建的树状组织，与模块类型正交。数据模型需新增：folder 标识（metadata 或独立索引）、项目↔文件夹关系、标签字段；同时保留现有 `moduleID` 作为 Category 维度。
- 结论：**必须扩展数据模型**（ProjectMetadata / 独立索引），不应把文件夹塞进 `GalleryFilter`。

---

## 3. 数据流（问题 1 详细展开）

### 3.1 项目列表

```text
CoreHomeView .task
  → CoreHomeState.reloadProjects()
  → projectStore.listProjects()   (LocalProjectStore: 扫描 Projects/ 目录)
  → ProjectMetadata → RecentProject (makeRecentProject)
  → CoreHomeState.projects（按 updatedAt 倒序）
  → filteredProjects(): 
      ui.selectedFilter.moduleID 过滤
      + ui.searchText 标题 contains
      + Array.prefix(10)          ← 硬编码 10 条上限
  → UI 网格
```

### 3.2 打开项目（当前语义 = 单击）

```text
ProjectCardView action
  → CoreHomeView onProjectTap
  → openProjectRequest(project)      (AppRootView 注入)
  → CoreHomeState.openProject        (loadProject + 刷新 updatedAt)
  → HomeWorkspaceOpenRequest(module, document)
  → HomeFeatureActions.openWorkspace (AppRootView)
  → AppNavigationState.openWorkspace → route = .workspace
```

### 3.3 创建项目

```text
创建作品按钮 → isShowingNewProjectPicker = true
  → NewProjectTypePickerView (sheet)
  → NewProjectModuleCard 点击 → onPick(descriptor.id)
  → createProjectRequest(module)     (AppRootView 注入)
  → CoreHomeState.createProject
      (构造 ProjectMetadata + 空 EMathicaDocument)
  → LocalProjectStore.createProject  (建包 + updatePreviewIfPossible)
  → HomeWorkspaceOpenRequest → openWorkspace
```

### 3.4 预览图生成与读取

```text
生成（App 侧，非 Home Feature）：
  createProject / saveProject
    → LocalProjectStore.updatePreviewIfPossible / writePreviewIfPossible
    → ProjectPreviewRenderer.renderPNGData(document)
        ├─ space:  SpaceWireframeRenderer 线框
        └─ plane:  PlaneExportService.exportPNG
  工作区退出：AppNavigationState.saveDocument(doc, previewPNGData:)（捕获实时画面）

读取（Home Feature 内）：
  previewURLForProjectID → LocalProjectStore.previewURL(for:)
  → ProjectThumbnailView .task
  → ProjectThumbnailImageLoader（全局队列解码 + NSCache 缓存）
  → 失败回退 ThumbnailShape(kind)
```

### 3.5 状态管理

- 全局导航：`AppNavigationState`（`@Observable`，`AppRoute` 枚举），只管理 `.home` / `.workspace`。
- 首页状态：`CoreHomeState`（`@Observable`），内部持有 `CoreHomeUIState`（`Codable/Hashable`，可持久化 UI 偏好）。
- 动作桥：`HomeFeatureActions` 目前只暴露 `openWorkspace` 一个动作。
- 选择模式：`CoreHomeUIState.isSelectionMode + selectedProjectIDs`，`GalleryBatchActionBar` 提供删除/移动/取消；删除走 `LocalProjectStore.deleteProject`（真实删文件，弹窗文案仍写「第一版为 mock 删除」，文案已过时）。

---

## 4. Preview Asset 审计（问题 2 的回答）

| 资产 | 是否存在 | 说明 |
| - | - | - |
| preview.png | ✅ | `.emathica/preview.png`，保存时由渲染器或工作区捕获更新 |
| thumbnail | ✅ | 客户端形状回退（`ProjectThumbnailKind`），非独立资产 |
| snapshot | ❌ | 无 |
| cover image | ⚠️ | 仅 `ProjectMetadata.previewImageName` 字符串，无独立封面机制 |
| render preview | ✅ | `ProjectPreviewRenderer` 按文档即时渲染 |

结论：**`Project → Preview Asset` 链路已存在**，但只有「单张 PNG」这一种形态。

与设计 6.1 差距：

- 设计要求 `Project Preview Asset` 抽象，支持 `preview.png / preview@2x.png / preview.animation / preview.3d`。当前 `ProjectPackageStructure` 只声明 `previewPNGPath`。
- 设计 6.2 要求「固定封面」能力（锁定后保存不覆盖）。当前保存必然重写 preview.png，无锁定概念。

未来存储建议（不做实现）：

- 包内新增 `preview/` 目录：`preview.png`（@1x 首页用）、`preview@2x.png`、`cover.png`（用户锁定封面）、`preview.animation`（预留）。
- `ProjectMetadata` 增加 `previewMode`（`automatic | locked`）与封面版本信息，保存时按模式决定是否覆盖。

---

## 5. 与 HomeGalleryUIDesign 差距清单（问题 4、5、6、7 的回答）

| 设计条款 | 设计要求 | 当前现状 | 差距 |
| - | - | - | - |
| 5.1 去卡片 | 无外框/圆角背景，文件感弱化 | `ProjectCardView` 有 RoundedRectangle 背景 + 描边 | 大 |
| 5.2 Preview First | 图片 > 标题 > 元数据 | 缩略图 114pt、卡片内文字并列 | 中 |
| 6.1 Preview Asset | preview.png/@2x/animation/3d 抽象 | 只有单 preview.png | 中 |
| 6.2 固定封面 | 自动更新 / 锁定封面 | 保存必覆盖 | 中 |
| 7 项目状态 | 正常/加载中/资源缺失/恢复失败 | 无 | 大 |
| 8 背景系统 | 选中作品 → 高斯模糊背景层 | 有 `CoreHeroBackgroundView`（数学纹理/渐变），无预览模糊 | 大 |
| 9 单击 | 进入 Preview Mode，不打开 | 直接打开计算器 | **大（最高优先）** |
| 9 双击 | 打开作品，放大动画 | 无双击 | 大 |
| 9 长按 | 进入 Management Mode | 长按仅 contextMenu「重命名」 | 大 |
| 10 搜索 | 名称/类型/标签/数学对象/公式 | 仅标题 contains | 大 |
| 11 项目编辑 | 封面 + 元数据编辑 + 更换封面 + 删除 | 无 | 大 |
| 12/13 模块 Carousel | Cover Flow、按距离缩放/模糊/透明度、无限循环、禁止分页提示 | 横向吸附轮播 + `1/7` 分页提示 + 占位图 | 大 |

### 5.1 Preview Mode 可行性（问题 4 的回答）

设计链路 `Normal → 单击 → Preview → 点空白 → Normal` 当前**完全不支持**。

需要的增量：

| 层 | 新增内容 |
| - | - |
| 状态 | `CoreHomeUIState` 增加 `previewingProjectID: UUID?`（纯 UI 态，不落盘更佳） |
| ViewModel | `CoreHomeState` 增加进入/退出 Preview、取详情元数据的方法 |
| 视图 | Preview 大图视图（复用 `ProjectThumbnailImageLoader` 加载 preview.png）、右侧详情面板（名称/类型/创建/更新/对象数/描述）、背景模糊层（`CoreHeroBackgroundView` 上叠 `.blur`） |
| Router | `AppRoute` 无需新增 case（Preview 是首页内部态）；若未来要「独立预览页」，可加 `.preview(projectID)` |

已具备的复用资产：`previewURL(for:)`、`ProjectThumbnailImageLoader`、`RecentProject` 元数据。

### 5.2 Management Mode 分析（问题 5 的回答）

当前支持：多选（按钮进入选择模式）、删除（真实删文件）、移动（改 moduleID）。缺：长按入口、文件夹操作、批量分享、置顶/排序。

需要的增量：

| 项 | 现状 | 增量 |
| - | - | - |
| 入口 | 顶部「选择」按钮 | + 长按进入（`onLongPressGesture`） |
| 多选 | `isSelectionMode` + `selectedProjectIDs` | 已有 |
| 删除 | `GalleryBatchActionBar` 删除 | 已有（文案需更新） |
| 移动 | `MoveDestinationSheet`（按模块） | + 文件夹目标 |
| 文件夹操作 | 无 | 新建/重命名/删除/置顶/排序 + 项目↔文件夹关系 |
| 批量分享 | 无 | 新增 ShareLink |

注意：当前「移动」在数据层 = 改 `metadata.moduleID` + `document.moduleID`，这是 Category 变更，**不能**与文件夹移动混用，需区分语义。

### 5.3 Module Carousel 架构调整（问题 6 的回答）

当前链路：`创建作品按钮 → sheet(NewProjectTypePickerView) → 横向 LazyHStack 吸附轮播 → 卡片占位图 → 点选即创建`。

迁移到 Cover Flow 需要：

| 维度 | 当前 | 迁移要求 |
| - | - | - |
| 模块目录来源 | `CalculatorModuleRegistry.all`（App 侧硬编码）→ `HomeModuleCatalog` | 目录可保持，但 `HomeModuleDescriptor` 需补足艺术资产/描述等字段 |
| Icon 系统 | `ModuleIconView`（36×36 圆角底 + 图片）+ assets 内 PNG/SVG | Carousel 需要按距离做 scale/blur/opacity，需独立可缩放呈现，不被 `ModuleIconView` 固定尺寸约束 |
| 创建入口 | sheet + 点选即创建 | 设计 12/13：中心大 icon + 模块名 + 简介；左右预览；无限循环；spring 吸附；**移除 `1/7` 分页提示**（当前 `pageIndicator` 直接违反设计） |
| 占位图 | `ModuleCardPlaceholder`（虚线「内容预览占位」） | 换成每个模块真实图形/插画 |
| 无限循环 | LazyHStack 固定列表 | 需索引取模包装 |

架构调整结论：Carousel 是 `EMathicaHomeFeature` 内部组件替换（Components + 少量 Layout 指标），不涉及 App 侧协议变更；`createProjectRequest` 保持不动。

### 5.4 Preview Asset 与未来 Icon 系统（问题 7 的回答）

当前已有资产：

- App Icon：`Assets.xcassets/AppIcon.appiconset/*.png`
- Module Icon：`Assets.xcassets/emathica_module_icons/{plane_calculator,space_calculator,modeling,music,data_analysis,notes_formula}.svg + .png` —— **SVG 源已存在**（渐变 + 玻璃质感设计）
- Project Preview：`preview.png`
- Thumbnail：`ProjectThumbnailKind`（代码绘制的 10 种数学形状）

未来链路 `数学计算器 → SVG → Icon Composer → Module Icon` 接入可行性：

- 模块 icon 已有 SVG 源（Assets 内），具备作为 Icon Composer 输入的素材。
- 当前无运行时 SVG 渲染管线（icon 通过 Xcode asset 编译成 PNG）。若 Carousel/Composer 需要程序化合成（换色、叠加数学图形、动画化），需引入 SVG 解析/渲染或统一走代码绘制（`ProjectThumbnailKind` 已是代码绘制路径，可复用同一思路做 `ModuleIconArt`）。
- `PlaneSVGRenderer` 已有 SVG 字符串生成基础设施（App 侧），可作为输出端参考，但属于导出用途，不建议直接复用为运行时 icon 渲染。

---

## 6. 推荐迁移 Phase

> 只做规划，不实现。每 Phase 独立可交付。

```
Phase 0  数据支撑（前置，非 UI）
         ├─ Preview Asset 抽象：包内 preview/ 目录 + ProjectMetadata 扩展
         │    (previewMode: automatic|locked, cover 版本)
         ├─ ProjectMetadata 增补：描述、tags、folder 关系、对象数量缓存
         ├─ ProjectStore 增补：folder/tag 查询、封面锁定写入
         └─ 对齐 .emathica 包命名（project.json vs metadata/document.json）

Phase 1  Preview Mode MVP
         ├─ CoreHomeUIState.previewingProjectID
         ├─ CoreHomeState preview 进出 + 详情组装
         ├─ 大图视图 + 右侧详情 + 背景模糊层（复用现有 loader）
         └─ 单击行为临时保留（先以「额外入口」露出预览，避免一步断裂）

Phase 2  交互语言迁移（对齐 UIInteractionLanguage）
         ├─ 单击 → Preview Mode；双击 → 打开（放大动画）
         ├─ 长按 → Management Mode（替换/并存「选择」按钮）
         ├─ Management 扩展：文件夹移动、批量分享、置顶排序
         └─ 两套布局（Pad/Phone）同步交互

Phase 3  Gallery 无卡片化 + Preview First
         ├─ ProjectCardView → 去卡片（无外框/背景，预览优先）
         ├─ 网格/尺寸重调（大图占主视觉）
         └─ 项目状态（加载中/资源缺失/恢复失败）占位

Phase 4  Module Carousel（Cover Flow）
         ├─ 移除 pageIndicator（违反设计 13）
         ├─ 距离驱动 scale/blur/opacity + 无限循环 + spring 吸附
         ├─ 模块真实图形替代占位图
         └─ HomeModuleDescriptor 补艺术资产字段

Phase 5  搜索增强 + 项目编辑
         ├─ 搜索扩展：类型/标签/对象/公式
         ├─ Project Edit View（更换封面/删除）
         └─ User Folder 完整管理界面
```

---

## 7. 风险点

1. **单击行为变更（最高风险）**
   当前单击 = 打开计算器。改为「单击预览、双击打开」会破坏既有肌肉记忆与 UITests（`eMathicaUITests`）。建议 Preview Mode 先行落地、交互迁移分阶段灰度。

2. **数据模型是持久化契约**
   `ProjectMetadata` / `EMathicaDocument` / `RecentProject` 均为 Codable 落盘。新增 folder/tags/previewMode 字段需向后兼容（`decodeIfPresent` / 默认值），否则旧 `.emathica` 包打不开。

3. **User Folder 与 Category 语义必须分离**
   当前「移动」复用 `metadata.moduleID`，若直接当文件夹语义用会污染 Category 过滤。需要独立的关系存储，避免把 moduleID 当路径用。

4. **两处模块真相源已不一致**
   `CalculatorModuleRegistry` 含 `notebook`，`GalleryFilter`（Home 侧）不含。任何「按模块」的新 UI（Carousel、过滤、移动）都应收敛到单一目录源，避免第三次分叉。

5. **UI 状态持久化约束**
   `CoreHomeUIState` 是 Codable。新增 `previewingProjectID` 这类瞬态字段时，若直接加入会被持久化（可能恢复出悬空选中态），建议拆分为「持久 UI 偏好」与「瞬态交互态」两层。

6. **模型层 UI 泄漏**
   `RecentProject.isSelected` 属于 UI 态。迁移 Management Mode 时建议清理，避免选择态写入模型/缓存。

7. **展示数量截断**
   `filteredProjects()` 硬编码 `prefix(10)`。Gallery 化后必须移除或改为分页/懒加载，否则大库浏览不可用。

8. **preview 覆盖策略冲突**
   固定封面（设计 6.2）与当前「保存必重写 preview.png」直接冲突，Phase 0 需先定义写入规则，否则 Phase 1+ 的预览图会随机变化。

9. **预览渲染成本**
   `ProjectPreviewRenderer` 每次保存同步渲染（UIGraphicsImageRenderer）。Gallery 大图/模糊背景会增加读取与解码压力，现有 `ProjectThumbnailImageCache`（NSCache）够用但需监控。

10. **Notebook 模块特殊性**
    Notebook 项目走 `AppNavigationState.notebookSession` 懒创建，且 `GalleryFilter` 无 notebook 分类。Carousel 与过滤扩展时需把 notebook 一并纳入，避免入口与分类脱节。

---

## 附录：审计范围

- 代码读取范围：`EMathicaHomeFeature`、`EMathicaDocumentKit`、`EMathicaWorkspaceKit`、`EMathicaThemeKit`（引用部分）、App 侧 `App/*`、`Services/*`、`CoreHome/*`、`CalculatorModules/*`。
- 设计依据：`Documentation/HomeGalleryUIDesign.md`、`Documentation/UIInteractionLanguage.md`。
- 本审计未修改任何 Swift 代码、UI、组件或数据模型。
