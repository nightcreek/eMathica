# Plot Sampling Risk Register

| 风险 | 当前证据/触发点 | 影响 | 缓解与验收 |
|---|---|---|---|
| 高频漏采 | uniform、单中点；代码注释承认 exploratory probe 未实现 | 丢峰/丢零点 | 多点 probe + 多尺度 fixture；报告 uncertain |
| 渐近线误连 | 单跳跃阈值和越界切段 | 错误跨断点连线 | 独立 domain/singularity detector；断段回归 |
| 无限递归 | 当前有 depth cap，但未来自适应可能扩张 | 卡死/栈风险 | depth、node、time、evaluation budget 全部硬上限 |
| 点数爆炸 | 尖点、高曲率、噪声会不断细分 | 内存/卡顿 | max points、优先级队列、降级到 uncertain |
| 主线程阻塞 | 当前采样调用未见统一 Task/cancellation | 交互失去响应 | 后台任务 + cooperative cancellation + latency metric |
| 缓存失效 | 当前未见采样 cache/key | 重复求值或错误复用 | key 含表达式、环境、viewport、quality、intent、seed、strategy version |
| 缩放抖动 | 每次 viewport 重新均匀采样，未有稳定性设计 | 画面跳动 | 相邻 zoom fixture；分层母线/增量复用 |
| 浮点溢出 | evaluator 以 nonFinite 结束；坐标上限是采样层保护 | 假断点/漏结构 | 分类 overflow/nonFinite；保留原因 |
| 隐式拓扑错误 | Marching Squares case 5/10 使用固定配对 | 错连/断裂/组件数错 | ambiguous diagnostics、渐近判据、拓扑 fixtures |
| 艺术不可复现 | 当前无艺术采样/seed 协议 | 无法回放和测试 | seed、版本、时间采样器显式化 |
| 数学/艺术边界混乱 | 单质量枚举容易把 artistic 当低质量 | 语义和验收混乱 | `SamplingIntent` 与 `SamplingQuality` 分离 |
| AST 与采样耦合 | Plane 通过 AST JSON/lowering 进入 Expr；legacy 直接 AlgebraExpression | 复用困难 | evaluator/curve protocol；输入 bridge 独立 |
| CAS 接口不稳定 | `ExprEvaluator` 与 `AlgebraEvaluator` 两套语义 | 结果不一致 | 统一 numeric adapter，建立一致性矩阵 |
| 过早抽象 | 目前输出/策略仍在演进 | 迁移返工 | 先实验 target/内部协议，再 extraction |

## 未冻结决策

- 是否支持无限参数范围；
- 是否把导数/区间能力作为 CAS 可选 capability；
- 艺术 primitive 是否进入同一个 output enum；
- 隐式曲线自适应四叉树的首个里程碑；
- renderer/hit-test 是否必须消费完全相同的 sampled result。

