# eMathica Mathematical Geometry & Sampling Infrastructure

> Canonical architecture index  
> Status: Phase 1B Canonical Geometry Representation implementation  
> Scope: frozen architecture plus Phase 1A foundation implementation  
> Snapshot: 2026-07-28

## 1. Purpose

This directory replaces the earlier 3D-only architecture direction with a
unified mathematical geometry and sampling infrastructure for eMathica.

The product identity is:

> eMathica is mathematical art software.

Its foundational flow is:

```text
Mathematical Expression
        ↓
Semantic Mathematical Object
        ↓
Canonical Geometry Representation
        ↓
Validated Mathematical Sampling
        ↓
2D / 3D Reliable Visualization
        ↓
Optional Artistic Transformation
        ↓
Mathematical Creation
```

The system does not generate meshes first. It preserves mathematical meaning
first, produces bounded and inspectable numerical representations second, and
creates standard or artistic visualizations on top.

## 2. Canonical documents

| Document | Ownership |
| --- | --- |
| [Architecture.md](./Architecture.md) | product boundaries, core model, sampling contracts, integration and migration decisions |
| [ModuleResponsibilities.md](./ModuleResponsibilities.md) | single-ownership rule, capability owners, consumers and forbidden responsibilities |
| [ContractFreeze.md](./ContractFreeze.md) | Frozen Swift API contracts for objects, canonical representations, evaluation and sampling boundaries |
| [SchemaFreeze.md](./SchemaFreeze.md) | Geometry Artifact schema ID, versioning and persistence rules |
| [AgentBoundary.md](./AgentBoundary.md) | Phase 1A agent ownership, file allowlists and parallel-development rules |
| [PackageDependencies.md](./PackageDependencies.md) | target packages, legal dependency directions, forbidden edges and extraction plan |
| [Roadmap.md](./Roadmap.md) | phased implementation, quality gates and current-to-target migration |
| [AgentTasks.md](./AgentTasks.md) | future parallel-agent work, file ownership, prerequisites and merge gates |

## 3. Relationship to existing documents

The open-source findings in
[OpenSourceResearch.md](../3DGeometryKernel/OpenSourceResearch.md) remain valid
research input.

The following earlier documents are superseded as architecture authorities:

- `Documentation/3DGeometryKernel/Architecture.md`
- `Documentation/3DGeometryKernel/Roadmap.md`

They remain historical evidence for the 3D-first proposal. New implementation
work must use this directory.

The maintained 2D plot-sampling documentation remains authoritative evidence
for current production and experiment status:

- `eMathica/Documentation/plot-sampling/README.md`
- `SamplingArchitecture.md`
- `ExperimentFramework.md`
- `StrategyEvaluation.md`
- `Metrics.md`
- `ProductionReadiness.md`

This revision does not alter that frozen taxonomy. In particular, it does not
override its conclusion that current evidence is insufficient to select one
global production-default sampling strategy.

## 4. Frozen decisions

1. The long-term core is `EMathicaGeometryCore`, not
   `EMathicaGeometry3DCore`.
2. The public model is dimension-aware. The first implementation guarantees
   Euclidean `R²` and `R³`; it does not claim a general differential-geometry
   engine.
3. Common mathematical objects remain first-class semantic objects and user
   tools.
4. Semantic objects lower to a small set of canonical representations.
5. Exact and symbolic values use MathCore `Expr`.
6. Mathematical sampling is an independent package and a mathematical
   reliability boundary.
7. 2D and 3D share geometry definitions, evaluation contracts, sampling
   budgets, diagnostics and validation concepts. They retain specialized
   algorithms and renderers.
8. Artistic sampling never replaces or bypasses validated mathematical
   sampling.
9. Appearance and artistic transformation are separate concerns.
10. Plane, Solid and Notebook are eMathica's three foundational calculators.
11. Modeling, Music and Data are extension calculators built on foundational
    artifacts.
12. Notebook stores and references neutral artifacts; it is not a geometry or
    CAS implementation.
13. Existing conflicting implementations should be deliberately migrated or
    refactored, not permanently duplicated for compatibility.
14. Meshes and GPU buffers are derived caches, never document truth.
15. Unsupported or unresolved regions remain explicit; an empty result cannot
    silently mean mathematical emptiness.
16. Single Ownership Rule: every mathematical capability has exactly one
    authoritative owner; all other modules consume its contract or evidence.

## 5. Current reality summary

| Area | Current evidence | Revision decision |
| --- | --- | --- |
| Math expressions | `Expr`, `Symbol`, evaluator, CAS and assumptions exist in `EMathicaMathCore` | retain as one-way dependency |
| 2D graph intent | `GraphIntent` covers explicit, implicit, parametric, polar, point, circle, conic and piecewise intents | adapt into unified semantic/canonical geometry |
| 2D sampling | `SamplingCore/Sampling2D` is inside the single MathCore target | extract through a gated refactor into `EMathicaSamplingEngine` |
| 2D render path | Plane uses shared `GraphIntentSampler2D` in some paths and legacy/app-local samplers in others | converge after parity evidence; do not preserve duplicate engines indefinitely |
| 3D model | numeric `WorldPoint3D`/`Vector3D` plus a mixed `GeometryDefinition` exist | move numeric view types toward rendering; replace mixed definition with typed geometry artifacts |
| 3D renderer | `SpaceWireframeRenderer` performs CPU projection into SwiftUI-oriented wireframe data | retain as regression/fallback during Metal migration, not as final surface renderer |
| dependencies | global `DependencyGraph` is empty; Plane scans `MathObject` dependencies; Space has no service | implement the real DAG in GeometryCore and migrate Plane through an adapter |
| commands | Graph backend currently samples directly; Geometry backend is type-erased | move concrete geometry/sampling behavior to integration packages |
| documents | `EMathicaDocument` persists MathCore `MathObject` values | introduce versioned neutral artifact envelopes and migrate without a package cycle |
| calculators | Plane is mature; Space is an MVP; Notes/Modeling/Music/Data are placeholders | preserve reality labels while updating the long-term product hierarchy |

## 6. Implementation rule

No coding phase may claim completion from a rendered demo alone.

Every phase requires:

- a package-boundary check;
- exact/symbolic round trips where relevant;
- numerical error and discontinuity evidence;
- deterministic fixtures;
- explicit unsupported/uncertain states;
- regression evidence for existing Plane behavior;
- no reverse dependency from a mathematical package to UI or rendering.
