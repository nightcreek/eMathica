# eMathica 3D Calculator Readiness Report — Phase 6.5

## Scope and decision

This report audits the existing GeometryCore, GeometrySolver, SamplingEngine,
RenderingCore, and ModelingCore chain. Phase 6.5 added tests, benchmarks, and
diagnostic documentation only; it does not change a mathematical definition,
sampling contract, rendering architecture, or UI implementation.

**Release assessment: Needs Improvement.**

The mathematical-object and validated-sample foundations are real and tested.
The current system is not yet suitable for a user-facing 3D Calculator release
because validation admission, scene semantics, discontinuity-safe rendering,
and platform UI acceptance each have an unresolved product gap.

## Evidence summary

| Area | Evidence | Result |
| --- | --- | --- |
| Geometry objects and representations | `GeometryCoverageValidationTests` and coverage matrix | 35 GeometryCore tests passed |
| Solver result normalization | GeometrySolver regression suite; no `SolverCircle3D` source/test matches | 7 tests passed |
| Sampling stress and Quality Gate | high-frequency, singular, restricted-domain, large-domain, and failed-gate fixtures | 41 SamplingEngine tests passed |
| Renderer/model product flow | scene/revision/visibility/transform tests and 1M-point adapter baseline | 15 RenderingCore tests passed |
| Modeling scene/artifact behavior | hierarchy, transform, serialization, Boolean relationship fixtures | 6 ModelingCore tests passed |

The renderer-neutral scene adapter baseline transformed 100 objects with
10,000 points each (1,000,000 points total) in roughly 120–175 ms across
audit runs on the audit machine. This is a diagnostic baseline only; it excludes sampling,
Metal upload/draw time, and UI work.

## Coverage status

| Status | Current scope |
| --- | --- |
| Validated | Line, Segment, Circle, Circle3D, Plane, Sphere, Cylinder, Cone, standard solver result types, finite-domain curve/surface fixtures, and selected implicit sphere/torus fixtures |
| Warning / conditional | Strict-budget high-frequency curves and surfaces, singular or domain-restricted fixtures, unresolved topology/regions |
| Representation-only | Spiral, Helix, and Torus where supplied as a parametric/implicit representation; these are not all first-class semantic GeometryCore objects |
| Unsupported | A strict guarantee that a discontinuous curve such as `tan(x)` cannot be connected across a discontinuity in every renderer |

## Blocking findings

1. A primitive with `validationStatus == .failed` can still be admitted to
   RenderingCore. Quality Gate failure is therefore not yet a display-admission
   guarantee.
2. `MathematicalSceneRenderAdapter` sorts nodes by UUID rather than scene
   root/child order, so user reorder intent is not represented reliably.
3. Parent visibility does not cascade to descendants.
4. `CurveSampleResult` does not carry segment-break topology. Diagnostics can
   identify `tan(x)` as conditional, but RenderingCore cannot prove it will not
   join samples across its discontinuities.
5. The Metal backend and 3D Calculator UI have no end-to-end draw-loop,
   camera-input, selection, or platform acceptance test.

## Required hardening before release

1. Define a rendering-admission policy: reject `failed`, preserve diagnostics,
   and explicitly specify treatment of `conditional` and `unknown` samples.
2. Traverse scene roots and ordered children; compute effective visibility from
   all ancestors.
3. Add a segmented-curve/discontinuity-boundary contract shared by sampling
   and rendering.
4. Add platform-level 3D Calculator acceptance tests for Metal presentation,
   camera interaction, selection/highlight, and stale-update behavior.

## Non-blocking follow-up

- Promote commonly used artistic representations such as Torus, Spiral, and
  Helix to semantic objects only when product workflows require them.
- Establish cross-machine performance budgets after the first real Metal/UI
  path exists.

## Linked audit evidence

- [Geometry coverage matrix](3DCalculatorCoverageMatrix.md)
- [Sampling reliability audit](../../SharedLibraries/EMathicaSamplingEngine/Documentation/Phase6_5SamplingReliability.md)
- [Rendering and modeling product audit](Phase6_5_RenderingModelingProductAudit.md)
