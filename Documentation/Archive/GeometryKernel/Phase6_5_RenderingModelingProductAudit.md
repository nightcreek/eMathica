# Phase 6.5 — Rendering and Modeling Product Audit

> Scope: renderer-neutral scene composition, revision handling, visibility,
> transform propagation, camera state, and diagnostic throughput.
>
> This is a product-hardening audit. It does not change GeometryCore,
> SamplingEngine, Rendering architecture, or Modeling architecture.
>
> Snapshot: 2026-07-28

## Evidence exercised

`EMathicaRenderingCoreTests/Phase65RenderingProductAuditTests.swift` adds
product-flow and diagnostic tests alongside the existing rendering tests.

| Area | Evidence | Result |
| --- | --- | --- |
| Scene reference to primitive | matching object ID and source revision | passes |
| Stale refresh | older primitive revision after a newer view revision | rejected |
| Hidden node | hidden child node | omitted |
| Local hierarchy transform | translated parent plus translated local child | composed correctly |
| Deletion | view object removal | removes only the requested render object |
| Camera state | existing orbit/zoom/pan coverage | passes |
| Large-scene adapter baseline | 100 objects × 10,000 points | 1,000,000 points transformed in 123,452,417 ns on the audit machine |

The timing is a diagnostic baseline, not a cross-machine performance gate. It
measures the renderer-neutral `MathematicalSceneRenderAdapter` only; it does
not measure Metal upload, draw calls, UI composition, or sampling.

## Confirmed boundaries

The audited flow remains:

```text
Geometry object reference
        ↓
MathematicalScene / transform / visibility
        ↓
Validated MathematicalRenderPrimitive
        ↓
MathematicalSceneRenderAdapter
        ↓
Mathematical3DView
        ↓
Metal buffer backend (when available)
```

The audit found no renderer-side evaluation, resampling, CAS call, or geometry
definition mutation. Scene nodes retain `GeometryObjectID` plus source revision
only; they do not copy geometry objects.

## Readiness findings

### Passed product invariants

- Local transforms compose with their parent transform for visible scene nodes.
- Hidden nodes are omitted.
- A primitive whose source revision does not match its scene reference is
  omitted.
- `Mathematical3DView` ignores out-of-order stale updates and rejects mismatched
  sampling-cache identities.
- A scene can contain many independent visible objects without one object's
  transform altering another's result.

### Blocking issues before user-facing 3D Calculator release

1. **Failed validation can still reach rendering.**
   `MathematicalSceneRenderAdapter` preserves a primitive whose
   `validationStatus` is `.failed`. This violates the Phase 6.5 requirement
   that the Quality Gate prevents incorrect mathematical visualization. A
   narrowly scoped follow-up must define the admission policy: normally omit
   failed primitives, retain diagnostics, and allow only explicitly supported
   warning/conditional presentation.

2. **Scene display ordering is not scene ordering.**
   The adapter currently sorts `scene.nodes.values` by UUID. It does not use
   `rootObjectIDs` and child order, so `MathematicalScene.reordering` does not
   determine render order. This blocks reliable multi-object product behavior.

3. **Parent visibility does not propagate.**
   The adapter checks only a node's `isVisible`; a visible child under an
   invisible parent remains renderable. The intended hierarchy visibility
   policy must be implemented and tested before product release.

4. **Interactive UI acceptance is not established.**
   `Mathematical3DView` is a renderer-neutral state model. The Metal backend
   currently creates a position buffer but this audit has no end-to-end view,
   draw-loop, selection, or platform-input test. A real 3D Calculator UI is
   therefore not yet validated.

## Readiness assessment

**3D Calculator status: Needs Improvement.**

The mathematical-rendering data flow and large renderer-neutral adapter path
are stable enough for targeted hardening. The three correctness/scene-semantics
findings above must be resolved before treating the calculator as user-ready;
the missing end-to-end UI acceptance remains a separate product gate.

## Recommended follow-up order

1. Define and implement a rendering admission policy for
   `validated`, `conditional`, `unknown`, and `failed` samples without changing
   sampling results.
2. Make scene traversal derive from root/child order and make effective
   visibility inherit from ancestors.
3. Add platform-level 3D Calculator integration tests for camera input,
   selection/highlight, and actual Metal draw presentation.
4. Re-run the Phase 6.5 audit together with sampling/geometry coverage reports
   and only then decide whether the next product phase is UI hardening or
   Notebook integration.
