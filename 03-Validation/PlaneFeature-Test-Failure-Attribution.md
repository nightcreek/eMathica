# PlaneFeature Integration Test Failure Attribution

Date: 2026-10-14

## Scope and method

Re-ran the five reported failing test methods in isolation before changing anything. The four Formula/semantic failures reproduced in PlaneFeature's core test target; the `1/x` viewport case reproduced in PlaneFeatureApple. Traced the Formula cases through `AuthoringSession.handle` → `AuthoringResolver` → host proposal application / interpretation. Traced the viewport case from the validation model's Formula edits through its FunctionDefinition and sampling request, then through viewport reprojection.

## Case-by-case conclusions

| Failing test | Before-fix observation | Attribution | Resolution |
|---|---|---|---|
| `conditionCandidateIsNeverCoercedIntoExprAndDiagnosticMapsToLayout` | The comparison key produced `.unhandled`; the test's `proposal(from:)` helper threw `expectedProposal`. | **Stale interaction setup, not a product regression.** FormulaUI intentionally refuses to wrap an arbitrary selected sequence with a comparison template: comparison creates a Condition with two expression branches, rather than one wrapper branch. That policy is documented in `AuthoringResolver.wrapCurrentSelection`'s dispatch. | Updated the test to delete the selected expression first, then construct and fill the Condition. It now verifies the completed comparison remains a Condition candidate and cannot commit into an Expr host. |
| `explicitPiAndSineTemplatesProduceTypedSemanticValues` | Sine insertion on a whole-formula selection committed `sin(x)`, while the test expected an empty `sin(□)` candidate. | **Stale expectation after selection wrapping.** The current contract moves the selected Formula sequence into the sine argument; the prior empty-argument expectation described replace-selection behavior. | Updated the assertion to require the typed `sin(x)` semantic value and Formula structure. The existing old-layout invalidation check remains. |
| `emptyFractionTemplateIsLaidOutBeforeItsBranchesInterpret` | The selected expression was wrapped into the fraction numerator, so the test's expectation that the last node was an empty fraction did not match the resulting Formula. | **Stale setup after selection wrapping.** A non-empty selection intentionally wraps; it does not request a blank template. | Moved the caret to the beginning and inserted a fraction with no selection. The test now checks the empty numerator and denominator remain laid out while the prior accepted FunctionDefinition is retained. |
| `unresolvedAmbiguousAndConditionCandidatesDoNotReplaceAcceptedDefinition` | Unresolved and ambiguous symbols retained the old definition as intended; the final comparison command on a selected range returned `.unhandled`, causing `expectedProposal`. | **Stale interaction setup, not a semantic failure.** This is the same deliberate Condition-vs-expression selection-wrapping boundary. | The test now clears the selected candidate before creating the comparison. It still asserts that the prior FunctionDefinition basis/value remain unchanged. |
| `viewportReprojectionKeepsObservedDiscontinuityAndPartialProvenance` | The graph had one path and `.current`, rather than two paths and `currentPartial`; the test's fixture helper selected the existing expression and then pressed fraction. | **Validation fixture drift, not a viewport reprojection defect.** The helper relied on the old replace-selection meaning of the fraction key. Under the current wrap contract, selecting the existing expression and pressing fraction wraps that expression. The later scripted numerator/denominator edits therefore did not establish the fixture promised by the test name. | Updated `replaceWithReciprocalX()` to explicitly delete the selected expression, insert an empty fraction, then enter `1` and `x`. Added an assertion on the actual sampling request expression to prove it is exactly `1/x`. Reprojection then preserves both segments and partial provenance. |

## Changes

- `02-Packages/PlaneFeature/Tests/PlaneFeatureTests/PlaneFormulaSemanticConsumerTests.swift`: align sine-selection and Condition-candidate scenarios with current FormulaUI selection semantics.
- `02-Packages/PlaneFeature/Tests/PlaneFeatureTests/PlaneFunctionDefinitionHostTests.swift`: create an actually empty fraction at a collapsed caret; clear the expression before testing Condition retention.
- `02-Packages/PlaneFeature/Sources/PlaneFeatureApple/PlaneRealtimePlotView.swift`: correct the validation helper's `1/x` construction sequence after the fraction command became selection-wrapping.
- `02-Packages/PlaneFeature/Tests/PlaneFeatureAppleTests/PlanePlotFrameFreshnessTests.swift`: assert the active sampling request is `1/x` before checking viewport reprojection.

No Formula AST, FormulaUI production logic, FunctionDefinition semantics, Sampling implementation, viewport freshness logic, assertions that weaken semantics, or keyboard layout were changed.

## Verification

- Five focused PlaneFeature test methods: passed after the updates.
- Full PlaneFeature package: 53 core tests and 26 Apple tests passed.
- Formula package: 70 tests passed.
- FormulaUI package: 47 core tests and 14 Apple rendering tests passed.
- MathKeyboard package: 14 tests passed.
- macOS eMathica Debug App `xcodebuild`: succeeded with exit code 0. Xcode printed a non-fatal multiple-destination warning and selected the arm64 My Mac destination.

## Remaining risks

- These results show the current FormulaUI wrapping contract and validation fixture behavior. They do not establish physical mouse/keyboard interaction in a live product window; this task requested test-failure attribution and App build, not manual UI acceptance.
- The `1/x` sampling result remains intentionally partial at `maximumSubdivisionDepth`; this is expected provenance for the finite adaptive sampler, not a complete continuity proof.
