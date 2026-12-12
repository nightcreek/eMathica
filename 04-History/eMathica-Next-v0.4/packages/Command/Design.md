# Command

状态：DRAFT，讨论稿。

## 目标与权威

Command 提供可携带类型化意图的交互传输、执行结果状态、取消/来源元数据和分发边界。意图表达“用户想做什么”，数学领域负责解释有效性，DocumentRuntime/文档用例负责事务和提交。Command 不拥有对象定义、文档快照、历史、计算算法、UI 行为或所有用例的统一枚举。不同产品可以让工具栏、快捷键、脚本和未来自然语言入口产生同一领域意图，再由产品端 adapter 接到相应 Feature。

本包 API 必须可扩展而不要求中央 enum 列出全部领域命令。类型化意图由其所有者定义；Command 只定义包内通用传递契约。不得通过 Any 字典把类型安全伪装成动态命令仓库。

## 操作草案

| 操作 | 输入 | 输出/失败 | 主要消费者 |
|---|---|---|---|
| `submit(typedIntent, context)` | 已类型化意图、来源上下文 | 接收句柄或明确 unsupported | 产品 App/Feature |
| `dispatch(intent, adapter)` | 意图、产品侧 adapter | typed result/diagnostic/cancelled | 产品组合层 |
| `cancel(handle)` | 活动命令句柄 | 取消请求及最终状态 | UI/产品运行时 |
| `report(result, target)` | 结果与消费目标 | 成功、无变化、失败或待处理状态 | 调用者 |

伪签名仅描述操作，不承诺具体 Swift associated type 方案。处理失败必须让调用者可见；准备/校验阶段无副作用，只有明确文档用例才能提交变化。

## 依赖与流程

唯一源码依赖：无。禁止导入 DocumentModel、DocumentRuntime、数学领域、Projection、Persistence、UI 或外部平台框架。Command 不承载每个领域的具体类型依赖；产品 Feature/App 定义领域 typed intent 与 adapter，组合层完成分派，不建立所有用例的中央 enum/registry。必要时可在消费侧用静态泛型路由或显式组合，不新增大框架。

流程：用户选择“以 A 为圆心、经过 B 作圆”工具 → Plane UI adapter 构造几何领域拥有的 typed intent → Command 传递给 Feature handler → handler 读取一致快照并调用 Geometry 校验 → DocumentRuntime 提交新对象与展示实例 → 返回对象 ID/诊断 → UI 更新。Command 本身不决定圆是否有效、不分配数学 Entity 身份，也不做求值。

## 生命周期、取消与兼容

意图在创建后不可因 UI 文本变化而改写；长任务的取消必须报告已取消/已完成/失败状态。取消不能回滚已经独立提交的事务，回滚通过显式撤销用例执行。重复点击是否去重由用例语义决定，不能全局假设所有命令幂等。命令历史可记录来源和摘要，但不等同持久文档内容或撤销栈。平台输入适配放 UI 层，Command core 保持不依赖平台。

## 旧项目证据、取舍与验收

旧项目 `EMathicaCommandKit`、Plane/Space 的 command handlers 和 `CalculatorModuleRegistry` 展示命令契约与产品路由线索；`EMathicaWorkspaceKit` 对多个领域和交互包的聚合，也警示 Command 不应再次成为统一全能执行中心。旧代码接线/测试均不是新方案证据。相比让每个 Feature 自建命令总线，共享窄传输契约可统一取消和诊断；代价是复杂事务与业务结果仍由 Feature 定义。

验收：来自两种 UI 入口的同一意图调用同一用例；未知意图显式 unsupported；命令校验失败不产生文档变更；成功结果明确返回 Entity ID 或诊断；取消态不可伪装成功；新增一个领域意图无需修改 Command 的中央枚举。未决：命令来源上下文、幂等键、结果生命周期与异步报告方式。开发不得把工具 ID、命令名称字符串当数学定义或对象身份。

## 接口消费示意与首期独立任务

具体 intent 类型归领域/Product Feature 所有；Command 提供类型保真的传递结果与来源元数据，不需要中心化列举所有 case。下例中 CircleIntent 是 Plane Feature 自己定义的值，Command 只包裹/传递，不解释它。

```text
intent = PlaneFeature.CircleIntent(center: ARef, through: BRef)
envelope = Command.submit(intent, source: toolbar)
result = planeAdapter.handle(envelope, context: activeDocument)
switch result {
  case prepared(candidate): runtime.propose(activeEdit, candidate)
  case rejected(diagnostics): UI.show(diagnostics) // 文档未变
  case unsupported(reason): UI.showUnsupported(reason)
}
Command.report(result, to: originatingConsumer)
```

Feature handler 检查一致快照、类型角色和领域结果；Runtime 决定事务提交。失败例：缺少 B 引用时 handler 返回诊断且不创建半成品；执行已提交后才收到取消，取消报告不能伪称回滚，需另发撤销用例。找不到该 Feature handler 时显式 unsupported，不能落到万能默认 handler。

首个独立任务：验证两个输入入口如何构造同一个 typed intent 并进入一个产品用例；范围只定义通用 envelope/result/cancellation 语义，不统一领域命令枚举；未决前置为 intent 的 Sendable/生命周期需求、异步结果来源标识和去重策略。交付为一页接线伪代码、失败状态表与类型所有者清单，不实现应用命令总线。验收：Command 零源码依赖；新 Feature intent 无需修改 Command 中央列表；失败不改文档；取消不隐式回滚已提交事务；产品侧静态路由可替代全局 registry。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：无内部包依赖。

清单中的直接源码消费者：[PlaneFeature](../PlaneFeature/Design.md)、[NotebookFeature](../NotebookFeature/Design.md)、[SpaceFeature](../SpaceFeature/Design.md)。消费者名单不是反向依赖。
