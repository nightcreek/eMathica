# Plane Axes / Grid Presentation First Slice

日期：2026-10-11  
结果标记：`PLANE_AXES_GRID_PRESENTATION_FIRST_SLICE_READY`

本首片增加 viewport-derived Cartesian axes 与 major grid。它只读取可见 x/y range、viewport size 和 `ViewConfigurationBasis`。不读取曲线 samples，不修改 FunctionDefinition、Sampling request/result、Formula barrier 或 Document state。

## 模型与职责

`CanvasAxesGridDeriver` 在 CanvasCore 同步生成不可变 `CanvasAxesGridPresentation`。结果绑定独立的 `CanvasViewConfigurationBasis`，包含 viewport、轴的可选屏幕位置、major ticks、vertical/horizontal major grid、已格式化 label anchor 和最小绘制 policy。PlaneFeature 将 `PlaneViewportConfiguration` 的 view identity/revision 显式映射为 Canvas basis，并把 axes/grid 放入每个 `PlaneRealtimePlotFrame`。noGraph 时 viewport 变化也会马上安装新的轴网格；有曲线时既有 Plane 投影/coverage 决策不变，axes 永远使用当前 viewport，即使曲线是旧覆盖 fallback 或 partial。

CanvasApple 的 `CoreGraphicsAxesGridRenderer` 只消费推导好的线坐标、label 和 style，负责 clipping、stroke 与基础 CoreText 文本绘制。轴线仅在零点落入正交可见范围时出现；不会贴到 viewport 边缘。Major grid 与 major ticks 一一对应；与可见轴重合的零线由 axis stroke 呈现，避免重复绘制。两个轴都可见时，原点仅显示一次 `0`。

## Tick 与格式策略

- 默认 major spacing 目标为 90 viewport pixels，调用方可在 70–120 pixels 内选择；maximum major tick count 默认为每轴 256。
- tick step 取 `1, 2, 5 × 10ⁿ` 候选中最接近目标像素密度且不超 count cap 的值。视口 span / 像素尺寸不变时，小 pan 不改 step；平移跨过某个 tick 只会改变范围内 tick 个数。
- Tick values 为有序、确定性的 `k × step`，限制 count，规范化浮点零。数字格式由独立 formatter 负责，零显示为 `0`，通常使用至多 6 位小数，极大/极小值使用基础科学记数。
- 本片不生成 minor grid，不做 label collision avoidance、log axis 或完整科学记数 typography。

Axes/grid 只绑定 viewport basis，不等待 Formula frame milestone 或 Sampling。Canvas/Plane frame freshness 仍防止旧 view frame 覆盖当前帧；它不与 curve sampling ticket 共用 freshness token。

## 验证

覆盖轴可见性四象限、nice-step 与密度变化、顺序/边界、零格式与原点标签去重、小幅 pan step 稳定、zoom/resize 密度更新、noGraph 生成、major ticks/grid 对应、四类极值范围（`[-1,1]`、`[-1000,1000]`、`[-0.001,0.001]`、`[1234,1240]`），以及 CoreGraphics offscreen 线绘制。Plane Apple frame 测试确认 axes basis 与当前 viewport basis 同步；viewport reprojection 测试确认采样 ticket 不变时 axes 仍按新 viewport 更新。

本机验证（macOS arm64，Swift Testing）：

- Canvas：12 CanvasCore tests、4 CanvasApple tests 通过。
- PlaneFeature：41 core/组合 tests、14 PlaneFeatureApple tests 通过。
- 运行命令使用 SwiftPM `--disable-sandbox` 与 `/tmp` scratch/cache，因为默认 SwiftPM module cache 路径在受限执行环境中不可写。
- 单次 debug test characterization：典型 `[-5,5] × [-5,5]` 视口生成 16 条 major grid lines；100 次推导（含 tick 格式化和 screen projection）在整包/隔离运行分别观测到约 5.4/15.3 ms，即每次约 0.054–0.153 ms；同一 presentation 的 100 次 CoreGraphics/CoreText offscreen draw 约 41.7 ms，均值约 0.417 ms/帧。测试调度造成明显抖动；数据仅用来排除每帧大量/无界工作，不是稳定延迟基准。

这些数据不是交互延迟或 FPS SLA。极端测试证明列出的范围不会发生无界 tick 分配或零/标签重复；没有验证任意接近 Double 极限的范围、标签碰撞、设备实际显示或多 View 产品生命周期。Axes/grid 与 curve partial/failure/noGraph 状态分离；这批 frame-level tests 未建立最终轴样式或产品 UX。

下一步可以接入正式 pan/zoom UX 与数学键盘，但还需独立决定轴标签碰撞和屏幕实机的交互/视觉表现；本首片不构成这些产品验收。
