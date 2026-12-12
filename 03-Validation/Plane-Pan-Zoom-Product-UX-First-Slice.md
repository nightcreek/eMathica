# Plane Pan / Zoom 产品交互首片

日期：2026-10-11  
目标标记：`PLANE_PAN_ZOOM_PRODUCT_UX_FIRST_SLICE_READY`（**代码与自动化契约完成；真实设备输入验收未完成**）  
范围：沿用既有 viewport、Canvas axes/grid、条件采样与 frame freshness；不修改 [D01–D06 架构决策状态](Architecture-Decision-Status.md)。

## 交互政策

AppKit 输入先保留设备类型，再归一成 Plane viewport intent：

- 鼠标拖动：抓住画布，horizontal / vertical / diagonal 位移均使数学场景同向跟随指针。
- 精确 trackpad two-finger scroll：平移；屏幕坐标 y 方向转换为 Canvas 的 y-down 方向，并按 backing scale 从 AppKit point 转为 viewport pixel。
- 传统非精确 mouse wheel：围绕指针缩放；没有有效指针坐标时使用 viewport 中心。向上滚动缩放进入。
- trackpad magnify：指数灵敏度缩放，围绕手势事件位置；正 magnification 表示 zoom-in。
- resize：独立调用 viewport resize，不进入鼠标/滚动归一。

滚轮灵敏度为 `0.12` exponent / event unit；magnify 灵敏度为 `2.0` exponent / magnification unit。每个输入事件缩放因子限定在 `[0.85, 1.18]`。这使倍率不直接等于原始 delta。每次 zoom 后可见 x/y span 分别限制在 `[1e-6, 1e6]`；非有限、非正 scale 拒绝。交互限幅只约束 view configuration，不限制数学定义。

鼠标拖动、trackpad scroll、trackpad magnify 保留连续 gesture identity 与事件计数；滚轮按离散 gesture 处理。trackpad momentum 延续 scroll gesture。Viewport basis 仍逐事件递增，Formula / semantic / FunctionDefinition basis 不变。coverage 内只重投影；coverage 外旧曲线以真实 basis 作为 fallback，最新 viewport 的 axes/grid 立即更新。未启动的旧 viewport request 任务可取消；Sampler/Coordinator 的新 target 会 supersede 旧工作，最终仍以完整 view basis 与 ticket 判定。

## Overscan 与 axes

当前 `20%` horizontal overscan 保持。自动化 coverage fixture 证明初始 x-span 10 时，约 5% span 的小 pan 不重采样；超出原 sampling domain 会生成新 target。尚无真实拖动会话数据，因此不能声称 20% 对连续手势已足够，也未据此调整该参数。

Axes/grid 始终绑定最新 `ViewConfigurationBasis`，不依赖 Formula barrier 或 Sampling ticket；曲线 partial provenance 和每段独立 path 不变。本轮没有加入 tick hysteresis：当前每次 zoom 都按像素目标密度确定 1/2/5 step，pan 不改变 span 因而保持 step；围绕 step 边界的小幅反复 pinch 是否造成可感知跳变，因真实 pinch 未能注入而 **UNVERIFIED**。

## 自动化证据

新增测试覆盖：

- horizontal / vertical / diagonal content-following pan；
- precise scroll → pan，traditional wheel → pointer-anchored zoom；
- pinch 指数灵敏度及 `[0.85, 1.18]` 单事件限幅；
- 非有限输入拒绝；
- 连续 gesture identity、changed event 计数、ended 清理；
- viewport zoom 限幅与 invalid scale 拒绝。

已有 freshness 测试继续覆盖：rapid viewport latest-wins、过期 frame 拒绝、过期 sampling ticket 拒绝、viewport basis 更新 axes、coverage 外 resampling、Formula / FunctionDefinition basis 不变、`1/x` 两段 partial 曲线、删除过程中迟到采样不能恢复 graph。Plane 模型记录 viewport target 与被 supersede target 数供 validation 窗口观察。

验证命令：`swift test --disable-sandbox --cache-path /tmp/emathica-spm-cache --scratch-path /tmp/emathica-plane-feature-tests-final --manifest-cache local`（在 `02-Packages/PlaneFeature`）。最终通过 **49 个 PlaneFeature/core 组合测试与 14 个 PlaneFeatureApple freshness 测试**。另对 validation App 执行 SwiftPM build，确认最终 AppKit/SwiftUI 装配可编译。

## 真实 macOS 窗口观察与输入限制

已在真实 macOS window 启动 validation app，看到 `x²` 及其曲线；AX 按钮将 Formula 替换为 `1/x`，状态变为 `currentPartial`，截图中 reciprocal 的两侧分支可见，图形未跨零闭合。这只验证真实窗口装配、按钮驱动的 Plane 链与 Canvas 显示，不等于验证手势。

窗口 AX / screenshot 可用，但 CUA 对绘图区域发起 `drag` 返回 `noWindowsAvailable`。因此本轮没有实际完成 mouse drag、mouse wheel、trackpad two-finger scroll、trackpad pinch/magnify 或窗口边缘拖动 resize。对应端到端 UX、轴/tick 跳变、20% overscan 感受、fallback 闪动、gesture 期间 Sampling 次数/持续时间与肉眼卡顿均 **UNVERIFIED**。Handler 编译和模拟 policy 测试不替代设备操作证据。

## 决策边界

数学 authority、Formula barrier、Sampling basis/ticket、Canvas frame freshness 与 D01–D06 均保持原合同。该实现已提供明确、限幅的产品输入政策和最新目标合并路径，但用户要求的真实鼠标/触控板/resize 手动验收尚未取得；因此不把目标标记报告为完全 READY。真实设备输入可用后，至少要逐项验收拖动、滚轮、双指平移、pinch、窗口 resize，并记录 gesture update 率、reprojection、采样 supersede、fallback 时长与最后一帧延迟。
