# Phase 6.5 Geometry Coverage Matrix

This matrix records the coverage exercised by the GeometryCore and Solver
validation tests. It deliberately distinguishes representation/evaluation
coverage from sampling, quality-gate, rendering, and UI acceptance; those are
owned by their respective Phase 6.5 audits.

| Category | Case | GeometryCore status | Evidence |
| --- | --- | --- | --- |
| Fundamental curve | Line | Supported | Parametric evaluation at a bound parameter. |
| Fundamental curve | Segment | Supported | Endpoint evaluation and closed parameter domain `[0, 1]`. |
| Fundamental curve | Circle | Supported | 2D parametric evaluation; implicit consistency is covered by existing tests. |
| Embedded curve | Circle3D | Supported | R3 embedding frame and period-endpoint consistency. |
| Parametric curve | Spiral | Representation supported | Evaluated as an R2 `ParametricRepresentation`; no first-class `Spiral` semantic object exists. |
| Parametric curve | Helix | Representation supported | Evaluated as an R3 `ParametricRepresentation`; no first-class `Helix` semantic object exists. |
| Closed curve | Circle3D period closure | Supported | Positions at `0` and `2π` agree within numeric evaluation tolerance. |
| Explicit surface | `z = x² + y²` | Representation supported | `ExplicitRepresentation` evaluates the scalar height; no first-class explicit-surface semantic object exists. |
| Parametric surface | `(u, v, sin(u))` | Representation supported | R3 point evaluation through `ParametricRepresentation`. |
| Implicit surface | `x² + y² + z² = 1` | Representation supported | Constraint evaluates to zero at a known surface point. |
| Traditional surface | Plane, Sphere, Cylinder, Cone | Supported at object/representation level | Existing GeometryCore tests cover canonical parametric/implicit mappings where provided. |
| Solver output | Line-Line, Line-Plane, Plane-Plane, Sphere-Plane | Supported | GeometrySolver tests verify standard GeometryCore result types; no solver-private `Circle3D` result remains. |

## Deliberate Limits

- This audit does not certify adaptive sampling stability, implicit extraction,
  topology quality, rendering output, or UI workflows.
- Torus is not yet a first-class GeometryCore semantic object. A torus can be
  expressed parametrically or implicitly only if a caller supplies the
  representation.
- Self-intersection, high curvature, and near-singular parameters are sampling
  and quality-gate cases. They must remain warnings or unresolved regions when
  the SamplingEngine cannot validate them; GeometryCore evaluation must not
  invent a visual result.

## Test Ownership

- `GeometryCoverageValidationTests` verifies GeometryCore representation and
  evaluation boundaries only.
- Sampling stress, quality-gate, rendering, product workflow, and performance
  audits are separate Phase 6.5 ownership areas and must not be inferred from
  this matrix.
