---
id: ADR-001
status: Adopted
modules:
  - MathEngine
  - GeometryKernel
  - Notebook
  - PlaneCalculator
  - SpaceCalculator
---

# ADR-001 — MathObject 与 ObjectKind 架构

**状态**：Adopted（部分实现，ObjectKind 为规划目标）
**日期**：2026-06（对象系统提案合并）；2026-07 修订于 Geometry 架构
**来源证据**：`eMathica/AI/Core/ObjectSystem.md`（Merged from DocumentObjectKindProposal.md, ObjectConversionProposal.md）、`Documentation/GeometryKernel/Architecture.md` §3.1

## Context

eMathica 需要一个统一的对象模型承载文档中的所有数学实体（点、线、曲线、曲面、公式、关系、表、集合、波动、文本、图像、slider、构造、插件）。
现状是 app 层 `MathObject` 混装了表达式显示、2D 位置、slider 设置、几何定义、依赖、状态、样式、可见性；`MathObjectType` 只有 9 个 case，3D 对象靠 `type + GeometryDefinition.kind` 组合表达，产生类型泄漏。

## Problem

- 对象种类缺少细粒度的稳定身份；3D 变体表达方式（type + kind 组合）导致语义身份与展示细节纠缠。
- `MathObject` 同时承担数学、文档与表现职责，无法直接作为内核对象或持久化工件。
- 需要支持未来大量种类（38 ObjectKind、12 域）与转换（conversion）语义而不破坏持久化。

## Decision

1. 引入 `ObjectKind` 点分记号身份体系（`domain.subtype`），规划 38 种、12 域；内置类型保留类型化 Swift 构造器。
2. 统一对象头：MUST（uuid、kind、createdAt、updatedAt、version）＋ SHOULD（displayName、createdBy、parentDocumentID）＋ MAY（preferredViews、enabledCalculators、primaryCalculator、dependencyGraph、transHistory）。
3. 对象生命周期八态（Created/Edited/Viewed/Converted/Active/Archived/Deleted/Restored/Imported），形成两个循环。
4. Conversion 是 **materialize** 语义：新对象带新 UUID，原对象保留；记录于 `trans.json`（时间轴），与 `DependencyGraph`（空间轴）严格分离。
5. 长期：`MathObject` 不继续膨胀，迁移为类型化版本化 Geometry 工件（见 ADR-002 与 GeometryKernel 迁移矩阵）。

## Consequences

- 正面：对象身份稳定、转换可审计、能力可查询；为 38 种对象与 2D/3D 统一提供了语言。
- 代价：ObjectKind 体系目前是**规划目标**，`MathObjectType` 仍是当前运行时事实；存在双轨过渡。
- 风险：若 `MathObject` 继续作为第二权威，定义与依赖会漂移；需按迁移矩阵逐步收敛。
