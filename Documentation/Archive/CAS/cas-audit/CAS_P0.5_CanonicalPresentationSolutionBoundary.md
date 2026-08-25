# CAS P0.5 — Presentation 的 canonical real solution boundary

## 目标

让方程与不等式在 Core presentation 层共享 `RealSolutionSet`，同时保留旧字段，避免
Workspace 或 FormulaDisplay 依赖具体 solver 类型。

## 实现

文件：

```text
SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/CASCore/CASOperationPresentation.swift
```

`CASOperationPresentation` 新增 optional：

```swift
realSolutionSet: RealSolutionSet?
```

`CASOperationPresentationBuilder` 的行为：

- equation solve：保留 `solutionSet`，并在 exact projection 成功时填充 `realSolutionSet`
  和 `conditionFormula`
- inequality solve：保留 `inequalitySolutionSet`，同时填充 `realSolutionSet`
  和 `conditionFormula`
- numeric 方程根：`realSolutionSet` 保持 `nil`，不发生精度语义丢失

## 兼容性

- 旧 `solutionSet` 与 `inequalitySolutionSet` 不删除、不改类型。
- `realSolutionSet` 使用 optional Codable 字段；旧 presentation 文档缺少该字段时仍可解码。
- Presentation 仍只依赖 MathCore 结构，不依赖 SwiftUI、FormulaDisplay 或 Workspace。

## 验证

`CASOperationPresentationTests` 覆盖方程 exact projection、不等式 canonical projection 和
包含新字段的 Codable 往返。

Workspace 通过 `WorkspaceCASOperationResult.realSolutionSet` 和
`WorkspaceCASOperationResult.conditionFormula` 只读消费 canonical 结果；这些属性仅转发
Core presentation，不新增 UI 或 solver 依赖。
