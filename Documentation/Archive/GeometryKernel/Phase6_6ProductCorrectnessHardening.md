# Phase 6.6 — Product Correctness Hardening

## Result

**3D Calculator status: Ready for Device Validation.**

This phase made only narrow correctness and validation-boundary changes. It
does not add geometry objects, solver behavior, sampling strategies, Notebook
integration, export, or a new calculator.

## Correctness boundaries completed

| Phase 6.5 blocker | Phase 6.6 result |
| --- | --- |
| Failed sample entered normal rendering | `MathematicalRenderAdmissionController` admits only `validated` and `conditional` samples. `failed` and `unknown` become diagnostic-only records without geometry positions. |
| Curves could be connected across discontinuities | `CurveSampleResult.segments` is authoritative. Rendering preserves `curveSegments` in one primitive; no edge is implied between segments. |
| UUID ordering ignored model hierarchy | Scene rendering uses deterministic preorder: declared roots, then declared child order. |
| Parent visibility did not hide children | Effective visibility is inherited as `parentVisible && node.isVisible`. |
| Device validation preparation absent | Camera, admitted-object selection/highlight state, and admitted-sample Metal position-buffer upload have focused validation coverage. |

## Compatibility and safety

- Legacy curve samples decode as one continuous segment; new samples encode
  explicit segments.
- Legacy renderer primitives decode as one curve segment when appropriate.
- Persisted `RenderableMathematicalSample` data rejects failed or unknown
  validation states during decoding.
- Existing flattened `CurveSampleResult.samples` remains available for source
  compatibility but is not an instruction to connect samples.
- Conditional samples retain warnings/diagnostics and remain renderable.
- Failed/unknown samples remain available only as diagnostic metadata, not
  normal render geometry.

## Regression evidence

| Package | Result |
| --- | --- |
| EMathicaGeometryCore | 35 tests passed |
| EMathicaGeometrySolver | 7 tests passed |
| EMathicaSamplingEngine | 46 tests passed |
| EMathicaRenderingCore | 27 tests passed |
| EMathicaModelingCore | 6 tests passed |

Focused additions cover `tan(x)`, `1/x`, `log(x)`, `sqrt(x)`, legacy segment
decoding, admission of validated/conditional samples, rejection of failed and
unknown samples, deterministic nested traversal, inherited visibility,
sibling reorder, Camera state, selection/highlight state, and Metal position
buffer preparation when a Metal device is present. Tangent overlays also
compute independently per curve segment.

## Device-validation boundary

The package-level mathematical/rendering chain is now safe to validate on a
real device:

```text
Validated or conditional mathematical sample
        ↓
RenderableMathematicalSample
        ↓
Scene traversal and effective visibility
        ↓
Segment-preserving render primitive
        ↓
Mathematical3DView selection/camera state
        ↓
Metal position-buffer upload
```

This is not a claim that an application-level 3D canvas has already passed UI
acceptance. The next phase must exercise an actual view/draw loop and input
events on target devices.
