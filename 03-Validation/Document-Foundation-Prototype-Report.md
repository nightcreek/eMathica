# Document 基础契约原型报告

状态：**局部原型验证完成；真实产品纵切未开始。** 决策状态以[架构决策状态表](Architecture-Decision-Status.md)为准。

## 问题

既有 Identity 原型把引用复制进 `IdentityRecord.references`，没有证明真实领域载荷能自行提取和改写引用；既有 typed partition 候选 A 将运行时状态保存为 bytes，没有比较已解码 value runtime；两者也没有证明身份与多个分区可以原子提交。

本轮只修正这些证据缺口，不实现 Plane、Persistence 或正式 Document API。

## 根因与所有权

- Entity 身份与 owner locator 属于 Document；引用角色和引用位置属于 Geometry/Notebook 定义。
- 原子作者状态属于 Document 提交边界；分区语义校验和 copy rewrite 由领域 capability 提供。
- 运行时表示属于 Document；稳定编码属于领域 codec 与 Persistence 边界。

因此不能用 Document 侧可编辑引用表补齐领域能力，也不能让 Geometry 为获得稳定 ID 而导入 Document。

## 变更

新增隔离 SwiftPM 实验 [document-foundation-prototype](../05-Prototypes/document-foundation-prototype/README.md)：

- `DocumentFoundationModel` 使用 string-backed typed ID、`EntityAddress`、owner partition record、显式 capability catalog 和 value-based runtime；
- Geometry/Notebook fixture target 以泛型 reference 保持对 Document 零依赖；
- Integration target 对真实点、圆和 Notebook embed 载荷提供 entity enumeration、reference extraction、copy rewrite 和 codec；
- `DocumentStore` 用一个无 suspension point 的 actor 操作组合跨分区候选、校验并发布；
- archive/reopen 在 capability 不可用时保留 opaque bytes；
- editable 但不可保存的 capability 被拒绝，避免运行时/存储能力静默分叉。

## 架构影响

- **数学语义：** 圆的 `center/through` 和 Notebook embed 保持在各自领域定义；Document 只消费派生 edge。
- **身份与生命周期：** `DocumentID + EntityID` 负责运行时地址，`EntityRecord.ownerPartitionID` 负责定位定义所有者；未引入中央对象类型枚举。
- **模块边界：** type erasure 限制在 Document package 内部；Integration 同时依赖领域与 Document，领域不反向依赖。
- **消费者与兼容：** unknown partition 只 round-trip，不获得 edit/copy/delete 安全声明。
- **临时路径：** fixture domain、string ID 和 JSON codec 均只服务原型，进入真实纵切后删除或由正式类型替换。

## 验证

- **测试：** 9 项 Swift Testing 通过，覆盖真实载荷引用、跨域 copy、失联引用、文档作用域、原子成功/失败、unknown round-trip 和 capability profile。
- **构建：** Apple Swift 6.4 debug test 与 release benchmark 可编译。
- **并发：** Swift 6 `@Sendable` 检查生效；候选闭包内无 `await`，失败前不发布 current snapshot。
- **性能：** 单次本机微基准显示 bytes-based 每次 JSON 解码/编码成本明显高于 value envelope 访问；只用于确定下一轮测量方向。
- **未验证：** 产品 Package、真实 Persistence、Plane 交互、内存峰值、复杂编辑复制、六平台和公开 ABI。

## 验证级别

当前最高级别：**isolated prototype / PROTOTYPED 范围证据**。它证明候选可以用 Swift 6 编译并满足列出的 9 个案例；不证明真实调用链或产品交互成立。

## 剩余风险

1. marker protocol 无法在类型系统中完全证明深度不可变，需要正式值准入规则与 reference-backed 反例测试。
2. owner locator 只到 partition；若领域内部定义不以 `EntityID` 直接索引，还需领域提供局部 locator，不能塞进中央 type enum。
3. capability catalog 同时承担 runtime 与 codec 信息只是原型便利；正式设计应让 Persistence codec owner 清楚，同时以 open-time profile 检查二者闭包。
4. actor 原子提交已证明，异步候选校验、superseded、观察顺序和结果资格仍未实现。
5. benchmark 没有测大值修改的 copy-on-write 和内存留存，不能据此选择候选 B。

## 后续门禁

1. 用真实 `Geometry.Definitions` 和 `Notebook.Model` target 替换 fixture，确认无需影子 DTO。
2. 增加 representative large-document benchmark：读取、单点编辑、批量 copy、快照并存、archive、峰值内存。
3. 贯通 Document → Persistence → Reopen，验证 codec profile、unknown resource 和同目标保存发布。
4. 贯通 MathSemantics → Geometry → Document → Plane，再验证 preview、取消、迟到结果与双视图。
