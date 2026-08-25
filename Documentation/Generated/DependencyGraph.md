<!-- GENERATED FILE -->
<!-- DO NOT EDIT MANUALLY -->
<!-- Source: Documentation/Modules/*/Status.md (dependencies) -->
<!-- Regenerate with: python3 Documentation/Generator/generate_dependency_graph.py -->

# eMathica Module Dependency Graph

> 模块依赖关系（方向：被依赖 → 依赖者，如 `MathEngine --> SamplingEngine`）。
> 来源：各模块 Status.md 的 `dependencies` 字段（基于包依赖与架构分层推导，非源码事实）。

## Dependency Table

| Module | Depends On |
|--------|-----------|
| PlaneCalculator | MathEngine, GeometryKernel, SamplingEngine, CommandSystem, WorkspaceInfrastructure |
| GeometryKernel | MathEngine |
| MathEngine | — |
| SamplingEngine | MathEngine, GeometryKernel |
| SurfaceRuntime | GeometryKernel, SamplingEngine, MathEngine |
| Notebook | WorkspaceInfrastructure, MathEngine, DocumentAndExport, CommandSystem |
| SpaceCalculator | MathEngine, GeometryKernel, SamplingEngine, SurfaceRuntime, WorkspaceInfrastructure |
| CommandSystem | MathEngine, GeometryKernel |
| DocumentAndExport | MathEngine |
| WorkspaceInfrastructure | MathEngine, GeometryKernel, SamplingEngine, MathInput, DocumentAndExport, CommandSystem |
| MathInput | MathEngine, CommandSystem |
| HomeAndTheme | DocumentAndExport, WorkspaceInfrastructure |
| OpenMathInk | MathInput, DocumentAndExport |
| ArtisticModeling | MathEngine, GeometryKernel, SamplingEngine, SurfaceRuntime |

## Dependency Graph (Mermaid)

```mermaid
graph TD
    MathEngine --> PlaneCalculator
    GeometryKernel --> PlaneCalculator
    SamplingEngine --> PlaneCalculator
    CommandSystem --> PlaneCalculator
    WorkspaceInfrastructure --> PlaneCalculator
    MathEngine --> GeometryKernel
    MathEngine --> SamplingEngine
    GeometryKernel --> SamplingEngine
    GeometryKernel --> SurfaceRuntime
    SamplingEngine --> SurfaceRuntime
    MathEngine --> SurfaceRuntime
    WorkspaceInfrastructure --> Notebook
    MathEngine --> Notebook
    DocumentAndExport --> Notebook
    CommandSystem --> Notebook
    MathEngine --> SpaceCalculator
    GeometryKernel --> SpaceCalculator
    SamplingEngine --> SpaceCalculator
    SurfaceRuntime --> SpaceCalculator
    WorkspaceInfrastructure --> SpaceCalculator
    MathEngine --> CommandSystem
    GeometryKernel --> CommandSystem
    MathEngine --> DocumentAndExport
    MathEngine --> WorkspaceInfrastructure
    GeometryKernel --> WorkspaceInfrastructure
    SamplingEngine --> WorkspaceInfrastructure
    MathInput --> WorkspaceInfrastructure
    DocumentAndExport --> WorkspaceInfrastructure
    CommandSystem --> WorkspaceInfrastructure
    MathEngine --> MathInput
    CommandSystem --> MathInput
    DocumentAndExport --> HomeAndTheme
    WorkspaceInfrastructure --> HomeAndTheme
    MathInput --> OpenMathInk
    DocumentAndExport --> OpenMathInk
    MathEngine --> ArtisticModeling
    GeometryKernel --> ArtisticModeling
    SamplingEngine --> ArtisticModeling
    SurfaceRuntime --> ArtisticModeling
```

## Notes

- 基础层（MathEngine）无依赖；扩展层（ArtisticModeling / OpenMathInk）依赖基础产物。
- 依赖只反映模块间关系，不表达运行时调用方向。
