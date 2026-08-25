---
module: OpenMathInk
category: Ecosystem
status: Stabilizing
progress: 40
priority: Low
dependencies:
  - MathInput
  - DocumentAndExport
---

## Current Stage:

当前处于 **Stabilizing（稳定化）** 阶段，估算进度 40%（估算值，基于 MVP 采集闭环已完成、扩展项与 Dataset 侧仍为规划状态的判断）。MVP 采集闭环（手写采集 → LaTeX 标注 → 文件夹格式数据集导出）已全部完成，正在稳定化；扩展项（ZIP 导出、macOS 适配）与 Dataset 格式设计均处于规划（Planned）状态。

## Completed:

- MVP 采集闭环全部功能：
  - 样本创建/编辑/确认流程。
  - PencilKit 手写捕获集成。
  - LaTeX 公式键盘输入。
  - 预览渲染占位（LatexRenderService 协议预留）。
  - 本地持久化（JSON + PNG + .drawing）。
- 数据集打包导出（文件夹格式：OpenMathInkDataset_YYYYMMDD_HHMMSS/，含 manifest.json、consent.json、license.txt、privacy_notice.txt、samples/）。
- 贡献者同意书与隐私声明流程；撤销/重做系统（UndoRedoManager）。
- 边界约束确立：Collector 不依赖 eMathica-only 创作能力（Canvas、CAS、Graphing、Sampling），依赖 SharedLibraries 共享包。
- 测试：CollectorFormulaDisplayTests、CollectorFormulaKeyboardTests、CollectorStorageCompatibilityTests。

## Developing:

- 稳定化与打磨中的 MVP 模块：手写画布（Handwriting Collection）、公式标注（Formula Labeling）、数据导出（DatasetPackageBuilder）、同意书流程（Consent Flow）、撤销/重做（Undo/Redo）。

## Blocked:

- 无明显阻塞项。
- 说明：Dataset 侧许可证（License）尚未确定（TBD），格式设计未开始，属于后续规划项而非当前阻塞。

## Next:

- ZIP 压缩导出（已预留扩展点）。
- macOS 适配。
- 样本质量评估界面、批量导入已有手写数据。
- 与 OpenMathInk Dataset 的集成管道及数据集格式设计。
