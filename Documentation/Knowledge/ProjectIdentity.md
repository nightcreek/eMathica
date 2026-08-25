# Project Identity — eMathica

> 事实来源：`eMathica/eMathica/AI/Core/*`、`eMathica-Hub/languages/zh-CN/README.md`、`Documentation/GeometryKernel/*`。
> 本文件回答「eMathica 是什么」。实现细节见 [ArchitecturePrinciples.md](./ArchitecturePrinciples.md)。

## 一句话定位

> **数学创作，不止于计算。**
> eMathica 是一个数学创作平台，让每个人都能用数学表达、探索和创作。

eMathica 的定位不是计算器，而是一个以**数学表达和创作为中心**的应用：把数学表达式经语义对象、可靠采样与可视化，最终转化为可创作、可分享的数学作品（数学艺术）。

## 核心流程

产品的基础流程（来自 GeometryKernel 架构文档）：

```text
Mathematical Expression
        ↓
Semantic Mathematical Object
        ↓
Canonical Geometry Representation
        ↓
Validated Mathematical Sampling
        ↓
2D / 3D Reliable Visualization
        ↓
Optional Artistic Transformation
        ↓
Mathematical Creation
```

系统的核心顺序是：先保留数学意义，再产生有界、可检视的数值表示，最后在其上构建标准或艺术化可视化。**不是先生成网格。**

## 产品目标

1. 让用户用数学表达、探索和创作，而不是只做数值计算。
2. 常见数学对象（点、线、圆、曲线、曲面、公式、表、集合……）是一等用户工具。
3. 2D（Plane）与 3D（Solid）共享同一数学语义体系，但保留各自算法与渲染器。
4. Notebook 作为创作与文档工作区，引用数学工件而非复制结果。
5. 数学视图与艺术视图明确区分；艺术输出永远建立在验证过的数学采样之上。
6. 面向学生创作者：数学作为艺术与探索媒介（见 eMathica-Hub Philosophy）。

## 计算器层次（产品结构）

### 基础计算器（Foundational Calculators）

| 计算器 | 职责 |
|--------|------|
| Plane Calculator | 2D 数学世界：函数/关系、显式/参数/极坐标/隐式曲线、点线圆、构造、区域、2D 数学艺术 |
| Solid Calculator | 3D 数学世界：空间几何、3D 曲线、显式/参数/隐式曲面、体与场（分阶段）、稳定 3D 可视化 |
| Notebook Calculator | 文档工作区：排序/分组/呈现、内嵌 Formula/CAS/Plane/Solid 结果、中性工件引用、保存/撤销/导出编排 |

### 扩展计算器（Extension Calculators）

| 计算器 | 职责 |
|--------|------|
| Modeling Calculator | 消费 Plane/Solid 输出的场景组合、变换层级、材质绑定、动画、作品装配 |
| Music Calculator | 把函数/时间序列映射为音频概念 |
| Data Calculator | 消费表、测量、模拟数据，经中性转换契约产生函数/场/点集 |

**依赖规则：** 扩展计算器永远不反向依赖基础计算器；Notebook 不实现数学。

## 生态系统（仓库）

| 仓库 | 角色 | 状态 |
|------|------|------|
| eMathica Core | 主应用（App shell + Plane/Space/Notebook 等计算器） | 持续开发中 |
| SharedLibraries | 共享 Swift Package 根（约 23 个包） | 当前物理 package root |
| OpenMathInk Collector | 手写数学数据采集 + LaTeX 标注工具 | MVP 完成 |
| OpenMathInk Dataset | 开源数学手写数据集 | 规划中（仅仓库初始化） |
| eMathica-Hub | 生态门户（哲学/仓库索引/愿景） | 稳定维护 |

## 工程组织（App-as-shell / Package-first）

- App target 只做 shell：导航、状态拼装、concrete service 注入。
- 可复用逻辑优先落在 `SharedLibraries/` 的 Swift package 中。
- `Packages/shared/`、`Packages/emathica-only/`、`Packages/openmathink-only/` 是未来 taxonomy 目标，不是当前事实。
- `LocalProjectStore`、`ProjectPreviewRenderer` 等 app-private 服务留在 app 边界。

## 关键术语入口

见 [Terminology.md](./Terminology.md)。架构原则见 [ArchitecturePrinciples.md](./ArchitecturePrinciples.md)。
