# Plane Viewport / Zoom / Pan 首片

日期：2026-10-11  
结果标记：`PLANE_VIEWPORT_ZOOM_PAN_FIRST_SLICE_READY`  
范围：单个二维显函数视图的 viewport 配置、投影重算与条件重采样；不修改 [D01–D06 架构决策状态](Architecture-Decision-Status.md)。

## 已实现的边界

`PlaneViewportConfiguration` 是平台无关、不可变的 view configuration，包含独立 `PlaneViewIdentity`、递增 `ViewConfigurationBasis`、可见 x/y ranges 和 Canvas viewport size。它由 Plane view/session host 持有，不进入 Formula 或 FunctionDefinition。每个新 view/session 可有自己的 identity；当前产品 slice 仍只展示一个 view。

CanvasCore 提供 `project(mathPoint)` 与 `unproject(screenPoint)`。映射有限、轴范围有序且非零；数学 y-up 映射到屏幕 y-down。反变换用于 anchor/后续 hit-test 坐标，不使像素值成为精确数学事实。

Plane 对屏幕拖动 delta 做可见 range 平移；围绕中心或任意屏幕锚点 zoom。zoom 前后 anchor 对应的数学点保持在同一 screen point。pan/zoom 只换 ViewConfigurationBasis；FormulaBasis 与 FunctionDefinitionBasis 不变。

AppKit plot surface 已接入 `mouseDragged`、`scrollWheel` 和 trackpad `magnify`，将事件转成 Plane model 的 pan/zoom 输入；视图 resize 会更新 viewport size。Canvas 仍只消费 Plane 生成的不可变 presentation/frame，不求值或触发 Sampling。

## 重投影和采样策略

Plane 使用显式 `PlaneSamplingDomainPolicy`，默认 horizontal overscan 为可见 x-span 的 20%，且策略构造限制在 0–50%。初始 visible x-range `[-5,5]` 形成 sampling domain `[-7,7]`。

- 可见 x-range 仍在当前采样覆盖内：立即以新 viewport 投影已有 sample，保留原 source/request basis，不创建 sampling generation。
- 可见 x-range 超出覆盖：立即投影保留旧结果为 `samplingWithFallback`，同时按最新 view basis 与新 domain 请求重采样。
- zoom 可以只重投影，也可以触发新请求，取决于 coverage；不要求每个手势 tick 都重采样。
- viewport-driven ticket 带 `ViewConfigurationBasis`；其 `FunctionDefinitionBasis` 可保持不变。新 view 不足覆盖时，旧 ticket 在启动异步 replacement 前就被撤销安装资格，避免 actor hop 期间的旧 completion 以 `.current` 覆盖新 view。
- 连续手势的中间 request 可被最新 view supersede。只有最新 view basis/ticket 的结果能成为当前曲线。
- viewport-only 更新不等待 Formula frame barrier，因为 Formula 没变。barrier 继续只保护来自新 Formula definition 的 graph coherence。
- 每个 sampling segment 独立投影。`1/x` 的两段和 `currentPartial` provenance/diagnostic 保留；投影和 clipping 不桥接、补采样或修改数学点。

## 验证

自动化验证包括：变换往返；数学原点投影；pan 只改变 view basis；center/off-center zoom in/out 锚点稳定；20% overscan coverage 判断；小 pan 即时重投影；超 coverage 后 request domain/view basis 更新；FunctionDefinition/Formula 不变；旧 frame completion 不回退 frame freshness；连续 viewport 更新 latest-wins；旧 viewport ticket 不发布；Formula barrier 不阻塞 viewport-only result；`1/x` 两段与 partial provenance 保持；删除期间新 viewport sampling 迟到不能恢复 graph。

本机命令与结果：

- `swift test --package-path 02-Packages/PlaneFeature`：通过，41 个 core/组合测试与 13 个 PlaneFeatureApple frame/view 测试。
- `swift test --package-path 02-Packages/Canvas`：通过，CanvasCore 6 项与 CanvasApple 3 项。
- `swift build --package-path 03-Validation/Plane-Realtime-Plot-App`：通过。第一次默认 sandbox 构建因 compiler module cache 在工作区外被拒；批准外部 cache 访问后构建成功。
- validation App 在 macOS window 中实际打开，观察到 `x²` 公式与曲线；AX 按钮操作有效。
- **真实指针注入未验证**：本环境的 CUA `drag`、坐标 `click` 与 `scroll` 均返回 `noWindowsAvailable`，而 AX 按钮仍可操作。因此 AppKit drag/scroll/magnify handler 已编译，核心变换和 Plane 更新由测试覆盖，但不能声称本轮已实际用 trackpad/mouse 完成端到端手势验证。

## 本机投影 characterization

这是当前机器上的小型 debug/test characterization，无延迟目标或跨平台保证。五次变化视口 projection 的中位数：

| Fixture | 点数 / segments | 5 次 viewport projection 中位数 |
|---|---:|---:|
| 合成 `x²` | 9 / 1 | 0.0079 ms |
| 合成曲线 | 200 / 1 | 0.0120 ms |
| 合成 partial | 500 / 2 | 0.0271 ms |
| Plane `1/x` 实际 presentation | 54 / 2 | 5 次小 pan 中位数 0.0216 ms |

coverage 内 zoom 的 view update 同步重投影，本机一次 view update 约 0.0190 ms；coverage 外 zoom 在约 11.0 ms 内观察到新 sampling request ticket（后续采样仍异步完成）。这些是一次 debug/test 运行记录，不是 UI latency SLA。

## 尚未验证与下一阶段

没有验证真实 trackpad/mouse 事件注入、最终手势 UX、连续超长手势压力、inertial scrolling、screen-space error quality、自动 y-range、命中/选择或双 View 产品界面。Cartesian major axes/grid 已在后续[Axes/Grid presentation 首片](Plane-Axes-Grid-Presentation-First-Slice.md)独立验证；该结果不改变本报告的 viewport/sampling 结论。采样质量仍是现有 preview policy，不是 screen-space error contract；20% x overscan 是明确 bounded policy，可由 Plane 后续配置改变。

因此平台无关 viewport、条件重采样和基础 axes/grid presentation slice 已就绪。正式 zoom/pan UX 前仍需在可注入指针事件的环境或人工设备操作中验证 AppKit event 到 viewport 的真实路径，再确定滚轮/trackpad 感受与频率策略。视口持久化仍未实现。
