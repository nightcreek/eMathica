# eMathica 3D Geometry Kernel — Phase Roadmap

> **Superseded:** This 3D-first roadmap is retained as historical planning
> evidence. New implementation sequencing is defined by the canonical
> [Mathematical Geometry & Sampling Roadmap](../GeometryKernel/Roadmap.md).

> Status: Phase 1 planning deliverable  
> Scope: implementation sequencing and acceptance gates; no production code  
> Design snapshot: 2026-07-27

Related documents:

- [Open Source Research](./OpenSourceResearch.md)
- [Architecture Proposal](./Architecture.md)

## 1. Phase naming

The current assignment is the research/design program phase. The requested
next assignment, “eMathica 3D Geometry Kernel Phase 2 — Core
Implementation”, starts the first implementation capability milestone below:
**Foundation**.

```text
Current program phase
  Research, audit, architecture
        ↓
Implementation milestone 1
  Foundation
        ↓
Implementation milestone 2
  Basic Geometry
        ↓
Implementation milestone 3
  Surface
        ↓
Implementation milestone 4
  Intersection
        ↓
Implementation milestone 5
  Advanced Calculus
```

This distinction keeps the user-facing assignment number from being confused
with the capability roadmap labels.

## 2. Cross-phase rules

Every phase must preserve:

- `Expr` as the symbolic scalar representation;
- exact/approximate/conditional/undefined distinctions;
- typed definitions and stable IDs as authority;
- explicit dependency edges and revisions;
- sampling and meshes as disposable derived products;
- no UI ownership in kernel packages;
- no raw-text or LaTeX parsing in command bridges;
- no CAD/B-Rep scope expansion;
- no renderer dependency in Core;
- no silent fallback from unsupported mathematics to an empty result;
- a real-time viewport that consumes the latest complete immutable snapshot
  without waiting on CAS or sampling;
- interactive and final-quality profiles over the same mathematical source;
- appearance and scene instances separated from mathematical geometry.

Each milestone ends with its own build/test gate. A later phase must not be
used to claim an earlier incomplete gate as passed.

---

## 3. Foundation

### Objective

Establish the smallest independent, exact/symbolic, dependency-aware 3D
geometry core.

### Deliverables

- `EMathicaGeometry3DCore` package/product
- `Point3D`
- symbolic `Vector3D`
- `Line3D`
- `Plane3D`
- `GeometryObject3D` protocol
- `GeometryValue3D`
- `GeometryDefinition3D`
- `GeometryObjectID`
- `GeometryObjectRecord3D`
- `GeometryEvaluationContext`
- `GeometryEvaluationResult`
- diagnostics and evidence
- forward/reverse dependency indexes
- cycle detection and topological recomputation
- schema-version-1 Codable fixtures

### Task order

1. Create package boundary and dependency rules.
2. Add evaluation context, result states, policies, and diagnostics.
3. Implement point and symbolic vector values.
4. Implement line and plane with explicit degeneracy conditions.
5. Add IDs, definitions, records, and dependency derivation.
6. Add transactional dependency graph/store.
7. Add narrow typed-artifact encoding proof.

### Required tests

- exact integer/rational/decimal/symbolic coordinates round-trip;
- decimal text is not guessed into a rational;
- vector add/subtract/dot/cross/norm identities;
- zero-vector normalization is conditional or undefined;
- line-through-equal-points and plane-degeneracy diagnostics;
- dependency cycle path;
- stable topological order;
- missing dependency retains the construction definition;
- `A`, `B`, `Line(A,B)` reevaluates after `A` changes;
- unrelated objects do not receive a new revision;
- Core imports neither UI nor rendering frameworks.

### Exit gate

Foundation is complete only when the package builds independently and all
listed tests pass. A demo object displayed through existing camera code is not
a substitute for the dependency and exactness tests.

### Explicit deferrals

- `Sphere`
- `Curve3D`
- `Surface3D`
- triangle meshes
- Metal
- general intersections
- workspace UI changes
- broad rename of the existing numeric `Vector3D`

---

## 4. Basic Geometry

### Objective

Complete common analytic objects and prove Command/Notebook integration without
coupling the kernel to application state. Deliver the first end-to-end
real-time mathematical-art viewport slice rather than postponing rendering
until complex surfaces exist.

### Deliverables

- `Sphere`
- `Transform3D`
- `Curve3D`
- circle, helix, and Bezier constructors
- parameter-domain types
- distance, angle, dot, cross, and norm expression builders
- analytic point/line/plane operations
- point, line, and curve samplers
- first Metal point/line/simple-curve pipelines
- `EMathicaGeometry3DRendering`
- `EMathicaGeometry3DRealtime`
- immutable scene snapshots and revision fences
- coarse-first refinement scheduling
- camera, depth, and object picking
- basic constant/scalar-field appearance
- shared-buffer instances with independent transforms
- interactive/final sampling profiles
- frame-time and input-to-visible instrumentation
- versioned generic command-artifact envelope
- `EMathicaGeometry3DCommands`
- app-owned notebook/workspace adapter prototype

### Integration decisions to implement

- command backend returns a typed versioned artifact;
- adapter creates an undoable document/cell transaction;
- `WorkspaceEffect` is only for transient presentation behavior;
- transforms create new geometry records by default;
- command availability is capability- and selection-aware;
- names lower to stable IDs before entering the kernel.

### Required tests

- sphere radius positive/zero/negative/unknown cases;
- transform composition order;
- Bezier provenance survives lowering/evaluation;
- bounded line and adaptive curve sampling;
- command accepts lowered tuples/references without parsing strings;
- command invocation does not mutate a document;
- artifact schema round-trip;
- adapter transaction supports undo/redo;
- command package introduces no dependency cycle;
- render loop does not call or await CAS/sampling;
- stale sampling results cannot replace the current scene;
- transform/color changes reuse geometry buffers;
- a fixed point/line scene remains interactive during parameter scrubbing on
  the selected baseline device.

### Exit gate

A notebook or workspace adapter can create and update typed point, line, plane,
sphere, and curve artifacts while Core remains application-independent. The
same artifacts drive a measured real-time Metal viewport through immutable
derived snapshots.

---

## 5. Surface

### Objective

Support parametric and implicit surfaces through a deterministic, bounded
sampling pipeline, extending the already-proven real-time renderer to triangle
surfaces and progressive refinement.

### Deliverables

- `Surface3D.parametric`
- `Surface3D.implicit`
- `ParameterDomain2D`
- `EMathicaGeometry3DSampling`
- sampling bounds, quality, budgets, revisions, and cancellation
- adaptive parametric surface tessellation
- structured scalar-field sampler
- deterministic marching-cubes extractor
- symbolic-gradient and numeric-normal pipeline
- `RenderablePrimitive3D`
- `GeometryBufferDescriptor3D`
- Metal triangle/surface pipelines
- progressive coarse-to-fine surface updates
- mathematical scalar-field color mapping
- optional RealityKit adapter proof of concept

### Required tests

- sphere and plane implicit fixtures;
- empty field and boundary/ambiguity fixtures;
- finite-value and index-range validation;
- vertex and triangle budgets;
- cancellation and stale-revision rejection;
- tighter error settings converge for reference parametric surfaces;
- gradient and finite-difference normal agreement;
- explicit Z-up mathematical to renderer coordinate conversion;
- `Double`-to-`Float` overflow rejection;
- Metal validation for targeted scenes;
- settled-state surface refinement does not stall viewport frames.

### Exit gate

The same mathematical surface can be rendered at multiple LODs without
changing or replacing its authoritative definition. Rendering contains no CAS
or dependency-graph logic.

---

## 6. Intersection

### Objective

Add proof-aware analytic intersections first, then bounded numerical methods
where mathematical contracts are explicit.

### Deliverables

- `IntersectionResult3D`
- exact/conditional line–plane
- plane–plane
- line–sphere
- sphere–sphere classification
- three-plane classification
- coincidence and degeneracy representation
- multivariate CAS capability audit and required extension plan
- bounded numerical fallback protocol
- curve/surface tracing only after error and termination policies exist

### Required tests

- zero, one, multiple, coincident, and conditional results;
- result ordering/canonicalization where applicable;
- exact cases do not unnecessarily convert to floating point;
- numeric results carry tolerance/error evidence;
- unsupported pairs return `unsupported`;
- an empty render primitive is never interpreted as an empty mathematical
  intersection.

### Exit gate

Every advertised object-pair capability states whether its evidence is exact,
conditional, or numeric. General surface intersections remain unavailable
until tracing correctness and termination gates pass.

---

## 7. Advanced Calculus

### Objective

Build mathematical visualization features on top of stable geometry, CAS,
sampling, and rendering contracts.

### Deliverables

- curve tangent, curvature, and frames
- surface partial derivatives and normals
- scalar fields
- vector fields
- gradient, divergence, and curl
- streamlines and integral curves
- multivariable integration visualization
- time-dependent objects and fields
- mathematical-art generation interfaces
- reproducible notebook visualization settings

### Required tests

- domain-aware differentiation;
- singular and zero-gradient diagnostics;
- analytic fixtures for gradient/divergence/curl;
- streamline error and termination policy;
- deterministic export-quality sampling;
- time is supplied by evaluation context;
- notebook replay reproduces evaluation and sampling settings.

### Exit gate

Calculus semantics are supplied by `Expr`/CAS, numerical fallbacks report their
policies, and rendering remains a consumer of revisioned sampled data.

---

## 8. Dependency map

```text
Foundation
  ├─ exact/symbolic object model
  ├─ evaluation states
  └─ dependency DAG
          ↓
Basic Geometry
  ├─ common objects and transforms
  ├─ command artifacts
  └─ notebook adapter
          ↓
Surface
  ├─ sampling contracts
  ├─ implicit extraction
  └─ real-time surface refinement
          ↓
Intersection
  ├─ analytic classification
  ├─ CAS system capabilities
  └─ numeric tracing
          ↓
Advanced Calculus
  ├─ derivatives and fields
  ├─ integration visualization
  └─ time-dependent math
```

Metal does not block Foundation, but a minimal point/line Metal vertical slice
is part of Basic Geometry so the real-time architecture is validated early.
General CAS system solving does not block exact point/line/plane objects. This
sequencing keeps the first coding batch small while avoiding a late,
bolted-on renderer.

## 9. Phase 2 kickoff checklist

Before writing the first production type:

- confirm the new package directory and product naming;
- record the public `Vector3D` collision as a known compatibility issue;
- confirm Core depends only on `EMathicaMathCore`;
- select schema ID/version constants;
- lock the first result-state vocabulary;
- write failing exactness and degeneracy tests;
- write the `A`, `B`, `Line(A,B)` dependency acceptance fixture;
- exclude surfaces, rendering, UI, and general intersections from the batch.

The recommended first pull-request boundary is Tasks 2.1–2.3 from
`Architecture.md`: package/evaluation primitives plus `Point3D` and
`Vector3D`. `Line3D`, `Plane3D`, records, and the dependency store can then
land in separate reviewable changes. Immediately after the Core gate, the
point/line real-time vertical slice should start; it must not wait for the
surface milestone.
