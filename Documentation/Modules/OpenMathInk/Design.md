# OpenMathInk — Design

本文档记录 OpenMathInk 模块的设计意图与架构决策。本模块属于 eMathica 生态（Ecosystem），围绕"采集 → 标注 → 打包 → 开源数据集"的数据管道展开。本文档记录"为什么这样设计"，不记录具体 Bug、临时实现细节或单次修改记录。

## Purpose

- 以 OpenMathInk Collector（SwiftUI + PencilKit 工具）采集手写数学并标注为 LaTeX，为 OpenMathInk Dataset 提供数据源。
- 把数据采集组织成合规、可复现的管道：采集 → 标注 → 打包 → 开源数据集。
- 作为生态数据工具保持独立性，不与主应用创作链路耦合。
- 以合规方式（同意书 / 隐私声明先行）服务开源数据集的可持续构建。

## Product Goal

- 完成从手写数学到开源数据集的闭环：Collector 负责采集与标注，Dataset 作为数据接收方。
- Collector 是生态中的独立工具，位于 eMathica Core 与 OpenMathInk Dataset 之间，依赖 SharedLibraries 共享包。
- 隐私与同意书合规是数据采集的硬性前提：每份导出数据包携带贡献者同意书与隐私声明。

## Core Concept

- **数据管道**：采集（手写捕获 + LaTeX 标注）→ 打包（文件夹格式导出）→ 开源数据集；各环节职责单一、顺序明确。
- **隐私/同意书合规**：贡献者同意书（consent.json）与隐私声明（privacy_notice.txt）随导出数据包一并携带，作为开源分发的前提。
- **导出格式可复现**：导出为时间戳目录 OpenMathInkDataset_YYYYMMDD_HHMMSS/，内含 manifest.json（清单）、consent.json（同意书）、license.txt（许可证）、privacy_notice.txt（隐私声明）与 samples/（样本元数据 JSON、手写渲染 PNG、PencilKit 笔触 .drawing）。
- **边界清晰**：OpenMathInkCollector 不依赖 eMathica 专属创作能力（Canvas、CAS、Graphing、Sampling），保持作为生态数据工具的独立性。
- **样本状态管理**：本地样本支持创建、编辑与确认，采集流程围绕样本生命周期展开。
- **MVP 范围明确**：当前以文件夹格式导出闭环为准；ZIP 压缩、macOS 适配与 Dataset 集成列入后续规划。

## Architecture Idea

- Collector 以 SwiftUI + PencilKit 构建：PencilKit 负责手写笔触捕获，LaTeX 键盘负责公式标注输入，预览渲染通过 LatexRenderService 协议预留占位，renderer 可替换。
- 本地持久化采用 JSON + PNG + .drawing 三件套：元数据、渲染图、原始笔触分离存储。
- 导出通过 DatasetPackageBuilder 组织为文件夹格式；ZIP 压缩导出预留为扩展点（当前 MVP 直接导出文件夹供 ShareLink 使用）。
- Collector 维护本地样本集合与贡献者同意书管理，支撑完整采集工作流。
- Dataset 侧当前处于规划：仅仓库初始化，许可证（License）TBD，格式设计尚未开始。

## Design Constraints

- Collector 不得依赖 eMathica-only 创作能力（Canvas、CAS、Graphing、Sampling）。
- 同意书与隐私声明流程必须在数据导出前完成，并随导出包携带。
- 导出格式需可复现（时间戳目录 + 固定文件结构），便于后续数据集整合与质量评估。
- 数据管道各环节（采集、标注、打包、开源）保持职责分离，避免工具耦合进主应用创作链路。
