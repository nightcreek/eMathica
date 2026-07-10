# Repository Index

> eMathica 生态系统入口索引。

`SharedLibraries/` 是当前真实 package root；未来 `Packages/shared/`、`Packages/emathica-only/`、`Packages/openmathink-only/` 仍只是 target taxonomy。

## 当前索引

| 名称 | 类型 | 用途 | 当前说明 |
|------|------|------|----------|
| `eMathica` | 主应用目录 | eMathica app shell | 当前主应用与 HomeFeature 消费端 |
| `SharedLibraries` | 共享包目录 | 6 个 SwiftPM 包 | 当前真实 package root |
| `OpenMathInkCollector` | 采集工具目录 | 手写采集与标注 | 采集 app，应该保持 openmathink-only |
| `OpenMathInkDataset` | 数据集目录 | 开源数据集 | 规划中 |
| `eMathica-Hub` | 门户目录 | 哲学、索引、当前状态 | 入口文档与导航 |

## 专项索引

- [Third-Party Index](./ThirdPartyIndex.md)
  - 项目族级第三方源码、字体与本地声明入口总览

## 关系说明

- Hub 提供导航和文档入口，不承载业务代码。
- eMathica app 依赖 SharedLibraries。
- OpenMathInkCollector 也依赖 SharedLibraries。
- SharedLibraries 的当前物理路径仍然是单个目录，不是最终 taxonomy。

## Package And Repository Boundary Principles

以下原则用于描述当前生态中的稳定边界，以及后续整理 package wiring 时应保持的方向。

### Package-first

- 稳定且可复用的能力应优先进入 package，而不是长期滞留在 app repo 内。
- `SharedLibraries/` 是当前真实 package root；未来是否继续细分目录，不改变这个现实。
- package 的边界应先由职责决定，再决定是否拆 target 或调整目录。

### App-as-shell

- `eMathica/` 应尽量保持为产品壳层，负责 app 入口、导航、平台 glue 与 feature 组合。
- 可独立理解、构建或复用的系统不应长期堆积在 app repo 中。
- 这也是 HomeFeature 已下沉到共享 package、MathInput consumer wiring 收口到 core product 的原因。

### Repository Roles

- `SharedLibraries/` 承接可复用 Swift packages 与 package 内部边界文档。
- `eMathica/` 承接主 app 的消费侧接入与 app-private 组合层。
- `OpenMathInkCollector/` 保持为数据采集工具，不应反向吸收 eMathica 创作系统。
- `OpenMathInkDataset/` 保持为数据集仓库，而不是应用逻辑仓库。
- `eMathica-Hub/` 负责总览、索引、原则与治理，不重复承接 package 内部实现文档。

### Current Reality vs Future Planning

- 当前真实结构仍是多 repo workspace，其中 `SharedLibraries/` 统一承载共享 package。
- future taxonomy 可以继续讨论，但不应被写成已经落地的物理结构。
- 像 MathInput、MathStructure、FormulaDisplay 这类 package 边界，详细设计应维护在对应 package 文档中，而不是在 Hub 中展开实现细节。
