# WorkspaceInfrastructure — Development

按阶段整理的开发历程。阶段名以证据为准，未来计划单独列出并标记为 Planned。

## 阶段总览

- Phase 工作区基础设施（Completed）
- Phase 修复 stub resolver 测试（Implementing）
- Phase 几何/采样新契约接入（Planned）

# Phase 工作区基础设施

```yaml
roadmap:
  id: workspace-infrastructure.foundation
  name: Workspace foundation
  order: 10
  status: Completed
  current: false
  steps:
    - id: workspace-infrastructure.foundation.workspace-shell
      name: Workspace view, state, layout, and configuration
      order: 10
      status: Completed
      current: false
    - id: workspace-infrastructure.foundation.tools
      name: Workspace tools, panels, commands, and input integration
      order: 20
      status: Completed
      current: false
```

Status: Completed
Goal: 建立计算器工作区的完整基础设施：视图/状态/布局、工具系统、对象面板、检查器、输入集成、命令系统、工具栏。
Implementation:
- `WorkspaceView` / `WorkspaceState` / `WorkspaceLayout`、`WorkspaceConfiguration`、`WorkspaceModuleProviding`、`CalculatorModuleType` 就位。
- Commands/History/Input/Inspector/Keyboard/ObjectPanel/Protocols/Shared/StructuredInput/Toolbar/Tools 各目录落地。
- 结构化输入语义降级位于 StructuredInput；几何依赖树位于 ObjectPanel。
Validation:
- `EMathicaWorkspaceKit` 测试套件覆盖对象面板、结构化输入、公式显示、集合/采样、检查器等。
- README 记录职责与依赖。
Known Issues:
- 测试上下文使用 `PlaneGeometryStubs`（空解析器）替代真实 `PlaneGeometryResolver`，导致 11 个测试失败（IMPLEMENTATION_REGRESSION，P1）。
- README 依赖描述过时（列 4 个，Package.swift 实际声明 9 个）。
Next Step:
- 修复 stub resolver 测试问题。

# Phase 修复 stub resolver 测试

```yaml
roadmap:
  # The documented fix plan is explicit, but its completion evidence is not.
  id: workspace-infrastructure.stub-resolver-tests
  name: Stub resolver test repair
  order: 20
  status: Implementing
  current: true
  next: true
  steps:
    - id: workspace-infrastructure.stub-resolver-tests.root-cause
      name: Stub resolver test-context root cause
      order: 10
      status: Completed
      current: false
    - id: workspace-infrastructure.stub-resolver-tests.real-resolver
      name: Connect tests to real PlaneGeometryResolver
      order: 20
      status: Implementing
      current: true
```

Status: Implementing
Goal: 修复 WorkspaceKit 测试上下文中 `PlaneGeometryStubs` 空解析器替代真实 `PlaneGeometryResolver` 导致的 11 个测试失败（P1）。
Implementation:
- 定位根因：`PlaneGeometryStubs` 空解析器在 WorkspaceKit 测试上下文生效，检查器属性解析、动态交点重算、无解过渡等行为无法在测试中验证。
- 修复方案：测试上下文接入真实 `PlaneGeometryResolver`（修复过程的具体落地证据不足，记为 Unknown）。
Validation:
- 修复完成的判据为 `PlaneGeometryDependencyTests` 中 11 个失败用例恢复通过。
Known Issues:
- 该问题类型为 IMPLEMENTATION_REGRESSION：测试上下文未接入真实解析器。
Next Step:
- 修复完成后，推进几何/采样新契约接入。

# Phase 几何/采样新契约接入

```yaml
roadmap:
  id: workspace-infrastructure.geometry-sampling-contract
  name: Geometry and sampling contract integration
  order: 30
  status: Planned
  current: false
  next: true
  steps:
    - id: workspace-infrastructure.geometry-sampling-contract.integration
      name: Integrate real geometry and sampling contracts
      order: 10
      status: Planned
      current: false
```

Status: Planned
Goal: 接入几何与采样的新契约，使工作区消费真实解析与采样能力。
Implementation:
- Unknown（尚未实施）。
Validation:
- Unknown。
Known Issues:
- 依赖清单以 `Package.swift` 为准（9 个依赖，含 `EMathicaGeometryCore`、`EMathicaSamplingEngine`、`EMathicaCommandKit`、`EMathicaFormulaDisplayKit`、`EMathicaFormulaKeyboardKit`），README 需同步更新。
Next Step:
- 待 stub resolver 修复稳定后启动。
