# End-To-End Reality Map

状态标记：

- `完整`
- `部分完整`
- `中断`
- `未接入`
- `重复路径`

## 1. 创建项目

状态：`完整`

链路：

1. `CoreHomeView` 触发 create action
2. `CoreHomeState.createProject(...)`
3. 生成 `EMathicaDocument`
4. `ProjectStore.createProject(...)`
5. `LocalProjectStore.createProject(...)`
6. 创建 package 目录
7. 写入 `metadata.json`
8. 写入 `document.json`
9. 可选写入 `preview.png`
10. `AppRootView` / `AppNavigationState` 打开 workspace

证据：

- `SharedLibraries/EMathicaHomeFeature/Sources/EMathicaHomeFeature/State/CoreHomeState.swift:73-111`
- `eMathica/eMathica/Services/LocalProjectStore.swift`

缺口：

- 非 Plane 模块创建后多为占位模块
- 正式 `.emathica` package manager 尚未独立完成

## 2. 打开项目

状态：`完整`

链路：

1. CoreHome 选中项目
2. `CoreHomeState.openProject(_:)`
3. `ProjectStore.loadProject(id:)`
4. `LocalProjectStore.loadProject(id:)`
5. 解码 `metadata.json` 与 `document.json`
6. 更新时间 `updatedAt`
7. 重新保存 metadata
8. `AppNavigationState.openWorkspace(...)`
9. `AppRootView` 构造 `WorkspaceConfiguration`
10. `WorkspaceView` 展示 document

证据：

- `CoreHomeState.swift:113-137`
- `AppNavigationState.swift`
- `AppRootView.swift:123-129`

## 3. 保存项目

状态：`完整`

链路：

1. `WorkspaceView` 触发关闭/返回或显式保存语义
2. `WorkspaceState.document` 已被命令更新
3. `WorkspaceNavigationDelegate.saveDocument(...)`
4. `AppNavigationState.saveDocument(...)`
5. `LocalProjectStore.saveProject(...)`
6. 重写 `metadata.json` / `document.json`
7. 调用 `ProjectPreviewRenderer.renderPNGData(for:)`
8. 更新 `preview.png`

证据：

- `EMathicaApp.swift:9-16`
- `AppNavigationState.swift`
- `LocalProjectStore.swift`

缺口：

- 未见独立 autosave 调度器
- 无损坏文件回滚策略

## 4. MathInput 提交到 Plane 对象

状态：`部分完整`

链路：

1. 用户在 `WorkspaceView` 输入区录入
2. `WorkspaceState` 维护 structured input / raw input
3. 提交时走 `WorkspaceState.dispatch(.submitInput)` 或编辑完成分支
4. `PlaneCommandHandler.handle(...)`
5. `PlaneExpressionService.buildExpression(...)`
6. `AlgebraCore.analyzePlaneLatex(...)`
7. 构造 `MathExpression`
8. 生成 `DocumentCommand.addObject(...)`
9. `EMathicaDocument.apply(...)`
10. `PlaneObjectRendererView` 渲染对象

证据：

- `WorkspaceState.swift:292-338, 1281-1338`
- `PlaneCommandHandler.swift`
- `PlaneExpressionService.swift`

中断点：

- structured AST 与纯文本/LaTeX parser 路径仍并存
- semantic lowering 与 committed renderer 未完全统一

## 5. explicitY

状态：`重复路径`

链路：

1. 输入 `y = ...` 或无等号 fallback 为 `y=...`
2. `PlaneExpressionService`
3. `MathExpression.algebra(analysis)`
4. `PlaneCommandHandler` 创建 function object
5. 保存到 `EMathicaDocument.objects`
6. 渲染时：
   - 主路径 A：`PlaneObjectRendererView` -> `legacyAlgebraSegments(...)` -> `PlaneLegacyExplicitSampling`
   - 辅助路径 B：`PlaneSemanticIntentResolver` -> `PlaneFallbackSamplingService`
7. Preview 时：
   - `ProjectPreviewRenderer` 也存在 legacy 与 fallback 双路径

证据：

- `PlaneExpressionService.swift`
- `PlaneObjectRendererView.swift:285, 689-767`
- `ProjectPreviewRenderer.swift:462, 674-782`

结论：

- 闭环已形成，所以不是 L1/L2 假实现
- 但不是单一路径，属于“已可用但架构未收敛”

## 6. explicitX

状态：`重复路径`

链路与 explicitY 类似：

1. 输入 `x = ...`
2. analysis -> object persistence
3. 主渲染仍通过 `PlaneLegacyExplicitSampling.sampleExplicitX`
4. semantic/fallback 路径存在但不是唯一 committed path

证据：

- `PlaneObjectRendererView.swift:315, 689-767`

## 7. parametric 2D

状态：`部分完整`

链路：

1. structured input 可 lowering 到 parametric semantic form
2. `PlaneSemanticIntentResolver` 可分类 intent
3. renderer 对 parametric 有 `ParametricCurveSampler.sample`
4. 用户可见结果存在

证据：

- `MathNodeSemanticLowering.swift`
- `PlaneSemanticIntentResolver.swift`
- `PlaneObjectRendererView.swift`

中断点：

- 主输入创建、preview、hit testing、edit propagation 的统一证据不如 explicit 路径完整

## 8. polar 2D

状态：`部分完整`

链路：

1. semantic lowering / classification 有支持
2. sampling fallback 路径存在
3. 可产生 plot segments

中断点：

- 未找到与 explicitY 同级别稳定 committed 主链证据

## 9. implicit 2D

状态：`部分完整`

链路：

1. semantic resolver 识别 implicit
2. `PlaneFallbackSamplingService.sampler(...)`
3. `limitSegmentsIfNeeded`
4. renderer / preview 消费 segments

证据：

- `PlaneFallbackSamplingService.swift`
- `ProjectPreviewRenderer.swift:674-681`

中断点：

- 交互编辑、稳定 hit test、对象属性闭环证据不足

## 10. 几何对象创建

状态：`完整`（基础几何）

链路：

1. toolbar 或 canvas action
2. `WorkspaceState.dispatch(...)`
3. `PlaneCommandHandler.handle(...)`
4. `DocumentCommand.addObject`
5. `EMathicaDocument.apply(...)`
6. `PlaneObjectRendererView`
7. object panel / inspector 更新

证据：

- `PlaneCommandHandler.swift`
- `WorkspaceState.swift:292-338`
- `WorkspaceView.swift`

覆盖最有证据的对象：

- point
- segment
- line
- ray
- circle
- arc

## 11. 对象编辑

状态：`部分完整`

链路：

1. 选中对象
2. `WorkspaceState` 加载 source/editorASTData 用于编辑
3. 再提交时走编辑分支
4. document mutation 替换对象表达式或几何定义
5. renderer 重新出图

证据：

- `WorkspaceState.swift:1281-1370`

中断点：

- 对复杂依赖对象的 edit propagation 证据不完整
- Space 模块编辑能力明显弱于 Plane

## 12. 对象删除

状态：`完整`

链路：

1. 选择对象后触发删除
2. `WorkspaceState.dispatch(.deleteSelectedObjects)`
3. module handler 产出 `DocumentCommand.removeObject`
4. `EMathicaDocument.apply(...)`
5. `WorkspaceState.applyGeometryDependencyCleanup(...)`
6. selection/object panel/renderer 更新

证据：

- `WorkspaceState.swift:495-505`
- `PlaneCommandHandler.swift`

## 13. Project Preview

状态：`完整，但重复路径`

链路：

1. 保存项目
2. `LocalProjectStore.saveProject`
3. `previewRenderer(document)`
4. `ProjectPreviewRenderer.renderPNGData(for:)`
5. 生成 `preview.png`
6. CoreHome 卡片通过 `previewURL` 读取显示

证据：

- `EMathicaApp.swift:9-16`
- `LocalProjectStore.swift`
- `ProjectPreviewRenderer.swift`

## 14. Collector Sample Export

状态：`完整`

链路：

1. 手写画布更新 `currentDrawingData`
2. 结构化标签通过 `CollectorMathInputState.session`
3. `saveCurrentDraft()`
4. `LocalSampleStore` 写 drawing / preview image / AST / sample index
5. `confirmSample(...)`
6. `exportConfirmedSamples(...)`
7. `DatasetPackageBuilder` 生成 export 目录与 manifest / consent / license / privacy / samples

证据：

- `HandwritingCanvasView.swift:21-27, 78-83`
- `CollectorMathInputState.swift:11-48`
- `CollectorWorkspaceState.swift`
- `LocalSampleStore.swift`
- `DatasetPackageBuilder.swift`

