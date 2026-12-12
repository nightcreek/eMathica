# Export

状态：DRAFT，讨论稿。

## 目标与权威

Export 编排用户选择的输出用途、格式、尺寸/质量设置，并将已提交文档内容转换为文件或数据流。它不是 DocumentModel 的存储层，也不解释数学定义、采样或绘图。导出的语义来源是文档快照；展示配置按目标要求参与确定外观。通用编码与格式策略由 Export 拥有；产品如何将对象投影为画面、表格或其他内容，由产品端注入 provider 完成。

Export 可通过注入 provider 接收投影、编码、渲染能力，但唯一源码依赖严格为 DocumentModel、Presentation；不得直接导入 Projection、Rendering、Sampling 或 Geometry。这样确保格式包不反向拥有产品数学解释，也避免把 Rendering 拉进 Export 依赖闭包。

## 操作草案

| 操作 | 输入 | 输出/失败 | 主要消费者 |
|---|---|---|---|
| `plan(snapshot, presentation, request)` | 已提交快照、展示配置、目标格式/用途 | 可执行计划或 unsupported/invalid options | 产品 Feature |
| `produce(plan, provider, sink)` | 计划、注入 provider、输出 sink | 成品、进度/取消状态或失败诊断 | App |
| `cancel(exportID)` | 活动导出标识 | 请求停止后续阶段；已完成写入仍需报告 | App |
| `validate(snapshot, request)` | 内容和导出目标 | 缺失内容、不可表达能力、质量不符诊断 | App/用户界面 |

伪签名不是实现 API。provider 可按目标向产品索取投影/渲染帧/文本编码，但不能把 UI 当前屏幕截图默认为正式输出。

## 依赖与流程

唯一源码依赖：DocumentModel、Presentation。禁止直接导入 Rendering、Projection、Sampling、MathSemantics、Geometry 或平台 UI；由产品端 adapter 实现 export provider，并在 App composition 注入。消费者使用 Export 不表示 Export 依赖消费者。

流程：用户选择导出 Plane PDF/SVG → App 固定已提交快照和展示配置 → Export 校验用途与格式 → 注入的 Plane provider 按约定产生 projection/rendering 输入 → Export 编码/组织格式数据并写临时目标 → 成功后发布文件并报告结果。provider 返回失败、缺失扩展或低于质量要求时，不能输出伪成功文件。动画逐帧导出沿用同一已选快照/时间计划，frame provider 属产品 adapter。

## 生命周期、取消与目标接纳

每个导出结果绑定请求用途、提交快照、展示配置及质量要求；预览帧不能自动替代精确测量/正式导出内容。取消后已产生的文件片段不得冒充完整成品；写入应采用临时目标后成功发布的策略（具体文件原子性由平台 adapter 验证）。同一路径的同时写入本设计先要求串行。展示缩放/样式是否影响输出，取决于 Export request 明确选择的视图/输出配置。导出失败不改变文档保存状态。

## 旧项目证据、取舍与验收

旧 `EMathicaExportKit` 有 Exporter、ExportRenderBackend 与文件写入端口；Plane `PlaneExportAdapter` 将 Plane 内容提供给格式包。但 DocumentAndExport 状态文档记录 PNG/SVG 仍在双轨迁移，CoreHome 也有独立预览导出路径。可提取注入边界和格式计划，不能声称导出路径已完全统一。相比 Export 直接依赖 Rendering，provider 方案保留产品归属；代价是注入契约需覆盖 provider 失败、质量和取消。

验收：旧文档快照导出不读入未提交候选；缺失对象能力给出明确失败；取消无完整目标文件；导出完成不把文档标为已保存；同一目标串行发布；低质量预览不冒充正式输出。未决：格式集合、目标质量分类、provider 输出模型、原子发布平台保证。开发不得在 Export 内重算数学、隐式抓取当前屏幕或直接导入 Rendering。

## 接口消费示意与首期独立任务

App 从 Runtime 取得已提交快照和 Presentation 输出配置，再传入 Export；产品端 provider 负责 Projection、产品编码或渲染，再以 Export 允许的 provider 形状注入。Export 不导入 Projection/Rendering，也不把 app 屏幕截图当默认正式内容。完成文件只代表导出成功，不改变文档保存状态。

```text
snapshot = runtime.readSnapshot(documentID, mode: committed)
request = ExportRequest(snapshot, presentation, purpose: svg, quality: final)
validation = Export.validate(snapshot, request)
if validation.rejectsExport: return diagnosticWithoutPublication
plan = Export.plan(request) // valid / unsupported / invalidTarget
payload = provider.produce(plan, from: snapshot) // projected/rendered/encoded candidate
check = consumer.checkTarget(payload, request, quality: final)
if check.rejectsTarget or request.isCancelled: return diagnosticWithoutPublication
published = sink.publishSerially(target, payload, requestID)
consumer.reportExport(requestID, check, published)
```

Export 先检查用途和格式，消费目标再核验 provider 结果对应快照与质量；失败时不发布完整目标文件。失败例：provider 表示未知对象缺失却只返回部分成功内容时，正式导出应中止或明确标为部分结果；取消发生于临时文件阶段时清理/隔离片段，不能冒充完整文件。低质量预览不能替代精确测量/最终导出。

首个独立任务：设计一个 SVG/PNG 静态快照导出流程，范围是 request、provider 接口语义、目标质量检查和串行发布顺序；未决前置为 Export 的目标质量分类、provider 传递模型和平台原子 rename 保证。交付为两阶段流程、失败矩阵和产品 Feature adapter 接线说明，不写 exporter 实现。验收：仅依赖 DocumentModel/Presentation；旧快照导出不读候选编辑；未支持结果显式失败；取消无完整目标；导出不改变 saved commit 标记。

## 关联设计文档

共同约束：[共同设计约束](../../00-共同设计约束.md)；全局接线：[跨包调用与验收](../../02-跨包调用与验收.md)。

允许直接源码依赖：[DocumentModel](../DocumentModel/Design.md)、[Presentation](../Presentation/Design.md)。

清单中的直接源码消费者：由 App、工具入口或外部制品消费端接入；详见本包接口表。消费者名单不是反向依赖。
