# eMathica Geometry Kernel Module Responsibilities

> Status: Phase 0.1 responsibility freeze  
> Scope: capability ownership and dependency boundaries; no production implementation

## 1. Single Ownership Rule

Every mathematical capability has exactly one authoritative owner. Other
modules may call the owner's contract, consume its results, or preserve its
evidence, but may not reimplement the capability. Temporary compatibility paths
require an explicit removal gate and must not become a second source of truth.

## 2. Responsibility model

### MathCore — Mathematical Truth Layer

**Owns:** `Expr`, `Symbol`, constants and function expressions; CAS
simplification, expansion, factorization and algebraic transformation; exact
evaluation, assumptions; and the geometry-neutral `ExpressionAnalysisProvider`
evidence types for simplification, derivatives, domains, singularities and
regularity.

**Must not implement:** geometry objects or relationships, sampling strategy or
algorithms, rendering, visualization or GPU resources. MathCore must not know
`Sphere`, `Curve`, `Surface` or `Mesh`.

### GeometryCore — Mathematical Object Layer

**Owns:** dimension-aware `R²`/`R³` spaces; first-class semantic objects;
explicit, parametric and implicit definitions; semantic lowering, identity,
dependencies and evaluation contracts; geometry relationships (distance,
intersection, projection and mathematical transforms); and geometry artifacts
and diagnostics.

**Consumes:** MathCore `Expr`, symbols, exact values and evaluation contracts.

**Must not implement:** CAS or expression analysis, sampling, rendering, GPU
buffers, materials or camera behavior. A semantic object lowers to a canonical
representation; it never owns `generateMesh()`.

### ExpressionAnalysisProvider — MathCore analysis contract

**Owns the answer to:** “what mathematical properties does this expression
have?” It returns structured evidence: simplified expression with preserved
source-domain restrictions, derivative evidence, domain conditions,
singularity evidence, and regularity/continuity/differentiability status.

It does **not** choose sample counts, subdivision thresholds, topology
strategies or renderer behavior. Those decisions belong to SamplingEngine or
the presentation layer.

### SamplingEngine — Mathematical Discretization Layer

**Owns:** adaptive curve subdivision, adaptive surface tessellation, implicit
surface extraction and spatial refinement, error estimation, sampling budgets,
validation certificates, and sampling-layer discontinuity/topology/normal
handling.

**Consumes:** GeometryCore numeric evaluation contracts and
`ExpressionAnalysisProvider` evidence.

**Must not implement:** semantic geometry definitions, CAS commands or
`CASOperationDispatcher`, Workspace/Command Runtime, expression-analysis
authority, rendering, materials or artistic effects. Evidence informs a
strategy; it does not prescribe a fixed point count.

### Artistic Sampling — Mathematical Art Layer

**Owns:** transformations of `Validated Mathematical Samples` into particles,
stylized curves, procedural effects and other mathematical-art primitives.

It may consume validated samples and certificates, but must not replace,
silently mutate or bypass mathematical sampling.

### Rendering — Visualization Layer

**Owns:** Metal backends, GPU resources, camera state, draw submission and
render-pipeline coordination.

It may consume sampling output, appearance descriptors and artistic primitives.
It must not perform mathematical analysis, geometry computation, automatic
resampling or geometry correction.

### Notebook — Mathematical Workspace Layer

**Owns:** documents, cells, object references, provenance and presentation
organization. It may consume MathCore results, GeometryCore artifacts and
rendered outputs. It must not become a CAS runtime, GeometryCore,
SamplingEngine or renderer backend.

### Modeling Calculator — Extension Calculator

**Owns:** scene composition, object instances, material binding and animation.
It consumes GeometryCore objects, validated samples, appearance fields and
Plane/Solid outputs. It must not reimplement Sphere, Surface, Curve or any
other GeometryCore semantic object.

## 3. Capability ownership matrix

| Capability | Authoritative owner | Consumers | Explicit non-owners |
| --- | --- | --- | --- |
| Expr/CAS/algebra | MathCore | Geometry; Sampling through contract | Rendering; Notebook |
| Simplification/domain/singularity evidence | ExpressionAnalysisProvider | Sampling; Geometry evaluation | Geometry; Rendering |
| Semantic geometry and definitions | GeometryCore | Calculators; Sampling | MathCore; Rendering |
| Geometry relationships | GeometryCore | Commands; calculators | Sampling; Rendering |
| Adaptive discretization and validation | SamplingEngine | Rendering; Artistic Sampling | MathCore; Geometry |
| Artistic transformation | Artistic Sampling | Art rendering; Modeling | Geometry; Sampling core |
| GPU/camera/draw pipeline | Rendering | Calculators; Notebook | MathCore; Geometry; Sampling |
| Document/provenance organization | Notebook | Product UI; extensions | MathCore; Geometry |
| Scene/material/animation composition | Modeling | Notebook; extensions | GeometryCore; MathCore |

## 4. Legal dependency graph

```text
MathCore
    ↑                 ↑
    │                 │
GeometryCore     SamplingEngine
    │                 │
    └──────────────┬──┘
                   ↓
               Rendering

Artistic Sampling consumes validated SamplingEngine output.
Notebook and Modeling consume neutral artifacts and outputs; neither is a
dependency of MathCore, GeometryCore or SamplingEngine.
```

Allowed direct edges are `GeometryCore → MathCore`,
`SamplingEngine → GeometryCore`, `SamplingEngine → MathCore` only through
`ExpressionAnalysisProvider`, and `Rendering → Sampling output`.

Forbidden edges include MathCore to Geometry/Sampling, GeometryCore to
Sampling/Rendering, SamplingEngine to `CASOperationDispatcher` or Workspace,
and Rendering to Geometry or mathematical analysis.

## 5. Freeze acceptance

Phase 0.1 is complete only when every new capability has one owner, all
canonical documents reference this ownership model, and the package graph has
no forbidden or hidden cycle. Phase 1A may start after those document and
contract checks pass; this document does not authorize production code.
