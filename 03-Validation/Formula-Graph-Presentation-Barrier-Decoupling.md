# Formula–Graph Presentation Barrier Decoupling

结果标记：`FORMULA_GRAPH_PRESENTATION_BARRIER_READY`  
验证日期：2026-10-11  
实现位置：[PlaneRealtimePlotView.swift](../02-Packages/PlaneFeature/Sources/PlaneFeatureApple/PlaneRealtimePlotView.swift)  
前序产品视图证据：[Product Realtime Plot View First Slice](Product-Realtime-Plot-View-First-Slice.md)

## Contract

Formula remains the authoring/editing projection. FunctionDefinition remains the graph mathematical authority. Plane owns sampling and current-result freshness. Canvas remains a presentation consumer.

When the host confirms a Formula edit, it installs the Formula layout/frame and immediately attempts interpretation and FunctionDefinition acceptance. This semantic path does not wait for Formula drawing, AppKit transaction completion, a Canvas frame, or display scanout. Accepted FunctionDefinition changes can start or supersede sampling while the Formula frame is still drawing.

The graph presentation barrier is presentation-only. A result may become accepted and ready in Plane before it can replace the graph currently shown by the View. The barrier retains a current result candidate with its source `FormulaBasis`, `FunctionDefinitionBasis`, and `SamplingBasis`; it publishes the candidate only after the corresponding latest Formula frame reaches the configured milestone and all three bases still match.

The selected milestone is: the latest Formula render input was accepted, then its AppKit/Core Animation transaction completion callback arrived. Frame installation alone does not establish completed drawing. The callback confirms completion of the associated rendering transaction, but does not claim physical display scanout. It never decides whether the Formula is mathematically valid and never cancels valid sampling work.

Identities remain separate:

- `FormulaBasis`: authoring structure/source freshness
- `FormulaFrameIdentity`: Formula render input and completion freshness
- `FunctionDefinitionBasis`: accepted graph definition freshness
- `SamplingBasis`: computation request/provider freshness
- `PlanePlotFrameIdentity`: Plane presentation/render freshness

## Verified

- A confirmed Formula edit runs semantic interpretation/acceptance without waiting for any render callback. The delayed-frame test observes a newer FunctionDefinition and a completed Sampling result while Formula transaction completion is still absent.
- Formula layout updates before sampling completes. Sampling runs through the existing coordinator; the slow evaluator fixture does not block the Formula authoring path.
- If sampling finishes first, the Plane result is held as pending presentation. The previous curve retains its old basis; the new curve installs only after the matching latest Formula milestone.
- Completion from an older Formula frame cannot release the latest pending graph. A stale sampling ticket cannot publish after a newer definition takes ownership.
- Rapid accepted edits converge on the latest FunctionDefinition/result. A pending result is cleared by explicit deletion; a late Formula frame callback or sampling completion cannot restore a graph.
- Incomplete Formula editing leaves the previous accepted FunctionDefinition and `.current` graph intact. This remains distinct from a newly accepted definition whose sampling is in progress and whose old graph is only a fallback.
- The test suite covers current `PlaneFeatureApple` model/barrier behavior, including slow Formula completion, sampling-before-frame completion, rapid edits, incomplete input, stale callbacks, and deletion.
- `swift test --package-path 02-Packages/PlaneFeature`: 37 core tests and 9 Apple/frame tests passed, including the explicit `x → x² → x²+1 → x²+2` latest-coherent-pair case.
- `swift build --package-path 03-Validation/Plane-Realtime-Plot-App`: passed.
- A macOS validation window was observed with the Formula-frame delay control enabled: status showed `ready · awaiting Formula frame` while graph publication was held, then changed to the new current graph after the frame milestone. This is a window-level validation harness, not a product interaction design.

## Unverified and bounded

- A real hidden/occluded window lifecycle was not separately exercised. The controlled delayed callback validates the hold/release behavior. If a View cannot produce the callback while unavailable, semantic state and sampling still progress; the candidate remains pending. On restoration, identity checks allow only the latest coherent Formula/graph pair to publish.
- No physical display scanout guarantee is made.
- No axes, grid, pan/zoom, gestures, keyboard redesign, multiple functions, animation, or cross-platform renderer work is included.

## Authority and status

The barrier controls only presentation eligibility. Formula renderer callbacks do not determine semantic acceptance. Plane and the sampling coordinator retain graph freshness authority; Canvas only consumes immutable presentation data. No architecture decision status was changed; canonical statuses remain listed in [Architecture Decision Status](Architecture-Decision-Status.md).

The result is sufficient to proceed to viewport/zoom/pan product interaction work while retaining the existing mathematical and presentation authority boundaries.
