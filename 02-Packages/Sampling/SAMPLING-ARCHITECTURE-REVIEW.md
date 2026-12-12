# Sampling 受限公共 API 架构评审

**评审结论：Conditional Pass（有条件通过设计，未批准实施）**
**范围：** 对 `SAMPLING-PUBLIC-API-DESIGN.md` 及 `SAMPLING-COMPATIBILITY-MIGRATION.md` 作架构准入评审。
**当前分支：** `nightcreek/sampling-autonomous-optimization`。
**正式决策：** D06 `VERTICAL_SLICE_VALIDATED`、D07 `FROZEN`；本评审未更改其机器或人工状态。

## 结论

提案可进入正式实现任务的范围/命名审查，因为它保留 D07 的单一 Sampling facade 和隐藏策略，把 Curve 与 Surface 区分为明确类型，并将数学定义、数值 evaluator、覆盖证据、运行结果、Plane 接纳和 Canvas 显示留给各自 owner。提案不会将当前 D06 显函数纵切扩大为“完整采样已验证”，也不会把 Space prototype 写作产品功能。

**Conditional** 的原因：现有 Plane result 无完整 span ledger；任意 evaluator/provider 及其数学来源的对应未经通用认证；Space 仍是孤立原型；公共错误、命名和 ABI 策略未作正式 owner 决策；网格局部有效性不覆盖全局嵌入。进入实现之前应关闭下述条件，但不需要为了 API 命名而改写 D06/D07。

## 评审矩阵

| 审查项 | 证据 / 判断 | 状态 |
|---|---|---|
| 数学权威与 AST | 请求直接使用 `MathSemantics.Expr`、`Symbol`、`Condition`；Sampling 不解析 Formula/LaTeX，不拥有数学定义 | 通过 |
| 依赖方向 | 提案允许 Sampling → MathSemantics；PlaneFeature、NumericalComputation 在 Sampling 上层；Geometry 不依赖 Sampling | 通过；实现时核依赖图 |
| API facade | 延续 `SamplingEngine.sample` 重载；无公共策略注册表或第二契约 authority | 通过 |
| 维度语义 | 曲线的参数轴/segment 与曲面的参数矩形/cell/triangle/mesh 分离 | 通过 |
| 质量与误差 | world/pixel/position/normal 目标分离；有限观察与条件 bound、end-to-end evidence 分级；缺少证据为 unknown | 设计充分；实现仍需证据审计 |
| coverage / discontinuity | point strata + open spans，surface cell complex 保留形状；unresolved/unexecuted 不桥接 | 设计充分；Plane 旧结果无法无损升级 |
| source freshness | Sampling 返回候选 basis，consumer 承担 currentness；不向 Sampling 加 `isCurrent` | 与现状和 D06 一致 |
| Space topology | 参数域覆盖、local topology、global embedding 分开；Iteration 740 反例明确限制 | 通过但仅限受限域；不得宣称无自交 |
| budget / cancellation | sampler 可拥有的计数在边界 reserve；同步 evaluator 只协作取消；墙钟和内存不承诺硬限 | 通过；实现需展示超限语义 |
| 演进 / ABI | 建议 source compatibility、legacy projection 暂留；实际发布/ABI 模式未知 | 待正式 owner 决策 |
| 迁移可逆性 | 旧→新为 lossy/unknown；新→旧仅展示投影；Plane/Space 分开阶段迁移 | 通过；实现不得偷增证据等级 |

## 条件 / 进入实现前的门槛

1. Sampling owner 批准精确 Swift public names、construction/validation errors、actor/sendability 与 collection semantics。
2. Plane owner 选择完整覆盖 producer 路径，确保 result 每条连接与其 parameter span/evidence 有可追溯关系。不能让 adapter 从 legacy points 推导该数据。
3. evaluator owner 固定 evaluator identity/revision 的生命周期，并说明 source expressions 与 evaluator closure 的映射责任。可信 provider 许可表不应由待评估证据自身注册。
4. Surface owner 限定完整矩形域与支持的 triangle/rectangle cell complex；拓扑证书假设、数值边界和 global embedding unknown 需在调用点可见。
5. 编写/执行正式 API 契约测试：错 basis、completed+unknown、budget/cancelled+unexecuted、gap 不桥接、evidence conflict/order invariance、triangle-preserving mapping、degenerate normal unknown。
6. Profiling coverage-ledger 内存与 assess 延迟；当前原型只测了一个大 ledger 的 assessment/构建时间而无峰值 RSS，因此不能据其承诺 runtime overhead。
7. Plane 切换之前完成旧结果到展示 projection 的差分检查、stale candidate 拒绝与必要的保存/重新打开检查；SpaceFeature 另设验收。

## 不构成门槛或暗示的事项

- D06 状态不是本提案的投票对象。本提案明确指出范围差异；若正式批准扩大 D06 适用能力，应另走 D06 决策更新流程。
- D07 保持原则级冻结。若实现改为多个 Sampling 权威、公共策略插件化、Sampling 依赖具体 NumericalComputation/Plane，才按 D07 reopen 条件复核。
- API 可先对已支持曲线做 additive producer contract；Surface 作为独立后续实现，不要求为获得 Curve API 而先交付 SpaceFeature。
- 本评审不是 release review、performance claim、UI 验收、通用数学证明或公共 ABI 稳定承诺。

## 验证证据与缺口

- 独立 `PublicSamplingAPIDesign` SwiftPM 原型只依赖 MathSemantics，Debug/Release 各 5 项测试覆盖请求类型/参数域、冻结 view revision 要求、piecewise 独立域与共享预算、曲线断段、参数对应、surface 三角与未执行覆盖语义。测试 target 使用普通 module import 与 public initializers。它证明草案模型可编译，不证明 ABI/API 可用性、采样器输出、performance 或数学 theorem。
- 内部 `SamplingContractPrototype` 另有其 Debug/Release 20 项合同测试和受限 coverage/evidence 验证；该实验与本次公共 API 型别原型目的不同，不能把前者测试数计入后者。
- D06/D07 状态和限制依据 `03-Validation/Architecture-Decision-Status.md` 与 `architecture-decisions.json`；设计案不改这些文件。
- 未验证：调用方编译/集成、Swift ABI、Notebook 保存/reopen、渲染/Export、device、多平台、峰值内存、end-to-end floating point error、global surface embedding。

## 最终建议

**Design Pass with Conditions / Conditional Pass.** 允许该受限方案进入正式 API owner 评审及单独实施任务拆分。未满足上节门槛前，不应替换正式 Sampling API 或 Plane 调用路径；SpaceFeature 恢复需独立批准。当前实验分支的文档与隔离原型不是 mainline 合并请求，也不修改 D06/D07。
