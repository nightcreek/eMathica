# Plot Sampling Experiment Plan

## 1. 实验目标

建立独立于 SwiftUI renderer 的 harness，使同一表达式、同一视口、同一时间预算、同一最大求值次数和同一点数上限运行不同策略。第一阶段允许直接复用 `EMathicaMathCore`，但不得把实验结果写回生产默认配置。

建议的最小输入：

```text
Expression / GraphIntent
Viewport: world rect + pixel width/height
Budget: wall time, max evaluations, max points/primitives
Quality + Intent + deterministic seed
Strategy identifier + version
```

建议输出 JSONL/CSV：request key、strategy、seed、status、evaluation count、point/segment/primitive count、elapsed time、diagnostics、metrics、determinism hash。

## 2. 测试函数集

### 一维基础和风险

`0`、`x`、`x²`、`x³`、`sin(x)`、`cos(x)`、`exp(x)`、`abs(x)`、`sqrt(abs(x))`、`cbrt(x)`（当前 evaluator 若不支持 cbrt 应记录为 unsupported，不伪造通过）。

`1/x`、`tan(x)`、`ln(x)`、`sqrt(x)`、`floor(x)`、`sign(x)`；`sin(100x)`、`sin(x²)`、`sin(1/x)`、`sin(kx)` with variable `k`；`exp(20x)`、`x^20`、`1/(x-a)` 和极小/极大系数。

### 参数/极坐标

circle、ellipse、spiral、Lissajous、cusp、自交曲线、非均匀参数速度曲线；polar circle、rose、spiral、negative radius、crossing the pole。

### 隐式

circle、ellipse、hyperbola、lemniscate、两个不连通组件、鞍点歧义、奇异隐式曲线；同时记录当前 evaluator/GraphIntent 是否可表达该 fixture。

### 艺术

至少选 `sin(x)`、Lissajous、自交或 cusp 三条曲线，分别运行节奏、受控随机、缺失、聚簇、多尺度叠加和函数驱动控制。

## 3. 视口矩阵

每个函数至少覆盖：

- `[-5,5]`、`[-50,50]`、窄窗口和高缩放窗口；
- 512×320、1024×640、手机尺寸和高 DPI 等比例视口；
- 平移跨过奇异点/定义域边界；
- 相邻缩放级别（例如 scale 0.9×、1×、1.1×）。

## 4. 指标

### A 准确绘图

求值次数、点/段数、最大/平均屏幕误差、错误连接间断、已知高频结构召回、尖点保留、预算是否满足、缩放后有效细节增长、相邻缩放点分布抖动、确定性 hash、取消延迟。

屏幕误差需要高密度参考样本或解析真值；“无参考时误差未知”，不能用采样器自己的中点误差代替最终指标。

### B 结构探索

已知奇异点/边界/窄峰/高频区发现率、误报率、不确定区间召回、预算不足时是否明确返回 `uncertain`、是否能区分“没有结构”和“未找到”。

### C 艺术表现

固定种子复现、参数连续变化稳定、动画时间连续、原曲线辨识度、密度/节奏/聚簇/缺失符合定义、非折线 primitive 输出能力、预览与最终风格一致性。

## 5. 对照策略和验收

第一轮只比较：uniform、screen-initial、single-midpoint、multi-probe、turn-angle、multi-scale probe、Marching Squares baseline、三种艺术最小策略。每轮固定 strategy version，避免策略实现变化污染结果。

第一阶段不以“平均点数最低”为胜负标准。应形成 per-fixture failure matrix，并保留失败样本、诊断和预算耗尽状态。

