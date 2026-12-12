# 隔离原型

这些 SwiftPM 工程用来检验局部类型关系和行为。它们不是 eMathica Next 产品源码，也不能证明真实 Package 调用链已经成立。

| 原型 | 覆盖内容 |
|---|---|
| [Document Identity](document-identity-prototype/README.md) | typed ID、文档作用域、早期 copy/remap 试验、archive/undo |
| [Document Partitions](document-partition-prototype/README.md) | bytes-based typed partition 候选 A |
| [Document Foundation](document-foundation-prototype/README.md) | value-based 候选 B、Geometry/Notebook fixture 引用和跨分区原子提交 |

当前状态和下一道验证门槛见[决策状态页](../03-Validation/Architecture-Decision-Status.md)。运行某个原型时，进入该目录按其 README 指令操作。
