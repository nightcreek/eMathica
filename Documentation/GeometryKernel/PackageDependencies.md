# eMathica Geometry & Sampling Package Dependency Graph

> Status: Phase 0.1 responsibility freeze  
> Scope: target dependency rules and staged extraction  
> Snapshot: 2026-07-28

## 1. Dependency rule

Arrows in this document mean:

```text
A → B
```

`A` imports and depends on `B`.

Dependencies flow from product/integration layers toward small mathematical
foundations. A foundational module never imports a calculator, Workspace,
Notebook, renderer or extension calculator.

The Single Ownership Rule applies to package boundaries: a dependency grants
access to an owner's contract, not permission to reimplement that capability.
`ExpressionAnalysisProvider` is a narrow MathCore contract, not a second CAS
package and the only permitted MathCore-facing analysis surface for
SamplingEngine.

## 2. Target graph

```mermaid
flowchart TD
    Math["EMathicaMathCore"]
    Geometry["EMathicaGeometryCore"]
    Sampling["EMathicaSamplingEngine"]
    Appearance["EMathicaAppearanceKit"]
    ArtSampling["EMathicaArtSamplingKit"]
    RenderingCore["EMathicaRenderingCore"]
    Rendering2D["EMathicaRendering2D"]
    Rendering3D["EMathicaRendering3DMetal"]
    Command["EMathicaCommandKit"]
    GeometryCommand["EMathicaGeometryCommandBridge"]
    Document["EMathicaDocumentKit"]
    GeometryDocument["EMathicaGeometryDocumentAdapter"]
    Workspace["EMathicaWorkspaceKit"]
    Plane["Plane Calculator Adapter"]
    Solid["Solid Calculator Adapter"]
    Notebook["Notebook Calculator"]
    NotebookGeometry["Notebook Geometry Adapter"]
    ArtRender["Art Rendering Adapter"]
    Modeling["EMathicaModelingKit"]
    Music["Music Calculator"]
    Data["Data Calculator"]

    Geometry --> Math
    Sampling --> Geometry
    Sampling -->|"ExpressionAnalysisProvider"| Math
    Appearance --> Math
    ArtSampling --> Sampling

    RenderingCore --> Sampling
    RenderingCore --> Appearance
    Rendering2D --> RenderingCore
    Rendering3D --> RenderingCore
    ArtRender --> ArtSampling
    ArtRender --> Appearance
    ArtRender --> RenderingCore

    GeometryCommand --> Geometry
    GeometryCommand --> Command
    GeometryDocument --> Geometry
    GeometryDocument --> Document

    Plane --> GeometryCommand
    Plane --> GeometryDocument
    Plane --> Sampling
    Plane --> Rendering2D
    Plane --> Workspace

    Solid --> GeometryCommand
    Solid --> GeometryDocument
    Solid --> Sampling
    Solid --> Rendering3D
    Solid --> Workspace

    Notebook --> Document
    Notebook --> Math
    NotebookGeometry --> Notebook
    NotebookGeometry --> GeometryDocument
    NotebookGeometry --> RenderingCore

    Modeling --> GeometryDocument
    Modeling --> Appearance
    Modeling --> Rendering3D
    Modeling --> ArtRender
    Music --> Math
    Music --> Document
    Data --> Math
    Data --> Document
```

## 3. Foundational packages

### 3.1 `EMathicaMathCore`

Owns:

- `Expr`, `Symbol`;
- exact/numeric values;
- evaluator and environments;
- CAS;
- assumptions;
- algebra and differentiation;
- the geometry-neutral `ExpressionAnalysisProvider` contract and its default
  bounded implementation.

Must not depend on:

- Geometry;
- Sampling;
- Rendering;
- Workspace;
- Notebook;
- any calculator.

Current correction required:

- sampling and application/document-oriented objects currently live inside the
  single MathCore target;
- sampling algorithms must be extracted without making MathCore import the
  new SamplingEngine;
- the new analysis facade must expose capability states and domain conditions
  instead of presenting bounded CAS features as universal;
- extraction is phased in the roadmap.

#### Logical versus physical analysis boundary

In the MathCore integration revision, SamplingEngine has a real direct package dependency on
`EMathicaMathCore`. Its source-level use is restricted to:

- `Expr`, `Symbol` and assumptions;
- expression-analysis request/result types;
- an injected `ExpressionAnalysisProvider`;
- exact/numeric value and diagnostic types required by that contract.

It must not instantiate `CASOperationDispatcher` or import a Command/Workspace
bridge.

MathCore is currently one Swift target, so a protocol inside it narrows API
coupling but not binary/build coupling. Phase 1.5 must measure whether a
physical `EMathicaMathAnalysisContracts` target is worth extracting. Such a
target cannot be cleanly isolated while its public contract directly uses
`Expr` unless the expression/value foundation is also split. V1 must not
perform that larger MathCore split speculatively.

### 3.2 `EMathicaGeometryCore`

Direct dependency:

- `EMathicaMathCore`.

Owns:

- spaces and dimensions;
- semantic objects;
- canonical representations;
- geometry artifacts and definitions;
- dependency DAG;
- evaluation states and geometry diagnostics.

Must not import:

- SamplingEngine;
- AppearanceKit;
- Rendering;
- CommandKit;
- DocumentKit;
- WorkspaceKit;
- SwiftUI, Metal or RealityKit.

Independent test requirement:

- `swift test` succeeds without any application or graphics framework;
- exact/symbolic fixtures and graph transactions are sufficient to exercise
  the package.

### 3.3 `EMathicaSamplingEngine`

Direct dependencies:

- `EMathicaGeometryCore`;
- `EMathicaMathCore`.

It consumes evaluated geometry and requests optional, bounded mathematical
evidence through the injected MathCore analysis contract. It may use a
domain-preserving prepared expression, derivatives, interval/regularity
evidence and exclusions. It does not call application CAS command-layer APIs.

Owns:

- mathematical sampling strategies;
- profiles, budgets and cancellation;
- discontinuity/domain classification;
- validated sample structures;
- sampling certificates;
- experiment-facing observability protocols;
- curve/surface/implicit/finite-complex sampling.

Must not import:

- AppearanceKit;
- ArtSamplingKit;
- Rendering;
- CommandKit;
- DocumentKit;
- WorkspaceKit;
- SwiftUI or Metal.

Independent test requirement:

- all algorithms run headlessly;
- analysis providers are injected and replaceable by deterministic mocks;
- no-analysis, partial-analysis and unsupported-analysis paths are tested;
- fixed fixtures produce deterministic hashes;
- reference/oracle infrastructure remains test-only.

### 3.4 `EMathicaAppearanceKit`

Direct dependency:

- `EMathicaMathCore`.

Owns:

- colors, ramps and appearance parameters;
- expression-driven color/opacity/width descriptors;
- texture/color/pattern field descriptors;
- dimension-neutral style schemas.

It does not decide where mathematical samples are placed. It does not own GPU
resources.

### 3.5 `EMathicaArtSamplingKit`

Direct dependency:

- `EMathicaSamplingEngine`.

Owns:

- transformations of validated sample products into artistic primitives;
- provenance, seeds and strategy versions;
- particle placement and curve/surface stylization;
- temporal artistic state contracts.

It must not:

- bypass mathematical sampling;
- claim mathematical accuracy for transformed output;
- import a renderer or Workspace.

This package begins only after Mathematical Sampling production gates.

## 4. Rendering packages

One Swift package may contain the following library targets while retaining
target-level dependency enforcement.

### 4.1 `EMathicaRenderingCore`

Direct dependencies:

- `EMathicaSamplingEngine`;
- `EMathicaAppearanceKit`.

Owns:

- renderer-neutral scene snapshots;
- standard sample-to-render conversion;
- buffer descriptors;
- object/revision/picking identity;
- frame publication contracts.

No Metal/SwiftUI requirement is allowed in this target.

### 4.2 `EMathicaRendering2D`

Direct dependency:

- `EMathicaRenderingCore`.

Owns:

- 2D coordinate transforms;
- path/fill/stroke primitives;
- 2D hit test acceleration;
- 2D export;
- CoreGraphics/Metal/SwiftUI-specific presentation adapters as separately
  layered files or targets.

### 4.3 `EMathicaRendering3DMetal`

Direct dependency:

- `EMathicaRenderingCore`.

Owns:

- camera matrices and depth;
- Metal buffers and shaders;
- point/line/triangle pipelines;
- lighting and picking;
- real-time frame/resource management.

### 4.4 `EMathicaArtRenderingAdapter`

Direct dependencies:

- `EMathicaArtSamplingKit`;
- `EMathicaAppearanceKit`;
- `EMathicaRenderingCore`.

It converts explicitly artistic primitives for either renderer. Keeping it
separate means the mathematical renderer does not require ArtSamplingKit.

## 5. Integration packages

### 5.1 `EMathicaGeometryCommandBridge`

Direct dependencies:

- `EMathicaGeometryCore`;
- `EMathicaCommandKit`.

Owns:

- semantic geometry command requests;
- command availability/capability mapping;
- lowered `Expr`/reference conversion;
- versioned geometry artifact results.

CommandKit remains unaware of concrete Geometry types.

### 5.2 `EMathicaGeometryDocumentAdapter`

Direct dependencies:

- `EMathicaGeometryCore`;
- `EMathicaDocumentKit`.

Owns:

- encoding/decoding geometry artifact envelopes;
- schema migration;
- document transaction conversion.

DocumentKit remains capable of preserving unknown artifact envelopes.

### 5.3 Plane and Solid adapters

These are application-owned integration targets, not foundational packages.

They may depend on:

- Geometry command/document bridges;
- SamplingEngine;
- their renderer;
- WorkspaceKit.

They own:

- tools;
- input/semantic adaptation;
- viewport interaction;
- selection;
- calculator-specific presentation.

They do not own mathematical sampling algorithms.

### 5.4 Notebook

Target rule:

- Notebook Calculator depends on DocumentKit and generic Math display/runtime
  capabilities;
- it does not directly import GeometryCore for persistence;
- `NotebookGeometryAdapter` imports both Notebook and the Geometry document
  adapter to render or execute geometry cells.

This pattern preserves plugin-like artifact independence without reducing
geometry to strings.

### 5.5 Extension calculators

ModelingKit, Music and Data may depend on foundational artifacts. None can
become a dependency of MathCore, GeometryCore, SamplingEngine or Notebook
storage.

## 6. Allowed dependency matrix

`✓` means a direct dependency is permitted. Blank means forbidden unless this
document is revised.

| Consumer ↓ / Provider → | Math | Geometry | Sampling | Appearance | Art Sampling | Rendering Core | Command | Document | Workspace |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| MathCore |  |  |  |  |  |  |  |  |  |
| GeometryCore | ✓ |  |  |  |  |  |  |  |  |
| SamplingEngine | ✓ | ✓ |  |  |  |  |  |  |  |
| AppearanceKit | ✓ |  |  |  |  |  |  |  |  |
| ArtSamplingKit |  |  | ✓ |  |  |  |  |  |  |
| RenderingCore |  |  | ✓ | ✓ |  |  |  |  |  |
| 2D/3D Renderer |  |  |  |  |  | ✓ |  |  |  |
| Art Rendering Adapter |  |  |  | ✓ | ✓ | ✓ |  |  |  |
| Geometry Command Bridge |  | ✓ |  |  |  |  | ✓ |  |  |
| Geometry Document Adapter |  | ✓ |  |  |  |  |  | ✓ |  |
| Plane/Solid adapters |  |  | ✓ |  |  | ✓ |  |  | ✓ |
| Notebook core | ✓ |  |  |  |  |  |  | ✓ |  |
| ModelingKit |  |  |  | ✓ |  | ✓ |  | ✓ |  |

The matrix records intended direct imports, not all transitive package edges.

## 7. Forbidden edges

CI architecture checks should reject:

```text
MathCore → Geometry / Sampling / Renderer / Calculator
GeometryCore → Sampling / Rendering / Command / Document / Workspace
SamplingEngine → Appearance / Art / Rendering / Workspace
SamplingEngine → CASOperationDispatcher / CAS command bridges / CommandKit
AppearanceKit → Sampling / Rendering / Workspace
ArtSamplingKit → GeometryCore / MathCore / CAS
RenderingCore → Geometry evaluation / CAS / Workspace
CommandKit → concrete GeometryCore / SamplingEngine
DocumentKit → concrete GeometryCore
Notebook core → concrete GeometryCore / SamplingEngine / renderer backend
Plane or Solid app code → algorithm implementations copied into the app target
ModelingKit → mutation of GeometryCore definitions through renderer meshes
```

### 7.1 Cycle audit

The current target graph remains acyclic:

```text
GeometryCore → MathCore
SamplingEngine → GeometryCore
SamplingEngine → MathCore
RenderingCore → SamplingEngine
```

The following changes would create or invite a cycle and are forbidden:

- MathCore importing GeometryCore or SamplingEngine;
- MathCore analysis request/result types mentioning geometry or sampling
  types;
- a legacy MathCore sampling API delegating back into SamplingEngine;
- SamplingEngine exposing CAS implementation types as its public contract.

SamplingEngine translates GeometryCore definitions into MathCore-only analysis
requests. MathCore returns geometry-neutral evidence. SamplingEngine then
combines that evidence with the geometry domain.

## 8. Current-to-target mapping

| Current source | Current module | Target owner | Migration |
| --- | --- | --- | --- |
| `SemanticCore/Expr.swift` | MathCore | MathCore | keep |
| simplifier, differentiator, assumptions and domain-condition capabilities | MathCore | MathCore analysis facade | adapt behind a bounded provider; do not claim complete analysis |
| `CASOperationDispatcher` | MathCore | general CAS boundary | keep out of SamplingEngine implementation |
| `GraphCore/GraphIntent.swift` | MathCore | Plane adapter or Geometry lowering compatibility | adapt, then narrow |
| `SamplingCore/Sampling2D/*` | MathCore | SamplingEngine | extract/refactor |
| `GeometryDefinition.swift` | MathCore | GeometryCore + document adapter | schema migration |
| `DependencyGraph.swift` | MathCore | GeometryCore | replace placeholder |
| `MathObject.swift` | MathCore | Document/Object layer | staged rehome; do not expand |
| `SpaceMath3D.swift` numeric point/vector | MathCore | RenderingCore/3D presentation | rename/rehome after reference audit |
| `SpaceCameraState` | MathCore | Rendering3D/application adapter | migrate |
| `GraphCommandBackend` | CommandKit | Geometry/Graph command integration | remove concrete sampler dependency |
| Plane legacy sampling files | app target | SamplingEngine | parity, adapter, delete |
| `SpaceWireframeRenderer` | app target | temporary fallback; Rendering3D target later | retain then retire |
| Plane dependency recompute service | app target | GeometryCore DAG adapter | parity then retire |
| `GeometryDependencyServiceProtocol` | WorkspaceKit | generic artifact invalidation adapter | evolve after Geometry DAG exists |

## 9. Extraction sequence

### Step A — Add new packages without moving old behavior

- create GeometryCore and SamplingEngine shells;
- freeze Geometry, Math Analysis and Sampling protocols and fixtures;
- ensure independent builds;
- no existing Plane behavior changes.

### Step B — Add the Math Analysis facade

- expose an injected, geometry-neutral analysis protocol in MathCore;
- adapt existing bounded simplification, differentiation, assumptions and
  domain-condition capabilities;
- preserve source expressions and original-domain conditions;
- make partial/unsupported results explicit;
- do not add GeometryCore or SamplingEngine imports to MathCore.

### Step C — Move sampling under controlled parity

- relocate shared sampling foundations and one strategy at a time;
- compare deterministic outputs and diagnostics;
- preserve the current production default.

Because SamplingEngine now imports MathCore, an old MathCore public entry point
must not delegate back into SamplingEngine. Temporary compatibility belongs in
an explicitly named target outside both modules, or consumers migrate in a
coordinated batch. Algorithm bodies must not become permanent duplicates.

### Step D — Migrate consumers

Recommended order:

1. experiment harness;
2. GraphCommand integration;
3. Plane draft preview;
4. committed Plane rendering;
5. hit testing;
6. export;
7. remove legacy app-local samplers.

### Step E — Remove compatibility

Remove an adapter only when:

- source search shows no unplanned consumers;
- focused and full regression suites pass;
- production-readiness documentation is updated by an explicit freeze revision;
- rollback evidence is recorded.

## 10. Package acceptance checks

Every new package must provide:

- an explicit dependency list;
- an import-deny check for forbidden layers;
- `swift test`;
- Codable schema fixtures where applicable;
- deterministic hashes for sampled output;
- provider/version and preserved-domain fixtures for Math-aware sampling;
- no import or construction of `CASOperationDispatcher` in SamplingEngine;
- no dependency on app assets or localized UI strings;
- versioned public diagnostics;
- an owner and migration/removal gate for compatibility APIs.
