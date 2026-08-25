# eMathica GeometryCore Phase 1A Agent Boundary Freeze

> Status: Phase 1A implementation preparation  
> Scope: ownership, write allowlists and concurrency rules

## 1. Agent ownership

### Geometry Agent

Owns the future `EMathicaGeometryCore` package and its contract tests.

Allowed:

- EuclideanSpace;
- GeometryPoint and GeometryVector;
- object ID and immutable object contract;
- definition and evaluation contracts;
- Phase 1A schema fixtures.

Forbidden:

- SamplingEngine or Sampling algorithms;
- Rendering, Metal, SwiftUI or materials;
- MathCore CAS or analysis implementation;
- Sphere, Curve, Surface or the complete semantic catalog in Phase 1A.

### Math Analysis Agent

Owns the MathCore `ExpressionAnalysisProvider` implementation and evidence
model in the already-existing MathCore package.

Allowed:

- simplification, derivative, domain, singularity and regularity evidence;
- provider capability/provenance states;
- MathCore analysis fixtures.

Forbidden:

- GeometryCore objects or definitions;
- Sampling strategies or sample counts;
- Rendering or document/workspace code;
- broadening CAS merely to satisfy a Sampling fixture.

### Sampling Agent

Owns the future `EMathicaSamplingEngine` package and sampling data contracts.

Allowed:

- `SampleableGeometry` boundary;
- sample request/output/certificate types;
- future adaptive algorithms after Phase 1A.

Forbidden:

- Geometry semantic definitions;
- CAS implementation or `CASOperationDispatcher`;
- expression-analysis authority;
- Renderer, Material or Artistic Sampling implementation.

## 2. File ownership

| Owner | Primary write allowlist | Read-only dependencies |
| --- | --- | --- |
| Geometry Agent | `SharedLibraries/EMathicaGeometryCore/**` | MathCore public contracts |
| Math Analysis Agent | MathCore analysis source/tests only | Geometry/Sampling contract docs |
| Sampling Agent | `SharedLibraries/EMathicaSamplingEngine/**` | Geometry evaluation and analysis contracts |
| Integration Owner | package manifests, adapter targets, migration docs | all lane outputs |

The four files in `Documentation/GeometryKernel/` are architecture-owned. An
agent may propose changes, but only the Integration Owner applies shared
contract changes after review.

## 3. Parallel development rules

- Phase 1A begins only after ContractFreeze, SchemaFreeze and this boundary
  document are approved.
- Agents may develop against mocks and frozen protocols; they must not edit a
  shared protocol independently.
- Package manifests and schema identifiers have one writer at a time.
- Math Analysis and Sampling can proceed in parallel against the frozen
  provider contract; Sampling consumes evidence but does not depend on the
  Math Analysis implementation branch.
- Geometry and Sampling do not import each other's implementation internals.
- Every cross-lane change is submitted as a design delta with a migration and
  compatibility impact.
- Before merge, architecture checks must reject forbidden imports and duplicate
  owners.

## 4. Phase 1A handoff

The Geometry Agent may hand off only Space, Point, Vector, identity,
definition/evaluation foundations and fixtures. Sampling and Rendering remain
unimplemented. The next gate is focused contract tests, not a visual demo.
