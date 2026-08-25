# Export Surface Integration Audit

> Phase Export-Surface-Integration-1 · 只读验证 + 最小接入
> 本阶段目标不是增加格式，而是验证架构：Surface 能否描述自己的能力、提供渲染目标，并且 ExportKit 从头到尾不知道 Surface 的存在。

---

## 1. Surface 接入架构图

```text
Surface Runtime (SpaceCalculator)
   │  MathObject[] / SpaceCameraState / SpaceViewportState
   │  （值快照，不修改 Workspace）
   ▼
SurfaceExportRenderTarget ──────  bundling cameraSnapshot + display cube
   │  kitRenderTarget()
   ▼
ExportContext / ExportRenderTarget     （ExportKit 类型）
   │  内容 = ExportContentSnapshot      （camera 藏在 opaque payload）
   ▼
SurfaceExportAdapter : ExportRenderBackend
   │  解码 marker → 复用 SpaceWireframeRenderer + 可选 mesh → CG 光栅化 PNG
   ▼
PNGExporter ──────────────► ExportResult / ExportArtifact（PNG ✅）

SurfaceAnimationFrameProvider : ExportAnimationFrameProvider
   │  合并 timeline/constant 参数 → 重建 snapshot → 调 backend.render
   ▼
MOVExporter ──────────────► ExportResult（MOV ✅，与 Plane 完全同一条动画管线）
```

与 Plane 的对照：

```text
Plane:    MathObject / CanvasState        → PlaneExportAdapter        → ExportKit
Surface:  MathObject / Camera / Viewport  → SurfaceExportAdapter      → ExportKit
```

两端共用同一批 ExportKit 类型：`ExportRenderTarget`、`ExportContentSnapshot`、`ExportRenderBackend`、`ExportAnimationFrameProvider`、`PNGExporter`、`MOVExporter`、`ExportDescriptor`、`ExportCapability`、`ExportParameter`。

## 2. 使用的 Export API

| API | 用途 | Surface 使用方式 |
| --- | --- | --- |
| `ExportDescriptor` / `ExportCapability` / `ExportParameter` | 描述导出能力 | `SurfaceExportDescriptorProvider`：formats `[.png, .mov]` → capabilities `{rasterImage, animation}`；camera + 动画参数用 `ExportParameter` 描述 |
| `ExportContentSnapshot` | 模块接缝 | `SurfaceExportMarker`（format + camera + viewport + parameters + mesh）整体编码进 opaque payload |
| `ExportRenderTarget` | 渲染目标 | `SurfaceExportRenderTarget.kitRenderTarget()` 把 camera/viewport 映射进 kit 目标 |
| `ExportRenderBackend` | 渲染接缝 | `SurfaceExportAdapter.render()` 光栅化 PNG |
| `ExportAnimationFrameProvider` | 动画帧接缝 | `SurfaceAnimationFrameProvider` 合并每帧参数后调 backend |
| `PNGExporter` / `MOVExporter` | 格式出口 | 原样复用，零修改 |
| `ExportFileWriting` | 文件出口 | 复用 `FileManagerExportWriter` / `InMemoryExportWriter`（测试） |

新增文件（全部在 App target，ExportKit 零改动）：

```text
eMathica/CalculatorModules/Space/Services/
  SurfaceExportDescriptorProvider.swift
  SurfaceExportRenderTarget.swift
  SurfaceExportAdapter.swift
  SurfaceAnimationFrameProvider.swift
eMathicaTests/
  SurfaceExportDescriptorTests.swift
  SurfaceExportAdapterTests.swift
  SurfaceAnimationFrameProviderTests.swift
```

## 3. Plane 与 Surface 共用部分

1. **同一套 ExportKit 协议**：`ExportRenderBackend` / `ExportAnimationFrameProvider` / `Exporter` / `ExportFileWriting`，没有为 Surface 新建任何 Export 基础设施。
2. **同一套 opaque snapshot 接缝**：camera、bounds、svgMode 等模块私有信息全部走 `ExportContentSnapshot.payload`，ExportKit 只当不透明字节。
3. **同一套参数动画管线**：`AnimationExportConfiguration → AnimationExportPlan → MOVExporter → frameProvider.renderFrame → backend.render`。Surface 的帧提供者只比 Plane 多了解码 `SurfaceExportMarker` 这一步。
4. **同一个描述层**：`ExportDescriptor` + `ExportParameter`（boundsPreset↔projection，svgMode↔projection，duration/fps/resolution/timelineSlider 完全一致）。
5. **同样的值快照纪律**：adapter 构造时捕获不可变副本（`Capture`），动画只改副本上的 `parameterValue`，绝不触碰 Workspace。

## 4. 发现的新问题

### 4.1 ExportContext 是否需要泛化？ —— 不需要（本阶段），但有一个已知边界

`ExportContext` 由 `renderTarget` + `metadata` 组成，本身是纯值类型、模块无关。Surface 通过把 camera 编码进 `ExportContentSnapshot` 完全够用，无需给 ExportContext 加任何字段。

**边界**：metadata 的 `parameterValues` 用 `[ParameterID: Double]` 表达，未来 Surface 若需要把"相机姿态"作为导出元数据（而非渲染输入）传递，仍然够用。结论：**不改 ExportContext**。

### 4.2 ExportRenderTarget 是否支持 3D？ —— "传输支持，类型不支持"

- **传输**：可以。camera（位置/旋转/投影/FOV）与 z-range 编码进 opaque `ExportContentSnapshot`，`SurfaceExportAdapter` 解码后还原，本阶段已验证 PNG 渲染正确且相机变化会改变输出。
- **类型**：不行。`ExportViewport` 只有 2D 的 `minX/minY/maxX/maxY`；`ExportRenderTarget` 没有 camera/projection 字段。`SurfaceExportRenderTarget.kitRenderTarget()` 只能把 x/y 范围映射进 `ExportViewport`，z-range 与投影被丢弃（见测试 `surfaceRenderTargetMapsCameraIntoOpaqueContent`）。

**后续选项（本阶段不做）**：
1. 保持现状 —— camera 永远走 opaque snapshot，ExportKit 不感知 3D；
2. 给 kit 增加 `ExportViewport3D`（或 `ExportCamera`）字段 —— 好处是统一 UI 可直接编辑相机参数，代价是 kit 向"知道 3D"迈一步，与"kit 不知道 Surface"不冲突（是数学概念而非模块类型），但需要新阶段决策。

### 4.3 AnimationParameter 是否需要扩展？ —— 不需要

本阶段验证了 Surface 动画参数（timelineSlider/duration/fps/resolution）与 Plane 完全同构，`ExportParameter` 的 `range/number/choice` 已覆盖。camera 参数（yaw/pitch/distance/fov/projection）也用现有 `number/choice` 表达成功。**结论：参数系统零扩展**。

### 4.4 是否需要 Model Export Capability？ —— 需要，但推迟

`ExportCapability` 已经预留 `.model` case（以及 `.document` / `.data`），`ExportFormat` 尚无 `.usdz` / `.stl`。本阶段 descriptor 明确只声明 `{.rasterImage, .animation}`，且测试断言 `!descriptor.supports(.model)`。

**建议**：USDZ/STL 阶段再做两件事，缺一不可：
1. `ExportFormat` 增加 `.usdz` / `.stl` 并映射 `primaryCapability = .model`；
2. `SurfaceExportDescriptorProvider` 的 formats 追加新 case。

这样描述层自动派生 capabilities，UI 无需改动 —— 这正是本阶段建立"formats 派生 capabilities"的收益。

### 4.5 其他记录

- **PNG 复用验证通过**：`PNGExporter` 驱动 `SurfaceExportAdapter` 产出有效 PNG（magic bytes + 尺寸正确），无 `SurfacePNGExporter`、无 PNG 逻辑复制、`PNGExporter` 未修改。
- **MOV 复用验证通过**：`MOVExporter` + `SurfaceAnimationFrameProvider` + `SurfaceExportAdapter` 端到端编码 MOV，证明 MOVExporter 与 Plane 无关（它只认 `ExportAnimationFrameProvider` 和 `ExportFileWriting`）。
- **已知简化**：Surface 导出光栅化目前是"线框场景 + 可选捕获 mesh"（painter's algorithm），与屏幕上 SwiftUI Canvas 覆盖层内容一致；未实现 Metal 渲染器的深度/光照效果，也未在导出时运行采样。surface mesh 由调用方通过 `SurfaceExportMarker.mesh` 提供（捕获的 `SurfaceRenderArtifactV3.mesh`），符合"不修改 Surface Sampling、不新增 3D 渲染器"约束。
- **后续接入 UI 时**：`SurfaceExportRenderTarget` 是 UI → ExportKit 的中间层，统一 Export UI 只需构造它并选择格式。

## 5. 成功标准对照

```text
Plane    PNG ✅  SVG ✅  MOV ✅
Surface  PNG ✅           MOV ✅
ExportKit  不知道 Plane（既有）  不知道 Surface（本阶段验证）
```
