# eMathica GeometryCore Contract Freeze

> Status: Phase 1B canonical representation implemented  
> Scope: Phase 1A foundation plus Phase 1B representation contracts

## 1. Contract invariants

- `R²` and `R³` are the only guaranteed v1 spaces.
- Mathematical definitions use exact/symbolic MathCore `Expr` values where
  applicable; numeric evaluation is a derived result.
- Phase 1A contracts are immutable and `Sendable`-oriented.
- A contract returns explicit status and diagnostics; absence is never silently
  interpreted as mathematical emptiness.
- No contract mentions Mesh, GPU, camera, Material, SwiftUI or Metal.

## 2. Geometry object contract

The mathematical object is immutable. Its definition and identity are stable
for the lifetime of an artifact revision. Editing creates a new revision of
the same logical object ID; it does not mutate a previously published value.

```swift
public protocol GeometryObject: Sendable {
    var id: GeometryObjectID { get }
    var revision: UInt64 { get }
    var definition: any GeometryDefinition { get }
    var metadata: GeometryMetadata { get }

    func evaluate(
        in context: GeometryEvaluationContext
    ) -> GeometryEvaluationResult
}
```

The protocol is a contract sketch, not an implementation requirement for a
single existential storage strategy. `GeometryObjectID` is permanently stable
within the document identity space; `revision` changes when the immutable
definition is replaced. Metadata belongs to GeometryCore only when it
describes mathematical identity/provenance, not presentation style.

## 3. Geometry definition contract

Definitions answer “what is this object?” and contain data, references and
expressions—not evaluator closures and not renderer buffers.

```swift
public protocol GeometryDefinition: Sendable, Codable {
    var semanticKind: GeometrySemanticKindID { get }
    var dependencies: [GeometryObjectID] { get }
    var representation: GeometryRepresentationValue { get }
}
```

The representation owns its ambient space and domain. The first representation
families are specialized types behind the value envelope:

- `ExplicitRepresentation`;
- `ParametricRepresentation`;
- `ImplicitRepresentation`.

`CanonicalGeometryDefinition` is the Phase 1B concrete definition that keeps
semantic identity/dependencies alongside one canonical representation. This
avoids a growing geometry-value enum while preserving the semantic constructor
above the canonical form.

## 3.1 Domain contract

Every representation carries a `GeometryDomain` containing variables,
assumptions, optional restriction expressions and an opaque
`analysisReference`. Its kind is explicit:

- `knownValid` — validity is established by the definition/evidence;
- `restricted` — validity is conditional on stored restrictions;
- `unknown` — no validity claim is made.

Domain restrictions are preserved data. GeometryCore does not infer them;
MathCore analysis evidence may be referenced or consumed by later adapters.

The design intentionally avoids a growing `GeometryValue3D` enum. Common
semantic constructors remain first-class above these canonical definitions.
Semantic lowering is lossless with respect to identity and provenance.

## 4. Evaluation contract

Evaluation converts an immutable definition into a geometry-native value for a
given context. It does not sample, triangulate or render.

```swift
public struct GeometryEvaluationContext: Sendable {
    public let bindings: [Symbol: Expr]
    public let assumptions: AssumptionSet
}

public enum GeometryEvaluationStatus: String, Codable, Sendable {
    case defined
    case conditional
    case unevaluated
    case undefined
    case missingDependency
    case unsupported
}

public struct GeometryEvaluationResult: Sendable {
    public let status: GeometryEvaluationStatus
    public let value: EvaluatedGeometryValue?
    public let domainStatus: GeometryDomainStatus
    public let diagnostics: [GeometryDiagnostic]
    public let evidence: GeometryEvaluationEvidence
}
```

`value` is a mathematical evaluated value, such as a numeric point, vector,
or scalar expression. It is not a render primitive. Phase 1B adds
`GeometryRepresentationEvaluationAdapter` and its default numeric adapter;
the adapter evaluates expressions through MathCore's evaluator, but does not
sample, simplify through application CAS commands, or render.

`evidence` is extensible and capability-based. Derivatives and normals may be
present when the definition can provide them, but they are optional evidence,
not mandatory Phase 1A fields. This prevents premature differential or
rendering design while keeping a stable extension point for SamplingEngine.

## 5. Euclidean space and point/vector contracts

Use one dimension-aware implementation with explicit `R²`/`R³` values:

```swift
public struct EuclideanSpace: Hashable, Codable, Sendable {
    public let dimension: Int
    public static let r2: EuclideanSpace
    public static let r3: EuclideanSpace
}

public struct GeometryPoint: Hashable, Codable, Sendable {
    public let space: EuclideanSpace
    public let coordinates: [Expr]
}

public struct GeometryVector: Hashable, Codable, Sendable {
    public let space: EuclideanSpace
    public let components: [Expr]
}
```

Required algebraic contract:

- `Point + Vector -> Point`;
- `Point - Vector -> Point`;
- `Point - Point -> Vector`;
- `Vector + Vector -> Vector`;
- `Vector - Vector -> Vector`;
- scalar multiplication;
- dot product;
- norm;
- conditional normalization;
- cross product only through an `R³` capability, never as an unconditional
  `R²` operation.

Matrix transforms remain MathCore responsibilities. Phase 1A does not add
matrix transformation APIs.

## 6. Sampling interface contract (interface only)

SamplingEngine receives an evaluation boundary, not GeometryCore internals or
CAS commands:

```swift
public protocol SampleableGeometry: Sendable {
    var samplingDomain: GeometrySamplingDomain { get }
    var evaluationProvider: any GeometryEvaluationProvider { get }
    var analysisDescriptor: GeometryAnalysisDescriptor? { get }
}

public protocol GeometryEvaluationProvider: Sendable {
    func evaluate(
        _ request: GeometryEvaluationRequest
    ) -> GeometryEvaluationResult
}
```

`analysisDescriptor` is an opaque request descriptor for the narrow
`ExpressionAnalysisProvider` contract. Sampling may receive evidence, but may
not inspect Expr internals, dispatch CAS commands or choose analysis results.
No sampling algorithm, mesh type or renderer output is introduced in Phase
1A.

## 7. Phase 1A implementation gate

Allowed implementation: Space, Point, Vector, object ID, immutable definition
and evaluation foundations, plus contract tests and Codable fixtures.

Forbidden implementation: Sphere, Curve, Surface, complex semantic catalog,
Sampling algorithms, Mesh, Renderer, Artistic Sampling and CAS changes.
