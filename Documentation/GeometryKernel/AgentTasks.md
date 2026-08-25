# eMathica Geometry & Sampling Agent Task Breakdown

> Status: Phase 0.1 responsibility freeze — future implementation plan  
> Scope: parallel-agent ownership and integration gates  
> Snapshot: 2026-07-28

## 1. Coordination model

All lanes follow the Single Ownership Rule. A lane may consume another lane's
frozen contract, but it may not reimplement that capability or edit the other
lane's source of truth.

Use three long-running implementation lanes, one short Math Analysis
prerequisite lane, and one integration owner. The Math Analysis lane completes
before full rendering concurrency when execution slots are limited.

| Lane | Primary responsibility | Must not own |
| --- | --- | --- |
| Agent A | Geometry semantic/canonical system | sampling algorithms, renderer |
| Agent M | Math Analysis contract implementation and bounded MathCore adapter | Geometry/Sampling types, sampling strategy, CAS expansion |
| Agent B | mathematical sampling and validation | semantic object catalog, CAS implementation, artistic algorithms |
| Agent C | rendering contracts and 2D/3D backends | CAS, geometry evaluation, sampling decisions |
| Main/integration owner | architecture gates, adapters, migration, cross-package validation | silently rewriting an agent's domain |

The lanes are parallel only after shared contracts are frozen. Parallel work
must not mean concurrent edits to the same package manifest, schema file or
documentation owner.

## 2. Shared prerequisites

Before dispatching implementation agents:

- Phase 0.1 responsibility freeze and the canonical documents are approved;
- `ContractFreeze.md`, `SchemaFreeze.md` and `AgentBoundary.md` are approved;
- package names and dependency directions are frozen;
- `EuclideanSpace`, evaluation states and numeric snapshot interfaces are
  frozen;
- `ExpressionAnalysisProvider`, capability states, source-domain preservation
  and provenance are frozen;
- `SamplingRequest`, validated output and certificate interfaces are frozen;
- schema identifiers/versions are assigned;
- fixture file formats are agreed;
- current dirty worktrees are inventoried;
- each task has an explicit write allowlist.

No agent may “improve” a shared contract unilaterally. Proposed changes return
to the integration owner as a design delta.

## 3. Agent A — Geometry Semantic System

### Mission

Implement the mathematical source-of-truth layer:

```text
Expr
  ↓
Semantic Geometry
  ↓
Canonical Representation
  ↓
Evaluation / Dependency
```

### Write ownership

Primary:

```text
SharedLibraries/EMathicaGeometryCore/
```

May update:

- GeometryCore package-local documentation;
- GeometryCore tests and fixtures.

Must not edit:

- current MathCore SamplingCore;
- Plane/Space renderer files;
- Rendering packages;
- Artistic Sampling;
- Workspace UI.

### Task A0 — Foundation design lock

Documentation/test-spec only:

- confirm `R²`/`R³` dimension rules;
- confirm semantic-versus-canonical identities;
- confirm result states;
- confirm schema IDs;
- confirm naming around existing numeric `Vector3D`.

Output:

- package-local `FoundationDesign.md`;
- test matrix;
- no production implementation.

Gate:

- integration owner approves;
- no conflict with MathCore `Expr` or existing public numeric 3D types.

### Task A1 — Space, point and vector

Implement:

- `EuclideanSpace`;
- `GeometryPoint`;
- `GeometryVector`;
- evaluated numeric counterparts;
- compatible operations;
- capability-gated `R³` cross product;
- evaluation context/results/diagnostics;
- Codable fixtures.

Do not implement:

- line/plane;
- records/DAG;
- Sampling.

Gate:

- exactness, dimension and conditional-normalization tests pass;
- GeometryCore imports MathCore only.

### Task A2 — Canonical representation foundation

Implement:

- parameter domains;
- affine;
- explicit;
- parametric;
- implicit;
- finite-complex;
- constructive;
- field/region representation skeletons;
- capability queries.

Gate:

- dimension/domain validation;
- unknown-schema preservation;
- no renderer concepts.

### Task A3 — Common semantic batch 1

Implement:

- Line;
- Ray;
- Segment;
- Circle;
- Arc;
- Plane;
- Sphere.

For each:

- typed operands;
- invariants/conditions;
- canonical lowering;
- persistence;
- operation capabilities.

Gate:

- exact fixtures and degeneracy diagnostics;
- semantic identity survives lowering.

### Task A4 — Common semantic batch 2

Implement:

- Ellipse, Parabola, Hyperbola, Conic;
- Polygon, Triangle, Rectangle, Regular Polygon;
- Cylinder, Cone;
- Box/Cube, Prism, Pyramid;
- Tetrahedron and Platonic solids;
- general Polyhedron finite complex.

Gate:

- finite incidence and stable IDs;
- no renderer triangulation stored as authority.

### Task A5 — Curves, surfaces, fields and regions

Implement:

- Explicit/Parametric/Polar/Bezier Curve semantic constructors;
- Explicit/Parametric/Implicit Surface;
- Scalar/Vector Field;
- Region/Volume definition;
- lowering and evaluation contracts.

Gate:

- parameter scope/domain fixtures;
- supported/unsupported capability matrix.

### Task A6 — Artifact and DAG

Implement:

- IDs and references;
- versioned artifact;
- definition-derived dependencies;
- graph indexes;
- cycle detection;
- transaction/topological evaluation;
- revisions/cache keys;
- missing-input state.

Gate:

- branching, cycle, deletion/missing and unrelated-revision tests;
- no Workspace/Document import.

### Agent A handoff

For every completed task provide:

- public API summary;
- schema version;
- exact files changed;
- test commands/results;
- unsupported cases;
- compatibility concerns;
- sample evaluated fixtures for Agent B.

---

## 4. Agent M — Math Analysis Contract

### Mission

Expose a narrow, geometry-neutral MathCore service that lets sampling reuse
bounded symbolic knowledge without calling application CAS commands or making
SamplingEngine responsible for CAS orchestration.

```text
Expr + variables + assumptions + requested capabilities
        ↓
ExpressionAnalysisProvider
        ↓
prepared expression + preserved domain + optional evidence + provenance
```

### Write ownership

Primary future location:

```text
SharedLibraries/EMathicaMathCore/
  Sources/EMathicaMathCore/AnalysisCore/
  Tests/EMathicaMathCoreTests/AnalysisCore/
```

May adapt existing public MathCore capabilities through new facade files.

Must not:

- import GeometryCore or SamplingEngine into MathCore;
- modify sampling or renderer packages;
- expose `CASOperationDispatcher` as the provider protocol;
- broaden existing CAS algorithms merely to satisfy a fixture;
- erase source-domain conditions during simplification;
- edit MathInput, FormulaDisplay, Workspace or Command Runtime.

### Task M0 — Capability audit

Documentation/test-spec only:

- inventory simplification, differentiation, assumptions, domain conditions,
  function-domain metadata and evaluators;
- classify each capability as implemented, bounded, partial or absent;
- record current result/condition/provenance shapes;
- identify where a unified facade can adapt rather than rewrite;
- decide whether a physical contracts target is justified.

Output:

- capability matrix;
- proposed request/result schema;
- no production implementation.

### Task M1 — Implement the Phase 0-frozen analysis contract

Implement the already-frozen contract:

- `ExpressionAnalysisProvider`;
- request variables, assumptions, capabilities and budget;
- cancellation;
- equivalence evidence;
- source-domain evidence and completeness;
- derivative, singularity and regularity evidence;
- explicit `proven/conditional/partial/unchanged/unsupported/invalid` states;
- provider ID/version and deterministic provenance.

Gate:

- request/result types mention no Geometry/Sampling/application types;
- Codable/Sendable policy is explicit;
- deterministic mock provider fixtures are available to Agent B.

### Task M2 — Bounded MathCore adapter

Adapt existing capabilities:

- semantics-preserving simplification;
- structured/conditional differentiation;
- rational denominator conditions;
- assumptions and function-domain rules;
- exact/approximate evaluation hints.

Do not claim complete symbolic domain or singularity analysis.

Gate:

- adapter never returns “unrestricted” merely because analysis is unsupported;
- budgets, cancellation and unsupported states are observable;
- `CASOperationDispatcher` is not required by the provider consumer.

### Task M3 — Domain-preservation suite

Required tests:

- `(x² - 1)/(x - 1)` retains `x ≠ 1` if evaluated as `x + 1`;
- continuous extension remains a separate semantic operation;
- `sin²(x) + cos²(x)` records equivalence assumptions/evidence;
- `sqrt(x - 1)` preserves an established `x ≥ 1` condition;
- `tan(x)` can report partial singularity evidence;
- derivative conditions and unsupported outcomes survive;
- no-analysis, timeout and budget exhaustion are typed.

### Agent M handoff

Provide:

- capability matrix and explicit non-capabilities;
- public contract and provider version;
- condition/equivalence semantics;
- exact files changed;
- tests and deterministic fixtures;
- target-splitting recommendation with evidence;
- mocks and examples for Agent B.

---

## 5. Agent B — High Precision Sampling Engine

### Mission

Build reliable, bounded and inspectable mathematical discretization.

It does not implement Artistic Sampling during Phases 1–3.
It consumes GeometryCore plus an injected MathCore
`ExpressionAnalysisProvider`; it does not own CAS algorithms.

### Write ownership

Primary:

```text
SharedLibraries/EMathicaSamplingEngine/
```

May update:

- SamplingEngine tests/fixtures;
- maintained Plot Sampling documents only when an explicitly approved freeze
  revision is part of the task.

Must not edit:

- `eMathica/Documentation/plot-sampling/Archive/`;
- MathCore CAS/Analysis implementation;
- GeometryCore semantic implementation;
- Plane UI/renderer;
- Artistic Sampling;
- Metal.

### Task B0 — Current sampling extraction audit

Read-only/code-fact report:

- enumerate current SamplingCore public APIs and consumers;
- identify duplicate Plane sampling paths;
- record current default behavior;
- map tests and experiment fixtures;
- define move/compatibility/removal order without a MathCore → SamplingEngine
  reverse dependency.

Output:

- extraction manifest;
- no code movement.

### Task B1 — Sampling contracts

Implement:

- prepared-sampling problem and provider injection;
- request/profile/budget/cancellation;
- analysis policy/budget/status/provenance;
- source-versus-prepared expression identity;
- preserved-domain evidence;
- sample validity;
- curve/surface/finite output schemas;
- certificate;
- strategy IDs/versions;
- deterministic hashing;
- compatibility adapter from current `SampleSet2D`.

Use Agent A evaluated fixtures or package-local mocks. Do not wait for the
entire semantic catalog.

Gate:

- headless package tests;
- deterministic encode/hash fixtures;
- mock, partial and unavailable analysis providers pass;
- a prepared expression cannot discard source-domain conditions;
- no `CASOperationDispatcher` import or construction;
- no implementation of simplification, domain, singularity or regularity
  analysis; consume `ExpressionAnalysisProvider` evidence instead;
- no renderer/Workspace import.

### Task B2 — Curve reference and strategy framework

Implement/migrate:

- uniform reference;
- screen-initial baseline;
- adaptive chord-error strategy;
- strategy selector interface;
- evaluator accounting;
- branch segmentation;
- discontinuity evidence;
- current explicit/parametric/polar/piecewise/conic adapters.

Gate:

- existing Plane experiment fixtures run through the new contract;
- current production default is unchanged;
- known high-frequency blind spots remain documented.

### Task B3 — Curve reliability expansion

Implement:

- domain/singularity hints supplied through the analysis provider;
- multi-signal refinement;
- derivative/curvature evidence;
- budget scheduler;
- periodic closure;
- optional interval-bound interface;
- unresolved-interval reporting.

Gate:

- curve production Gate C in Roadmap;
- `(x² - 1)/(x - 1)` retains its removable hole unless explicitly extended;
- no unsafe `1/x`/`tan` connections in declared fixtures.

### Task B4 — Parametric/explicit surfaces

Implement:

- conforming adaptive patch tree;
- crack-free neighbor refinement;
- height-field specialization;
- derivative/normal policy;
- seam/orientation handling;
- temporal reuse and hysteresis;
- surface certificate metrics.

Gate:

- surface Gate P;
- fixed sphere/torus/saddle/high-frequency fixtures.

### Task B5 — Implicit geometry

Implement:

- migrate/evolve 2D marching squares;
- 3D uniform marching-cubes reference;
- ambiguity and validity classification;
- uncertain cells;
- adaptive octree prototype;
- normal generation;
- topology metrics.

Gate:

- implicit Gate I;
- no uncertain cell silently declared empty.

### Task B6 — Traditional specialized samplers

Implement:

- clipping;
- circles/conics;
- Bezier;
- polygon/polyhedron triangulation;
- sphere/cylinder/cone specialized paths.

Gate:

- output conforms to the same validation/certificate contract;
- analytic and sampled boundaries agree within declared profiles.

### Agent B handoff

Provide:

- strategy and schema version;
- supported object/representation matrix;
- validation report;
- known blind spots;
- evaluation/memory budgets;
- Math analysis provider/version and preserved conditions;
- deterministic hashes;
- compatibility removal status;
- fixtures for Agent C.

---

## 6. Agent C — Rendering Pipeline

### Mission

Render the newest complete validated sample snapshot without performing
mathematical work on the frame thread.

### Write ownership

Primary:

```text
SharedLibraries/EMathicaRenderingKit/
```

Targets:

- `EMathicaRenderingCore`;
- `EMathicaRendering2D`;
- `EMathicaRendering3DMetal`.

May update:

- renderer tests;
- shader sources;
- renderer-specific fixtures.

Must not edit:

- GeometryCore;
- Sampling algorithms;
- CAS;
- Plane/Solid tool or document logic;
- ArtSampling before Phase 4.

Rendering must not evaluate expressions, correct geometry or trigger automatic
resampling. It reports stale or invalid snapshots to the owning pipeline.

### Task C0 — Rendering contract fixture

Implement:

- immutable render snapshot;
- revision/picking identity;
- buffer descriptors;
- mock validated curve/surface fixtures;
- stale publication rejection.

This may proceed using static fixtures before Agent B algorithms are ready.

Gate:

- RenderingCore has no Metal/SwiftUI dependency;
- mock snapshots are deterministic.

### Task C1 — 2D renderer adapter

Implement:

- validated curve branches to paths;
- point/line/polygon primitives;
- viewport transforms;
- hit-test acceleration contract;
- appearance binding;
- export fixture.

Gate:

- no expression evaluation in renderer;
- branch boundaries are respected;
- parity fixtures prepared for Plane migration.

### Task C2 — 3D Metal point/line vertical slice

Implement:

- point and line pipelines;
- camera/depth;
- buffers;
- picking;
- frame synchronization;
- latest-snapshot rendering;
- instrumentation.

Gate:

- current Space point/line projection/selection comparison;
- frame loop performs no CAS/sampling.

### Task C3 — 3D surface rendering

Implement:

- indexed triangle pipeline;
- normals and standard lighting;
- culling;
- LOD snapshot replacement;
- basic appearance;
- buffer reuse.

Gate:

- fixed surface fixtures;
- stale/coarse/refined revisions behave correctly;
- Metal validation clean.

### Task C4 — Plane/Solid integration support

Agent C owns renderer adapters, not calculator state.

Provide:

- APIs consumed by integration owner;
- parity screenshots/metrics;
- fallback requirements;
- performance data.

### Agent C handoff

Provide:

- render snapshot schema;
- buffer layout version;
- supported primitive matrix;
- frame/latency measurements;
- Metal validation result;
- unresolved parity gaps;
- fixtures for application integration.

---

## 7. Main/integration owner

### Responsibilities

- protect architecture and scope;
- audit worktrees before each merge;
- resolve shared schema proposals;
- own top-level documentation;
- create product adapters;
- coordinate Document/Command changes;
- enforce package dependency graph;
- run cross-package and application validation;
- decide compatibility removal.

### Integration tasks

#### I0 — Package setup

- create manifests in dependency order;
- add boundary checks;
- record direct `SamplingEngine → MathCore + GeometryCore` dependencies;
- reject MathCore imports of Geometry/Sampling and Sampling imports of
  `CASOperationDispatcher`/CommandKit;
- avoid one giant umbrella target.

#### I0.5 — Math Analysis integration gate

- merge Agent M contract before Agent B's provider integration;
- verify provider types are geometry-neutral;
- verify source-domain/equivalence fixtures;
- decide physical target extraction from evidence, not diagram preference;
- ensure legacy MathCore sampling APIs do not delegate to SamplingEngine.

#### I1 — Command/Document artifacts

- add neutral versioned artifact envelope;
- implement Geometry bridges outside CommandKit/DocumentKit;
- preserve current documents.

#### I2 — Plane migration

- adapt `GraphIntent` into Geometry;
- migrate preview, committed render, hit test and export in order;
- remove legacy algorithms only after parity.

#### I3 — Solid migration

- adapt current Space objects;
- preserve wireframe fallback;
- migrate point/line/plane and then curves/surfaces to Metal.

#### I4 — Notebook boundary

- preserve unknown artifacts without Geometry import;
- add Notebook Geometry adapter;
- keep cell provenance separate from object dependencies.

#### I5 — Product documents

- keep the revised calculator hierarchy aligned;
- preserve corrected implemented/target labels;
- do not alter frozen scope documents without a dedicated task.

---

## 8. Safe concurrency schedule

| Wave | Agent A | Agent M | Agent B | Agent C | Integration owner |
| --- | --- | --- | --- | --- | --- |
| 0 | A0 design lock | M0 capability audit | B0 extraction audit | — | freeze shared schemas |
| 1 | A1 point/vector | M1 analysis contract | B1 core sample schemas | — | package/boundary checks |
| 2 | A2 representations | M2/M3 adapter and domain suite | B1 provider integration/mocks | — | Math Analysis integration gate |
| 3 | A3 semantic batch 1 | handoff complete | B2/B3 curves | C0/C1 contracts and 2D | artifact envelopes/adapters |
| 4 | A4/A5 catalog | — | B4/B5 surfaces/implicit | C2 point/line Metal | staged calculator migration |
| 5 | A6 DAG | — | B6 specialized paths | C3/C4 surfaces/parity | end-to-end gates |

When only three worker slots plus the integration owner are available, Agent M
and Agent C never run concurrently. Rendering work starts after the Math
Analysis handoff.

Dependencies:

- B1 core schemas do not wait for M2, but provider integration waits for M1.
- Agent B uses deterministic provider mocks before M2 is merged.
- B2 integration requires A1/A2 evaluated fixtures.
- B2/B3 Math-aware behavior requires M2/M3 gates.
- C1 requires B1 schema, not final sampling quality.
- C3 production integration requires B4/B5 gates.
- Artistic Sampling is not part of these waves.

## 9. Shared-file exclusion rules

Agents must not concurrently edit:

- root workspace/project configuration;
- the same `Package.swift`;
- schema ID registries;
- Math Analysis request/result contract files;
- canonical architecture documents;
- existing frozen Plot Sampling docs;
- current Plane renderer/sampling consumer files.

Those changes are serialized through the integration owner.

## 10. Merge checklist

Every agent result must include:

- scope completed and explicitly deferred;
- `git status --short` for its package/repository;
- exact changed files;
- source-based API summary;
- tests run and results;
- environment failures separated from code failures;
- no unrelated edits;
- schema/strategy versions;
- compatibility impact;
- unresolved risks marked `待确认`.

Cross-lane merge requires:

- package graph remains acyclic;
- fixtures use matching schema versions;
- prepared expressions retain source-domain conditions and provider
  provenance;
- MathCore contains no Geometry/Sampling imports;
- SamplingEngine contains no general CAS dispatcher or application command
  import;
- mathematical source and derived data are not conflated;
- current Plane tests remain green;
- no artistic algorithm enters Mathematical Sampling;
- no renderer executes evaluator/CAS code.

## 11. Phase 4 artistic agent work

Only after mathematical gates pass, create a separate Artistic Sampling task.

Engineering agent responsibilities:

- implement the approved interface;
- preserve source certificate and provenance;
- make deterministic/stochastic behavior explicit;
- add resource budgets and temporal stability;
- avoid inventing product aesthetics.

Creator responsibility:

- propose artistic algorithms;
- define desired visual grammar;
- approve output quality;
- decide which controls belong in Plane, Solid or Modeling.

This division keeps the infrastructure mathematically accountable while
preserving eMathica's distinctive artistic authorship.
