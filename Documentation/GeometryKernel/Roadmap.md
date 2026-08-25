# eMathica Geometry & Sampling Development Roadmap

> Status: Phase 1A Geometry Foundation implementation  
> Scope: phased implementation and migration plan  
> Snapshot: 2026-07-28

## 1. Roadmap rules

1. No phase starts production work before its required contracts are frozen.
2. A rendered demo is not a mathematical-quality gate.
3. Existing Plane behavior remains regression-covered during extraction.
4. Current Sampling evidence does not justify a single global default.
5. Mathematical Sampling must pass its gate before Artistic Sampling ships.
6. Common semantic objects are a first-version requirement, but their
   implementation is split into bounded batches.
7. Geometry and Sampling may be developed concurrently only against frozen
   interfaces and shared fixtures.
8. Compatibility adapters require removal criteria.
9. “Unsupported” and “unresolved” are acceptable explicit results; fabricated
   success is not.
10. Symbolic preprocessing may optimize evaluation but must preserve the
    source expression, source domain and required conditions.
11. Sampling may consume MathCore analysis evidence through the frozen
    provider contract, but never calls `CASOperationDispatcher` or
    Workspace/Command Runtime.
12. Phase completion requires documentation, tests and dependency checks.

## 2. Program view

```text
Phase 0 — Architecture Freeze
       ↓
Phase 1A/1B — Geometry Foundation ────────┐
       │                                   │
       └──── frozen evaluation contracts ──┤
                                           ▼
Phase 1.5 — Math Analysis Contract
       ↓
Phase 1C–1E — Geometry semantic/artifact follow-on
       ↓
Phase 2 — High Precision Mathematical Sampling
       ↓
Phase 3 — 2D / 3D Renderer Integration
       ↓
Phase 4 — Artistic Sampling
       ↓
Phase 5 — Plane / Solid / Notebook Integration
```

Only Phase 1A/1B may begin immediately after this freeze. Geometry semantic,
artifact and command follow-on work (Phase 1C–1E) waits for the Phase 1.5
contract implementation where it needs analysis evidence.

Geometry and sampling-contract preparation can overlap after Phase 0:

- Geometry develops real semantic/canonical objects.
- Sampling develops protocols, fixtures and baseline algorithms against
  frozen mock/evaluated representations.
- Math-aware sampling integration waits for the Phase 1.5 analysis contract.
- Sampling integration with each real object waits for that object's
  evaluation contract.

---

## 3. Phase 0 — Architecture Freeze

### Objective

Turn the architecture revision into stable implementation contracts and
resolve current-document conflicts before creating packages.

### Deliverables

- canonical Architecture document;
- Package Dependency Graph;
- versioned geometry artifact envelope design;
- `R²`/`R³` dimension policy;
- semantic object catalog and priority;
- canonical representation schema;
- evaluation result vocabulary;
- Math Analysis request/result, capability and provenance vocabulary;
- source-domain-preserving preprocessing rules;
- sampling request/output/certificate schema;
- mathematical versus artistic sampling boundary;
- current-to-target migration matrix;
- agent file ownership and integration gates.
- Phase 1A API, artifact schema and agent-boundary freeze documents.

### Decisions to freeze

#### Product

- Plane, Solid and Notebook are foundational calculators.
- Modeling, Music and Data are extensions.
- Solid produces mathematical 3D objects, not editable model meshes.

#### Geometry

- GeometryCore directly uses MathCore `Expr`.
- V1 guarantees `R²` and `R³`.
- common semantic objects remain first-class;
- canonical representations are explicit, parametric, implicit, affine,
  finite-complex, constructive, field and region families;
- semantic identity survives lowering.

#### Sampling

- SamplingEngine directly depends on GeometryCore and MathCore;
- MathCore access is restricted to an injected, geometry-neutral
  `ExpressionAnalysisProvider` and its mathematical value/result types;
- SamplingEngine does not call `CASOperationDispatcher`, CAS command bridges
  or Command Runtime;
- symbolic preprocessing never silently enlarges the source domain;
- outputs contain evidence and attributes, not only points/triangles;
- strategy selection remains open until validation;
- artistic algorithms consume validated samples only.

### Existing documentation actions

- mark the old 3D Architecture/Roadmap as superseded;
- retain the open-source research;
- keep the Plot Sampling Freeze v1 files unchanged;
- keep the revised `Calculators.md` and `ObjectKinds.md` aligned with the
  foundational/extension hierarchy and actual surface availability;
- do not rewrite the frozen Plane v1 scope during this architecture task.

### Exit gate

- stakeholder approves the canonical documents;
- no unresolved package cycle;
- MathCore analysis contracts contain no Geometry/Sampling types;
- every compatibility adapter has a removal gate;
- first two coding batches have exact file ownership;
- no production source has been changed during the design phase.

Phase 0 also freezes capability ownership under the Single Ownership Rule.
Phase 1.5 implements the already-frozen Math Analysis contract; it does not
reopen its semantic ownership or schema.

---

## 4. Phase 1 — Geometry Foundation

### Objective

Create the minimum dimension-aware mathematical foundation first. Broad common
traditional geometry coverage, artifacts and the dependency DAG are follow-on
subphases and are not Phase 1A entry criteria.

### Phase 1A — Space, values and evaluation

Phase 1A is intentionally limited to Space, Point, Vector, object identity,
the definition contract and the evaluation contract. It does not implement
SamplingEngine, rendering or the complete semantic catalog.

Deliver:

- `EMathicaGeometryCore` package;
- `EuclideanSpace.r2/.r3`;
- `GeometryPoint`;
- `GeometryVector`;
- numeric evaluated point/vector snapshots;
- vector operations and capability-gated `R³` cross product;
- evaluation context;
- defined/conditional/unevaluated/undefined/missing/unsupported results;
- diagnostics and conditions;
- schema-version foundation.

Tests:

- dimension mismatch;
- exact integer/rational/decimal/symbol preservation;
- no `0.333333 → 1/3` coercion;
- conditional zero-vector normalization;
- `R²` cross-product rejection;
- finite/non-finite numeric evaluation;
- Codable fixtures.

### Phase 1B — Canonical representations

Phase 1B establishes the representation language only. It does not implement
semantic primitives, sampling or rendering.

Deliver:

- `GeometryDomain` with known-valid, restricted and unknown states;
- `ExplicitRepresentation` backed by MathCore `Expr`;
- `ParametricRepresentation` backed by MathCore `Expr`;
- `ImplicitRepresentation` backed by MathCore `Expr`;
- `CanonicalGeometryDefinition` and representation value envelope;
- `GeometryRepresentationEvaluationAdapter` contract and numeric adapter;
- evaluation diagnostics and domain status propagation.

Tests:

- expression, variable, space and domain preservation;
- parameter/output dimension validation;
- explicit, parametric and implicit evaluation contract;
- restricted-domain preservation;
- missing numeric binding diagnostics.

Phase 1B must not add curves, surfaces, spheres, finite complexes,
constructive geometry, fields, regions, sampling, mesh or renderer APIs.

Phase 1C–1E remain planned Geometry Foundation follow-on work. They are not
part of the Phase 1A coding authorization and must not be pulled forward by an
agent for convenience.

### Phase 1C — Common semantic objects

First-version semantic constructors:

#### Spatial foundations

- Point;
- Vector;
- Coordinate Frame.

#### Linear

- Line;
- Ray;
- Segment;
- Polyline.

#### Plane geometry

- Circle;
- Arc;
- Ellipse;
- Parabola;
- Hyperbola;
- general Conic;
- Polygon;
- Triangle;
- Rectangle;
- Regular Polygon.

#### Spatial geometry

- Plane;
- circle embedded in `R³`;
- Sphere;
- Cylinder;
- Cone;
- Box/Cube;
- Prism;
- Pyramid;
- Tetrahedron;
- Platonic-solid definitions;
- general Polyhedron finite complex.

#### Curves and surfaces

- Explicit Curve;
- Parametric Curve;
- Polar Curve;
- Bezier Curve;
- Explicit Surface;
- Parametric Surface;
- Implicit Surface.

#### Deferred from Phase 1

- CAD Boolean solids;
- fillet/chamfer;
- NURBS editing;
- manifold/tensor abstractions;
- mesh editing;
- general constraint solver;
- arbitrary-dimensional rendering.

### Semantic lowering requirements

Every built-in object declares:

- semantic kind and version;
- operands and invariants;
- canonical representation options;
- supported operations;
- evaluation conditions;
- sampling capabilities;
- persistence round trip;
- tool/command label.

Examples:

```text
Circle → parametric curve + implicit relation
Sphere → specialized/parametric surface + implicit relation
Line → affine representation + line domain
Polygon → finite complex
Cylinder → semantic object + parametric/implicit representations
```

### Phase 1D — Artifacts and dependency graph

Deliver:

- stable object IDs and references;
- `GeometryArtifact`;
- versioned semantic payload;
- definition-derived object and symbol dependencies;
- forward/reverse indexes;
- cycle detection;
- deterministic topological evaluation;
- transaction and revision model;
- cache keys;
- missing-input preservation.

Tests:

- `A`, `B`, `Line(A,B)` update;
- multi-level branching;
- cycle diagnostic path;
- unrelated revision stability;
- missing input retains definition/provenance;
- atomic multi-object construction;
- symbol change invalidation.

### Phase 1E — Document and Command boundary spike

Deliver:

- neutral artifact envelope proposal in Document/Command boundaries;
- Geometry document adapter prototype;
- Geometry command bridge prototype;
- one Plane point/line round-trip fixture;
- one Solid point/line round-trip fixture.

No UI or renderer implementation is required.

### Phase 1 migration actions

Do not expand:

- current mixed `MathObject.geometryDefinition`;
- empty `DependencyGraph`;
- numeric `WorldPoint3D` as the symbolic model.

Instead:

- adapt current MathObject IDs to Geometry artifact IDs;
- keep current document schema readable;
- add explicit schema migration fixtures;
- leave Plane behavior unchanged until Phase 3 consumer migration.

### Phase 1 exit gate

- GeometryCore builds/tests independently;
- all listed semantic kinds have typed constructors and lowering/evaluation
  fixtures, even when some advanced operations remain unsupported;
- exact source values survive;
- dependency transactions are deterministic;
- no Sampling/Rendering/Workspace import exists;
- document and command envelopes round-trip without strings-as-serialization.

---

## 5. Phase 1.5 — Math Analysis Contract

### Objective

Turn existing bounded MathCore capabilities into a controlled,
sampling-oriented analysis service without adding Geometry or Sampling
knowledge to MathCore.

This is a contract/adaptation milestone, not a general CAS-completeness
project.

### Current capability basis

Reuse where valid:

- `Expr`, `Symbol` and `AssumptionSet`;
- `ExpressionSimplifier` and structured transformation results;
- structured/conditional symbolic differentiation;
- `DomainCondition`, `DomainConditionSet` and condition formulas;
- rational reduction with preserved denominator conditions;
- function-domain metadata;
- exact/approximate evaluators.

Do not claim that current MathCore already provides complete symbolic domain,
singularity, interval or regularity analysis.

### Phase 1.5A — Contract

Freeze:

- `ExpressionAnalysisProvider`;
- request variables, assumptions, requested capabilities and analysis budget;
- provider cancellation;
- prepared expression and equivalence evidence;
- source-domain evidence and completeness state;
- derivative evidence with conditions;
- singularity and regularity evidence;
- `proven/conditional/partial/unchanged/unsupported/invalid` states;
- provider ID/version and deterministic provenance.

MathCore-owned request/result types must not import or mention:

- GeometryCore;
- SamplingEngine;
- rendering;
- calculators;
- Workspace or Command Runtime.

### Phase 1.5B — Domain-preserving adapter

Adapt existing MathCore capabilities behind the contract.

Required semantics:

```text
source expression
        ↓ bounded analysis
evaluation expression + equivalence evidence
        +
preserved source domain / exclusions
        +
optional derivative and singularity evidence
```

The source expression remains authoritative. An optimized evaluand is used
only inside the recorded equivalence scope.

### Phase 1.5C — Contract validation

Required fixtures:

- `(x² - 1)/(x - 1)` may prepare as `x + 1` while retaining `x ≠ 1`;
- a continuous extension is distinct from simplification;
- `sin²(x) + cos²(x)` records the assumptions/evidence supporting `1`;
- `sqrt(x - 1)` preserves `x ≥ 1` when established;
- `tan(x)` may return partial singularity evidence without claiming
  completeness;
- first/second derivatives preserve required assumptions and unsupported
  outcomes;
- no-analysis, timeout, cancellation and budget-exhaustion results are typed;
- mock providers can deterministically drive SamplingEngine tests.

### Physical target decision

MathCore is currently one Swift target. Phase 1.5 records the direct
SamplingEngine → MathCore dependency as the honest v1 package graph.

Only split a physical `EMathicaMathAnalysisContracts` target if the audit shows
clear build/ownership value and a clean expression/value dependency boundary.
Do not split `Expr` or the CAS package merely to make the diagram appear more
decoupled.

### Phase 1.5 exit gate

- the analysis API is geometry-neutral;
- no MathCore → GeometryCore/SamplingEngine edge exists;
- domain-preservation fixtures pass;
- bounded/unsupported capability states are honest;
- SamplingEngine can use a mock provider without CAS implementation details;
- `CASOperationDispatcher` is absent from SamplingEngine design and imports;
- provider and condition data participate in cache/provenance design.

---

## 6. Phase 2 — High Precision Mathematical Sampling

### Objective

Build the reliable 2D/3D mathematical sampling infrastructure and migrate the
proven current 2D assets without promoting unproven heuristics.

### Phase 2A — Package extraction and contract

Deliver:

- `EMathicaSamplingEngine`;
- direct GeometryCore and MathCore dependencies;
- injected `ExpressionAnalysisProvider`;
- `PreparedSamplingProblem`;
- `SamplingRequest`;
- profiles and budgets;
- cancellation;
- strategy identifiers/versions;
- sample validity;
- curve and surface sample attributes;
- `SamplingCertificate`;
- analysis status/provenance and preserved-domain evidence;
- deterministic hashing;
- compatibility adapter for current `SampleSet2D`.

Migration:

- move reusable source from MathCore with history-preserving file moves during
  implementation;
- do not duplicate algorithm bodies;
- legacy compatibility lives outside MathCore and SamplingEngine when needed;
- MathCore must not delegate to SamplingEngine;
- keep the production default unchanged until gates pass.

### Phase 2B — Curve sampling

Support:

- explicit curves in `R²`;
- parametric curves in `R²` and `R³`;
- polar curves;
- conics and semantic curves;
- piecewise curves.

Strategies/capabilities:

- uniform baseline;
- screen-initial baseline;
- adaptive chord error;
- multi-signal refinement;
- analytic singularity/domain hints;
- derivative/curvature evidence;
- branch segmentation;
- periodic closure;
- deterministic budget scheduling;
- optional interval-bound strategy when MathCore support exists.

Do not claim a generic finite-probe strategy detects all high-frequency
features.

### Phase 2C — Parametric and explicit surfaces

Deliver:

- parameter-domain partition;
- conforming/balanced adaptive patch tree;
- crack-free edge coordination;
- explicit-height-field specialization;
- analytic/numeric derivative policy;
- stable normal orientation;
- periodic seam handling;
- degeneracy/singularity reporting;
- temporal subdivision reuse;
- coarse-first and export profiles.

### Phase 2D — Implicit geometry

Deliver:

- 2D adaptive marching-squares evolution;
- 3D uniform marching-cubes reference;
- scalar-cell validity classification;
- ambiguity/topology fixtures;
- adaptive octree prototype;
- uncertain/unresolved cell reporting;
- interval/bound interface;
- stable normal generation.

Later candidates:

- dual contouring for sharp features;
- flying-edges optimization;
- GPU field evaluation.

They cannot replace the reference path without parity evidence.

### Phase 2E — Traditional geometry samplers

Deliver specialized reliable paths for:

- infinite line/plane clipping;
- circle/conic tessellation;
- polygon triangulation;
- polyhedron face triangulation;
- sphere/cylinder/cone;
- Bezier subdivision.

Specialized output still conforms to the shared validated sample contract.

### Phase 2F — Validation framework

Reuse and extend the existing frozen experiment principles:

- versioned case definitions;
- versioned Math analysis provider/provenance;
- source-versus-prepared-expression fixtures;
- preserved-domain and exclusion checks;
- reference/oracle versions;
- deterministic JSONL;
- feature recall;
- branch-aware error;
- discontinuity safety;
- evaluator counts;
- zoom stability;
- topology and seam metrics;
- temporal stability;
- memory and cancellation;
- unresolved-domain reporting.

Required curve families:

- ordinary;
- high-frequency;
- singular;
- cusp;
- piecewise;
- periodic;
- self-intersecting;
- polar.

Required surface families:

- traditional quadrics;
- high-curvature;
- high-frequency;
- periodic;
- singular/degenerate;
- non-orientable where applicable;
- implicit multi-component;
- small-feature;
- time-varying.

### Phase 2 production gates

#### Gate C — Curves

- no unsafe connection across known exclusions;
- prepared expressions cannot erase source-domain holes or conditions;
- partial/unsupported analysis degrades evidence explicitly;
- fixed feature-recall and branch-error thresholds per declared profile;
- budget/cancellation deterministic;
- Plane critical regressions pass;
- unresolved intervals reported.

#### Gate P — Parametric surfaces

- no emitted cracks/T-junctions;
- analytic derivatives record their conditions and numeric fallback;
- seam/normal/orientation fixtures pass;
- error and budget evidence recorded;
- degenerate patches do not fabricate valid triangles.

#### Gate I — Implicit geometry

- reference marching behavior deterministic;
- domain/interval evidence records provider status and provenance;
- ambiguity and component fixtures pass;
- uncertain cells are not declared empty;
- topology/normal metrics pass declared thresholds.

### Phase 2 exit gate

- at least one production-approved strategy family per supported representation;
- no requirement for one global default;
- full evidence and limitations documented;
- current Plot Sampling documentation receives an explicit future freeze
  revision only after new evidence, not as part of silent migration;
- Artistic Sampling remains unshipped.

---

## 7. Phase 3 — 2D/3D Renderer Integration

### Objective

Connect validated samples to reliable, real-time 2D and 3D presentation and
retire duplicate calculator-local sampling paths.

### Phase 3A — RenderingCore

Deliver:

- immutable render snapshots;
- source/revision/picking identity;
- standard sample-to-render conversion;
- appearance binding;
- publication and stale-result rules;
- buffer descriptors;
- latency/frame observability.

### Phase 3B — Plane integration

Migration order:

1. experiment and debug comparison;
2. draft preview;
3. committed object rendering;
4. hit testing;
5. export;
6. remove app-local explicit/parametric sampler bodies.

Requirements:

- one mathematical sampling source;
- profile selection remains explicit;
- preview/committed/export may request different profiles;
- renderer does not evaluate expressions;
- the frozen Plane v1 behavior is regression-tested.

### Phase 3C — Solid Metal vertical slice

Deliver in increasing scope:

1. point;
2. line/segment/ray;
3. plane and finite polygons;
4. 3D curves;
5. triangle surfaces;
6. implicit surfaces.

Also:

- camera and coordinate conversion;
- depth;
- object/primitive picking;
- double/triple buffering;
- latest-complete scene snapshot;
- coarse-first refinement;
- basic lighting and standard appearance.

The existing CPU/SwiftUI `SpaceWireframeRenderer` remains a comparison/fallback
until point/line/plane selection and projection parity pass.

### Phase 3D — Real-time gate

Measure fixed baseline scenes:

- input-to-evaluated snapshot;
- Math analysis/preparation duration;
- input-to-first-visible sample;
- sampling duration;
- upload duration;
- CPU/GPU frame time;
- stale/cancelled work;
- geometry counts.

The selected baseline device/profile should target a 60 Hz frame loop for
already-published geometry. CAS, Math analysis and sampling never execute on
the frame thread.

### Phase 3 exit gate

- Plane uses the unified mathematical sampling path for all production
  consumers;
- Solid displays foundational objects and surfaces through Metal;
- current wireframe fallback is removable or has a documented remaining gap;
- renderer packages contain no CAS/dependency evaluation;
- stale samples cannot overwrite current revisions;
- export-quality output is reproducible.

---

## 8. Phase 4 — Artistic Sampling

### Prerequisite

Phase 2 production gates and Phase 3 standard rendering must pass.

### Objective

Provide a safe creative layer over validated mathematical samples without
weakening mathematical credibility.

### Phase 4A — Artistic contract

Deliver:

- `EMathicaArtSamplingKit`;
- source certificate/provenance requirement;
- strategy/version/seed model;
- artistic primitive schema;
- deterministic and intentionally stochastic modes;
- Mathematical View versus Artistic View labeling;
- reversible mode switching.

### Phase 4B — Initial capability families

Engineering-ready interfaces:

- particle placement along curve/surface samples;
- curvature-driven density;
- tangent/normal-aligned marks;
- repeated and offset traces;
- stylized line resampling;
- temporal trails;
- procedural placement constraints.

The exact aesthetics and product-facing algorithms are supplied through the
creator's artistic direction rather than frozen by the infrastructure team.

### Phase 4C — Appearance integration

Deliver:

- color/opacity/width maps;
- Plane-generated color and pattern fields;
- surface parameter, normal and curvature bindings;
- animation parameter bindings;
- 2D and 3D renderer parity for shared descriptors where meaningful.

### Phase 4 validation

- every artistic output traces to a validated mathematical source;
- transformations are visibly identified;
- seeds/settings make export reproducible when requested;
- art algorithms cannot mutate Geometry artifacts;
- mathematical mode remains available;
- artistic temporal behavior does not overwrite mathematical diagnostics.

### Phase 4 exit gate

- at least one creator-approved artistic workflow works in both Plane and Solid
  through shared contracts;
- mathematical and artistic output cannot be confused in persistence/export;
- Appearance and ArtSampling remain separate modules.

---

## 9. Phase 5 — Plane / Solid / Notebook Integration

### Objective

Integrate the frozen Geometry/Sampling contracts with Plane, Solid and
Notebook. Modeling remains an extension calculator and a separate product
route; it is not the Geometry Kernel's main Phase 5 implementation.

### Inputs

- Plane mathematical objects and color/pattern fields;
- Solid mathematical geometry;
- validated/sample/render artifacts;
- Appearance descriptors;
- Notebook references.

### Deliverables

- Plane Graph objects adapted to GeometryCore curves and fields;
- Solid calculator objects adapted to GeometryCore definitions and samples;
- Notebook references to neutral mathematical artifacts;
- document/provenance round trips for Plane, Solid and Notebook;
- migration parity reports and removal gates for legacy sampling paths;
- standard mathematical and artistic-view selection through existing contracts.

### Boundaries

Plane/Solid/Notebook integration may:

- adapt calculator workflows;
- reference GeometryCore artifacts;
- request SamplingEngine profiles through the approved integration boundary.

It may not:

- create a parallel curve or surface system;
- move CAS, geometry, sampling or rendering ownership into Notebook;
- silently bake renderer data as mathematical truth.

Modeling Calculator remains an extension route. Its scene, material,
composition and animation work is planned separately and must consume the
foundational outputs rather than become a GeometryCore dependency.

### Exit gate

- Plane, Solid and Notebook use the shared contracts without duplicate
  mathematical implementations;
- existing Plane behavior has parity evidence;
- neutral artifacts round-trip without requiring mesh truth;
- legacy adapters have explicit removal gates;
- Modeling remains removable without breaking foundational packages.

---

## 10. Post-v1 directions

After Phase 5:

- analytic and numerical intersections;
- advanced multivariable calculus;
- vector-field streamlines;
- volume visualization;
- higher-quality implicit topology methods;
- GPU sampling after CPU parity;
- conversion contracts for Music/Data;
- richer Notebook creation workflows;
- optional RealityKit spatial presentation.

These are not reasons to weaken current package boundaries.

## 11. Stop conditions

Pause a phase and return to architecture review if:

- a package cycle appears;
- two modules both become sources of mathematical truth;
- symbolic preprocessing enlarges a source domain or drops required
  conditions;
- SamplingEngine calls `CASOperationDispatcher` or application CAS commands;
- MathCore analysis contracts mention Geometry/Sampling types;
- a strategy needs UI or renderer state to be mathematically valid;
- sampling claims cannot be measured;
- current Plane behavior changes without an explicit migration gate;
- artistic output bypasses validated samples;
- a compatibility adapter has no removal plan;
- a common object can only be persisted as a string or mesh;
- a rendered blank is interpreted as mathematical emptiness.
