# Strategy Evaluation

## Evaluation template

### Uniform

**Overview**：固定参数区间数量，作为最小性能与混叠基线。

**Strengths**：简单、确定、易于建立 Reference Sampling 对照。

**Weaknesses**：不感知屏幕几何、局部曲率、定义域边界或高频结构。

**Typical Failure**：周期压缩、尖点欠采样、间断附近危险连接。

**Current Evidence**：只能作为基线，不能作为生产默认 Strategy。

**Recommended Usage**：参考基线、回归对照和高密度实验参考。

### Single Midpoint

**Overview**：使用端点与单个中点的屏幕空间弦误差进行递归细分。

**Strengths**：成本较低；对普通连续曲线有效；行为容易解释。

**Weaknesses**：对称振荡可能在中点处隐藏；单一 probe 不能证明区间内没有结构。

**Typical Failure**：`sin(kx)` 高频区间漏采，尤其在预算和点数上限下。

**Current Evidence**：是有价值的 adaptive baseline，但不是高频安全保证。

**Recommended Usage**：低频数学曲线的对照策略，或作为组合策略的低成本 refinement。

### Multi-Probe

**Overview**：在 1/4、1/2、3/4 位置进行确定性探测。

**Strengths**：降低单个中点恰好隐藏结构的风险；probe provenance 可记录。

**Weaknesses**：每个细分区间的 probe 成本更高；仍不能发现所有高频结构。

**Typical Failure**：在统一 evaluation budget 下，额外探测消耗预算但 recall 未必提高。

**Current Evidence**：当前固定矩阵没有显示全局优势。

**Recommended Usage**：作为条件式 refinement 和后续实验候选，不作为无条件默认。

### Screen Initial + Single Midpoint

**Overview**：按 Logical Point 间距建立屏幕驱动初始区间，再使用 Single Midpoint。

**Strengths**：普通曲线几何误差改善；初始密度与 viewport 关联；在当前高频矩阵中通常优于 Screen Initial + Multi-Probe。

**Weaknesses**：屏幕初始密度不能替代频率分析；预算不足时仍会漏采。

**Typical Failure**：高频周期数量超过预算时仍出现 aliasing。

**Current Evidence**：当前最有价值的准确绘图实验基线，但尚不足以成为生产默认。

**Recommended Usage**：Phase 1.5 后续实验的主要 baseline。

### Screen Initial + Multi-Probe

**Overview**：按屏幕驱动初始区间，再使用 Multi-Probe refinement。

**Strengths**：结合初始屏幕密度和多位置探测；协议上适合继续比较。

**Weaknesses**：probe 成本高；相同预算下可能输出更少有效结构。

**Typical Failure**：`sin(100x)` 等高频 case 中 recall 低于 Screen Initial + Single Midpoint。

**Current Evidence**：当前未证明优于 Screen Initial + Single Midpoint。

**Recommended Usage**：仅在实验或特定风险区域中条件式启用。

## Comparison

没有证据支持单一 Sampling Strategy 全局胜出。生产方向应支持 Strategy Selection、Budget Scheduling 和 Discontinuity Classification，并按曲线类别、视口和预算选择组合，而不是固定 Single Midpoint 或固定 Multi-Probe。

## Adaptive Surface Best-First Quadtree

**Overview**：以 patch error/risk 为 priority，使用全局 best-first refinement、probe cache、2:1 balance 和 conforming triangulation。

**Expected Strengths**：平面可停在 2 triangles；局部高曲率优先获得预算；triangle budget 可作为 hard limit。

**Known Risks**：误差 estimator 可能漏掉未探测结构；balance/transition 会放大单次 split 成本；定义域边界不能仅由几何误差处理。

**Current Evidence**：Phase 6.8 只有 test-only reference scheduler 的架构契约证据，尚无生产精度、性能或 topology 对比数据。

**Recommended Usage**：继续作为实验候选；当前不得替换生产 `AdaptiveSurfaceSampler`。
