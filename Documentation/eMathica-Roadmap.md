<!-- GENERATED FILE -->
<!-- DO NOT EDIT MANUALLY -->
<!-- Source: Documentation/Modules/*/Status.md + embedded Development.md roadmap blocks -->
<!-- Regenerate with: python3 Documentation/Generator/generate_roadmap.py -->

# eMathica Development Roadmap

> Module 状态事实来源：`Documentation/Modules/*/Status.md`；Phase / Step 事实来源：已迁移的 `Development.md` roadmap blocks。
> 共 14 个模块。

## Module Overview

```mermaid
mindmap
  root((eMathica))
    Calculator
      PlaneCalculator
        Stabilizing (70%)
        Repository and capability audit
          Completed
          Plane repository and capability baseline
            Completed
        HomeFeature migration
          Completed · Next
          HomeFeature migration
            Completed
        Plane stabilization and regression coverage
          Implementing · Current
          Plane MVP main loop stabilization
            Implementing · Current
        2026-06 capability gap audit snapshot
          Completed
          GeoGebra comparison and regression baseline
            Completed
        PlaneRenderScene migration
          Planned · Next
          Renderer-independent scene adapter
            Planned
          Canvas and export parity stages
            Planned
        Feature expansion
          Planned
          Additional geometry and region tools
            Planned
          Styles, animation, and export expansion
            Planned
      Notebook
        Designed (15%)
        Notebook Workspace MVP design
          Completed
          Notebook Workspace MVP contract
            Completed
          Formula Cell reference model
            Completed
          Notebook transaction lifecycle
            Completed
          Text Cell persistence
            Completed
          Typed ObjectProjection kinds
            Completed
          Command adapter and CAS backend boundary
            Completed
          Structured substitution from lowered Expr
            Completed
        NotebookCore package implementation
          Implementing · Current · Next
          NotebookDocument, JSON codec, and Cell types
            Implementing · Current
          NotebookRenderPlan and renderer interfaces
            Implementing · Current
          Layout model, Canvas document, and ink foundation
            Implementing · Current
        UnifiedCanvas architecture
          Implementing · Current · Next
          NotebookCanvasDocument sidecar
            Implementing · Current
          Unified Canvas object model
            Implementing · Current
          Runtime adapter registry
            Implementing · Current
          PDF/DOCX two-stage import boundary
            Implementing · Current
        Notebook Workspace and export integration
          Planned
          Notebook and Workspace session integration
            Planned
          Notebook export pipeline integration
            Planned
      SpaceCalculator
        Implementing (25%)
        MVP wireframe path
          Completed
          Numeric spatial values and geometry definitions
            Completed
          CPU wireframe renderer
            Completed
          Selection and camera interaction
            Completed
        SurfaceRuntime V3 integration
          Completed · Next
          SpaceCanvasView V3 path
            Completed
        V3 legacy cleanup
          Completed
          Space V3-only cleanup
            Completed
        Solid Calculator
          Planned · Next
          GeometryKernel-aligned Solid contract
            Planned
          Metal rendering direction
            Planned
          Formula-driven 3D geometry and dependency service
            Planned
    Core Computation
      GeometryKernel
        Implementing (45%)
        Architecture freeze
          Completed
          Geometry architecture and contract freeze
            Completed
        Phase 1A space, values, and evaluation
          Completed · Next
          Dimension-aware geometry values and evaluation
            Completed
        Phase 1B canonical representation
          Completed · Next
          Canonical geometry representation language
            Completed
        Phase 1C common semantic objects
          Planned · Next
          Typed semantic constructors
            Planned
        Phase 1D artifacts and dependency DAG
          Planned · Next
          Stable object identity and references
            Planned
          Typed dependency DAG and revision model
            Planned
        Phase 1E document and command boundary spike
          Planned · Next
          Neutral artifact envelope adapter
            Planned
          Plane and Solid round-trip fixtures
            Planned
      MathEngine
        Stabilizing (75%)
        Repository and capability audit
          Completed
          MathCore capability inventory
            Completed
        HomeFeature migration
          Completed · Next
          MathCore-backed HomeFeature stability
            Completed
        Plane stabilization
          Implementing · Current
          GraphIntent classification paths
            Implementing · Current
          CAS evaluation and exact arithmetic paths
            Implementing · Current
          Assumptions and conditional results
            Implementing · Current
        Math Analysis contract
          Planned · Next
          ExpressionAnalysisProvider contract freeze
            Planned
          Domain-preserving analysis adapter
            Planned
          Contract fixtures and mock provider validation
            Planned
      SamplingEngine
        Implementing (40%)
        Phase 6.5 sampling reliability audit
          Completed
          SamplingQualityGate and evidence certificates
            Completed
        Phase 2A package extraction and contract
          Planned
          History-preserving 2D asset extraction
            Planned
          Sampling engine contract surface
            Planned
          Production gate and deterministic validation
            Planned
        Phase 2B–2F sampling capabilities and validation
          Planned · Next
          Curve sampling capability families
            Planned
          Surface and implicit geometry sampling
            Planned
          Sampling validation framework
            Planned
    Rendering
      SurfaceRuntime
        Implementing (35%)
        V1/V2 legacy cleanup
          Completed
          Remove legacy V1/V2 runtime chain
            Completed
          Migrate call sites to V3
            Completed
          Preserve V3 support contracts
            Completed
        Progressive preview
          Completed
          Integrate progressive preview into V3 coordinator
            Completed
        Sampling reuse and cache
          Completed
          Cross-tick sampling reuse
            Completed
          Mesh fragment LRU
            Completed
          Cross-tick coverage continuity audit
            Completed
        V3 runtime evolution and observability
          Implementing · Current · Next
          Rendering core backend and timing
            Implementing · Current
          Surface rendering bridge V3
            Implementing · Current
          Runtime benchmark and observability
            Implementing · Current
    Infrastructure
      CommandSystem
        Stabilizing (70%)
        Command framework foundation
          Completed
          Command runtime and registry
            Completed
          Command context resolution
            Completed
        Backend capability matrix
          Completed · Next
          Typed command backends
            Completed
          Explicit backend availability states
            Completed
        Geometry/Sampling backend migration and neutral artifact envelope
          Planned · Next
          Move sampling implementation ownership
            Planned
          Versioned neutral artifact envelope
            Planned
      DocumentAndExport
        Stabilizing (60%)
        Export foundation
          Completed
          Export Core values and protocols
            Completed
          PNG and SVG exporters
            Completed
          Export file-writing boundary
            Completed
        Export Animation 3
          Completed · Next
          Animation export configuration and plan
            Completed
          MOV export pipeline
            Completed
        PNG/SVG renderer decoupling migration
          Implementing · Current
          App-side PlaneExportAdapter bridge
            Implementing · Current
          ExportKit render backend abstraction
            Implementing · Current
        Export Document 4
          Planned · Next
          Notebook PDF DOCX Markdown export
            Planned
      WorkspaceInfrastructure
        Stabilizing (65%)
        Workspace foundation
          Completed
          Workspace view, state, layout, and configuration
            Completed
          Workspace tools, panels, commands, and input integration
            Completed
        Stub resolver test repair
          Implementing · Current · Next
          Stub resolver test-context root cause
            Completed
          Connect tests to real PlaneGeometryResolver
            Implementing · Current
        Geometry and sampling contract integration
          Planned · Next
          Integrate real geometry and sampling contracts
            Planned
    Input
      MathInput
        Stabilizing (65%)
        Input system foundation
          Completed
          Math input core capability layer
            Completed
          MathInputUI placeholder target
            Completed
        Formula Display integration
          Completed · Next
          Formula display infrastructure
            Completed
        Formula Keyboard v1.0 architecture and implementation
          Completed · Next
          Static definition model and semantic vocabulary
            Completed
          Four-mode keyboard structure and runtime boundary
            Completed
        Real SwiftUI keyboard surface
          Planned · Next
          Keyboard surface host selection
            Planned
          Interactive SwiftUI keyboard view
            Planned
    UI
      HomeAndTheme
        Completed (90%)
        Home foundation
          Completed
          Home core components and state
            Completed
          Home interaction language
            Completed
          Theme foundation
            Completed
        HomeFeature package migration
          Completed
          HomeFeature package boundary
            Completed
          Package-backed home screen
            Completed
        Home Module Carousel spatialization
          Completed
          Infinite loop and circular distance
            Completed
          Distance-aware scale, opacity, and blur
            Completed
          Spring snap positioning
            Completed
          Immersive background treatment
            Completed
          Continuous spatial animation
            Completed
          Unified gesture language
            Completed
        HomeGallery refinement
          Planned · Next
          Category filter and User Folder separation
            Planned
          Polymorphic preview assets
            Planned
          Interaction and animation tuning
            Planned
    Ecosystem
      OpenMathInk
        Stabilizing (40%)
        MVP collection loop
          Completed
          Handwriting capture and annotation flow
            Completed
          Local persistence and dataset export
            Completed
          Contributor consent and privacy flow
            Completed
          Undo and redo system
            Completed
          Collector compatibility and UI tests
            Completed
        ZIP export and macOS extension
          Planned
          ZIP export
            Planned
          macOS adaptation
            Planned
          Sample quality assessment and batch import
            Planned
        Dataset format design
          Planned
          Dataset structure and license design
            Planned
          Collector integration pipeline
            Planned
    Extension
      ArtisticModeling
        Implementing (15%)
        ArtisticSampling package skeleton and contract
          Developing · Current
          ArtisticSampling package skeleton and core contracts
            Developing · Current
        Mathematical sampling and artifact production gate
          Planned
          Production gate acceptance criteria
            Planned
        Standard rendering
          Planned
          Standard rendering pipeline
            Planned
        Artistic Sampling
          Planned
          Validated-sample artistic primitives
            Planned
          Source artifact and sampling certificate traceability
            Planned
click PlaneCalculator href "Modules/PlaneCalculator/Status.md"
click GeometryKernel href "Modules/GeometryKernel/Status.md"
click MathEngine href "Modules/MathEngine/Status.md"
click SamplingEngine href "Modules/SamplingEngine/Status.md"
click SurfaceRuntime href "Modules/SurfaceRuntime/Status.md"
click Notebook href "Modules/Notebook/Status.md"
click SpaceCalculator href "Modules/SpaceCalculator/Status.md"
click CommandSystem href "Modules/CommandSystem/Status.md"
click DocumentAndExport href "Modules/DocumentAndExport/Status.md"
click WorkspaceInfrastructure href "Modules/WorkspaceInfrastructure/Status.md"
click MathInput href "Modules/MathInput/Status.md"
click HomeAndTheme href "Modules/HomeAndTheme/Status.md"
click OpenMathInk href "Modules/OpenMathInk/Status.md"
click ArtisticModeling href "Modules/ArtisticModeling/Status.md"
```

## Status Summary

| Module | Category | Status | Progress | Priority |
|--------|----------|--------|:--------:|:--------:|
| PlaneCalculator | Calculator | Stabilizing | 70% | High |
| GeometryKernel | Core Computation | Implementing | 45% | High |
| MathEngine | Core Computation | Stabilizing | 75% | High |
| SamplingEngine | Core Computation | Implementing | 40% | High |
| SurfaceRuntime | Rendering | Implementing | 35% | High |
| Notebook | Calculator | Designed | 15% | Medium |
| SpaceCalculator | Calculator | Implementing | 25% | Medium |
| CommandSystem | Infrastructure | Stabilizing | 70% | Medium |
| DocumentAndExport | Infrastructure | Stabilizing | 60% | Medium |
| WorkspaceInfrastructure | Infrastructure | Stabilizing | 65% | Medium |
| MathInput | Input | Stabilizing | 65% | Medium |
| HomeAndTheme | UI | Completed | 90% | Medium |
| OpenMathInk | Ecosystem | Stabilizing | 40% | Low |
| ArtisticModeling | Extension | Implementing | 15% | Low |

## Phase / Step Details

| Module | Phase | Phase Status | Current | Next | Next Action |
|--------|-------|--------------|---------|------|-------------|
| [PlaneCalculator](Modules/PlaneCalculator/Status.md) | [Repository and capability audit](Modules/PlaneCalculator/Development.md) | Completed | No | No | — |
| [PlaneCalculator](Modules/PlaneCalculator/Status.md) | [HomeFeature migration](Modules/PlaneCalculator/Development.md) | Completed | No | Yes | — |
| [PlaneCalculator](Modules/PlaneCalculator/Status.md) | [Plane stabilization and regression coverage](Modules/PlaneCalculator/Development.md) | Implementing | Yes | No | 修复上述 P1 问题；推进 PlaneRenderScene 阶段化落地。 |
| [PlaneCalculator](Modules/PlaneCalculator/Status.md) | [2026-06 capability gap audit snapshot](Modules/PlaneCalculator/Development.md) | Completed | No | No | — |
| [PlaneCalculator](Modules/PlaneCalculator/Status.md) | [PlaneRenderScene migration](Modules/PlaneCalculator/Development.md) | Planned | No | Yes | — |
| [PlaneCalculator](Modules/PlaneCalculator/Status.md) | [Feature expansion](Modules/PlaneCalculator/Development.md) | Planned | No | No | — |
| [GeometryKernel](Modules/GeometryKernel/Status.md) | [Architecture freeze](Modules/GeometryKernel/Development.md) | Completed | No | No | — |
| [GeometryKernel](Modules/GeometryKernel/Status.md) | [Phase 1A space, values, and evaluation](Modules/GeometryKernel/Development.md) | Completed | No | Yes | — |
| [GeometryKernel](Modules/GeometryKernel/Status.md) | [Phase 1B canonical representation](Modules/GeometryKernel/Development.md) | Completed | No | Yes | — |
| [GeometryKernel](Modules/GeometryKernel/Status.md) | [Phase 1C common semantic objects](Modules/GeometryKernel/Development.md) | Planned | No | Yes | — |
| [GeometryKernel](Modules/GeometryKernel/Status.md) | [Phase 1D artifacts and dependency DAG](Modules/GeometryKernel/Development.md) | Planned | No | Yes | — |
| [GeometryKernel](Modules/GeometryKernel/Status.md) | [Phase 1E document and command boundary spike](Modules/GeometryKernel/Development.md) | Planned | No | Yes | — |
| [MathEngine](Modules/MathEngine/Status.md) | [Repository and capability audit](Modules/MathEngine/Development.md) | Completed | No | No | — |
| [MathEngine](Modules/MathEngine/Status.md) | [HomeFeature migration](Modules/MathEngine/Development.md) | Completed | No | Yes | — |
| [MathEngine](Modules/MathEngine/Status.md) | [Plane stabilization](Modules/MathEngine/Development.md) | Implementing | Yes | No | — |
| [MathEngine](Modules/MathEngine/Status.md) | [Math Analysis contract](Modules/MathEngine/Development.md) | Planned | No | Yes | — |
| [SamplingEngine](Modules/SamplingEngine/Status.md) | [Phase 6.5 sampling reliability audit](Modules/SamplingEngine/Development.md) | Completed | No | No | — |
| [SamplingEngine](Modules/SamplingEngine/Status.md) | [Phase 2A package extraction and contract](Modules/SamplingEngine/Development.md) | Planned | No | No | — |
| [SamplingEngine](Modules/SamplingEngine/Status.md) | [Phase 2B–2F sampling capabilities and validation](Modules/SamplingEngine/Development.md) | Planned | No | Yes | — |
| [SurfaceRuntime](Modules/SurfaceRuntime/Status.md) | [V1/V2 legacy cleanup](Modules/SurfaceRuntime/Development.md) | Completed | No | No | — |
| [SurfaceRuntime](Modules/SurfaceRuntime/Status.md) | [Progressive preview](Modules/SurfaceRuntime/Development.md) | Completed | No | No | — |
| [SurfaceRuntime](Modules/SurfaceRuntime/Status.md) | [Sampling reuse and cache](Modules/SurfaceRuntime/Development.md) | Completed | No | No | — |
| [SurfaceRuntime](Modules/SurfaceRuntime/Status.md) | [V3 runtime evolution and observability](Modules/SurfaceRuntime/Development.md) | Implementing | Yes | Yes | 待 Geometry/Sampling 契约（Phase 2/3）就绪后接入统一数学采样源与 Solid 集成。 |
| [Notebook](Modules/Notebook/Status.md) | [Notebook Workspace MVP design](Modules/Notebook/Development.md) | Completed | No | No | — |
| [Notebook](Modules/Notebook/Status.md) | [NotebookCore package implementation](Modules/Notebook/Development.md) | Implementing | Yes | Yes | 继续实现并接入应用层。 |
| [Notebook](Modules/Notebook/Status.md) | [UnifiedCanvas architecture](Modules/Notebook/Development.md) | Implementing | Yes | Yes | 完成核心实现后接入 Workspace 与导出管线。 |
| [Notebook](Modules/Notebook/Status.md) | [Notebook Workspace and export integration](Modules/Notebook/Development.md) | Planned | No | No | — |
| [SpaceCalculator](Modules/SpaceCalculator/Status.md) | [MVP wireframe path](Modules/SpaceCalculator/Development.md) | Completed | No | No | — |
| [SpaceCalculator](Modules/SpaceCalculator/Status.md) | [SurfaceRuntime V3 integration](Modules/SpaceCalculator/Development.md) | Completed | No | Yes | — |
| [SpaceCalculator](Modules/SpaceCalculator/Status.md) | [V3 legacy cleanup](Modules/SpaceCalculator/Development.md) | Completed | No | No | — |
| [SpaceCalculator](Modules/SpaceCalculator/Status.md) | [Solid Calculator](Modules/SpaceCalculator/Development.md) | Planned | No | Yes | 待 GeometryKernel 统一架构与采样/渲染层成熟后启动。 |
| [CommandSystem](Modules/CommandSystem/Status.md) | [Command framework foundation](Modules/CommandSystem/Development.md) | Completed | No | No | — |
| [CommandSystem](Modules/CommandSystem/Status.md) | [Backend capability matrix](Modules/CommandSystem/Development.md) | Completed | No | Yes | — |
| [CommandSystem](Modules/CommandSystem/Status.md) | [Geometry/Sampling backend migration and neutral artifact envelope](Modules/CommandSystem/Development.md) | Planned | No | Yes | 明确采样实现的新归属与中性工件信封的 schema 版本化方案后实施。 |
| [DocumentAndExport](Modules/DocumentAndExport/Status.md) | [Export foundation](Modules/DocumentAndExport/Development.md) | Completed | No | No | — |
| [DocumentAndExport](Modules/DocumentAndExport/Status.md) | [Export Animation 3](Modules/DocumentAndExport/Development.md) | Completed | No | Yes | — |
| [DocumentAndExport](Modules/DocumentAndExport/Status.md) | [PNG/SVG renderer decoupling migration](Modules/DocumentAndExport/Development.md) | Implementing | Yes | No | 完成解耦后清理双轨，进入 Export-Document-4 规划。 |
| [DocumentAndExport](Modules/DocumentAndExport/Status.md) | [Export Document 4](Modules/DocumentAndExport/Development.md) | Planned | No | Yes | — |
| [WorkspaceInfrastructure](Modules/WorkspaceInfrastructure/Status.md) | [Workspace foundation](Modules/WorkspaceInfrastructure/Development.md) | Completed | No | No | — |
| [WorkspaceInfrastructure](Modules/WorkspaceInfrastructure/Status.md) | [Stub resolver test repair](Modules/WorkspaceInfrastructure/Development.md) | Implementing | Yes | Yes | — |
| [WorkspaceInfrastructure](Modules/WorkspaceInfrastructure/Status.md) | [Geometry and sampling contract integration](Modules/WorkspaceInfrastructure/Development.md) | Planned | No | Yes | — |
| [MathInput](Modules/MathInput/Status.md) | [Input system foundation](Modules/MathInput/Development.md) | Completed | No | No | — |
| [MathInput](Modules/MathInput/Status.md) | [Formula Display integration](Modules/MathInput/Development.md) | Completed | No | Yes | — |
| [MathInput](Modules/MathInput/Status.md) | [Formula Keyboard v1.0 architecture and implementation](Modules/MathInput/Development.md) | Completed | No | Yes | — |
| [MathInput](Modules/MathInput/Status.md) | [Real SwiftUI keyboard surface](Modules/MathInput/Development.md) | Planned | No | Yes | — |
| [HomeAndTheme](Modules/HomeAndTheme/Status.md) | [Home foundation](Modules/HomeAndTheme/Development.md) | Completed | No | No | — |
| [HomeAndTheme](Modules/HomeAndTheme/Status.md) | [HomeFeature package migration](Modules/HomeAndTheme/Development.md) | Completed | No | No | — |
| [HomeAndTheme](Modules/HomeAndTheme/Status.md) | [Home Module Carousel spatialization](Modules/HomeAndTheme/Development.md) | Completed | No | No | — |
| [HomeAndTheme](Modules/HomeAndTheme/Status.md) | [HomeGallery refinement](Modules/HomeAndTheme/Development.md) | Planned | No | Yes | 按产品优先级启动细化项。 |
| [OpenMathInk](Modules/OpenMathInk/Status.md) | [MVP collection loop](Modules/OpenMathInk/Development.md) | Completed | No | No | — |
| [OpenMathInk](Modules/OpenMathInk/Status.md) | [ZIP export and macOS extension](Modules/OpenMathInk/Development.md) | Planned | No | No | 按 ROADMAP 优先级推进 ZIP 压缩导出与 macOS 适配。 |
| [OpenMathInk](Modules/OpenMathInk/Status.md) | [Dataset format design](Modules/OpenMathInk/Development.md) | Planned | No | No | — |
| [ArtisticModeling](Modules/ArtisticModeling/Status.md) | [ArtisticSampling package skeleton and contract](Modules/ArtisticModeling/Development.md) | Developing | Yes | No | 对现有包骨架与契约进行成熟度审计，补齐与验证采样、溯源契约的衔接。 |
| [ArtisticModeling](Modules/ArtisticModeling/Status.md) | [Mathematical sampling and artifact production gate](Modules/ArtisticModeling/Development.md) | Planned | No | No | 规划生产门的具体验收标准，作为 Phase 4 的前提之一。 |
| [ArtisticModeling](Modules/ArtisticModeling/Status.md) | [Standard rendering](Modules/ArtisticModeling/Development.md) | Planned | No | No | — |
| [ArtisticModeling](Modules/ArtisticModeling/Status.md) | [Artistic Sampling](Modules/ArtisticModeling/Development.md) | Planned | No | No | — |

| Module | Phase | Step | Status | Current | Next |
|--------|-------|------|--------|---------|------|
| PlaneCalculator | Repository and capability audit | [Plane repository and capability baseline](Modules/PlaneCalculator/Development.md) | Completed | No | No |
| PlaneCalculator | HomeFeature migration | [HomeFeature migration](Modules/PlaneCalculator/Development.md) | Completed | No | No |
| PlaneCalculator | Plane stabilization and regression coverage | [Plane MVP main loop stabilization](Modules/PlaneCalculator/Development.md) | Implementing | Yes | No |
| PlaneCalculator | 2026-06 capability gap audit snapshot | [GeoGebra comparison and regression baseline](Modules/PlaneCalculator/Development.md) | Completed | No | No |
| PlaneCalculator | PlaneRenderScene migration | [Renderer-independent scene adapter](Modules/PlaneCalculator/Development.md) | Planned | No | No |
| PlaneCalculator | PlaneRenderScene migration | [Canvas and export parity stages](Modules/PlaneCalculator/Development.md) | Planned | No | No |
| PlaneCalculator | Feature expansion | [Additional geometry and region tools](Modules/PlaneCalculator/Development.md) | Planned | No | No |
| PlaneCalculator | Feature expansion | [Styles, animation, and export expansion](Modules/PlaneCalculator/Development.md) | Planned | No | No |
| GeometryKernel | Architecture freeze | [Geometry architecture and contract freeze](Modules/GeometryKernel/Development.md) | Completed | No | No |
| GeometryKernel | Phase 1A space, values, and evaluation | [Dimension-aware geometry values and evaluation](Modules/GeometryKernel/Development.md) | Completed | No | No |
| GeometryKernel | Phase 1B canonical representation | [Canonical geometry representation language](Modules/GeometryKernel/Development.md) | Completed | No | No |
| GeometryKernel | Phase 1C common semantic objects | [Typed semantic constructors](Modules/GeometryKernel/Development.md) | Planned | No | No |
| GeometryKernel | Phase 1D artifacts and dependency DAG | [Stable object identity and references](Modules/GeometryKernel/Development.md) | Planned | No | No |
| GeometryKernel | Phase 1D artifacts and dependency DAG | [Typed dependency DAG and revision model](Modules/GeometryKernel/Development.md) | Planned | No | No |
| GeometryKernel | Phase 1E document and command boundary spike | [Neutral artifact envelope adapter](Modules/GeometryKernel/Development.md) | Planned | No | No |
| GeometryKernel | Phase 1E document and command boundary spike | [Plane and Solid round-trip fixtures](Modules/GeometryKernel/Development.md) | Planned | No | No |
| MathEngine | Repository and capability audit | [MathCore capability inventory](Modules/MathEngine/Development.md) | Completed | No | No |
| MathEngine | HomeFeature migration | [MathCore-backed HomeFeature stability](Modules/MathEngine/Development.md) | Completed | No | No |
| MathEngine | Plane stabilization | [GraphIntent classification paths](Modules/MathEngine/Development.md) | Implementing | Yes | No |
| MathEngine | Plane stabilization | [CAS evaluation and exact arithmetic paths](Modules/MathEngine/Development.md) | Implementing | Yes | No |
| MathEngine | Plane stabilization | [Assumptions and conditional results](Modules/MathEngine/Development.md) | Implementing | Yes | No |
| MathEngine | Math Analysis contract | [ExpressionAnalysisProvider contract freeze](Modules/MathEngine/Development.md) | Planned | No | No |
| MathEngine | Math Analysis contract | [Domain-preserving analysis adapter](Modules/MathEngine/Development.md) | Planned | No | No |
| MathEngine | Math Analysis contract | [Contract fixtures and mock provider validation](Modules/MathEngine/Development.md) | Planned | No | No |
| SamplingEngine | Phase 6.5 sampling reliability audit | [SamplingQualityGate and evidence certificates](Modules/SamplingEngine/Development.md) | Completed | No | No |
| SamplingEngine | Phase 2A package extraction and contract | [History-preserving 2D asset extraction](Modules/SamplingEngine/Development.md) | Planned | No | No |
| SamplingEngine | Phase 2A package extraction and contract | [Sampling engine contract surface](Modules/SamplingEngine/Development.md) | Planned | No | No |
| SamplingEngine | Phase 2A package extraction and contract | [Production gate and deterministic validation](Modules/SamplingEngine/Development.md) | Planned | No | No |
| SamplingEngine | Phase 2B–2F sampling capabilities and validation | [Curve sampling capability families](Modules/SamplingEngine/Development.md) | Planned | No | No |
| SamplingEngine | Phase 2B–2F sampling capabilities and validation | [Surface and implicit geometry sampling](Modules/SamplingEngine/Development.md) | Planned | No | No |
| SamplingEngine | Phase 2B–2F sampling capabilities and validation | [Sampling validation framework](Modules/SamplingEngine/Development.md) | Planned | No | No |
| SurfaceRuntime | V1/V2 legacy cleanup | [Remove legacy V1/V2 runtime chain](Modules/SurfaceRuntime/Development.md) | Completed | No | No |
| SurfaceRuntime | V1/V2 legacy cleanup | [Migrate call sites to V3](Modules/SurfaceRuntime/Development.md) | Completed | No | No |
| SurfaceRuntime | V1/V2 legacy cleanup | [Preserve V3 support contracts](Modules/SurfaceRuntime/Development.md) | Completed | No | No |
| SurfaceRuntime | Progressive preview | [Integrate progressive preview into V3 coordinator](Modules/SurfaceRuntime/Development.md) | Completed | No | No |
| SurfaceRuntime | Sampling reuse and cache | [Cross-tick sampling reuse](Modules/SurfaceRuntime/Development.md) | Completed | No | No |
| SurfaceRuntime | Sampling reuse and cache | [Mesh fragment LRU](Modules/SurfaceRuntime/Development.md) | Completed | No | No |
| SurfaceRuntime | Sampling reuse and cache | [Cross-tick coverage continuity audit](Modules/SurfaceRuntime/Development.md) | Completed | No | No |
| SurfaceRuntime | V3 runtime evolution and observability | [Rendering core backend and timing](Modules/SurfaceRuntime/Development.md) | Implementing | Yes | No |
| SurfaceRuntime | V3 runtime evolution and observability | [Surface rendering bridge V3](Modules/SurfaceRuntime/Development.md) | Implementing | Yes | No |
| SurfaceRuntime | V3 runtime evolution and observability | [Runtime benchmark and observability](Modules/SurfaceRuntime/Development.md) | Implementing | Yes | No |
| Notebook | Notebook Workspace MVP design | [Notebook Workspace MVP contract](Modules/Notebook/Development.md) | Completed | No | No |
| Notebook | Notebook Workspace MVP design | [Formula Cell reference model](Modules/Notebook/Development.md) | Completed | No | No |
| Notebook | Notebook Workspace MVP design | [Notebook transaction lifecycle](Modules/Notebook/Development.md) | Completed | No | No |
| Notebook | Notebook Workspace MVP design | [Text Cell persistence](Modules/Notebook/Development.md) | Completed | No | No |
| Notebook | Notebook Workspace MVP design | [Typed ObjectProjection kinds](Modules/Notebook/Development.md) | Completed | No | No |
| Notebook | Notebook Workspace MVP design | [Command adapter and CAS backend boundary](Modules/Notebook/Development.md) | Completed | No | No |
| Notebook | Notebook Workspace MVP design | [Structured substitution from lowered Expr](Modules/Notebook/Development.md) | Completed | No | No |
| Notebook | NotebookCore package implementation | [NotebookDocument, JSON codec, and Cell types](Modules/Notebook/Development.md) | Implementing | Yes | No |
| Notebook | NotebookCore package implementation | [NotebookRenderPlan and renderer interfaces](Modules/Notebook/Development.md) | Implementing | Yes | No |
| Notebook | NotebookCore package implementation | [Layout model, Canvas document, and ink foundation](Modules/Notebook/Development.md) | Implementing | Yes | No |
| Notebook | UnifiedCanvas architecture | [NotebookCanvasDocument sidecar](Modules/Notebook/Development.md) | Implementing | Yes | No |
| Notebook | UnifiedCanvas architecture | [Unified Canvas object model](Modules/Notebook/Development.md) | Implementing | Yes | No |
| Notebook | UnifiedCanvas architecture | [Runtime adapter registry](Modules/Notebook/Development.md) | Implementing | Yes | No |
| Notebook | UnifiedCanvas architecture | [PDF/DOCX two-stage import boundary](Modules/Notebook/Development.md) | Implementing | Yes | No |
| Notebook | Notebook Workspace and export integration | [Notebook and Workspace session integration](Modules/Notebook/Development.md) | Planned | No | No |
| Notebook | Notebook Workspace and export integration | [Notebook export pipeline integration](Modules/Notebook/Development.md) | Planned | No | No |
| SpaceCalculator | MVP wireframe path | [Numeric spatial values and geometry definitions](Modules/SpaceCalculator/Development.md) | Completed | No | No |
| SpaceCalculator | MVP wireframe path | [CPU wireframe renderer](Modules/SpaceCalculator/Development.md) | Completed | No | No |
| SpaceCalculator | MVP wireframe path | [Selection and camera interaction](Modules/SpaceCalculator/Development.md) | Completed | No | No |
| SpaceCalculator | SurfaceRuntime V3 integration | [SpaceCanvasView V3 path](Modules/SpaceCalculator/Development.md) | Completed | No | No |
| SpaceCalculator | V3 legacy cleanup | [Space V3-only cleanup](Modules/SpaceCalculator/Development.md) | Completed | No | No |
| SpaceCalculator | Solid Calculator | [GeometryKernel-aligned Solid contract](Modules/SpaceCalculator/Development.md) | Planned | No | No |
| SpaceCalculator | Solid Calculator | [Metal rendering direction](Modules/SpaceCalculator/Development.md) | Planned | No | No |
| SpaceCalculator | Solid Calculator | [Formula-driven 3D geometry and dependency service](Modules/SpaceCalculator/Development.md) | Planned | No | No |
| CommandSystem | Command framework foundation | [Command runtime and registry](Modules/CommandSystem/Development.md) | Completed | No | No |
| CommandSystem | Command framework foundation | [Command context resolution](Modules/CommandSystem/Development.md) | Completed | No | No |
| CommandSystem | Backend capability matrix | [Typed command backends](Modules/CommandSystem/Development.md) | Completed | No | No |
| CommandSystem | Backend capability matrix | [Explicit backend availability states](Modules/CommandSystem/Development.md) | Completed | No | No |
| CommandSystem | Geometry/Sampling backend migration and neutral artifact envelope | [Move sampling implementation ownership](Modules/CommandSystem/Development.md) | Planned | No | No |
| CommandSystem | Geometry/Sampling backend migration and neutral artifact envelope | [Versioned neutral artifact envelope](Modules/CommandSystem/Development.md) | Planned | No | No |
| DocumentAndExport | Export foundation | [Export Core values and protocols](Modules/DocumentAndExport/Development.md) | Completed | No | No |
| DocumentAndExport | Export foundation | [PNG and SVG exporters](Modules/DocumentAndExport/Development.md) | Completed | No | No |
| DocumentAndExport | Export foundation | [Export file-writing boundary](Modules/DocumentAndExport/Development.md) | Completed | No | No |
| DocumentAndExport | Export Animation 3 | [Animation export configuration and plan](Modules/DocumentAndExport/Development.md) | Completed | No | No |
| DocumentAndExport | Export Animation 3 | [MOV export pipeline](Modules/DocumentAndExport/Development.md) | Completed | No | No |
| DocumentAndExport | PNG/SVG renderer decoupling migration | [App-side PlaneExportAdapter bridge](Modules/DocumentAndExport/Development.md) | Implementing | Yes | No |
| DocumentAndExport | PNG/SVG renderer decoupling migration | [ExportKit render backend abstraction](Modules/DocumentAndExport/Development.md) | Implementing | Yes | No |
| DocumentAndExport | Export Document 4 | [Notebook PDF DOCX Markdown export](Modules/DocumentAndExport/Development.md) | Planned | No | No |
| WorkspaceInfrastructure | Workspace foundation | [Workspace view, state, layout, and configuration](Modules/WorkspaceInfrastructure/Development.md) | Completed | No | No |
| WorkspaceInfrastructure | Workspace foundation | [Workspace tools, panels, commands, and input integration](Modules/WorkspaceInfrastructure/Development.md) | Completed | No | No |
| WorkspaceInfrastructure | Stub resolver test repair | [Stub resolver test-context root cause](Modules/WorkspaceInfrastructure/Development.md) | Completed | No | No |
| WorkspaceInfrastructure | Stub resolver test repair | [Connect tests to real PlaneGeometryResolver](Modules/WorkspaceInfrastructure/Development.md) | Implementing | Yes | No |
| WorkspaceInfrastructure | Geometry and sampling contract integration | [Integrate real geometry and sampling contracts](Modules/WorkspaceInfrastructure/Development.md) | Planned | No | No |
| MathInput | Input system foundation | [Math input core capability layer](Modules/MathInput/Development.md) | Completed | No | No |
| MathInput | Input system foundation | [MathInputUI placeholder target](Modules/MathInput/Development.md) | Completed | No | No |
| MathInput | Formula Display integration | [Formula display infrastructure](Modules/MathInput/Development.md) | Completed | No | No |
| MathInput | Formula Keyboard v1.0 architecture and implementation | [Static definition model and semantic vocabulary](Modules/MathInput/Development.md) | Completed | No | No |
| MathInput | Formula Keyboard v1.0 architecture and implementation | [Four-mode keyboard structure and runtime boundary](Modules/MathInput/Development.md) | Completed | No | No |
| MathInput | Real SwiftUI keyboard surface | [Keyboard surface host selection](Modules/MathInput/Development.md) | Planned | No | No |
| MathInput | Real SwiftUI keyboard surface | [Interactive SwiftUI keyboard view](Modules/MathInput/Development.md) | Planned | No | No |
| HomeAndTheme | Home foundation | [Home core components and state](Modules/HomeAndTheme/Development.md) | Completed | No | No |
| HomeAndTheme | Home foundation | [Home interaction language](Modules/HomeAndTheme/Development.md) | Completed | No | No |
| HomeAndTheme | Home foundation | [Theme foundation](Modules/HomeAndTheme/Development.md) | Completed | No | No |
| HomeAndTheme | HomeFeature package migration | [HomeFeature package boundary](Modules/HomeAndTheme/Development.md) | Completed | No | No |
| HomeAndTheme | HomeFeature package migration | [Package-backed home screen](Modules/HomeAndTheme/Development.md) | Completed | No | No |
| HomeAndTheme | Home Module Carousel spatialization | [Infinite loop and circular distance](Modules/HomeAndTheme/Development.md) | Completed | No | No |
| HomeAndTheme | Home Module Carousel spatialization | [Distance-aware scale, opacity, and blur](Modules/HomeAndTheme/Development.md) | Completed | No | No |
| HomeAndTheme | Home Module Carousel spatialization | [Spring snap positioning](Modules/HomeAndTheme/Development.md) | Completed | No | No |
| HomeAndTheme | Home Module Carousel spatialization | [Immersive background treatment](Modules/HomeAndTheme/Development.md) | Completed | No | No |
| HomeAndTheme | Home Module Carousel spatialization | [Continuous spatial animation](Modules/HomeAndTheme/Development.md) | Completed | No | No |
| HomeAndTheme | Home Module Carousel spatialization | [Unified gesture language](Modules/HomeAndTheme/Development.md) | Completed | No | No |
| HomeAndTheme | HomeGallery refinement | [Category filter and User Folder separation](Modules/HomeAndTheme/Development.md) | Planned | No | No |
| HomeAndTheme | HomeGallery refinement | [Polymorphic preview assets](Modules/HomeAndTheme/Development.md) | Planned | No | No |
| HomeAndTheme | HomeGallery refinement | [Interaction and animation tuning](Modules/HomeAndTheme/Development.md) | Planned | No | No |
| OpenMathInk | MVP collection loop | [Handwriting capture and annotation flow](Modules/OpenMathInk/Development.md) | Completed | No | No |
| OpenMathInk | MVP collection loop | [Local persistence and dataset export](Modules/OpenMathInk/Development.md) | Completed | No | No |
| OpenMathInk | MVP collection loop | [Contributor consent and privacy flow](Modules/OpenMathInk/Development.md) | Completed | No | No |
| OpenMathInk | MVP collection loop | [Undo and redo system](Modules/OpenMathInk/Development.md) | Completed | No | No |
| OpenMathInk | MVP collection loop | [Collector compatibility and UI tests](Modules/OpenMathInk/Development.md) | Completed | No | No |
| OpenMathInk | ZIP export and macOS extension | [ZIP export](Modules/OpenMathInk/Development.md) | Planned | No | No |
| OpenMathInk | ZIP export and macOS extension | [macOS adaptation](Modules/OpenMathInk/Development.md) | Planned | No | No |
| OpenMathInk | ZIP export and macOS extension | [Sample quality assessment and batch import](Modules/OpenMathInk/Development.md) | Planned | No | No |
| OpenMathInk | Dataset format design | [Dataset structure and license design](Modules/OpenMathInk/Development.md) | Planned | No | No |
| OpenMathInk | Dataset format design | [Collector integration pipeline](Modules/OpenMathInk/Development.md) | Planned | No | No |
| ArtisticModeling | ArtisticSampling package skeleton and contract | [ArtisticSampling package skeleton and core contracts](Modules/ArtisticModeling/Development.md) | Developing | Yes | No |
| ArtisticModeling | Mathematical sampling and artifact production gate | [Production gate acceptance criteria](Modules/ArtisticModeling/Development.md) | Planned | No | No |
| ArtisticModeling | Standard rendering | [Standard rendering pipeline](Modules/ArtisticModeling/Development.md) | Planned | No | No |
| ArtisticModeling | Artistic Sampling | [Validated-sample artistic primitives](Modules/ArtisticModeling/Development.md) | Planned | No | No |
| ArtisticModeling | Artistic Sampling | [Source artifact and sampling certificate traceability](Modules/ArtisticModeling/Development.md) | Planned | No | No |

## Notes

- 进度为估算值（见各模块 Status.md 的 Current Stage）。
- Mermaid 模块节点可点击跳转到 `Modules/<Module>/Status.md`；Phase / Step 详情链接到对应 `Development.md`。
- 本 Roadmap 不自动计算 Module progress、Module status 或 next；只渲染已声明数据。
- 本 Roadmap 不包含 Bug / Known Issues / ADR 详情；这些属于对应源文档。
