# Semantic Symbol Identity Persistence Integration 首片

日期：2026-10-10。本文记录 D03 reopen harness 中一条受限的 MathSemantics Symbol persistence integration。架构决策状态仍以[唯一状态表](Architecture-Decision-Status.md)为准；本 slice 未修改 D01 状态，也未修改 D02 authority contract。

## 结论

在 domain codec / restore 边界显式携带 stable scope 与 declaration references，可以跨独立进程恢复 resolved Symbol 对应关系，同时为新 runtime scope/declaration 创建全新的 opaque identity。该方案不需要全局 registry，也不要求 MathSemantics 依赖 Document。验证代码和 JSON codec 只属于 `03-Validation/Document-Runtime-Reopen-Slice`，不是正式 Persistence schema。

独立 producer 写入 archive 后退出；新的 verifier 进程读取真实磁盘 bytes，解码 scope/declaration reference，按宿主独立给出的 expected scope owner 恢复 MathSemantics scope，重建 Expr 与 Condition，并将重新编码后的完整 archive 与原 bytes 比较。载荷使用生产 MathSemantics `Expr`/`Condition`、Document snapshot 与 Persistence archive 类型；scope codec / host fixture 是验证 target 自己的临时实现，不是现有 `PlaneExpressionHost` 的生产 persistence codec。结果见 [symbol-cross-process-reopen.json](Document-Runtime-Reopen-Slice/Results/symbol-cross-process-reopen.json)。

## 身份分层

| 层 | 本 slice 的表示 | 责任 |
|---|---|---|
| runtime scope | MathSemantics `ScopeIdentity` + `ScopeBasis` opaque values | 只标识一次进程中的 scope 和 immutable revision；不序列化。恢复会创建新 identity/basis。 |
| runtime declaration | MathSemantics `DeclarationIdentity` 与 `SymbolDeclaration` handle | 只标识当前 runtime scope 中的一项声明；name 仅用于显示/输入 lookup。 |
| persisted scope owner | `PersistedScopeReference(documentKey, partitionKey, ownerKey, scopeKey)` | 由领域/host 持有并随该 scope 保存。字段是稳定 owner locator 的 slice 表示，不是 DocumentID、Notebook block ID 或 FormulaUI object/session identity。 |
| persisted declaration | `PersistedDeclarationReference(scope, key)` | 完整 scope reference 加由 owner 分配的 declaration-stable key；不是 display name、声明顺序或数组 index。 |

该边界采用两层身份：Document/domain host 提供稳定 owner/location reference，语义层只提供 runtime declaration handle。当前生产 [`DocumentID`](../02-Packages/Document/Sources/DocumentModel/DocumentSnapshot.swift) 的契约仍是内存 Document 实例身份；早期 [Document identity prototype](Document-Foundation-Prototype-Report.md) 的 owner locator 也不是正式生产领域身份 API。因此此 slice 让验证 host 显式提供 stable string keys，并要求 decode 时由调用方独立给出 expected `PersistedScopeReference`。全产品中这些 key 的最终 owner 和生成政策仍未冻结。

## Restore 与错误处理

`SymbolRestoreContext` 是单次 restore/install 操作的 immutable context：它用完整 scope reference 映射恢复后的 `SymbolScope`，再以完整 declaration reference 映射新建的 `SymbolDeclaration`。重复的 persisted scope reference、同一 scope 内重复 declaration key、错误 owner、缺失 scope/declaration、malformed key 和超出 MathSemantics scope/name budget 的记录都会拒绝。符号解码时同时检查载荷 reference 与 expected scope，不尝试按名字查找、自动创建声明、删除 Symbol 或降级成 unresolved name。

`MathSemantics.SymbolScope.symbol(for:)` 是本 slice 所需的最小生产 API：给定该 immutable scope 中的精确 `SymbolDeclaration` handle 后建立 resolved `Symbol`，并验证 handle 属于该 scope revision。它不暴露 runtime UUID，不接受持久化 key，也不执行 persistence mapping。MathSemantics 对 Document、Persistence 和 Formula 均无依赖。

`ScopeBasis` 不进入 wire payload。restore 得到新的 runtime basis；测试通过两次独立 restore 同一记录确认 basis 不相等，且 restored Expr 通过新 scope validation。旧 interpretation/source map 因此不能拿旧 ScopeBasis 冒充新 runtime interpretation 的当前依据。

“歧义引用”按层拒绝：本格式没有仅凭 declaration key 或 name 的无作用域 lookup；声明引用必须包含完整 scope。重复的完整 scope/declaration key 会拒绝。相同 local declaration key 出现在不同完整 scope 中是两个不同引用，不会冲突。

## 实际往返覆盖

同一 payload 中包含：

- 两个都显示为 `x`、但 persisted declaration key 不同的声明，以及唯一 `a`；恢复后 `lookup("x")` 仍为 ambiguous，`lookup("a")` 仍为 unique。
- `x`、`x + x`、`a * x + sin(x)`、`sin(x)`、`x₁ + x₂` 对应的 typed Expr fixtures，以及 `x > 0` Condition。
- 重复引用在恢复后指向同一个新 runtime declaration；两个同名异声明仍不相等；Expr 和 Condition 均由恢复后的 scope validation 接受。

验证输出确认 producer 已退出后 verifier 成功、`x + x` 重复引用身份保持、同名异声明保持区分、Condition 引用保持、scope lookup 语义不变，并且重新编码的 archive bytes 完全相等。这里的 byte-equal 证明此实验 codec 的稳定往返，不冻结 production schema，也不证明跨版本迁移、恶意载荷安全或任意 host owner 稳定性。

## owner 与 Package 边界

- **MathSemantics 不持久化或拥有 stable owner key。** 它只验证当前 scope 的精确声明 handle。
- **Document 不解释 Symbol。** `DocumentSnapshot` / `SnapshotArchive` 在该 harness 中只承载 opaque `PartitionPayload`。
- **domain codec/host integration** 负责 `Symbol → PersistedDeclarationReference → bytes` 以及反向 restore；host 另行验证期望 scope owner。
- 没有 global registry、name-based rebind 或数组位置身份。

这与 D02 保持一致：Formula 没有写入 semantic declaration identity，source-first Notebook Formula persistence 不变；Plane committed Expr 恢复是 domain value 的恢复，不构成 Expr → Formula reconstruction，也不要求 Formula projection attachment。未发现跨消费者 authority contract friction。

## 回归与边界

本次验证通过：MathSemantics 18、Formula 59、PlaneFeature 10、Document 4、Persistence 3，以及本验证 Package 11 项测试。producer/verifier cross-process probe 另行通过，完整 archive 重新编码 bytes 相等。架构状态一致性检查和 design-set/link 检查在报告完成后运行；跨平台编译仍未验证。

**该 slice 关闭的是“resolved Symbol 关系如何在一个受控 semantic scope archive 中恢复”这一窄问题。** 本段是该 slice 完成时的评估快照：当时跨文档复制及 Geometry deletion/copy policy 证据尚未齐备，因此建议暂不推进 D01。后续 Geometry identity 与跨文档 copy slices 已补上当前受限纵切证据；截至 2026-10-10 的状态与剩余范围以[架构决策状态表](Architecture-Decision-Status.md)为准。本 slice 仍不冻结全产品 stable owner 生成政策、协作身份/冲突或 persistence schema。
