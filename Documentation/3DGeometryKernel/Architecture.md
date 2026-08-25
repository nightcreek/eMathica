# eMathica 3D Geometry Kernel — Architecture Proposal

> **Superseded:** This 3D-first proposal is retained as historical design
> evidence. New implementation work must follow the canonical
> [Mathematical Geometry & Sampling Architecture](../GeometryKernel/Architecture.md).

> Status: Phase 1 design proposal  
> Scope: architecture and future API design only; no production implementation  
> Design snapshot: 2026-07-27  
> Companion research: [OpenSourceResearch.md](./OpenSourceResearch.md)

## 1. Decision

eMathica should have an independent 3D geometry kernel.

eMathica's product identity is a **mathematical art and visualization
environment**. It should therefore learn aggressively from modeling software:
non-destructive operation history, object/data separation, transform
hierarchies, instancing, dirty propagation, evaluated scene snapshots,
animation, and responsive viewports. The boundary is not “do not learn from
Blender or FreeCAD”; it is “do not make editable meshes, B-Rep solids, or CAD
manufacturing semantics the mathematical source of truth.”

The kernel should be a small, Swift-native mathematical layer whose
authoritative data is made of `Expr`, typed geometry definitions, stable object
references, domains, assumptions, and dependency provenance. Meshes and GPU
buffers are derived products. Those derived products must nevertheless be
designed for continuous, low-latency regeneration and real-time display.

The core flow is:

```text
MathInput
    ↓ semantic lowering
Expr / object reference
    ↓ typed construction command
GeometryDefinition3D
    ↓ dependency evaluation
EvaluatedGeometry3D
    ↓ sampling
RenderablePrimitive3D
    ↓ buffer preparation
GeometryBuffer3D
    ↓ revisioned publication
Real-time scene snapshot
    ↓ frame loop
Metal renderer
```

This design deliberately does not import a CAD kernel, expose a mesh editor, or
bind geometry objects to SwiftUI, RealityKit, SceneKit, a workspace, or a
notebook.

### 1.1 Architecture rules

1. Mathematical definitions are authoritative; meshes are caches.
2. Exact and symbolic `Expr` values remain intact until numeric evaluation is
   explicitly requested.
3. Geometry construction, dependency evaluation, sampling, and rendering are
   separate packages.
4. Dependencies are data, not evaluator closures or implicit object pointers.
5. Evaluation is deterministic for a fixed definition, dependency revision,
   environment, assumptions, and policy.
6. A command computes a typed result; only an application adapter mutates a
   document or notebook.
7. Undefined, conditional, unsupported, and missing-input results are explicit
   states, not `nil`, zero vectors, empty meshes, or crashes.
8. CPU mathematical evaluation uses exact values or `Double`; conversion to
   `Float` happens only at the GPU-buffer boundary.
9. Coordinate-system conversion is explicit.
10. The first implementation is intentionally smaller than GeoGebra, OCCT,
    FreeCAD, VTK, or Blender.
11. Real-time feedback is a first-class product requirement: the render loop
    never waits for CAS, graph recomputation, or high-quality tessellation.
12. Editing quality and final/export quality share mathematical definitions but
    may use different sampling budgets.
13. Appearance, time, instances, and scene transforms are first-class
    mathematical-art inputs, while remaining separate from geometry truth.

### 1.2 Non-goals

- boundary-representation solids
- boolean solid modeling
- general-purpose mesh editing, sculpting, UV editing, or DCC material-node
  authoring
- CAD tolerancing, healing, manufacturing data, or constraint solving
- a general scene authoring database
- kernel ownership of UI selection, inspector, gesture, or camera state
- a second symbolic algebra engine inside the geometry package
- GPU-first evaluation before a deterministic CPU reference exists

The non-goals do not exclude a focused mathematical-art appearance system,
real-time camera controls in the application, GPU procedural effects, or
non-destructive typed geometry operations.

---

## 2. Current eMathica architecture audit

This proposal is based on the current source tree rather than only the desired
diagram.

### 2.1 Existing assets to reuse

| Existing component | Current fact | 3D-kernel implication |
| --- | --- | --- |
| `EMathicaMathCore/Expression/Expr.swift` | `Expr` already represents exact integers/rationals, decimal text, real values, symbols, functions, equations, tuples, vectors, matrices, assignments, and definitions | Geometry coordinates and equations should use `Expr`; do not introduce a string expression format |
| `EvaluationEnvironment` and `ExprEvaluator` | symbolic expressions can be evaluated against an environment | Geometry evaluation should adapt this mechanism rather than own a new variable table |
| `CASEvaluator` | distinguishes exact, approximate, unevaluated, and conditional results | Geometry should preserve the same distinction |
| `CASOperationDispatcher` | accepts structured CAS requests | Geometry-to-CAS integration should construct requests, never parse UI text |
| `CommandKit` | owns generic command identifiers, semantic values, context, backend protocols, results, and application-neutral effects | 3D commands should be a thin typed backend over lowered semantics |
| `WorkspaceState.dispatch` | delegates to a module command handler and then applies document commands and workspace effects | Geometry commands must not directly mutate `WorkspaceState` |
| `GeometryDependencyServiceProtocol` | allows a module-specific dependency recomputation service | A 3D adapter can integrate without teaching the kernel about the workspace |
| `SpaceMath3D.swift` | contains numeric `WorldPoint3D`, numeric `Vector3D`, and `SpaceCameraState` | Camera/projection utilities can be adapted, but they are not a symbolic geometry model |
| `MathObject` / `GeometryDefinition` | already carry identity, display metadata, some geometry fields, and dependency metadata | The application layer needs a typed 3D artifact bridge; the new core should not enlarge this mixed app model |

### 2.2 Gaps and conflicts

#### `DependencyGraph` is not yet an implementation

The current `DependencyGraph` type is an empty value shell. The plane module
performs dependency recomputation by scanning objects and switching over a
fixed set of 2D dependency cases. That approach is serviceable for the current
surface but does not provide a reusable, typed, cycle-checked 3D DAG.

The 3D kernel therefore needs its own generic graph implementation with:

- forward edges: derived object → direct inputs
- reverse edges: input → direct dependents
- cycle detection
- affected-closure calculation
- deterministic topological ordering
- revision-based cache invalidation
- explicit missing-dependency state

This graph should remain package-local until its abstraction has proved useful
enough to unify with the existing 2D path.

#### `Vector3D` already exists

`SpaceMath3D.swift` already declares a public numeric `Vector3D`. The requested
kernel type is different: its components must be symbolic `Expr` values.
Importing both modules could therefore make unqualified `Vector3D` ambiguous.

Phase 2 should use the requested public name in the new package:

```swift
EMathicaGeometry3DCore.Vector3D
```

and keep the existing type untouched during the first coding batch. A later,
separate compatibility change may rename the existing rendering/view value to
`WorldVector3D` or `NumericVector3D`, with a deprecation window. A broad rename
must not be hidden inside geometry-kernel implementation.

#### Existing `MathObject` is not the new kernel protocol

The current application `MathObject` combines expression, document position,
style, graph metadata, geometry metadata, and dependency state. Reusing it as
the kernel object would bind a mathematical package to workspace and
presentation concepts.

The kernel should instead own `GeometryObject3D` and
`GeometryObjectRecord3D`. An app adapter may project a record into a
`MathObject`, or a future document schema may store the typed artifact
directly.

#### Current command artifacts are too weak for typed persistence

`CommandResult.Payload.createdObjects` currently carries generic object
metadata, not a versioned typed geometry payload. That is enough to describe an
output but not enough to reconstruct `Line3D`, `Surface3D`, or dependency
provenance without lossy strings.

Before workspace integration, `CommandKit` should gain an application-neutral,
versioned artifact envelope. This is a small cross-package prerequisite, not a
reason for `CommandKit` to import the geometry package.

#### Current equation solving is not a general 3D intersection engine

The current solver covers a bounded set of primarily univariate cases. It
cannot be treated as proof that arbitrary systems, implicit intersections, or
surface-surface intersections are available.

Intersection commands must advertise capabilities. Analytic cases can be
implemented individually; general symbolic systems and numerical continuation
belong to later milestones.

---

## 3. Package architecture

### 3.1 Package graph

```text
                         EMathicaMathCore
                           ↑           ↑
                           │           │
          EMathicaGeometry3DCore       CommandKit
                    ↑                  ↑
                    ├──────────┐       │
                    │          └───────┤
                    │                  │
      EMathicaGeometry3DSampling   EMathicaGeometry3DCommands
                    ↑
                    │
      EMathicaGeometry3DRendering
                    ↑
                    │
       EMathicaGeometry3DRealtime

      EMathicaGeometry3DKit
        └─ umbrella exports only

Application-owned adapters:
  SpaceGeometry3DAdapter
  NotebookGeometry3DAdapter
  Optional RealityKitGeometry3DAdapter
```

### 3.2 Package responsibilities

#### `EMathicaGeometry3DCore`

Depends on `EMathicaMathCore` only.

Owns:

- symbolic geometry values
- object identifiers and references
- geometry definitions and provenance
- domains and transformations
- evaluation context and result types
- geometry invariants
- dependency graph and evaluation plan
- geometry-to-`Expr` builders
- persistence schema for kernel records

Does not own:

- triangle meshes
- Metal types
- commands
- document mutation
- camera state
- styles or UI

#### `EMathicaGeometry3DSampling`

Depends on `EMathicaGeometry3DCore`.

Owns:

- sampling requests and budgets
- spatial bounds
- curve subdivision
- parametric surface tessellation
- implicit scalar-field sampling
- marching-cubes extraction
- normal generation
- cancellation and progress
- sampled primitive validation

It has no Metal dependency. A deterministic CPU implementation is the
reference behavior.

#### `EMathicaGeometry3DRendering`

Depends on `EMathicaGeometry3DSampling`.

Owns:

- conversion from sampled primitives to GPU buffers
- Metal vertex/index layouts
- pipeline states and shader interfaces
- render snapshots
- draw ordering, depth, clipping, and picking IDs
- buffer lifetime and frame synchronization
- camera and coordinate-convention adapters

It does not evaluate `Expr`, solve equations, or mutate geometry records.

#### `EMathicaGeometry3DRealtime`

Depends on Core, Sampling, and Rendering.

Owns:

- dirty-set coalescing and revision fences
- coarse-first, refine-later sampling schedules
- cancellation and stale-result suppression
- immutable evaluated-scene publication
- render instances and transform hierarchy
- appearance/uniform snapshots
- frame-time and latency instrumentation
- selection/picking result mapping back to stable object IDs

It coordinates asynchronous work but does not own document truth, parse
commands, or expose SwiftUI views. This package is the mathematical equivalent
of a modeling application's evaluated viewport runtime.

#### `EMathicaGeometry3DCommands`

Depends on `EMathicaGeometry3DCore` and `CommandKit`.

Owns:

- typed 3D command operations
- validation of `CommandSemanticValue`
- conversion from tuples, expressions, and references
- availability diagnostics
- calls to core construction/evaluation services
- encoding typed geometry artifacts into command results

It does not import a workspace, notebook, SwiftUI, Metal, or RealityKit.

#### `EMathicaGeometry3DKit`

An umbrella product for clients that want the whole feature set. It should
contain no behavior that creates coupling between the five layers.

### 3.3 Dependency constraints

The package manifest and CI should enforce:

- Core must not import Sampling, Rendering, Commands, Metal, RealityKit,
  SceneKit, SwiftUI, or an app target.
- Sampling must not import Rendering, CommandKit, or a workspace.
- Rendering may not call CAS or traverse the dependency graph.
- Realtime may consume immutable Core evaluations and Sampling/Rendering
  products, but may not mutate the document store.
- Commands may not import Rendering or mutate a document.
- Application adapters may depend downward on packages; packages never depend
  upward on adapters.

### 3.4 Modeling-software patterns to adopt

The following concepts should be treated as deliberate design inputs:

| Modeling-software pattern | eMathica adaptation |
| --- | --- |
| object/data separation | a scene instance references a mathematical object and reusable render resources |
| non-destructive modifier/history stack | typed `GeometryDefinition3D` operations create derived records and DAG edges |
| dependency-graph dirty tagging | recompute only affected objects and publish by revision |
| evaluated scene | immutable `GeometrySceneSnapshot3D` distinct from editable definitions |
| linked duplicates/instances | many transforms/appearances may share one sampled geometry buffer |
| viewport vs final render | interactive and export sampling profiles share the same source definition |
| transform hierarchy | rendering relationship only; never a substitute for mathematical dependency |
| animation channels | application/runtime supplies time and parameter values to evaluation context |
| materials and attribute fields | focused appearance model driven by constants or mathematical scalar/vector fields |

This is a non-destructive mathematical modeling workflow. It is closer to
“equation and operator graph → evaluated scene” than to either “equation →
static plot” or “editable mesh → final asset.”

---

## 4. Representation model

The kernel uses four distinct representations.

| Stage | Example | Authority | Lifetime |
| --- | --- | --- | --- |
| symbolic definition | `Line(A, B)`, `x²+y²+z²=1` | authoritative | persisted |
| evaluated geometry | numeric point, normalized plane coefficients, parameter evaluator | derived but semantically meaningful | cached by revisions |
| sampled primitive | polyline or triangle mesh | derived approximation | cancellable cache |
| GPU buffer | packed `Float` vertices and indices | rendering implementation detail | frame/resource lifetime |

No reverse conversion from mesh to mathematical definition is promised.

### 4.1 Scalar policy

- Store exact and symbolic components as `Expr`.
- Keep user decimal literals as their existing exact decimal representation;
  do not guess rational values.
- Evaluate to `Double` only with an explicit environment and policy.
- Reject non-finite numeric values before sampling or buffer creation.
- Convert to `Float` at the renderer boundary, with overflow diagnostics.

### 4.2 Coordinate policy

The mathematical core uses a right-handed Cartesian `(x, y, z)` coordinate
space and does not assign a semantic “up” direction.

Presentation adapters declare a conversion:

```swift
public struct CoordinateConvention3D: Sendable, Hashable, Codable {
    public var handedness: Handedness
    public var verticalAxis: Axis3D
    public var unitScale: Double
}
```

The recommended eMathica presentation default is right-handed, Z-up. The
existing `SpaceCameraState` is Y-up with a `-Z` forward convention, so its
adapter must apply an explicit axis permutation. A silent reinterpretation is
not allowed.

---

## 5. Core data model

All declarations below are API sketches, not production code.

### 5.1 Identity and references

```swift
public struct GeometryObjectID: Hashable, Codable, Sendable {
    public let rawValue: UUID
}

public struct GeometryObjectReference<Value>: Hashable, Codable, Sendable {
    public let id: GeometryObjectID
}
```

Typed references are useful inside construction APIs. Persistence may encode
only the ID and validate the expected kind during decoding/evaluation.

### 5.2 `Point3D`

```swift
public struct Point3D: Hashable, Codable, Sendable {
    public var x: Expr
    public var y: Expr
    public var z: Expr

    public func evaluated(
        in context: GeometryEvaluationContext
    ) -> GeometryEvaluationResult<EvaluatedPoint3D>
}

public struct EvaluatedPoint3D: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double
}
```

`Point3D(x: .symbol(Symbol(name: "a")), y: .integer(2), z: ...)` is a valid
definition even when `a` is not currently bound. Missing bindings produce an
unevaluated or missing-symbol diagnostic, not `(0, 2, ...)`.

### 5.3 `Vector3D`

```swift
public struct Vector3D: Hashable, Codable, Sendable {
    public var x: Expr
    public var y: Expr
    public var z: Expr

    public static func + (lhs: Self, rhs: Self) -> Self
    public static func - (lhs: Self, rhs: Self) -> Self
    public func dot(_ other: Self) -> Expr
    public func cross(_ other: Self) -> Self
    public var squaredNorm: Expr { get }
    public var norm: Expr { get }
    public func normalized() -> ConditionalGeometryValue<Self>
}
```

Addition, subtraction, dot product, cross product, and norm build `Expr`
trees. `normalized()` carries the condition `norm != 0`; it must not silently
produce a zero vector when the condition is false or unknown.

### 5.4 `Line3D`

```swift
public struct Line3D: Hashable, Codable, Sendable {
    public var point: Point3D
    public var direction: Vector3D
}
```

Meaning:

```text
r(t) = point + t · direction
```

Invariant: `direction` is provably or numerically nonzero. If nonzero status is
unknown, the result is conditional. A factory such as `line(through:and:)`
constructs `direction = B - A` and preserves the `A != B` condition.

The infinite line has no sampling length. A `SamplingBounds3D` request clips it
to a finite render interval.

### 5.5 `Plane3D`

```swift
public struct Plane3D: Hashable, Codable, Sendable {
    public var a: Expr
    public var b: Expr
    public var c: Expr
    public var d: Expr

    public var normal: Vector3D { get }
    public func equation(
        x: Expr = .symbol(Symbol(name: "x", role: .variable)),
        y: Expr = .symbol(Symbol(name: "y", role: .variable)),
        z: Expr = .symbol(Symbol(name: "z", role: .variable))
    ) -> Expr
}
```

Meaning:

```text
a·x + b·y + c·z + d = 0
```

Invariant: `(a, b, c) != (0, 0, 0)`.

Normalization is optional and must declare its purpose. Symbolic equality
should not depend on floating normalization. Canonicalization may remove a
known common exact scalar factor, but it must preserve conditions and must not
guess signs for unevaluated expressions.

### 5.6 `Sphere`

```swift
public struct Sphere: Hashable, Codable, Sendable {
    public var center: Point3D
    public var radius: Expr
}
```

Meaning:

```text
(x-a)² + (y-b)² + (z-c)² = r²
```

The constructor should distinguish:

- `r > 0`: regular sphere
- `r = 0`: degenerate point sphere, if the calling policy permits it
- `r < 0`: undefined over real geometry
- unknown sign: conditional result

### 5.7 `Curve3D`

```swift
public struct ParameterDomain1D: Hashable, Codable, Sendable {
    public var lower: Expr?
    public var upper: Expr?
    public var lowerClosure: BoundaryClosure
    public var upperClosure: BoundaryClosure
}

public struct ParametricCurve3D: Hashable, Codable, Sendable {
    public var parameter: Symbol
    public var x: Expr
    public var y: Expr
    public var z: Expr
    public var domain: ParameterDomain1D
}

public enum Curve3D: Hashable, Codable, Sendable {
    case parametric(ParametricCurve3D)
    case bezier(controlPoints: [Point3D], domain: ParameterDomain1D)
}
```

Circle and helix constructors may lower to parametric expressions. Bezier
curves should retain control points and kind for stable editing/provenance even
if evaluation uses an exact polynomial expression.

An unbounded domain is mathematically valid. Rendering it requires explicit
sampling bounds or a parameter window.

### 5.8 `Surface3D`

```swift
public struct ParameterDomain2D: Hashable, Codable, Sendable {
    public var u: ParameterDomain1D
    public var v: ParameterDomain1D
}

public struct ParametricSurface3D: Hashable, Codable, Sendable {
    public var u: Symbol
    public var v: Symbol
    public var x: Expr
    public var y: Expr
    public var z: Expr
    public var domain: ParameterDomain2D
}

public struct ImplicitSurface3D: Hashable, Codable, Sendable {
    public var x: Symbol
    public var y: Symbol
    public var z: Symbol
    public var field: Expr
    public var isoValue: Expr
}

public enum Surface3D: Hashable, Codable, Sendable {
    case parametric(ParametricSurface3D)
    case implicit(ImplicitSurface3D)
}
```

The finite sampling box is intentionally absent from
`ImplicitSurface3D`. The equation defines the mathematical surface; bounds,
resolution, and triangle budget belong to a sampling request.

### 5.9 Transform

```swift
public enum Transform3D: Hashable, Codable, Sendable {
    case translation(Vector3D)
    case rotation(axis: Line3D, angle: Expr)
    case scaling(center: Point3D, factors: Vector3D)
    case affine(MatrixExpr)
    case composition([Transform3D])
}
```

Transforms should remain symbolic where possible. Projective transforms are
out of the initial scope unless a mathematical feature needs them. The
`affine` constructor validates that the existing MathCore `MatrixExpr` is 4×4
and has affine last-row semantics; it does not accept arbitrary matrix shapes.

### 5.10 Closed value enum and open behavior protocol

A protocol is useful to describe common behavior, but a closed enum is better
for exhaustive persistence and command dispatch.

```swift
public protocol GeometryObject3D: Sendable {
    static var kind: GeometryKind3D { get }
    var expressions: [Expr] { get }
    func validate(
        in context: GeometryValidationContext
    ) -> GeometryValidationResult
}

public enum GeometryValue3D: Hashable, Codable, Sendable {
    case point(Point3D)
    case vector(Vector3D)
    case line(Line3D)
    case plane(Plane3D)
    case sphere(Sphere)
    case curve(Curve3D)
    case surface(Surface3D)
}
```

This avoids a class hierarchy while keeping generic algorithms possible.

---

## 6. Definitions, records, and provenance

A geometry value and a construction recipe are different concepts. A line
that was entered as `r(t)=...` and a line defined by `Line(A,B)` can evaluate
to the same value while having different dependencies and edit behavior.

### 6.1 Definition

```swift
public enum GeometryDefinition3D: Hashable, Codable, Sendable {
    case literal(GeometryValue3D)

    case lineThroughPoints(
        GeometryObjectID,
        GeometryObjectID
    )
    case planeThroughPoints(
        GeometryObjectID,
        GeometryObjectID,
        GeometryObjectID
    )
    case sphereByCenterAndRadius(
        center: GeometryObjectID,
        radius: Expr
    )
    case transformed(
        source: GeometryObjectID,
        transform: Transform3D
    )
    case intersection(
        lhs: GeometryObjectID,
        rhs: GeometryObjectID,
        selector: IntersectionSelector3D?
    )

    public var objectDependencies: Set<GeometryObjectID> { get }
    public var symbolDependencies: Set<Symbol> { get }
}
```

Dependencies are derived from the definition and its expressions. They are not
stored as a second manually maintained list that can drift.

### 6.2 Record

```swift
public struct GeometryObjectRecord3D: Hashable, Codable, Sendable {
    public var id: GeometryObjectID
    public var name: String?
    public var definition: GeometryDefinition3D
    public var provenance: GeometryProvenance
    public var revision: UInt64
}
```

`name` is optional document metadata, not mathematical identity. Style,
visibility, selection, and cell layout remain outside the core record.

### 6.3 Provenance

```swift
public struct GeometryProvenance: Hashable, Codable, Sendable {
    public var origin: Origin
    public var sourceCommand: String?
    public var sourceCellID: UUID?
    public var createdAtSchemaVersion: Int
}
```

Provenance supports inspection and notebook history. It does not replace the
dependency graph.

---

## 7. Evaluation model

### 7.1 Context

```swift
public struct GeometryEvaluationContext: Sendable {
    public var environment: EvaluationEnvironment
    public var assumptions: AssumptionSet
    public var objectResolver: any GeometryObjectResolving
    public var numericPolicy: NumericEvaluationPolicy
    public var contextRevision: UInt64
    public var time: Expr?
}
```

Time is an input variable. This allows animation without making frame number or
render state authoritative.

### 7.2 Result

```swift
public enum GeometryEvaluationResult<Value: Sendable>: Sendable {
    case defined(Value, evidence: GeometryEvidence)
    case conditional(
        Value,
        conditions: [Expr],
        evidence: GeometryEvidence
    )
    case unevaluated(
        residual: GeometryResidual,
        diagnostics: [GeometryDiagnostic]
    )
    case undefined([GeometryDiagnostic])
    case missingDependency(
        ids: Set<GeometryObjectID>,
        diagnostics: [GeometryDiagnostic]
    )
    case unsupported(
        capability: GeometryCapability,
        diagnostics: [GeometryDiagnostic]
    )
}
```

Important distinctions:

- `undefined`: the construction is mathematically invalid under known facts.
- `conditional`: valid if explicit conditions hold.
- `unevaluated`: the definition is meaningful but current bindings are
  insufficient.
- `missingDependency`: an object reference cannot be resolved.
- `unsupported`: the requested mathematics is outside implemented capability.

### 7.3 Evaluated values

```swift
public enum EvaluatedGeometry3D: Sendable {
    case point(EvaluatedPoint3D)
    case vector(EvaluatedVector3D)
    case line(EvaluatedLine3D)
    case plane(EvaluatedPlane3D)
    case sphere(EvaluatedSphere)
    case curve(EvaluatedParametricCurve3D)
    case surface(EvaluatedSurface3D)
}
```

Evaluated curves and surfaces may contain safe evaluator handles built from
immutable expressions and an environment snapshot. Such handles are runtime
caches; they are never encoded in a document.

### 7.4 Invariants

Validation occurs at two levels:

1. Symbolic validation determines facts that can be proved or records
   conditions.
2. Numeric validation rechecks finite values, degeneracy, and tolerances at the
   requested evaluation point.

A tolerance is part of `NumericEvaluationPolicy`; it must not enter exact
symbolic equality.

---

## 8. Dependency system

### 8.1 Three graphs, not one

eMathica should distinguish:

1. **Mathematical dependency DAG** — which geometry definitions depend on
   which objects or symbols.
2. **Notebook provenance graph** — which cell or command produced an object.
3. **Render scene graph** — transform/group hierarchy for presentation.

They may share IDs, but an edge in one graph does not imply an edge in another.
This prevents Blender-style scene parenting or notebook order from becoming
mathematical truth.

### 8.2 Graph data

```swift
public struct GeometryDependencyGraph3D: Sendable {
    // derived object -> direct object inputs
    private var inputs: [GeometryObjectID: Set<GeometryObjectID>]

    // input object -> direct derived objects
    private var dependents: [GeometryObjectID: Set<GeometryObjectID>]

    // symbol -> objects whose definitions mention it
    private var symbolDependents: [Symbol: Set<GeometryObjectID>]
}
```

The graph does not contain object values or evaluator closures.

### 8.3 Transactional update algorithm

For a transaction that adds, edits, or deletes records:

1. Decode and validate every changed definition.
2. Derive object and symbol dependencies.
3. Verify referenced kinds when resolvable.
4. Apply proposed edges to a temporary graph.
5. Reject cycles with a diagnostic path such as `A → L → T → A`.
6. Find the affected closure through reverse edges.
7. Topologically order affected records; use stable ID ordering to break ties.
8. Evaluate each record once using new upstream snapshots.
9. Atomically publish records, graph, evaluations, and diagnostics.
10. Schedule sampling only for render-visible changed evaluations.
11. Tag sampling work with the published object revision.
12. Discard any result whose revision is no longer current.

This is the useful part of GeoGebra/FreeCAD dynamic recomputation without their
large mutable object systems.

### 8.4 Example

```text
A = (1, 2, 3)      B = (4, 5, 6)
       \             /
        \           /
          L = Line(A, B)
                  |
                  |
          P = Plane(L, C)
```

Changing `A` affects `{A, L, P}`. `B` and `C` are read, but not reevaluated.
The update order is `A`, `L`, `P`. Sampling for the old `L` or `P` revision is
cancelled or ignored.

### 8.5 Cache key

An evaluated-object cache key should include:

```text
definition revision
+ ordered direct-dependency revisions
+ evaluation-context revision
+ assumption revision
+ numeric-policy identifier
```

A sampling cache key additionally includes bounds, quality, error tolerance,
normal policy, and sampler version.

### 8.6 Delete and missing-input policy

Deleting an input should not erase the derived object’s construction recipe.
The default behavior is:

```text
definition retained
→ state becomes missingDependency
→ UI may offer restore, rebind, detach, or cascade-delete
```

Cascade deletion is an explicit application action. Detach replaces a derived
definition with a literal snapshot only after the user asks for that semantic
change.

### 8.7 Concurrency

The store/evaluator can be isolated behind an actor:

```swift
public actor GeometryStore3D {
    public func apply(
        _ transaction: GeometryTransaction3D,
        context: GeometryEvaluationContext
    ) async -> GeometryTransactionResult3D
}
```

The actor serializes graph publication. Evaluation of independent nodes at the
same topological level may run in a task group after all inputs are immutable
snapshots. Sampling is separately cancellable and never blocks graph mutation.

---

## 9. CAS integration

### 9.1 Ownership boundary

The geometry kernel knows geometric meaning. The CAS owns algebra.

```text
Geometry operation
    ↓ constructs
Expr / CASOperationRequest
    ↓
EMathicaMathCore CAS
    ↓
exact / approximate / conditional / unevaluated result
    ↓ interpreted as
GeometryEvaluationResult
```

The kernel may directly build algebraically exact expressions such as:

```text
P - Q
dot(v, w)
cross(v, w)
sqrt(dot(v, v))
(x-a)² + (y-b)² + (z-c)² - r²
```

It must not implement a competing simplifier, parser, polynomial engine, or
equation solver.

### 9.2 Geometry expression service

```swift
public protocol GeometryExpressionBuilding: Sendable {
    func displacement(from: Point3D, to: Point3D) -> Vector3D
    func squaredDistance(_ lhs: Point3D, _ rhs: Point3D) -> Expr
    func distance(_ lhs: Point3D, _ rhs: Point3D) -> Expr
    func dot(_ lhs: Vector3D, _ rhs: Vector3D) -> Expr
    func cross(_ lhs: Vector3D, _ rhs: Vector3D) -> Vector3D
    func angle(_ lhs: Vector3D, _ rhs: Vector3D)
        -> ConditionalGeometryValue<Expr>
}
```

The returned expressions can then be simplified or numerically evaluated by
MathCore.

### 9.3 Differentiation

Parametric curve tangents and parametric surface partial derivatives should be
requested from the CAS:

```text
curve tangent       = ∂r/∂t
surface tangent_u   = ∂r/∂u
surface tangent_v   = ∂r/∂v
surface normal      = tangent_u × tangent_v
implicit normal     = ∇F
```

The geometry layer attaches domain and degeneracy conditions. If symbolic
differentiation is unsupported, a sampler may use a declared numeric finite
difference fallback; the result must record that evidence.

### 9.4 Intersections

Use specialized exact algorithms before a general solver:

- line–plane
- plane–plane
- line–sphere
- sphere–sphere classification
- three-plane point, line, coincident, or inconsistent classification

Each result is an intersection set, not always a single point:

```swift
public enum IntersectionResult3D: Sendable {
    case empty
    case finite([GeometryValue3D])
    case coincident(GeometryValue3D)
    case conditional(
        alternatives: [ConditionalIntersection3D]
    )
    case unevaluated(Expr)
    case unsupported(GeometryCapability)
}
```

General implicit curve/surface and surface/surface intersections require
multivariate systems plus numerical tracing. They belong to Phase 4 and must
remain `unsupported` until those capabilities exist.

---

## 10. Command integration

### 10.1 Decision

A geometry command should produce a typed geometry artifact and an
application-neutral command result. It should not directly insert an object
and should not use `WorkspaceEffect` as persistence.

```text
MathInput / keyboard / notebook
    ↓ lowered Expr + references
CommandContext + Geometry3DCommandOperation
    ↓
EMathicaGeometry3DCommands
    ↓ validates and constructs
CommandResult(versioned geometry artifact)
    ↓
Workspace or Notebook adapter
    ↓
DocumentCommand / cell-output transaction
```

`WorkspaceEffect` remains suitable for transient behavior such as focus,
selection, toast, camera framing, or presenting diagnostics. Creation and
replacement of mathematical objects must be document commands or equivalent
notebook transactions so they participate in undo, persistence, collaboration,
and recomputation.

### 10.2 Typed operation

The existing coarse command families can remain stable. A 3D backend receives
a typed operation:

```swift
public enum Geometry3DCommandOperation: Sendable {
    case constructPoint3D(x: Expr, y: Expr, z: Expr)
    case constructVector3D(x: Expr, y: Expr, z: Expr)
    case constructLine3D(
        point: GeometryObjectID,
        pointOrDirection: LineSecondOperand
    )
    case constructPlane(PlaneConstructionInput)
    case constructSphere(center: GeometryObjectID, radius: Expr)
    case intersect(GeometryObjectID, GeometryObjectID)
    case distance(GeometryOperand3D, GeometryOperand3D)
    case angle(GeometryOperand3D, GeometryOperand3D)
    case transform(GeometryObjectID, Transform3D)
}
```

UI labels such as `constructPoint3D` may map to a stable
`geometry.construct` command family plus the typed operation. The kernel does
not parse the label or raw source text.

`CommandSemanticValue.expression(.tuple(...))` can represent literal
coordinates. `.reference(...)` represents existing objects. The command
adapter validates arity and expected geometry kind.

### 10.3 Availability

Availability is structured:

```swift
public enum Geometry3DCommandAvailability: Sendable {
    case available
    case invalidSelection(expected: [GeometryKind3D], actual: [GeometryKind3D])
    case missingCapability(GeometryCapability)
    case unresolvedReference(GeometryObjectID)
    case invalidArguments([GeometryDiagnostic])
    case backendUnavailable
}
```

Suggestion surfaces may ask for availability. They do not execute or mutate
objects until explicit confirmation.

### 10.4 Versioned artifact envelope

Proposed small `CommandKit` extension:

```swift
public struct EncodedCommandArtifact: Sendable {
    public var id: UUID
    public var kind: String
    public var schemaID: String
    public var schemaVersion: Int
    public var payload: Data
}
```

`CommandResult.Payload` can add:

```swift
case artifacts([EncodedCommandArtifact])
```

The geometry command package encodes
`GeometryObjectRecord3D`. The app adapter recognizes the schema and creates a
document or notebook transaction.

This envelope prevents a package cycle:

- `CommandKit` knows bytes and schema identity.
- `EMathicaGeometry3DCommands` knows the geometry schema.
- the application knows how to persist it.

String metadata must not be used as a hidden serialization channel.

### 10.5 Command semantics table

| Command | Core result | CAS involvement | Application action |
| --- | --- | --- | --- |
| construct point/vector | literal record | validate/evaluate expressions | insert record |
| construct line/plane/sphere | derived or literal record | conditions/simplification | insert record |
| distance/angle | `Expr` result | simplify/evaluate | create formula result or notebook output |
| intersect | intersection set or unsupported result | solve/simplify when supported | insert zero, one, or multiple named results transactionally |
| transform | new derived record by default | symbolic expression transform | insert new record |

---

## 11. Notebook integration

### 11.1 Cell outputs

A notebook cell should emit typed artifacts:

```swift
public enum NotebookOutputArtifact {
    case expression(Expr)
    case geometry3D(GeometryObjectRecord3D)
    case geometryCollection3D([GeometryObjectRecord3D])
    case diagnostic([GeometryDiagnostic])
}
```

The persisted form should use stable schema identifiers rather than depending
on Swift enum mangling.

### 11.2 History model

This sequence:

```text
Cell 1: cube or sphere primitive
Cell 2: transform(Cell 1 output)
Cell 3: intersect(Cell 2 output, plane)
```

forms a branching mathematical DAG. By default:

- a transform creates a new object;
- the source remains available;
- a cell edit proposes an atomic graph transaction;
- downstream cells reevaluate in topological order;
- undo restores both records and edges;
- the visually “latest” object is a notebook presentation choice, not kernel
  truth.

This adopts FreeCAD’s explicit parametric lineage while rejecting single-body
or single-tip semantics.

### 11.3 Stable references and names

Cells and definitions reference object IDs. Names are resolved to IDs by the
notebook/document layer at command-lowering time. Renaming an object therefore
does not rewrite every mathematical definition.

### 11.4 Failure behavior

If an edited cell makes a construction undefined:

- retain its typed definition;
- publish the diagnostic state;
- mark downstream objects conditional, undefined, or blocked as appropriate;
- do not substitute their last good values as if current;
- an application may visually retain the last render snapshot only when it is
  clearly marked stale.

---

## 12. Sampling architecture

### 12.1 Requests

```swift
public struct GeometrySamplingRequest3D: Sendable {
    public var bounds: SamplingBounds3D
    public var quality: SamplingQuality3D
    public var maximumError: Double
    public var maximumVertices: Int
    public var maximumTriangles: Int
    public var normalPolicy: NormalPolicy3D
    public var cameraMetric: CameraMetric3D?
    public var objectRevision: UInt64
}
```

Bounds and budgets are mandatory for unbounded or implicit geometry. Invalid
budgets fail before allocating large buffers.

### 12.2 Output

```swift
public enum RenderablePrimitive3D: Sendable {
    case pointSet(PointSet3D)
    case polyline(Polyline3D)
    case triangleMesh(TriangleMesh3D)
}

public struct TriangleMesh3D: Sendable {
    public var positions: [SIMD3<Double>]
    public var normals: [SIMD3<Double>]?
    public var indices: [UInt32]
    public var sourceRevision: UInt64
    public var diagnostics: [SamplingDiagnostic]
}
```

Colors, materials, selection state, and labels are render attributes, not
mathematical geometry.

### 12.3 Per-object strategies

| Object | Sampling strategy |
| --- | --- |
| point | one evaluated point; no tessellation |
| vector | line segment plus optional renderer-owned arrow glyph |
| infinite line | analytic clipping against request bounds |
| plane | analytic clipping polygon against request bounds |
| sphere | parametric/adaptive tessellation initially; implicit path also testable |
| parametric curve | adaptive subdivision using chord error and optional curvature |
| Bezier curve | de Casteljau subdivision with error bound |
| parametric surface | adaptive UV subdivision with position/normal error |
| implicit surface | bounded scalar grid followed by marching cubes |

### 12.4 Implicit surface pipeline

```text
ImplicitSurface3D: F(x,y,z) = iso
    ↓ bind environment and validate finite bounds
ScalarFieldSampler3D
    ↓ structured samples + valid/invalid mask
MarchingCubesSampler3D
    ↓ indexed triangle mesh
NormalGenerator3D
    ↓ gradient normals or geometric fallback
RenderablePrimitive3D.triangleMesh
```

Requirements:

- caller supplies a finite 3D box;
- resolution or error target is explicit;
- invalid/non-finite samples have a policy;
- work observes cancellation;
- output carries object revision;
- vertex/triangle budgets are enforced;
- boundary and ambiguity policy is versioned for reproducibility;
- sampler reports clipped, incomplete, or budget-exceeded output.

Marching cubes is the first deterministic baseline. A flying-edges or GPU
implementation can replace the extractor behind the same contract after
parity, topology, and performance tests.

### 12.5 Normals

Preferred order:

1. CAS-derived exact gradient/partial derivatives, numerically evaluated.
2. Automatic symbolic derivative already available in MathCore.
3. Explicit finite-difference fallback with step policy.
4. Triangle geometric normals as the last rendering fallback.

Zero-gradient or degenerate-parametric points produce diagnostics. They are not
normalized to arbitrary vectors.

### 12.6 Level of detail

LOD is a sampling concern driven by a request. Camera-dependent refinement may
be used for interactive rendering, but exporting or notebook reproducibility
should use camera-independent quality settings.

---

## 13. Apple rendering strategy

### 13.1 Comparison

| Technology | Strength | Limitation for eMathica | Decision |
| --- | --- | --- | --- |
| Metal | explicit GPU buffers, compute, shaders, synchronization, performance control, stable mathematical rendering backend | highest engineering cost; eMathica owns camera, picking, resource lifetime, shaders | primary renderer |
| RealityKit | high-level entity/component scene, Apple-platform integration, spatial/visionOS features, custom meshes including `LowLevelMesh` | scene semantics and platform availability are broader than kernel needs; less direct control than a dedicated Metal path | optional presentation adapter |
| SceneKit | mature scene graph and simple onboarding | Apple documentation now marks it deprecated; unsuitable as the foundation of a new renderer | do not create a new backend |

### 13.2 Renderer architecture

```text
GeometryEvaluationSnapshot
      ↓
GeometrySamplingService
      ↓
RenderablePrimitive3D (Double, platform-neutral)
      ↓
GeometryBufferBuilder3D
      ↓ validation / coordinate map / Float conversion
MetalGeometryBuffer3D
      ↓
MetalGeometryRenderer
      ↓
color + depth + picking attachments
```

The renderer sees immutable, revisioned snapshots. It never reads mutable
geometry records mid-frame.

### 13.3 Buffer model

```swift
public struct GeometryBufferDescriptor3D: Sendable {
    public var positions: ContiguousArray<SIMD3<Float>>
    public var normals: ContiguousArray<SIMD3<Float>>
    public var indices: ContiguousArray<UInt32>
    public var subranges: [GeometryDrawRange3D]
    public var objectRevision: UInt64
}
```

The builder:

- checks all `Double` values are finite and representable;
- applies coordinate convention and unit scale once;
- generates stable per-object picking IDs;
- selects 16- or 32-bit indices when useful;
- retains source revision and bounds.

### 13.4 Frame/resource policy

- Use immutable render snapshots.
- Use double or triple buffering for dynamic resources.
- Replace buffers only at a safe synchronization point.
- Drop stale completed sampling jobs.
- Keep object data separate from material/style data so recoloring does not
  resample geometry.
- Frustum culling and LOD consume evaluated bounds, not raw expressions.
- Large buffer uploads and shader compilation must not occur on the UI thread.

### 13.5 Optional RealityKit adapter

A separate adapter can map `RenderablePrimitive3D` or
`GeometryBufferDescriptor3D` to `MeshResource`/`LowLevelMesh` and attach it to
entities. It is useful for visionOS, rapid spatial integration, or embedding in
an existing RealityKit scene.

RealityKit entity parenting remains presentation state. It must not rewrite
the mathematical dependency DAG.

### 13.6 Primary Apple references

- [Metal Programming Guide](https://developer.apple.com/library/archive/documentation/Miscellaneous/Conceptual/MetalProgrammingGuide/)
- [RealityKit](https://developer.apple.com/documentation/realitykit/)
- [RealityKit `LowLevelMesh`](https://developer.apple.com/documentation/realitykit/lowlevelmesh)
- [SceneKit](https://developer.apple.com/documentation/scenekit/)

### 13.7 Real-time viewport contract

The viewport is not a synchronous tail call after evaluation. It is a
continuously running consumer of the newest complete snapshot:

```text
parameter / timeline / gesture change
        ↓
coalesce changes into a geometry transaction
        ↓
evaluate affected DAG nodes
        ├──────────────→ publish analytic point/line/transform changes
        ↓
schedule coarse sampling with current revision
        ↓
publish coarse immutable scene snapshot
        ↓
schedule adaptive refinement
        ↓
replace buffers only if revision is still current

Metal frame loop
        ↓ every frame
draw latest published snapshot; never await CAS or sampling
```

The runtime should support three work paths:

1. **Immediate analytic path** — points, finite line segments, transforms,
   uniforms, visibility, and appearance changes update without retessellation.
2. **Interactive sampling path** — curves and surfaces receive bounded,
   coarse-first sampling suitable for manipulation and parameter scrubbing.
3. **Final-quality path** — export or settled-state refinement uses
   camera-independent error targets and larger budgets.

Edits are coalesced, but mathematical transactions are not silently skipped.
If revisions `41`, `42`, and `43` arrive while revision `41` is sampling, work
for `41` can be cancelled and only `43` published. Diagnostics still identify
which authoritative definition is current.

### 13.8 Performance profiles and observability

Targets must be stated per supported device class and scene fixture rather
than as universal guarantees. The initial interactive profile should aim for:

- a 60 Hz viewport on the selected baseline Mac/iPad for already-uploaded
  geometry;
- no CAS, dependency traversal, tessellation, allocation-heavy upload, or
  shader compilation on the render thread;
- basic point/line/transform edits visible in the next available snapshot;
- coarse geometry delivered before expensive refinement;
- bounded per-object and per-frame upload work;
- graceful quality reduction rather than an unbounded frame stall.

The runtime records:

- input-to-evaluated-snapshot latency;
- input-to-first-visible-snapshot latency;
- sampling and upload duration;
- cancelled and stale jobs;
- vertex/triangle counts;
- frame CPU/GPU time;
- cache hits and evictions.

Phase acceptance should use fixed mathematical-art scenes and percentile
measurements, not an isolated frames-per-second claim.

### 13.9 Mathematical-art scene and appearance

Geometry remains authoritative, but a mathematical art application also needs
first-class, non-destructive presentation data:

```swift
public struct GeometryInstance3D: Sendable {
    public var instanceID: UUID
    public var geometryID: GeometryObjectID
    public var parentInstanceID: UUID?
    public var transform: EvaluatedTransform3D
    public var appearanceID: UUID
    public var visibility: VisibilityState3D
}

public enum ColorSource3D: Sendable {
    case constant(LinearRGBA)
    case scalarField(
        expression: Expr,
        colorMap: ColorMap3D,
        range: ClosedRange<Double>
    )
    case normalDirection
    case parameter(Symbol)
}
```

The conceptual division is:

| Data | Owner | Can change without resampling? |
| --- | --- | --- |
| equation, curve, surface, dependencies | Core/document | normally no |
| sampled positions/normals/indices | Sampling cache | derived |
| instance transform | Realtime scene | yes, unless mathematically baked |
| color map, opacity, line width, point size | appearance system | usually yes |
| light, camera, background, post-process | renderer/application | yes |

Instancing enables mathematical art such as repeated transformed curves,
lattices, orbit families, and parameter sweeps without duplicating geometry
buffers. Mathematical scalar fields can drive colors and other bounded
appearance parameters. A future GPU evaluator may accelerate approved
expressions, but CPU evaluation remains the reference contract.

---

## 14. Persistence and schema evolution

### 14.1 Persist

- geometry object ID
- schema ID and version
- typed `GeometryDefinition3D`
- `Expr` data
- parameter domains
- object and symbol references
- provenance
- definition revision or document transaction revision

### 14.2 Do not persist as authority

- evaluator closures
- topological order
- reverse dependency indexes
- numeric evaluation caches
- sampled meshes
- GPU buffers
- Metal resource identifiers
- camera-dependent LOD

These can be rebuilt.

### 14.3 Versioning

Recommended schema identity:

```text
org.emathica.geometry3d.object-record
version 1
```

Decoding performs:

1. envelope validation;
2. schema-version migration;
3. `Expr` and definition decoding;
4. dependency derivation;
5. invariant validation;
6. graph reconstruction and cycle check.

Unknown future variants return an unsupported-schema artifact that preserves
the original payload for round-trip safety where practical.

---

## 15. Diagnostics and capability model

Diagnostics should be stable data:

```swift
public struct GeometryDiagnostic: Hashable, Codable, Sendable {
    public var code: GeometryDiagnosticCode
    public var severity: DiagnosticSeverity
    public var messageKey: String
    public var arguments: [String: String]
    public var relatedObjects: [GeometryObjectID]
    public var residualExpression: Expr?
}
```

Example codes:

- `missing_symbol`
- `missing_dependency`
- `dependency_cycle`
- `zero_direction`
- `degenerate_plane`
- `negative_radius`
- `normalization_requires_nonzero`
- `non_finite_evaluation`
- `sampling_bounds_required`
- `sampling_budget_exceeded`
- `intersection_not_supported`
- `cas_capability_unavailable`
- `stale_sampling_result`

User-facing localization belongs above the kernel.

Capabilities are queryable:

```swift
public enum GeometryCapability: Hashable, Codable, Sendable {
    case evaluateBasicObjects
    case sampleParametricCurve
    case sampleParametricSurface
    case sampleImplicitSurface
    case intersect(GeometryKind3D, GeometryKind3D)
    case symbolicGradient
    case numericalIntersectionTracing
}
```

This prevents UI and command suggestions from promising unavailable
operations.

---

## 16. Testing strategy

### 16.1 Core unit tests

- exact `Expr` coordinates survive construction and Codable round trips;
- decimal input such as `0.333333` is not rewritten to `1/3`;
- vector add/subtract/dot/cross identities;
- zero-vector normalization is undefined or conditional;
- line-through-equal-points diagnostics;
- plane zero-normal diagnostics;
- sphere radius sign cases;
- curve/surface symbol scoping and domain validation;
- transform composition order;
- dependency extraction from every definition case;
- cycle paths and stable topological order;
- missing-input definitions retain provenance;
- result-state distinctions survive encoding where applicable.

### 16.2 Property tests

- `v × v = 0`;
- `v · (v × w) = 0` after exact simplification when supported;
- line-through-points contains both source points;
- plane-through-points contains its sources for non-collinear points;
- transforms preserve declared invariants;
- graph order always places dependencies before dependents;
- unrelated nodes do not receive new revisions.

Property tests must respect conditions rather than asserting identities outside
their domains.

### 16.3 Sampling tests

- analytic curves converge under tighter error thresholds;
- output respects vertex/triangle budgets;
- every index is in range;
- no non-finite buffer value is emitted;
- marching-cubes fixtures for sphere, plane, empty field, and boundary cases;
- analytic-gradient and finite-difference normals agree within policy;
- cancellation prevents publication;
- stale revisions are discarded;
- deterministic reference settings produce stable topology/count fixtures.

### 16.4 Command tests

- semantic tuples and references lower without raw-text parsing;
- invalid selection and missing backend return structured availability;
- commands return artifacts without mutating a document;
- artifact schema round-trips;
- workspace/notebook adapters produce undoable transactions;
- unavailable intersections do not fabricate empty results.

### 16.5 Rendering tests

- coordinate conversion fixtures;
- `Double` to `Float` overflow rejection;
- vertex/index layout contract tests;
- depth and picking ID render snapshots;
- buffer replacement does not show stale revisions;
- Metal validation clean in targeted test scenes;
- optional RealityKit adapter parity for positions/normals/indices.

---

## 17. Delivery roadmap

The current research/design task is **Program Phase 1**. The milestones below
are implementation capability phases. Therefore the next requested
“Phase 2 — Core Implementation” begins capability milestone K1, Foundation.

### Program Phase 1 — Research and architecture

Deliverables:

- open-source architecture research
- current eMathica architecture audit
- package and API proposal
- dependency/CAS/Command/Notebook/rendering decisions
- implementation roadmap and acceptance gates

Exit gate:

- no unresolved package cycle;
- authoritative vs derived representations are explicit;
- current integration gaps are recorded;
- Coding Phase has bounded tasks.

### K1 / Phase 1 — Foundation

Scope:

- scaffold `EMathicaGeometry3DCore`
- `Point3D`
- symbolic `Vector3D`
- `Line3D`
- `Plane3D`
- `GeometryObject3D`
- `GeometryValue3D`
- minimal `GeometryDefinition3D`
- `GeometryObjectRecord3D`
- evaluation context/result/diagnostics
- dependency DAG foundation
- exact/Codable/basic dependency tests

Not in K1:

- surfaces
- meshes or Metal
- general intersections
- workspace UI
- broad rename of the existing numeric `Vector3D`

Exit gate:

- package builds independently;
- exact/symbolic values round-trip;
- basic invariants are explicit;
- `A`, `B`, `Line(A,B)` recomputes deterministically;
- cycles and missing dependencies are diagnosed;
- no app/UI dependency.

### K2 / Phase 2 — Basic Geometry

Scope:

- `Sphere`
- transforms
- circle, helix, and Bezier `Curve3D`
- parameter domains
- distance, dot, cross, norm, and angle expression builders
- line/plane analytic constructions
- point/line/curve sampling
- first `EMathicaGeometry3DRendering` Metal slice for point, line, and simple
  curve primitives
- `EMathicaGeometry3DRealtime` revision/coalescing/snapshot coordinator
- camera, depth, picking, and basic appearance
- transform and shared-buffer instancing
- interactive vs final-quality sampling profiles
- parameter-scrubbing latency instrumentation
- versioned CommandKit artifact envelope
- 3D command backend
- notebook/workspace adapter prototype

Exit gate:

- commands create typed, undoable artifacts through an adapter;
- transformations create new objects by default;
- symbolic and numeric results remain distinguishable;
- line/curve rendering uses disposable sampled data;
- the render loop never waits on CAS or sampling;
- a fixed basic-geometry scene remains interactive while parameters change;
- stale revisions cannot replace the newest scene snapshot.

### K3 / Phase 3 — Surface

Scope:

- parametric and implicit `Surface3D`
- bounded scalar-field sampler
- deterministic marching cubes
- parametric adaptive tessellation
- gradient/normal pipeline
- triangle geometry buffers and surface Metal pipelines
- coarse-first surface refinement
- mathematical scalar-field color mapping
- optional RealityKit proof of concept

Exit gate:

- standard parametric and implicit fixtures render within budgets;
- cancellation and stale revision behavior pass;
- source definition remains unchanged across LODs;
- renderer contains no CAS or dependency logic;
- settled refinement improves quality without blocking viewport frames.

### K4 / Phase 4 — Intersection

Scope:

- typed intersection-set model
- exact line/plane/sphere cases
- degeneracy and coincidence classification
- CAS multivariate capability assessment/extension
- bounded numerical fallback
- curve/surface tracing only after correctness criteria are defined

Exit gate:

- every supported pair declares exact/numeric evidence;
- unsupported pairs remain structured unsupported;
- no “empty mesh means no intersection” inference;
- conditional and coincident results are preserved.

### K5 / Phase 5 — Advanced Calculus

Scope:

- curve tangent, curvature, and moving frames
- surface partials, normals, and curvature where supported
- scalar and vector fields
- gradient, divergence, curl
- streamlines and integral curves
- multivariable integration visualization
- time-dependent geometry and fields
- mathematical-art generation APIs

Exit gate:

- calculus semantics come from `Expr`/CAS;
- numerical fallbacks state error and domain policy;
- time is evaluation context, not renderer-owned truth;
- notebook results are reproducible under recorded settings.

---

## 18. Next Coding Phase task breakdown

The first implementation should be split into reviewable tasks:

### Task 2.1 — Package and naming boundary

- create `EMathicaGeometry3DCore`;
- depend on `EMathicaMathCore` only;
- document the existing numeric `Vector3D` collision;
- add compile-time dependency-boundary checks.

Acceptance: empty package and a consumer fixture build without UI/Metal imports.

### Task 2.2 — Scalar evaluation primitives

- add geometry evaluation context, policies, evidence, diagnostics, and results;
- write the adapter from `ExprEvaluator`/`CASEvaluator`;
- test exact, approximate, unevaluated, conditional, undefined, and non-finite
  behavior.

Acceptance: no implicit zero/default substitution.

### Task 2.3 — Point and vector

- implement `Point3D` and symbolic `Vector3D`;
- implement add, subtract, dot, cross, norm, and conditional normalize;
- add Codable and algebraic tests.

Acceptance: symbolic coordinates survive all operations without forced numeric
evaluation.

### Task 2.4 — Line and plane

- implement `Line3D` and `Plane3D`;
- add literal and through-point factories;
- encode nonzero/noncollinear conditions;
- add exact containment tests.

Acceptance: degeneracies return structured results.

### Task 2.5 — Object record and definitions

- implement IDs, values, definitions, records, and provenance;
- derive dependencies from definitions;
- add schema version 1 round-trip fixtures.

Acceptance: no separately editable dependency array.

### Task 2.6 — Dependency graph and store

- implement forward/reverse indexes;
- cycle validation and deterministic topological order;
- transactional recomputation;
- missing-dependency policy;
- revision cache keys.

Acceptance: the `A`, `B`, `Line(A,B)` scenario and branching/cycle fixtures
pass; unrelated nodes retain revisions.

### Task 2.7 — Integration design spike, not broad integration

- prototype encoding a record as a versioned command artifact;
- prove an app-side adapter can decode it;
- do not change workspace UI or ship a renderer.

Acceptance: package direction remains acyclic and the core has no CommandKit or
workspace import.

### Task 2.8 — Real-time vertical slice after the Core gate

- create a minimal Metal point/line renderer in the Rendering package;
- publish immutable scene snapshots through the Realtime package;
- update transforms and basic appearance without resampling;
- coalesce parameter edits and reject stale revisions;
- record input-to-visible latency and frame CPU/GPU time.

Acceptance: a fixed point/line mathematical-art scene remains responsive during
parameter scrubbing, while Core stays renderer-independent. This task follows,
and does not weaken, the Core correctness gate.

---

## 19. Risks and mitigations

| Risk | Consequence | Mitigation |
| --- | --- | --- |
| symbolic type duplicates existing numeric `Vector3D` | ambiguous imports and accidental conversions | module-qualify initially; plan a separate compatibility rename |
| app `MathObject` becomes a second 3D authority | definitions and dependencies drift | persist the typed kernel record or an explicit lossless adapter projection |
| command metadata used as serialization | data loss and unversioned formats | add a versioned binary artifact envelope |
| CAS assumed to solve arbitrary systems | incorrect intersection promises | capability-gate every intersection pair |
| construction order used as dependency order | fragile notebook edits | explicit DAG plus separate provenance order |
| camera/scene hierarchy leaks into mathematics | transform and dependency corruption | separate render scene graph |
| mesh cached as object truth | LOD changes alter semantics | mesh is revisioned and disposable |
| implicit sampling has unbounded allocation | hangs or memory pressure | mandatory bounds, budgets, cancellation |
| floating tolerance affects symbolic equality | inconsistent results | tolerance only in numeric policy |
| stale async sampling overwrites new geometry | visible regressions | revision tags and publication check |
| Metal-first implementation hides math errors | hard-to-test behavior | deterministic CPU evaluator/sampler baseline |
| real-time rendering is postponed until surfaces | architecture is validated too late and interaction feels bolted on | ship a point/line Metal vertical slice in Basic Geometry |
| rendering waits for exact/high-quality results | parameter editing stalls | latest-snapshot frame loop plus coarse-first refinement |
| appearance becomes geometry truth | recoloring forces recomputation and harms reuse | separate appearance and instance snapshots from mathematical records |

---

## 20. Success-criteria answers

### 20.1 Does eMathica need an independent Geometry Kernel?

Yes. Geometry has durable mathematical concepts—typed objects, construction
definitions, domains, degeneracy, dependency evaluation, intersection sets,
and sampling contracts—that belong neither in the CAS, command framework,
workspace model, nor renderer. A separate kernel preserves those boundaries
and supports notebooks, 3D functions, surfaces, vector fields, calculus, and
mathematical art without making any one UI or renderer authoritative.

### 20.2 Why not use Blender or Open CASCADE directly?

OCCT is built around CAD geometry/topology, B-Rep solids, tolerances, and
industrial modeling workflows. Blender is built around an editable scene and
content-authoring database. Both are much larger than eMathica’s mathematical
need, have mismatched object authority, complicate Swift/package portability,
and would still require a symbolic `Expr`/dependency/notebook layer above them.

Their ideas are useful; their kernels are not the correct eMathica core.

### 20.3 What is the minimum viable object set?

Foundation:

- `Point3D`
- symbolic `Vector3D`
- `Line3D`
- `Plane3D`
- `GeometryObject3D`
- `GeometryValue3D`
- `GeometryDefinition3D`
- `GeometryObjectRecord3D`
- evaluation context/result/diagnostics
- dependency DAG

`Sphere`, `Curve3D`, and `Surface3D` are required by the complete design but
should follow the foundation in bounded milestones.

### 20.4 How does it integrate with CAS, Command, and Notebook?

- **CAS:** Geometry builds `Expr` and structured CAS requests; MathCore performs
  algebra, differentiation, simplification, solving, and numeric evaluation.
- **Command:** A thin 3D backend accepts lowered expressions/references and
  returns a typed, versioned artifact. It does not mutate the workspace.
- **Notebook:** An app adapter applies the artifact as an undoable cell/document
  transaction. Stable IDs form a dependency DAG; cell order and render scene
  hierarchy remain separate.

### 20.5 How should the next Coding Phase be split?

Implement package boundary first, then evaluation/result primitives, then
point/vector, line/plane, typed records/definitions, dependency graph/store,
and finally a narrow artifact integration spike. Each task has an independent
testable exit gate in section 18. Sampling, surfaces, Metal, and general
intersections are explicitly deferred.

---

## 21. Final architecture in one view

```text
AUTHORING
MathInput ──→ Semantic Layer ──→ Expr / references
                                      │
                                      ▼
COMMAND
CommandContext ──→ Geometry3DCommands ──→ versioned artifact
                                                │
                                                ▼
DOCUMENT / NOTEBOOK
adapter ──→ undoable transaction ──→ GeometryObjectRecord3D
                                                │
                                                ▼
MATHEMATICAL KERNEL
definition ──→ dependency DAG ──→ evaluation ──→ exact/conditional/numeric state
                        ▲                         │
                        └──────── CAS/Expr ───────┘
                                                  │
                                                  ▼
VISUALIZATION
sampling request ──→ sampled primitive ──→ geometry buffer
      bounds/budget       disposable             Float/GPU
                                                  │
                                                  ▼
instance + appearance ──→ real-time scene snapshot ──→ Metal frame loop
                              newest complete state      never awaits CAS

ORTHOGONAL APPLICATION STATE
notebook provenance       render scene graph       style/camera/selection
```

The essential contract is simple: eMathica stores mathematical intent,
recomputes it through an explicit dependency graph, samples it under explicit
budgets, and renders the resulting buffers. No downstream approximation
becomes the upstream truth.
