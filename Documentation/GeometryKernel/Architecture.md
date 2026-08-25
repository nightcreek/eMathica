# eMathica Mathematical Geometry & Sampling Architecture

> Status: Phase 1B Canonical Geometry Representation implementation  
> Scope: architecture, interfaces, Phase 1A foundation and Phase 1B representations  
> Snapshot: 2026-07-28

## 1. Executive decision

The earlier `EMathicaGeometry3DCore` proposal is replaced by:

```text
EMathicaMathCore ───────────────┐
        ↓                      │ controlled analysis contract
EMathicaGeometryCore           │
        └──────────────┬───────┘
                       ↓
          EMathicaSamplingEngine
                       ↓
          2D / 3D Rendering Adapters
```

The change is architectural, not cosmetic.

eMathica has one mathematical geometry system serving two foundational visual
calculators:

- Plane Calculator — the 2D mathematical world;
- Solid Calculator — the 3D mathematical world.

Notebook Calculator is the foundational document and creation workspace. It
references Math, Geometry and CAS artifacts without implementing their
mathematics.

Modeling, Music and Data are extension calculators. They consume foundational
artifacts and do not define the GeometryCore.

## 1.1 Phase 1B canonical representation contract

The production Phase 1B contract is deliberately smaller than the complete
future representation catalogue described later in this document. The current
GeometryCore implementation contains only:

```text
GeometryDomain
  ├─ knownValid
  ├─ restricted
  └─ unknown

ExplicitRepresentation
ParametricRepresentation
ImplicitRepresentation

CanonicalGeometryDefinition
GeometryRepresentationEvaluationAdapter
```

All expressions are MathCore `Expr` values. A representation owns its
dimension-aware `EuclideanSpace` and domain; a definition owns semantic kind,
dependencies and the canonical representation. The default adapter evaluates
numeric expressions through MathCore's evaluator and returns
`GeometryEvaluationResult`. It does not invoke application CAS commands,
sample, generate meshes or render. The later design sketches in this document
are roadmap material and are not Phase 1B implementation authorization.

The system's primary invariant is:

> Preserve mathematical meaning, produce reliable and inspectable samples,
> then create standard or artistic visualizations.

### 1.1 What is unified

- exact/symbolic scalar representation;
- Euclidean space and dimension validation;
- semantic object identity;
- canonical geometry representations;
- dependency and evaluation state;
- sampling requests, budgets, cancellation and diagnostics;
- validation vocabulary and reproducibility metadata;
- symbolic-analysis requests, evidence and provenance used by sampling;
- document artifact identity;
- standard-to-artistic provenance.

### 1.2 What remains specialized

- algorithms for explicit curves, parametric curves, implicit curves,
  parametric surfaces, implicit surfaces and finite complexes;
- 2D and 3D viewport metrics;
- 2D path/fill rendering;
- 3D depth, camera, lighting, picking and Metal pipelines;
- calculator-specific tools and interaction;
- export formats.

“Unified” must not become “one generic algorithm for every dimension.”

---

## 2. Product architecture

### 2.1 Foundational calculators

#### Plane Calculator

Owns the 2D user workflow:

- functions and relations;
- explicit, parametric, polar and implicit curves;
- points, lines, rays, segments, circles, arcs and conics;
- plane geometry construction;
- regions and future 2D fields;
- 2D mathematical art presentation.

Its durable outputs are 2D mathematical artifacts, not screenshots or
polylines.

#### Solid Calculator

Owns the 3D user workflow:

- traditional spatial geometry;
- 3D curves;
- explicit surfaces `z = f(x,y)`;
- parametric surfaces `r(u,v)`;
- implicit surfaces `F(x,y,z) = 0`;
- volumes and scalar/vector fields as phased capabilities;
- stable 3D mathematical visualization.

Its durable outputs are mathematical 3D artifacts, not editable mesh assets.

#### Notebook Calculator

Owns:

- document workflow;
- ordering, grouping and presentation;
- embedded Formula, CAS, Plane and Solid results;
- explanation and creation history;
- neutral artifact references;
- save, load, undo and export orchestration.

Notebook does not own:

- `Expr` evaluation;
- geometry lowering;
- sampling;
- rendering algorithms.

It must not import a concrete geometry package merely to preserve an artifact.
A neutral schema envelope in the document layer provides this separation.

### 2.2 Extension calculators

#### Modeling Calculator

Consumes Plane and Solid outputs to provide:

- object composition;
- scene and transform hierarchy;
- material binding;
- animation and timeline;
- artwork assembly.

It may cache or instance sampled geometry, but cannot turn a renderer mesh into
the source mathematical object.

#### Music Calculator

Consumes functions, time series and mathematical structures to map them to
audio concepts. Geometry may be one input, not a dependency of MathCore.

#### Data Calculator

Consumes tables, measurements, simulations and mathematical models. It may
produce functions, fields or point sets through neutral conversion contracts.

### 2.3 Product dependency rule

```text
Plane ───────┐
Solid ───────┼──→ Notebook references and presents artifacts
CAS ─────────┘

Plane outputs ─┐
Solid outputs ─┼──→ Modeling / Music / Data extensions
Notebook refs ─┘
```

No extension calculator becomes a reverse dependency of a foundational
package.

---

## 3. Current architecture audit

### 3.1 Current assets

#### MathCore is real and reusable

`SharedLibraries/EMathicaMathCore` currently provides:

- `Expr` and `Symbol`;
- exact integer/rational/decimal representations;
- numeric evaluator and environments;
- CAS evaluation, simplification, solving and differentiation capabilities;
- assumptions and structured conditional results;
- `GraphIntent`;
- current 2D `SamplingCore`;
- numeric 3D camera/view types;
- the current mixed `MathObject` model.

Decision: GeometryCore directly depends on MathCore `Expr`. A second
`GeometryExpression` language would duplicate semantics and introduce
conversion loss.

MathCore also contains reusable pieces needed by mathematical sampling:

- `ExpressionSimplifier` and structured transformation results;
- `SymbolicDifferentiator` and conditional differentiation outcomes;
- `AssumptionSet`;
- `DomainCondition`, `DomainConditionSet` and condition formulas;
- exact rational-function reduction with preserved domain conditions;
- `MathFunctionRegistry` domain rules;
- exact and approximate evaluation services.

These capabilities are currently distributed across one
`EMathicaMathCore` target. There is no unified, sampling-oriented
`ExpressionAnalysisProvider`, and current domain/singularity analysis is
bounded rather than complete.

Decision: add a narrow logical Math Analysis Service in MathCore before
high-precision sampling integration. SamplingEngine may import MathCore for
that contract and its mathematical value types, but it must not call
application command bridges or treat unsupported analysis as proof.

#### Current 2D sampling is substantial but not yet a separate module

The single `EMathicaMathCore` target contains:

- `ExplicitFunctionSampler2D`;
- `ParametricCurveSampler2D`;
- `PolarCurveSampler2D`;
- `ImplicitCurveSampler2D`;
- `PiecewiseSampler2D`;
- `ConicSampler2D`;
- `PrimitiveSampler2D`;
- `GraphIntentSampler2D`;
- sampling profiles, viewports, ranges, issues and sample sets.

Current `SamplePoint2D` stores only numeric `x/y`; `SampleSegment2D` stores
points; `SampleSet2D` stores segments and issues. These are useful production
assets but are insufficient as the long-term validated-sampling contract
because they do not carry parameter, tangent, normal, curvature, local error,
branch identity, uncertainty, strategy version or completion evidence.

#### Current 2D strategy evidence is intentionally inconclusive

The maintained Plot Sampling documentation establishes:

- Uniform is a baseline, not a production default.
- Single-midpoint adaptive refinement can miss symmetric/high-frequency
  structure.
- Multi-probe reduces some blind spots but consumes more budget and still does
  not guarantee feature discovery.
- Screen-initial plus midpoint is currently a useful experimental baseline,
  not a proven global default.
- Reference sampling is an experimental approximation, not truth.
- Feature recall, discontinuity safety and branch-aware error are separate
  metrics.

Decision: the unified SamplingEngine must support strategy selection and
evidence. It must not rename an existing heuristic “high precision” and declare
the problem solved.

#### Plane currently has multiple sampling paths

Current Plane source includes:

- shared `GraphIntentSampler2D` integration;
- `PlaneSampleSetAdapter`;
- `PlaneFallbackSamplingService`;
- `PlaneLegacyExplicitSampling`;
- an app-local `ParametricCurveSampler`;
- renderer and hit-test paths that do not all consume the same sampling source.

Decision: do not preserve permanent dual engines. Migration requires parity
fixtures, then one authoritative mathematical sampling path for preview,
committed rendering, hit testing and export profiles.

#### Space is an MVP wireframe path

Current Space source provides:

- numeric `WorldPoint3D` and `Vector3D`;
- `SpaceCameraState`;
- point, segment, line and plane definitions in the mixed
  `GeometryDefinition`;
- `SpaceWireframeRenderer`, which performs CPU projection and emits
  SwiftUI-oriented wireframe points, segments and polygons;
- selection and camera interaction.

It does not provide formula-driven 3D curves/surfaces, a dependency service or
a Metal surface renderer.

Decision: keep the wireframe path as a regression oracle and temporary
fallback. Do not extend it into the final surface/rendering architecture.

#### The current global dependency graph is a placeholder

`DependencyGraph` is an empty Codable/Hashable struct. Plane implements a
service that scans `MathObject.geometryDependency`, walks downstream references
and switches over fixed dependency cases. Space returns no dependency service.

Decision: implement a real typed DAG in GeometryCore. Plane migrates through an
adapter and its switch-based recomputation is retired after parity. Deleting a
source should retain a derived definition in `missingDependency` state rather
than erase its provenance by default.

#### Current object storage mixes domains

Current `MathObject` contains:

- expression display data;
- 2D positions and points;
- slider settings;
- geometry definition and dependency;
- definition status;
- style and visibility.

`GeometryDefinition` mixes 2D anchors and numeric 3D view values.

Decision: do not expand these structures into the new core. Introduce typed,
versioned Geometry artifacts and adapt them into the current document during
migration. Long term, document/presentation state should move out of MathCore.

#### Current Command boundaries are partly suitable

Positive:

- `CommandContext` carries lowered `Expr` and object references;
- geometry backends are type-erased;
- unavailable backends return an explicit state;
- Workspace applies document operations/effects after command handling.

Conflicts:

- `GraphCommandBackend` directly owns `GraphIntentSampler2D`;
- its result can be a sampled graph rather than a durable mathematical
  artifact;
- `CreatedObject` metadata cannot losslessly encode a typed geometry record.

Decision: keep CommandKit generic. Concrete Geometry/Sampling backends move to
an integration package, and CommandKit gains or reuses a versioned neutral
artifact envelope.

### 3.2 Current documentation conflicts

The current product documents describe all six calculators as peer modules and
describe Modeling as parameterized surface generation. The current
`ObjectKinds.md` also presents some planned capabilities as available, such as
equating `plane3D` with a general explicit surface.

These claims conflict with both current source and the revised product model.

Decision: Phase 0 must update product architecture documentation separately.
This architecture document records the target; it does not silently rewrite
the frozen Plane v1 scope or Plot Sampling archive.

---

## 4. Target conceptual layers

```text
Layer 0 — Mathematical language
  MathCore: Expr, Symbol, CAS, assumptions, evaluator

Layer 1 — Mathematical geometry
  GeometryCore: space, semantic objects, canonical representations,
  dependencies, evaluation

Layer 2 — Reliable discretization
  SamplingEngine: strategies, budgets, validation, validated samples

Layer 3a — Standard appearance
  AppearanceKit: color/width/opacity/field mapping descriptors

Layer 3b — Artistic transformation
  ArtSamplingKit: consumes validated samples and produces attributed artistic
  primitives

Layer 4 — Rendering
  RenderingCore + 2D Renderer + 3D Metal Renderer

Layer 5 — Product adapters
  Plane, Solid, Notebook and extension calculators
```

Each layer consumes immutable outputs from the layer below. No lower layer
knows a higher layer exists.

### 4.1 Module Ownership and Capability Boundaries

The Phase 0.1 **Single Ownership Rule** is authoritative:

> Every mathematical capability has exactly one authoritative owner.

`MathCore` owns expression truth and the geometry-neutral
`ExpressionAnalysisProvider` evidence contract. `GeometryCore` owns semantic
objects, canonical definitions and geometry relationships. `SamplingEngine`
owns discretization, refinement, error control and validation. Rendering owns
only visualization execution; Notebook owns document organization; Modeling
owns scene composition. Artistic sampling consumes validated mathematical
samples and is not a replacement sampling path.

The complete Owns/Consumes/Must-not-implement matrix is maintained in
[ModuleResponsibilities.md](./ModuleResponsibilities.md). Analysis evidence
may inform a sampling strategy but never chooses sample counts or tessellation
policy, and rendering never performs mathematical correction or automatic
resampling.

Phase 1A API and persistence contracts are frozen in
[ContractFreeze.md](./ContractFreeze.md) and
[SchemaFreeze.md](./SchemaFreeze.md). Agent write ownership is frozen in
[AgentBoundary.md](./AgentBoundary.md).

---

## 5. GeometryCore

### 5.1 Scope

GeometryCore owns mathematical geometry, not drawing.

It owns:

- Euclidean space and dimension validation;
- semantic geometry objects;
- canonical geometry representations;
- exact/symbolic definitions;
- object identity and references;
- mathematical transforms;
- dependency graph;
- evaluation contexts and results;
- geometric conditions and diagnostics;
- versioned geometry artifact schema.

It does not own:

- sampling algorithms;
- viewport or pixels;
- render primitives;
- styles, materials or artistic effects;
- UI, tools or gestures;
- document ordering;
- scene composition.

### 5.2 Dimension policy

The API should be dimension-aware, but v1 guarantees only `R²` and `R³`.

```swift
public struct EuclideanSpace: Hashable, Codable, Sendable {
    public let dimension: Int

    public static let r2: EuclideanSpace
    public static let r3: EuclideanSpace
}
```

Rules:

- a constructor validates that coordinate/component count equals the space
  dimension;
- binary operations require equal spaces;
- operations query capabilities;
- 3D cross product is exposed only for `R³`;
- rendering adapters explicitly support dimensions;
- a dimension value greater than 3 can round-trip as data only when its schema
  permits, but is `unsupported` for v1 evaluation/visualization.

Do not infer all semantics solely from `coordinates.count`.

### 5.3 Point and vector

```swift
public struct GeometryPoint: Hashable, Codable, Sendable {
    public let space: EuclideanSpace
    public let coordinates: [Expr]
}

public struct GeometryVector: Hashable, Codable, Sendable {
    public let space: EuclideanSpace
    public let components: [Expr]
}
```

Common operations:

- addition/subtraction for compatible vectors;
- point ± vector;
- point-to-point displacement;
- dot product;
- norm and conditional normalization;
- linear combinations;
- `cross` through an `R³` capability service.

Exact expressions remain intact. Numeric evaluated values use a separate
snapshot type.

### 5.4 Semantic objects remain first-class

Users and tools work with recognizable mathematical objects. The semantic
catalog must not be replaced by a generic “implicit object” tool.

#### Foundation catalog

| Category | Semantic objects |
| --- | --- |
| spatial foundations | Point, Vector, Coordinate Frame |
| linear | Line, Ray, Segment, Polyline |
| plane geometry | Circle, Arc, Ellipse, Parabola, Hyperbola, Conic |
| polygons | Polygon, Triangle, Rectangle, Regular Polygon |
| spatial geometry | Plane, Circle in `R³`, Sphere, Cylinder, Cone |
| polyhedra | Polyhedron, Box/Cube, Prism, Pyramid, Tetrahedron, Platonic solids |
| curves | Explicit Curve, Parametric Curve, Polar Curve, Bezier Curve |
| surfaces | Explicit Surface, Parametric Surface, Implicit Surface |
| fields/regions | Scalar Field, Vector Field, Region/Volume definition |

This is a product catalog, not one giant `GeometryValue` case list.

### 5.5 Semantic identity and canonical representation

A semantic object answers:

> What did the user create?

A canonical representation answers:

> How can it be evaluated, analyzed or sampled?

Examples:

```text
Circle(center, radius)
  ├─ implicit representation in R²
  └─ parametric representation for curve sampling

Sphere(center, radius)
  ├─ implicit representation for containment/intersection
  └─ parametric or specialized representation for sampling

Line(A, B)
  └─ affine/parametric representation with an unbounded domain

Polygon(vertices)
  └─ exact finite-complex representation
```

The semantic object and its construction provenance are preserved even when a
canonical form is available. Lowering is not destructive.

### 5.6 Canonical representation families

Use a small set of representation families:

```swift
public enum GeometryRepresentation: Hashable, Codable, Sendable {
    case point(PointRepresentation)
    case affine(AffineRepresentation)
    case explicit(ExplicitRepresentation)
    case parametric(ParametricRepresentation)
    case implicit(ImplicitRepresentation)
    case finiteComplex(FiniteComplexRepresentation)
    case constructive(ConstructiveRepresentation)
    case field(FieldRepresentation)
    case region(RegionRepresentation)
}
```

This is a design sketch. The production schema may split these families into
separate Codable envelopes to avoid one mechanically large source file.

#### Explicit representation

Examples:

- `y = f(x)` in `R²`;
- `z = f(x,y)` in `R³`.

Carries:

- independent variables;
- dependent axis;
- expression;
- domain.

#### Parametric representation

```swift
public struct ParametricRepresentation {
    public let parameters: [Symbol]
    public let components: [Expr]
    public let domain: ParameterDomain
    public let targetSpace: EuclideanSpace
}
```

Supports:

- curves: `R → R²/R³`;
- surfaces: `R² → R³`.

V1 does not promise arbitrary-dimensional manifold operations.

#### Implicit representation

```swift
public struct ImplicitRepresentation {
    public let variables: [Symbol]
    public let relation: Expr
    public let ambientSpace: EuclideanSpace
}
```

Supports:

- implicit curves in `R²`;
- implicit surfaces in `R³`;
- region/volume predicates through a separate relation/inequality semantic.

#### Finite complex

Polygons and polyhedra need exact finite incidence, but that is not a
renderer mesh.

```swift
public struct FiniteComplexRepresentation {
    public let space: EuclideanSpace
    public let vertices: [GeometryPoint]
    public let cells: [FiniteCell]
}
```

Its edges/faces are mathematical boundary and incidence data with stable IDs.
Renderer triangulation, duplicated vertices, normals and GPU index buffers are
derived separately.

#### Constructive representation

Represents typed non-destructive operations:

- mathematical transform;
- trim or restrict domain;
- intersection;
- projection/embedding;
- offset or normal displacement when mathematically defined;
- future union/difference only after region semantics are designed.

It is not a CAD modifier stack and not a Boolean-solid promise.

### 5.7 Semantic catalog extensibility

Avoid both extremes:

- one enum case for every future named object;
- untyped string registries with no Codable safety.

Recommended pattern:

- stable `GeometrySemanticKindID` string identifier;
- versioned semantic payload envelope;
- built-in typed payloads grouped by domain;
- canonical-lowering registry keyed by kind ID;
- unknown payload preservation for round trips;
- capability queries rather than exhaustive switches in every consumer.

Built-in common objects still receive typed Swift constructors and tools.

### 5.8 Symbolic and evaluated lifecycle

```text
GeometryArtifact
  semantic object + Expr + domain + dependencies
        ↓ evaluate(context)
GeometryEvaluation
  defined / conditional / unevaluated / undefined /
  missingDependency / unsupported
        ↓ resolved source expressions and numeric parameters
EvaluatedGeometry
        ↓ injected Math Analysis Service
PreparedSamplingProblem
  evaluation expressions + preserved source-domain evidence +
  optional derivatives/singularity/regularity evidence
        ↓ sampling request
ValidatedSamples
```

The evaluator never rewrites an exact source into a floating definition.
Symbolic preprocessing never replaces the persisted source expression.
Sampling strategies receive both the original mathematical definition and the
prepared evaluation form, together with the conditions under which the latter
is equivalent.

### 5.9 Geometry artifact

```swift
public struct GeometryArtifact: Hashable, Codable, Sendable {
    public let id: GeometryObjectID
    public let schemaID: String
    public let schemaVersion: Int
    public let semanticKind: GeometrySemanticKindID
    public let semanticPayload: GeometrySemanticPayload
    public let definition: GeometryDefinition
    public let provenance: GeometryProvenance
    public let revision: UInt64
}
```

Style, visibility, camera, selection and notebook placement are not stored in
the mathematical artifact.

### 5.10 Definition and dependencies

Definitions store data, not closures:

```swift
public enum GeometryDefinition {
    case literal(GeometryRepresentation)
    case semanticConstruction(
        kind: GeometrySemanticKindID,
        inputs: [GeometryOperand]
    )
    case derived(
        operation: GeometryOperation,
        inputs: [GeometryObjectID]
    )
}
```

Object and symbol dependencies are derived from definitions and expressions.
There is no separately editable dependency list.

### 5.11 Dependency graph

GeometryCore owns object-level mathematical dependencies:

- input object → dependent object reverse index;
- derived object → inputs forward index;
- symbol → objects reverse index;
- cycle detection with paths;
- affected closure;
- deterministic topological order;
- revision and cache keys;
- missing-input states.

Notebook owns cell provenance/order. Rendering owns scene transforms. These
graphs share IDs but not edge semantics.

### 5.12 Mathematical transform vs render instance

These must remain separate:

```text
Mathematical transform
  T(S) is a new derived mathematical object
  persisted in GeometryDefinition

Render instance transform
  the same evaluated/sample data appears at another scene transform
  owned by rendering/modeling presentation
```

A render instance never changes geometry dependencies unless explicitly baked
through a mathematical command.

### 5.13 Volume policy

V1 should define volume/region semantics because multivariable calculus and
future modeling depend on them:

```text
Region(predicate in R²)
Volume(predicate in R³)
Boundary(reference to curve/surface)
```

V1 does not need volumetric rendering or Boolean solids. Persistence and
containment/evaluation can precede rendering.

---

## 6. SamplingEngine

### 6.1 Role

`EMathicaSamplingEngine` is an independent mathematical reliability module.

It depends directly on:

- GeometryCore's evaluated-geometry interface;
- MathCore's narrow Math Analysis Service contract.

It produces renderer-neutral validated sample products. The direct MathCore
dependency exists so that sampling can request domain-preserving symbolic
preprocessing, derivatives and mathematical evidence instead of rediscovering
those facts numerically.

It does not own:

- semantic authoring;
- CAS algorithms;
- general-purpose `CASOperationDispatcher` orchestration;
- user commands or Command Runtime;
- document mutation;
- appearance;
- artistic stylization;
- renderer buffers;
- UI.

Sampling algorithms receive an injected `ExpressionAnalysisProvider`. They do
not construct an application CAS command, interpret UI intent, or assume every
analysis capability is available.

### 6.2 Math Analysis Service

MathCore owns a geometry-neutral analysis contract. Its request and result
types may contain MathCore concepts such as `Expr`, `Symbol`, assumptions and
domain conditions, but must not mention GeometryCore, SamplingEngine,
renderers, calculators or Workspace.

Design sketch:

```swift
public protocol ExpressionAnalysisProvider: Sendable {
    func analyze(
        _ request: ExpressionAnalysisRequest
    ) async -> ExpressionAnalysisResult
}

public struct ExpressionAnalysisRequest: Sendable {
    public let expression: Expr
    public let variables: [Symbol]
    public let assumptions: AssumptionSet
    public let requestedCapabilities: ExpressionAnalysisCapabilities
    public let budget: ExpressionAnalysisBudget
}

public struct PreparedExpressionAnalysis: Sendable {
    public let sourceExpression: Expr
    public let evaluationExpression: Expr
    public let equivalence: ExpressionEquivalenceEvidence
    public let sourceDomain: DomainAnalysisEvidence
    public let derivatives: [Symbol: DerivativeAnalysisEvidence]
    public let singularities: SingularityAnalysisEvidence
    public let regularity: RegularityAnalysisEvidence
    public let provenance: MathAnalysisProvenance
}
```

Every capability has an explicit state:

```text
proven / conditional / partial / unchanged / unsupported / invalid
```

The contract is not a promise that MathCore can completely solve arbitrary
domains or singularities. A provider may return useful partial evidence while
marking the remainder unresolved.

#### Domain-preserving simplification

Sampling may evaluate a simpler expression only when its relationship to the
source is recorded.

For example:

```text
source:
  (x² - 1) / (x - 1)

evaluation expression:
  x + 1

preserved source condition:
  x ≠ 1
```

The optimized expression improves evaluation, but the source still has a
removable discontinuity at `x = 1`. Sampling must split or mark that point
unless the user explicitly constructs a continuous extension. Simplification
must never silently enlarge the source domain.

Likewise:

- `sin²(x) + cos²(x)` may prepare as `1` only when the identity is proven
  under the active mathematical assumptions;
- `sqrt(x - 1)` should carry `x ≥ 1` when the provider can establish it;
- unknown domain or singularity analysis remains `partial` or `unsupported`,
  not “unrestricted.”

#### Preprocessing pipeline

```text
GeometryCore evaluated definition
        ↓
collect source Expr, variables, assumptions and declared domain
        ↓
ExpressionAnalysisProvider
        ├─ semantics-preserving simplification
        ├─ first/second derivative evidence
        ├─ domain and exclusion evidence
        ├─ singularity/regularity hints
        └─ capability status + provenance
        ↓
SamplingEngine validates equivalence and intersects domains
        ↓
PreparedSamplingProblem
        ↓
numeric/adaptive sampling
```

Rules:

- declared geometry domain ∩ source-expression domain is authoritative;
- a simplified evaluand is an optimization, never a new definition;
- analysis budgets and cancellation are separate from sampling budgets;
- source, prepared expression, conditions and provider version participate in
  cache identity;
- if analysis is unavailable, sampling may fall back to the source expression
  with weaker evidence and explicit certificate diagnostics;
- sampling strategies must not switch directly over
  `CASOperationResult` or instantiate `CASOperationDispatcher`.

### 6.3 Mathematical honesty

“High precision” means:

- explicit error targets;
- deterministic strategies;
- bounded budgets;
- diagnostics;
- feature/discontinuity evidence;
- unresolved-region reporting;
- reproducible strategy versions.

It does not mean universal proof that no feature was missed.

Without analytic regularity, interval bounds or a proven frequency/derivative
bound, finitely sampling an arbitrary expression cannot guarantee discovery of
all oscillations or small components. The engine must report the strength of
its evidence rather than hide uncertainty behind a dense mesh.

### 6.4 Request

```swift
public struct SamplingRequest {
    public let profile: SamplingProfile
    public let domain: SamplingDomain
    public let viewportMetric: ViewportMetric?
    public let worldErrorTolerance: Double?
    public let screenErrorTolerance: Double?
    public let evaluationBudget: Int
    public let primitiveBudget: Int
    public let maximumDepth: Int
    public let analysisPolicy: SamplingAnalysisPolicy
    public let analysisBudget: ExpressionAnalysisBudget
    public let derivativePolicy: DerivativePolicy
    public let discontinuityPolicy: DiscontinuityPolicy
    public let objectRevision: UInt64
    public let strategyVersion: String
}
```

All budgets must be validated before work begins.

### 6.5 Profiles

| Profile | Goal | Camera dependence | Typical use |
| --- | --- | --- | --- |
| preview | fastest bounded response | allowed | input preview |
| interactive | responsive and visually stable | allowed | pan/zoom/parameter editing |
| balanced | normal mathematical view | limited | settled viewport |
| precise | tighter world/screen error | optional | inspection |
| export | deterministic final quality | no hidden camera dependence | image/vector/mesh export |
| experiment | explicit strategy under test | recorded | validation harness only |

Profiles select constraints, not an undocumented universal algorithm.

### 6.6 Validated sample products

Do not return only `[Point]` or a bare triangle mesh.

#### Curve samples

```swift
public struct CurveSample {
    public let position: NumericPoint
    public let parameter: Double
    public let tangent: NumericVector?
    public let normal: NumericVector?
    public let curvature: Double?
    public let branchID: SampleBranchID
    public let localErrorBound: Double?
    public let validity: SampleValidity
}

public struct ValidatedCurveSamples {
    public let branches: [CurveSampleBranch]
    public let certificate: SamplingCertificate
}
```

#### Surface samples

```swift
public struct SurfaceVertexSample {
    public let position: NumericPoint
    public let parameters: SIMD2<Double>?
    public let normal: NumericVector?
    public let principalCurvature: SIMD2<Double>?
    public let localErrorBound: Double?
    public let validity: SampleValidity
}

public struct ValidatedSurfaceSamples {
    public let topology: SurfaceSampleTopology
    public let vertices: [SurfaceVertexSample]
    public let certificate: SamplingCertificate
}
```

#### Certificate

```swift
public struct SamplingCertificate {
    public let status: SamplingCompletionStatus
    public let achievedWorldError: Double?
    public let achievedScreenError: Double?
    public let unresolvedDomains: [SamplingDomain]
    public let discontinuities: [DiscontinuityEvidence]
    public let issues: [SamplingIssue]
    public let analysisStatus: SamplingAnalysisStatus
    public let analysisProvenance: MathAnalysisProvenance?
    public let preservedDomainEvidence: SamplingDomainEvidence
    public let evaluationCount: Int
    public let strategyVersion: String
    public let deterministicHash: String
    public let sourceRevision: UInt64
}
```

The certificate is evidence, not a formal proof unless a strategy explicitly
provides proof-grade interval bounds.

### 6.7 Curve pipeline

```text
explicit / parametric / polar curve
        ↓
domain and singularity pre-analysis
        ↓
initial interval schedule
        ↓
multi-signal refinement
        ├─ screen/world chord error
        ├─ tangent/derivative variation
        ├─ curvature evidence
        ├─ sign/extrema/frequency hints
        └─ invalid/non-finite classification
        ↓
branch segmentation
        ↓
validated curve sample branches
```

Important rules:

- a missing/undefined midpoint splits or marks an interval; it does not connect
  endpoints;
- large coordinate jumps alone are a warning, not a proof of discontinuity;
- one midpoint or a fixed set of probes cannot prove no hidden oscillation;
- analytic discontinuity/pole detection from CAS should seed excluded
  intervals when available;
- interval or derivative bounds should be used when implemented;
- periodic closure and self-intersection are distinct properties;
- zoom stability and feature recall are measured separately.

### 6.8 Parametric surface pipeline

```text
parameter domain
        ↓
initial conforming patch grid
        ↓
evaluate corners, center, derivatives and validity
        ↓
estimate position/normal/curvature error
        ↓
balanced adaptive subdivision
        ↓
edge refinement propagation / crack-free stitching
        ↓
orientation and seam validation
        ↓
validated surface topology
```

Requirements:

- no T-junction cracks in emitted topology;
- deterministic diagonal/orientation policy;
- periodic seams have stable identifiers and closure checks;
- singular parameter locations remain explicit;
- triangle inversion and degeneracy diagnostics;
- normals prefer analytic derivatives and use declared numeric fallback;
- refinement is bounded by budget and reports unresolved patches;
- adjacent frame/parameter changes reuse stable subdivision where safe.

### 6.9 Explicit surfaces

`z = f(x,y)` lowers to a specialized parametric surface:

```text
S(u,v) = (u, v, f(u,v))
```

The semantic explicit-surface identity remains available. Sampling may use
specialized height-field error estimators and grid reuse, but must produce the
same validated surface contract.

### 6.10 Implicit curves and surfaces

#### 2D

Current `ImplicitCurveSampler2D` uses a fixed scalar grid, edge interpolation,
ambiguous-cell pairing and optional segment stitching. It is a useful
marching-squares baseline.

Target:

- adaptive spatial cells;
- ambiguity resolution with field evidence;
- explicit unresolved cells;
- topology and stitching validation;
- interval bounds when available;
- deterministic cell IDs and hashes.

#### 3D

Reference path:

```text
F(x,y,z) = iso
        ↓
bounded scalar-field evaluation
        ↓
cell classification
        ↓
uniform marching cubes reference
        ↓
topology/normal/error validation
```

Then add adaptive octree extraction.

Corner signs alone cannot prove an apparently empty cell contains no small
surface. Adaptive classification therefore distinguishes:

- proven empty, when interval/bound evidence permits;
- active;
- invalid;
- uncertain and refinable;
- unresolved because budget was exhausted.

Dual contouring is a later candidate for sharp features. It does not replace
the marching-cubes reference until parity and topology gates pass.

### 6.11 Traditional finite geometry

Points, segments, polygon edges and polyhedron faces should not be forced
through curve/surface discovery algorithms.

They use exact finite data plus controlled render conversion:

- analytic clipping for infinite lines/planes;
- adaptive circle/conic tessellation by screen/world error;
- deterministic polygon triangulation;
- polyhedron face triangulation preserving stable face IDs;
- sphere/cylinder/cone specialized samplers may be selected when they improve
  quality, but output the common validated contract.

### 6.12 Temporal coherence

For parameter animation:

- object revision and time sample are part of cache identity;
- the renderer displays the newest complete snapshot;
- stale jobs cannot publish;
- previous subdivision trees may seed the next frame;
- stable parameter/patch IDs reduce popping;
- hysteresis prevents refinement oscillation;
- coarse-first refinement is allowed;
- visual continuity never hides a current mathematical invalidity.

### 6.13 Validation system

#### Math analysis contract suites

- `(x² - 1)/(x - 1)` may use `x + 1` as an evaluand while retaining
  `x ≠ 1`;
- `sin²(x) + cos²(x)` simplifies only with recorded equivalence evidence;
- `sqrt(x - 1)` preserves `x ≥ 1` when established;
- `tan(x)` reports known or partial singularity evidence without claiming
  completeness;
- first/second derivatives retain required conditions and unsupported states;
- provider timeout, cancellation and budget exhaustion are explicit;
- no-analysis and partial-analysis fallback paths remain deterministic.

#### Curve suites

- ordinary low-curvature functions;
- `sin(kx)` frequency families across viewport/budget pairs;
- `1/x`, `tan(x)` and removable/essential discontinuities;
- cusps and near-cusps;
- Lissajous and self-intersecting parametric curves;
- polar roses and negative-radius behavior;
- piecewise boundaries;
- large-scale/near-zero coordinate ranges.

Metrics:

- feature recall against versioned oracles;
- branch-aware geometric error;
- discontinuity safety;
- closure and parameter coverage;
- evaluation efficiency;
- deterministic repeatability;
- zoom stability;
- unresolved-domain measure.

#### Surface suites

- plane, sphere, cylinder, cone and torus;
- saddle and high-curvature surfaces;
- periodic seams;
- poles and degenerate parameterizations;
- high-frequency height fields;
- Mobius strip orientation behavior;
- implicit sphere, gyroid and multiple components;
- small-feature and ambiguous-cell fixtures;
- time-varying surfaces.

Metrics:

- position and normal error;
- crack/T-junction count;
- inverted/degenerate triangle count;
- component and boundary consistency;
- seam closure;
- unresolved volume/area estimate;
- temporal topology churn;
- evaluation and memory budget;
- deterministic hash.

### 6.14 Production gate

A strategy can become a production default only when:

- its supported representation/domain is declared;
- source-domain conditions survive symbolic preprocessing;
- analysis provider identity, version and capability status are recorded;
- critical fixtures pass;
- failure and uncertainty are visible;
- budgets and cancellation work;
- current Plane regressions pass;
- deterministic output is versioned;
- no weaker strategy is silently labeled precise;
- export behavior is reproducible;
- a rollback/compatibility route exists.

No single global strategy is required. A selector may choose by geometry type,
analytic evidence, viewport and profile.

---

## 7. Artistic sampling and appearance

### 7.1 Ordering rule

```text
Geometry
    ↓
Validated Mathematical Samples
    ↓
Artistic Transformation
    ↓
Appearance Binding
    ↓
Renderer
```

Artistic sampling cannot read an arbitrary equation and independently invent
geometry while presenting itself as the mathematical view.

### 7.2 Separate modules

#### `EMathicaArtSamplingKit`

Consumes validated samples and produces attributed artistic primitives:

- particle distributions;
- stylized curve traces;
- curvature-driven placement;
- repeated/offset trajectories;
- procedural art structures;
- time-coherent artistic transformations.

Every output records:

- source artifact and revision;
- source sampling certificate;
- artistic strategy ID/version;
- random seed, if any;
- parameters;
- whether topology/position was artistically transformed.

#### `EMathicaAppearanceKit`

Defines how primitives appear:

- constant and expression-driven color;
- opacity;
- line width and point size;
- color maps;
- scalar/vector-field mappings;
- 2D pattern fields;
- surface parameter/normal/curvature bindings.

Appearance normally changes without mathematical resampling.

### 7.3 Mode clarity

The product must distinguish:

- Mathematical View — validated samples with standard presentation;
- Artistic View — explicitly transformed/stylized output.

Artistic mode is optional and reversible. Export metadata should preserve which
mode and strategy produced the work.

### 7.4 User/engineering division

Engineering provides:

- reliable sampling inputs;
- stable attributes;
- deterministic/provenance contracts;
- safe budgets;
- renderer-neutral artistic primitive interfaces.

The product creator defines the artistic ideas, aesthetic rules and desired
generative language. This avoids encoding one agent's aesthetic assumptions as
the platform's permanent art model.

---

## 8. Rendering architecture

### 8.1 Shared rendering core

`EMathicaRenderingCore` consumes:

- validated mathematical samples;
- optional artistic primitives;
- appearance descriptors;
- object/revision/picking IDs.

It defines platform-neutral render snapshots and buffer descriptors.

### 8.2 2D renderer

Owns:

- world-to-screen transforms;
- paths, strokes, fills and clipping;
- axes and grid composition;
- 2D hit-testing acceleration;
- 2D export;
- color/pattern field presentation.

It must not run sampling inside a SwiftUI `body`.

### 8.3 3D renderer

Primary backend: Metal.

Owns:

- depth and camera matrices;
- point/line/triangle pipelines;
- indexed buffers;
- lighting and mathematical appearance shaders;
- object/primitive picking;
- culling and LOD consumption;
- double/triple-buffered updates;
- latest-complete snapshot rendering.

RealityKit may be an optional spatial adapter. SceneKit is not the new
foundation.

### 8.4 Real-time contract

The frame loop never awaits:

- CAS;
- dependency evaluation;
- sampling;
- artistic transformation;
- large buffer upload;
- shader compilation.

It renders the newest complete immutable snapshot. Background work uses
revision fences and coarse-first refinement.

### 8.5 Mesh status

Triangle and polyline data are:

- derived;
- versioned;
- profile-specific;
- reproducible when requested;
- disposable.

They are never the durable geometry artifact.

---

## 9. Command, document and Notebook integration

### 9.1 Command

User-facing semantic commands remain explicit:

```text
geometry.point
geometry.line
geometry.circle
geometry.sphere
geometry.curve
geometry.surface
geometry.intersect
geometry.transform
```

They lower into a shared typed `GeometryConstructionRequest`; command IDs do
not need one backend implementation per dimension.

The command backend:

- consumes lowered `Expr` and stable references;
- validates selection and capabilities;
- creates a typed Geometry artifact or mathematical result;
- returns a versioned neutral artifact envelope;
- does not mutate Workspace or sample for persistence.

### 9.2 Document artifact envelope

```swift
public struct DocumentArtifactEnvelope: Codable, Sendable {
    public let artifactID: UUID
    public let schemaID: String
    public let schemaVersion: Int
    public let payload: Data
}
```

DocumentKit can preserve an unknown geometry artifact without importing
GeometryCore. A Geometry document adapter decodes it for calculators.

This is the intended way to keep Notebook independent from concrete Geometry.

### 9.3 Notebook

Notebook references:

- `Expr`/CAS outputs;
- Plane geometry artifacts;
- Solid geometry artifacts;
- render previews;
- explanations.

Cell dependency/provenance remains separate from Geometry object dependencies.
Cell order is not mathematical evaluation order.

### 9.4 Workspace

Workspace adapters translate:

```text
Geometry command artifact
    ↓
DocumentCommand
    ↓
document mutation / undo
    ↓
Geometry dependency transaction
    ↓
sampling and rendering invalidation
```

`WorkspaceEffect` is reserved for transient selection, focus, camera and
notifications.

---

## 10. Existing-system migration decisions

| Existing area | Decision | Reason |
| --- | --- | --- |
| MathCore `Expr`, `Symbol`, evaluator, CAS, assumptions | Keep | authoritative mathematical language |
| scattered MathCore simplification/differentiation/domain capabilities | Add a narrow analysis facade | sampling needs controlled evidence; current capabilities are real but not one complete service |
| `CASOperationDispatcher` | Keep out of SamplingEngine algorithms | it is a general operation boundary, not the sampling analysis contract |
| `GraphIntent` | Adapter then narrow/refactor | useful 2D lowering result, but Plane-specific intent should not be universal geometry truth |
| MathCore `SamplingCore/Sampling2D` | Extract/refactor | real reusable algorithms, currently coupled to the MathCore target |
| frozen Plot Sampling docs | Keep as evidence | validated taxonomy and explicit non-readiness conclusion |
| Plane legacy samplers | Remove after parity | duplicate behavior and long-term drift risk |
| `SamplePoint2D`/`SampleSet2D` | Compatibility adapter, then replace | insufficient attributes/evidence for unified sampling |
| `MathObject` | Migrate, do not expand | mixes mathematical, document and presentation state |
| `GeometryDefinition` | Replace via schema migration | mixes 2D anchors and numeric 3D view data |
| empty `DependencyGraph` | Replace | not a functioning graph |
| Plane switch-based dependency recompute | Adapter then retire | behavior exists but does not scale or preserve generic provenance |
| numeric `WorldPoint3D`/`Vector3D` | Rehome/rename | useful renderer values, not symbolic GeometryCore types |
| `SpaceCameraState` | Keep in 3D presentation adapter | camera is not geometry truth |
| `SpaceWireframeRenderer` | Keep temporarily as regression/fallback | useful MVP, not final Metal/surface architecture |
| `GraphCommandBackend` concrete sampler ownership | Refactor | CommandKit should not own a sampling implementation |
| `GeometryCommandBackend` type-erased adapter | Keep/evolve | correct low-coupling direction |
| `CreatedObject` string metadata | Replace for geometry persistence | not lossless or versioned |
| Plane v1 scope | Keep frozen | current product boundary; migrate implementation under separate gates |
| revised Calculator product docs | Keep aligned | foundational/extension hierarchy and current surface status are now corrected |

### 10.1 Refactor policy

Compatibility adapters are temporary migration tools with:

- owner;
- removal gate;
- usage telemetry or search check;
- deprecation milestone.

An adapter without a removal condition is a second architecture.

---

## 11. Reliability invariants

1. Exact and symbolic `Expr` is never replaced by sampled numeric data.
2. Decimal input is not guessed into an exact rational.
3. Mathematical and rendering transforms remain distinct.
4. Semantic object identity survives canonical lowering.
5. Symbolic preprocessing never enlarges the source domain silently.
6. Sampling never crosses a known invalid interval.
7. Unsupported or partial Math analysis remains explicit evidence.
8. Unresolved sampling regions are visible in the certificate.
9. Artistic output records its validated source and strategy.
10. An empty render result is not proof of an empty mathematical object.
11. Renderer threads never perform CAS, graph traversal, geometry correction or
    automatic resampling.
12. Stale revisions cannot publish.
13. Plane and Solid share contracts, not necessarily implementations.
14. Notebook and extension calculators do not create reverse dependencies.
15. Mesh/cache schemas never become the document source of truth.
16. Current feature claims distinguish implemented, target and unsupported.

---

## 12. Architecture acceptance criteria

This revision is ready for implementation planning when:

- the package graph is acyclic;
- `R²`/`R³` support and higher-dimensional non-goals are explicit;
- common semantic objects remain user-visible;
- canonical representation families are bounded;
- Math Analysis request/result contracts preserve source semantics and expose
  bounded capability states;
- SamplingEngine uses the narrow analysis provider rather than general CAS
  command orchestration
  commands;
- mathematical sampling has typed evidence and uncertainty;
- Artistic Sampling depends on validated sampling;
- current Plane sampling evidence is preserved;
- migration decisions identify keep/adapter/refactor paths;
- current Space wireframe is not mistaken for the target renderer;
- Command/Document/Notebook can move typed artifacts without package cycles;
- future agents have non-overlapping ownership and merge gates.

## 13. Final architecture

```text
                              EMathicaMathCore
                 Expr / CAS / Math Analysis Service
                       │          │              │
                       ▼          │              ▼
             EMathicaGeometryCore │   EMathicaAppearanceKit
       semantic objects + representations        │
       dependency DAG + typed artifacts          │
                       │          │              │
                       └──────────┤              │
                                  ▼              │
                       EMathicaSamplingEngine     │
              evaluated geometry + injected      │
                   Math analysis contract        │
       validated curves / surfaces / finite complexes   │
             error + uncertainty + provenance           │
                     │                   │               │
                     │                   ▼               │
                     │        EMathicaArtSamplingKit     │
                     │        artistic transformations  │
                     │                   │               │
                     │                   ▼               │
                     │        Art Rendering Adapter      │
                     │                   │               │
                     └───────────────────┴───────────────┘
                                         │
                                         ▼
                              EMathicaRenderingCore
                                   │             │
                                   ▼             ▼
                             2D Renderer     3D Metal Renderer
                                   │             │
                                   ▼             ▼
                          Plane Calculator  Solid Calculator
                                   \             /
                                    \           /
                                     ▼         ▼
                                 Notebook Calculator
                                         │
                                         ▼
                         Modeling / Music / Data extensions
```

The foundational pipeline produces reliable mathematical artifacts and
samples. The product layers decide how users create, combine and present them.
