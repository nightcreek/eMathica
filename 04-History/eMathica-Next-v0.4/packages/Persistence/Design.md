# Persistence

状态：DRAFT，讨论稿；文件格式与 D04 未冻结。

## 目标与权威

Persistence 负责把 DocumentModel 的已提交快照编码、写入、读取、解码和迁移为版本化文档格式。它不拥有数学含义或编辑内存模型；文件内容不能成为唯一数学权威。普通保存只读取已提交快照，不混入编辑候选、投影、采样、GPU 或 renderer cache。Entity ID、定义、显式约束、展示实例与必要兼容元数据应可恢复；依赖索引及求值结果可重建。

未知领域载荷保留、重存和可编辑性分开处理（D04）。能原样保留未知字节，不意味着 Persistence 可以解读、求值或编辑。不得使用无 schema 的 Any 字典冒充稳定契约，也不得创建中心对象枚举来承接所有领域。

## 操作草案

| 操作 | 输入 | 输出/失败 | 主要消费者 |
|---|---|---|---|
| `encode(committedSnapshot, formatPolicy)` | 已提交快照、兼容策略 | 版本化 bytes/包计划或不可编码诊断 | App IO adapter |
| `decode(bytes, supportedCapabilities)` | 字节与能力支持集 | DocumentModel 快照/未知 capability/迁移诊断 | App IO adapter |
| `migrate(payload, fromVersion, toVersion)` | 旧载荷与版本 | 新载荷或明确阻断错误 | Persistence |
| `write(snapshot, destination)` | 已提交快照及目标 | 发布成功与对应提交标识，或 I/O 失败 | App/DocumentRuntime port |
| `read(source)` | 位置/句柄 | 快照或 corruption/unsupported 错误 | App |

接口草案不确定字节是否为 Swift Data、包目录或流。失败必须区分损坏、版本未知、必要能力缺失、引用缺失与访问失败。

## 依赖与流程

唯一源码依赖：DocumentModel。禁止直接依赖 Geometry、MathSemantics、Projection、Rendering、UI 或命令包。平台文件系统适配位于产品 App/Feature；Persistence 编码器不得通过重建渲染图像来恢复定义。公式字段使用 FormulaModel 持久契约，由 DocumentModel 的载荷边界提供给 Persistence，但本包不另依赖其他包，必要转换由模型 adapter 注入/承载。

流程：用户保存 → Runtime 选定提交 D0 → Persistence 编码 D0 并写目标 → 发布该目标的保存成功(commit D0) → 如此期间已形成 D1，D1 继续标为未保存。对同一文件目标串行发布，避免晚完成的 D0 覆盖 D1。读入时迁移格式 → 恢复稳定身份和定义 → 缺失扩展保留可诊断状态，不构造伪对象。

## 生命周期、兼容与平台

格式版本与 capability 版本需有清晰兼容政策；旧格式只通过显式 migration path 读取，不在解码器里静默猜测。保存成功绑定到明确快照，不因较早保存任务回调清除较新修改标记。临时导入/导出与原项目写入目标隔离。纯编解码路径避免平台 UI 依赖，文件 I/O 适配不成为跨平台声明的证据。

## 旧项目证据、取舍与验收

旧 DocumentKit `PersistenceFoundation.swift`（当前工作树 untracked）尝试 ProjectManifest、Entity envelope、typed relationship、capability payload 和 unknown field 保存；`LocalProjectStore.saveNotebookBundle` 同时发布 project capability 与 notebook sidecars。可借鉴版本化与兼容问题，不能照搬双写为已证明原子事务。相比每个领域自行写文件格式，集中编码边界利于兼容；代价是不能让格式模型反向统治数学领域。

验收：保存/读取保留 ID、定义和两展示实例；未知能力不能被宣称可编辑；删除所有派生缓存后仍可恢复定义；D0 保存完成不把 D1 标为已保存；旧格式显式迁移失败时不静默丢数据；损坏状态可定位。未决：D03载荷形状、D04未知载荷保留、包目录原子发布细节与恢复策略。开发不得以序列化成功推断语义恢复正确。

## 接口消费示意与首期独立任务

Persistence 接收 Runtime 选定的已提交 DocumentModel 快照；同一目标发布由 App/IO adapter 串行。D03 候选接线是受控不可变 owner 分区：领域 owner 提供 `validate/freeze` adapter，Persistence 在调用方注入 owner codec 后编码/解码该分区；Persistence 不直接依赖各领域，也不解释其内容。

```text
snapshot = runtime.readSnapshot(openDocumentID, mode: committed)
checked = ownerAdapter.validatePartition(snapshot.partition(ownerKey))
if checked.rejectsEncoding: return diagnosticWithoutWrite
encoded = Persistence.encode(snapshot, ownerCodecs: injectedCodecs)
writeResult = ioAdapter.publishSerially(target, encoded, commitID)
if writeResult.isSuccess:
    runtime.markSaved(writeResult.commitBasis, writeResult.destination)
else:
    return writeDiagnostic // 保存基准不变
decoded = Persistence.decode(bytes, ownerCodecs: injectedCodecs)
if decoded.isRestorableUnderPolicy:
    app.open(runtime, decoded.snapshot) // App提供快照，Runtime管理活动文档
else:
    return decodeDiagnostic // 不创建伪空文档
```

若 owner codec 缺失，未知分区只能按 D04 定义保留/阻断，不能声称可编辑；校验与字节编解码不由 DocumentModel 实现。失败例：旧格式损坏时返回 corruption/diagnostic，不静默构造空文档；D0 写入晚完成时不能覆盖已发布 D1，同一目标必须串行。

首个独立任务：定义一个版本化项目快照的 encode/decode/publish 行为，范围含已知 DocumentModel 核心记录和一个可选 owner 分区的 adapter spike；未决前置 D03 分区封装、D04 未知字节保留和平台原子发布保证须保持显式候选。交付为格式版本草案、迁移表、未知分区策略和同目标发布时序，不实现领域 codec。验收：保存只读已提交快照；decode 不改变身份；缺失 owner 能力不伪称完整恢复；D0 保存回调不清除 D1 未保存状态。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[DocumentModel](../DocumentModel/Design.md)。

清单中的直接源码消费者：由 App、工具入口或外部制品消费端接入；详见本包接口表。消费者名单不是反向依赖。
