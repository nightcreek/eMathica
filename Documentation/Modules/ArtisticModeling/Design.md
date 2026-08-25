# ArtisticModeling — Design

本文档记录 ArtisticModeling 模块的设计意图与架构决策。本模块属于 eMathica 扩展计算器（Modeling）范畴，围绕"安全创作层"展开。本文档记录"为什么这样设计"，不记录具体 Bug、临时实现细节或单次修改记录。

## Purpose

- 提供安全创作层：在可靠的数学工件之上进行艺术化表达，让创作不污染数学语义。
- 支撑 Modeling 扩展计算器的创作能力（场景组合、实例、材质与动画）。
- 确保艺术输出可溯源、可逆，且与数学视图明确区分。

## Product Goal

- eMathica 产品结构：基础计算器（Plane / Solid / Notebook）与扩展计算器（Modeling / Music / Data）。
- 扩展计算器消费基础工件，不反向依赖基础计算器。
- Modeling Calculator 拥有场景组合、实例、材质与动画等创作能力的归属。
- ArtisticSampling 作为独立包存在，只消费 validated mathematical samples（已验证的数学采样），并产出带属性的艺术基元。

## Core Concept

- **安全创作层**：艺术采样绝不绕过验证采样；不能读取任意方程并独立发明几何，却冒充数学视图。
- **视图可区分且可逆**：数学视图（validated samples + 标准呈现）与艺术视图（显式变换/风格化输出）必须明确区分；艺术模式可选且可逆；导出元数据保留产生作品所使用的模式与策略。
- **输出可溯源**：每个艺术输出都记录源工件与 revision、源采样证书、艺术策略 ID/版本、随机 seed（如有）、参数，以及拓扑/位置是否被艺术变换过。
- **确定性/随机模式显式**：随机 seed 与参数作为显式记录的一部分，保证可复现与可审计。
- **外观与艺术变换分离**：外观变化（颜色、不透明度、线宽等）通常不触发数学重采样。
- **创作与工程分工**：工程提供可靠输入与契约，创作者定义美学；避免把某个 agent 的审美固化为平台永久艺术模型。

## Architecture Idea

- 固定流水线：Geometry → Validated Mathematical Samples → Artistic Transformation → Appearance Binding → Renderer。
- ArtisticSampling 消费已验证样本，产出粒子分布、风格化曲线轨迹、曲率驱动放置、重复/偏移轨迹、程序化艺术结构、时间相干艺术变换等带属性艺术基元。
- 外观（Appearance）由独立描述层承载：颜色/不透明度/线宽/色图/标量场映射等。
- ArtisticSampling 是独立包，与基础计算器解耦，并向 renderer 提供接口。

## Design Constraints

- 艺术采样必须依赖 validated mathematical sampling，绝不能绕过验证采样直接发明几何。
- 数学视图与艺术视图必须可区分且可逆，导出元数据必须保留模式与策略信息。
- 扩展计算器（Modeling/Music/Data）只消费基础工件，不反向依赖基础计算器。
- Modeling Calculator 拥有场景组合/实例/材质/动画的归属权。
- 工程侧提供可靠输入与契约，创作者定义美学规则，两者边界不可互相侵占。
