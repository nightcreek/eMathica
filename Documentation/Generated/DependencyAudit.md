<!-- GENERATED FILE -->
<!-- DO NOT EDIT MANUALLY -->
<!-- Source: SharedLibraries/*/Package.swift + Modules/*/Status.md (dependencies) -->
<!-- Regenerate with: python3 Documentation/Generator/check_dependencies.py -->

# eMathica Dependency Audit

> 代码依赖（可选 workspace/SharedLibraries/*/Package.swift）vs 文档依赖（Modules/*/Status.md `dependencies`）对比。
> **advisory**：差异为提示，不自动修改任何文件；代码依赖 ≠ 文档依赖属正常情况。
> Code evidence: unavailable (no workspace root supplied or SharedLibraries is absent).

## Audit Table

| Module | Documentation Depends On | Code Evidence Depends On | Classification |
|--------|--------------------------|---------------------------|----------------|
| PlaneCalculator | MathEngine, GeometryKernel, SamplingEngine, CommandSystem, WorkspaceInfrastructure | unavailable | Code evidence unavailable |
| GeometryKernel | MathEngine | unavailable | Code evidence unavailable |
| MathEngine | — | unavailable | Code evidence unavailable |
| SamplingEngine | MathEngine, GeometryKernel | unavailable | Code evidence unavailable |
| SurfaceRuntime | GeometryKernel, SamplingEngine, MathEngine | unavailable | Code evidence unavailable |
| Notebook | WorkspaceInfrastructure, MathEngine, DocumentAndExport, CommandSystem | unavailable | Code evidence unavailable |
| SpaceCalculator | MathEngine, GeometryKernel, SamplingEngine, SurfaceRuntime, WorkspaceInfrastructure | unavailable | Code evidence unavailable |
| CommandSystem | MathEngine, GeometryKernel | unavailable | Code evidence unavailable |
| DocumentAndExport | MathEngine | unavailable | Code evidence unavailable |
| WorkspaceInfrastructure | MathEngine, GeometryKernel, SamplingEngine, MathInput, DocumentAndExport, CommandSystem | unavailable | Code evidence unavailable |
| MathInput | MathEngine, CommandSystem | unavailable | Code evidence unavailable |
| HomeAndTheme | DocumentAndExport, WorkspaceInfrastructure | unavailable | Code evidence unavailable |
| OpenMathInk | MathInput, DocumentAndExport | unavailable | Code evidence unavailable |
| ArtisticModeling | MathEngine, GeometryKernel, SamplingEngine, SurfaceRuntime | unavailable | Code evidence unavailable |

## Advisory Notes

- 无差异提示。

## 说明

- Confirmed：文档声明且有代码依赖证据；Documentation-only：有代码证据可用但未匹配（架构/产品依赖属正常）；
  Possible Missing：有代码依赖但文档未声明（advisory）；Unknown：模块暂无 package 证据。
- Code evidence unavailable：未提供 aggregate workspace root 或 SharedLibraries 不存在，不对代码架构作结论。
- 包→模块映射统一由 `repository_module_map.json` 提供（Phase 6A，单一映射源）。
