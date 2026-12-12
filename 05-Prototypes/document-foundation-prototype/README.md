# Document Foundation Prototype

状态：**隔离架构原型；不是 eMathica Next 产品源码，也不是已冻结 API。**

本原型补足前两个实验没有覆盖的三件事：

1. 引用只存在于真实 Geometry/Notebook 领域载荷中，`EntityRecord` 只保存存在性与 owner partition；
2. 身份记录、Geometry 定义和 Notebook 块可在一次同步、actor-isolated 提交中原子发布；
3. D03 候选 B 在运行时保存受控 type-erased `Sendable` 值，只在 archive/reopen 边界编码。

## Target 边界

| Target | 作用 | 依赖边界 |
|---|---|---|
| `DocumentFoundationModel` | typed ID、scope-bound address、owner locator、value runtime、显式 capability catalog、原子提交与 archive envelope | 不导入 Geometry/Notebook |
| `GeometryFixtureDomain` | 泛型点/圆定义和 Geometry graph | 不导入 Document |
| `NotebookFixtureDomain` | 泛型文本/数学对象嵌入块 | 不导入 Document |
| `DocumentFoundationIntegration` | 将两个领域值接入 Document capability；提取/复制改写真实载荷引用 | 同时理解双方，且不使用全局 registry |
| `DocumentFoundationBenchmark` | 对比 bytes-based 每读写编码与 value-based envelope 访问 | 只提供方向性本机数据 |

`package` 访问控制把 type erasure、未类型化替换和 catalog 构造限制在本 SwiftPM package 内。公开编辑入口只能用 typed capability；声明可编辑却没有保存 encoder 的 capability 会在候选阶段被拒绝。

## 已执行行为

Apple Swift 6.4、macOS arm64 下，Swift Testing 共 9 项通过：

- Geometry 圆的 `center/through` 与 Notebook embed 引用从领域定义提取；
- 同一次 copy 的 Geometry 与 Notebook 真实载荷按同一映射重写；
- 复制范围外引用保持原身份；
- 缺失依赖仍是定义中的显式引用；
- `DocumentID + EntityID` address 不能在另一文档解析；
- Geometry 与 Notebook 更新只在同一 revision 一次发布；
- 第二个分区修改失败时，第一个修改也不发布；
- unknown partition 以 opaque bytes 保存、重开和再保存；
- capability profile 分开报告 edit、reference、copy、save/open 等能力。

执行命令：

```sh
swift test --scratch-path /private/tmp/emathica-document-foundation-build
```

## 单次方向性微基准

Release 构建，5,000 个 Geometry 对象、1,000 个 Notebook 块、总编码载荷 312,864 bytes，各 50 次：

| 操作 | bytes-based | value-based |
|---|---:|---:|
| 读取两个分区 | 665,954,083 ns 总计，约 13.32 ms/次 | 6,166 ns 总计，约 0.000123 ms/次 |
| 替换 Geometry envelope | 494,218,167 ns 总计，约 9.88 ms/次 | 24,875 ns 总计，约 0.000498 ms/次 |

命令：

```sh
swift run -c release --scratch-path /private/tmp/emathica-document-foundation-release DocumentFoundationBenchmark
```

数字只说明“每次访问都 JSON encode/decode”在这个负载上有明显表示层成本。value-based 路径没有测量领域字典的实际修改复制、完整候选校验、actor hop、archive 编码、峰值内存、资源载荷或移动/非 Apple 平台；编译器也可能优化微基准中的值读取。它不能单独决定正式表示。

## 明确未验证

- 没有接入真实 MathSemantics、Geometry、Notebook、Persistence 或 Plane 产品 target；
- `DocumentPartitionValue` 是语义 marker，`Sendable` 不自动证明任意引用类型深度不可变；
- string-backed ID 只是跨平台原型值，不是 wire format 或 ABI 决策；
- 没有 undo/redo、预览会话、观察背压、结果资格、资源租约或保存发布并发；
- unknown partition 的关系与资源闭包仍不可知，不能据此允许安全删除或独立复制；
- macOS 测试不构成 iOS/iPadOS/Android/Windows/Linux 编译证据。

本段为原型完成时的后续建议快照。其后已由真实 Plane/Persistence reopen、Geometry typed consumer、macOS/Linux publication 与性能验证推进 D01/D03；当前状态以[架构决策状态表](../../03-Validation/Architecture-Decision-Status.md)为准。该原型仍仅作为候选探索背景，不代表正式 API 或存储契约。
