# Plot Sampling Implementation Roadmap

## Phase 0：现状审计（本轮）

完成代码/文档/测试路径盘点，确认 MathCore 已有采样核心、Plane 存在 legacy/semantic 双轨、当前质量数字的实际字段和单位，并建立风险与策略地图。

## Phase 1：实验框架

在不改变生产默认行为的前提下，加入独立 runner、固定 request/viewport/budget、evaluation counter、determinism hash、fixture metadata 和 JSONL 结果。优先实现 `0/x/sin(100x)/abs`、circle、Lissajous、circle implicit。

## Phase 2：准确绘图基线

统一一维 evaluator adapter；保留 uniform 作为 baseline；定义 SampledCurve/segment/continuity 需求；补定义域、非有限、取消和预算诊断。先覆盖显式 Y/X 与参数曲线。

## Phase 3：准确绘图混合自适应

实验比较 screen-initial + multi-probe chord + turn-angle + max segment length + max parameter step。以 fixture matrix 决定默认组合，不以单一阈值命名最终算法。

## Phase 4：参数与极坐标

统一参数保序、周期边界、负半径/过极点诊断和非均匀参数速度处理；极坐标保留 provenance，再委托参数 backend。

## Phase 5：结构探索

建立独立 exploratory result：特征候选、风险区间、不确定区间和预算不足状态。先做多尺度/非二进制 probe，再评估导数、曲率、CAS 奇异提示；不把 exploratory 降级为 precise 的更密配置。

## Phase 6：艺术采样基础

先实现固定 seed 的节奏、受控随机、缺失和聚簇四种 primitive 生成，分清参数域、几何域、表现域三层；建立 preview/high-quality 风格一致性和动画连续性测试。

## Phase 7：隐式曲线

固化 Marching Squares baseline 的 ambiguous cell 诊断/渐近判据/拓扑 fixtures；支持不连通组件和奇异曲线测试。只有在 baseline 可评测后再决定四叉树。

## Phase 8：交互性能、缓存与增量更新

后台采样 Task、取消、可复用母线、viewport/strategy cache key、preview-to-final 增量更新，统一 committed render/preview/hit-test 的结果来源。

## Phase 9：高级区间分析与精确模式

按 capability 引入区间求值、导数界、奇异点候选和更强的确定性保证；所有能力以可选 capability 注入，不让 MathCore 被 UI 或单一 CAS 后端绑死。

## 进入生产实现的条件

当前不建议直接进入“大规模生产自适应采样器”实现。具备进入 Phase 1 的条件：核心代码和基础测试已存在、输入/输出边界可观察、可建立独立 harness。进入 Phase 2/3 前必须先解决：实验指标、路径对照、取消/预算协议和 legacy/semantic 一致性验收。

