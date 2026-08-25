# Animation Export Architecture Review

> Phase: Export-Integration-Audit-1 · 只读审计 · 日期：2026-08-17
> 对象：`AnimationExportConfiguration` / `AnimationExportPlan` / `ExportAnimationFrameProvider` / `MOVExporter`

---

## 1. 现状模型

```
AnimationExportConfiguration
├── timelineParameter: ParameterID          // 一个 Slider 作为时间轴
├── timelineRange: ClosedRange<Double>      // 时间轴扫描范围
├── constantParameters: [ParameterID: Double] // 其余 Slider 冻结为常量
├── duration: Double                        // 时长（秒）
├── frameRate: Int                          // 帧率
├── outputSize: ExportPixelSize?            // 分辨率
└── parameterState(at:) -> [ParameterID: Double]  // 线性插值 + 常量合并

AnimationExportPlan
├── timelineParameter / timelineRange / constantParameterCount
├── duration / frameRate / frameCount       // frameCount = ceil(duration×fps)
└── pixelWidth / pixelHeight

ExportAnimationFrameProvider
└── renderFrame(context:time:frameIndex:parameters:) -> ExportRenderedFrame

MOVExporter
├── plan(context:configuration:)  → AnimationExportPlan
└── export(context:configuration:progress:) → 逐帧 provider 渲染 → AVFoundation 编码
```

---

## 2. 目标场景覆盖评估

### 2.1 参数动画：slider a 0 → 10

| 需求 | 支持 | 说明 |
|------|------|------|
| 时间轴扫描 | ✅ | `timelineRange = 0...10`，`parameterState(at:)` 按时间线性插值 |
| 帧数 | ✅ | `frameCount = max(1, ceil(duration×fps))` |

### 2.2 多参数冻结：a(t) / b=5 / c=π

| 需求 | 支持 | 说明 |
|------|------|------|
| 冻结常量 | ✅ | `constantParameters = [b: 5, c: π]`（Double 可表达 π） |
| 冻结值不参与插值 | ✅ | `parameterState` 仅覆盖 `timelineParameter`，其余原样保留 |
| 动画不修改 Workspace | ✅ | 值快照：`PlaneExportAdapter.parameterSnapshot` 仅改副本 |

### 2.3 非 Slider 参数（未来）

| 场景 | 当前模型 | 评估 |
|------|---------|------|
| camera rotation（角度） | `ParameterID: Double` | ✅ 可表达（标量） |
| notebook step（步骤索引） | `ParameterID: Double` | ✅ 可表达（标量） |
| geometry transformation（矩阵） | `ParameterID: Double` | ⚠️ **不可表达**：矩阵/向量不是单 Double |

#### 扩展性结论

- `ParameterID` 是不透明字符串键，与模块无关 —— 语义上可扩展。
- **局限 1**：参数值类型只有 `Double`。矩阵/向量/颜色等结构化参数需要 `parameterValue` 泛型化或"值提供器"。
- **局限 2**：插值固定为线性（`parameterState(at:)`），无 easing/曲线/关键帧。
- **局限 3**：App 侧 `PlaneExportAdapter.parameterSnapshot` 只对 `.parameter` 类型的 MathObject 按 name 覆盖值；camera/geometry 等驱动参数需要 adapter 侧新增解释逻辑（合理，但属于"参数应用"职责在模块侧扩展，而非 ExportKit 变更）。

---

## 3. 接口稳定性评估

| 接口 | 满足参数动画 | 满足冻结 | 可扩展性 |
|------|:---:|:---:|------|
| `AnimationExportConfiguration` | ✅ | ✅ | 值类型、Hashable、Sendable；新增字段向后兼容（带默认值） |
| `AnimationExportPlan` | ✅ | — | 纯数据，可追加字段 |
| `ExportAnimationFrameProvider` | ✅ | — | 契约稳定，渲染实现完全在 App 侧 |
| `MOVExporter` | ✅ | — | plan/export 分离，非视频平台优雅降级 |

## 4. 结论

当前动画抽象**完整支撑参数动画与多参数冻结**；对非 Slider 参数中的**标量驱动**（相机旋转、步骤索引）可扩展，对**结构化参数**（变换矩阵等）需要在未来引入更丰富的参数值模型。本阶段不实现。
