---
module: WorkspaceInfrastructure
category: Infrastructure
status: Stabilizing
progress: 65
priority: Medium
dependencies:
  - MathEngine
  - GeometryKernel
  - SamplingEngine
  - MathInput
  - DocumentAndExport
  - CommandSystem
---

## Current Stage:

WorkspaceInfrastructure 正处于 Stabilizing 阶段。

progress 为估算值 65：工作区基础设施主体已就位并可运行，但存在已知 P1 测试回归（stub resolver）尚未修复，几何/采样新契约接入仍为规划项，故未进入 Completed。

稳定化的前置条件是修复 stub resolver 测试，使测试上下文接入真实解析能力。

修复完成后才能以真实几何解析结果验证检查器与依赖呈现行为。

## Completed:

- 工作区基础设施：`WorkspaceView` / `WorkspaceState` / `WorkspaceLayout`、`WorkspaceConfiguration`、`WorkspaceModuleProviding`、`CalculatorModuleType`。
- 功能分区：Commands/（命令处理）、History/（已删除对象历史）、Input/（草稿数学与公式编辑）、Inspector/（几何检查器）、Keyboard/（公式编辑器与数学键盘视图）、ObjectPanel/（代数对象面板、几何依赖树）、Protocols/（canonicalizers、navigation、naming）、Shared/（formatters、icons）、StructuredInput/（语义降级与诊断展示）、Toolbar/、Tools/。
- 边界约束：WorkspaceEffect 仅限瞬态表现；语义降级显式诊断；依赖注入经协议（`GeometryDependencyServiceProtocol`、`InputCanonicalizerProtocol`、`SemanticIntentAdapterProtocol` 等）。
- 依赖边界：以 `Package.swift` 实际声明为准（9 个依赖，含 `EMathicaGeometryCore`、`EMathicaSamplingEngine`、`EMathicaCommandKit`、`EMathicaFormulaDisplayKit`、`EMathicaFormulaKeyboardKit`）。

## Developing:

- 修复 stub resolver 测试（P1）：`PlaneGeometryStubs` 空解析器替代真实 `PlaneGeometryResolver` 导致 11 个测试失败（IMPLEMENTATION_REGRESSION），修复进行中。
- README 依赖描述与 `Package.swift` 的同步维护。

## Blocked:

- 测试上下文未接入真实 `PlaneGeometryResolver`（P1）为已知阻塞，影响 `PlaneGeometryDependencyTests` 等 11 个用例的通过。
- 修复前，检查器相关行为无法在测试上下文得到真实几何验证。

## Next:

- 修复 WorkspaceKit 测试上下文，以真实 `PlaneGeometryResolver` 替换 stubs，恢复 11 个失败用例。
- 几何/采样新契约接入（Planned）。
- 接入后以真实解析/采样结果跑通检查器、依赖树与面板呈现的端到端验证。
- 同步 README 依赖描述：README 所列 4 个依赖与 `Package.swift` 实际声明的 9 个依赖（含 `EMathicaGeometryCore`、`EMathicaSamplingEngine`、`EMathicaCommandKit`、`EMathicaFormulaDisplayKit`、`EMathicaFormulaKeyboardKit`）不一致，以 `Package.swift` 为准。
