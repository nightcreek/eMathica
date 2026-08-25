# CAS P0.5 — Plane Explicit Sampling Delegation

## Scope

This increment migrates the Plane legacy explicit X/Y sampling execution
boundary. Implicit preview remains unchanged. Draft preview, object-rendering,
and explicit hit-test X/Y consumers now enter the semantic overload; the
sampling algorithm and geometry/drawing behavior remain unchanged.

## Before

`PlaneLegacyExplicitSampling` evaluated an `AlgebraExpression` at every sample
point with `[String: Double]` and `AlgebraEvaluator.evaluate`. Although
`AlgebraEvaluator` already projected through the semantic facade, the Plane
service still paid the legacy model and string-keyed environment boundary for
every point.

## After

The primary internal execution path now consumes:

```text
Expr + [Symbol: Double]
→ EvaluationEnvironment
→ ExprEvaluator
→ finite Double
→ PlotSegment
```

The old overloads remain available:

```text
AlgebraExpression + [String: Double]
→ one-time AlgebraSemanticAdapter conversion
→ canonical Expr path
```

The old compatibility policy is checked before adaptation, so unsupported
legacy functions such as the previously rejected `floor`/`ceil` projection do
not gain behavior accidentally.

## Preserved sampling semantics

- sample count and inclusive endpoint loop;
- expanded world bounds;
- discontinuity threshold and segment flushing;
- finite-value filtering;
- explicit X/Y point orientation;
- `[String: Double]` legacy call-site API.

Only the expression/evaluator boundary changed.

## Evidence

| Path | Symbol / test | Evidence |
|---|---|---|
| `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneLegacyExplicitSampling.swift` | `sampleExplicitY/X(Expr, ...)` | Canonical semantic execution overloads |
| same | legacy `sampleExplicitY/X(AlgebraExpression, ...)` | One-time compatibility adaptation |
| `eMathica/eMathicaTests/PlaneExplicitFunctionDiscontinuityTests.swift` | `semanticExplicitSamplingUsesCanonicalExprEvaluator` | Direct semantic Plane sampling validation |
| `SharedLibraries/EMathicaMathCore/Sources/EMathicaMathCore/EvaluationCore/ExprEvaluator.swift` | `evaluate` | Unified numeric owner |

## Validation status

The `eMathica` Debug simulator build succeeds. The targeted App test command
reaches the test target but is currently blocked at link time by existing
undefined `FormulaDisplaySwiftUI` symbols. This is an app dependency/linkage
failure, not a Plane sampling assertion failure. MathCore and WorkspaceKit
package tests remain the executable numeric regression coverage for this
increment.

## Remaining migration boundary

`PlaneDraftPreviewService`, `PlaneObjectRendererView`, and the explicit X/Y
fallback in `PlaneHitTestService` now perform the one-time compatibility
projection at their consumer boundary and call the semantic `Expr` overload
directly. `ProjectPreviewRenderer` implicit evaluation remains out of scope.

## Consumer migration evidence

| Consumer | Semantic entry | Preserved behavior |
|---|---|---|
| `PlaneDraftPreviewService.sampleExplicitY/X` | `semanticExpression(from:)` + `[Symbol: Double]` | 700 samples, viewport derivation, X/Y orientation |
| `PlaneObjectRendererView.drawExplicitY/X` | `semanticExpression(from:)` + `[Symbol: Double]` | size-based sample count, drawing and segment filtering |
| `PlaneHitTestService.sampleExplicitY/X` | `semanticExpression(from:)` + `[Symbol: Double]` | 240–2400 samples, viewport derivation, X/Y orientation and hit threshold unchanged |

The latest targeted Plane App test attempt is blocked during existing
`eMathicaTests` compilation by unrelated FormulaKeyboard and thumbnail symbols
(`MathKeyboardVisualMetrics`, `PlatformThumbnailImage`, and
`ProjectThumbnailImageLoader`). A previous test attempt reached the known
`FormulaDisplaySwiftUI` linker failure. The successful App Debug build verifies
that the migrated Plane consumers type-check and link into the app build
product.
