# CAS P0.5 — Non-Finite Analysis Boundary

## 1. Problem

Plane analysis previously had an unsafe boundary around constant numeric expressions. Parser output could contain a constant power, division, or function whose `Double` result was NaN or Infinity; downstream formatting and integer-oriented helpers were not uniformly guarded.

This was especially relevant to sources such as:

- `exp(1000)`
- `ln(0)`
- `\\sqrt{-1}`
- `1/0`

The required behavior is: preserve the expression structure, emit a structured `AlgebraDiagnostic` with error severity, and never terminate the process or silently turn the analysis into a valid finite expression.

## 2. Implementation

### Constant-function validation

`AlgebraSimplifier` now evaluates only constant arguments for the existing supported numeric functions. If the result is non-finite, it appends an error diagnostic and preserves the function node.

### Constant power validation

The parser represents `\\sqrt{-1}` as a power expression. `AlgebraSimplifier` now checks constant `pow` results, emits an error for NaN/Infinity, and preserves the power node instead of returning `.number(nan)`.

### Constant division validation

Constant division by zero and non-finite quotient results now emit an error and preserve the divide node.

### Formatting and integer conversion guards

The following formatters now guard finite values and the representable `Int` range before conversion:

- `AlgebraDisplayFormatter`
- `AlgebraLatexFormatter`
- `AlgebraSimplifier.formatNumber`
- `SingleVariablePolynomial` exponent conversion

Non-finite values are represented textually only at the diagnostic/display boundary; they are not accepted by the numeric compatibility projection.

## 3. Semantic Contract

| Input | Analysis result | Numeric legacy result |
|---|---|---|
| `exp(1000)` | expression retained + error diagnostic | `nil` through facade projection |
| `ln(0)` | expression retained + error diagnostic | `nil` |
| `\\sqrt{-1}` | power expression retained + error diagnostic | `nil` |
| `1/0` | divide expression retained + error diagnostic | `nil` |
| finite constant expression | existing simplified expression | finite `Double` when evaluated |

This boundary does not introduce symbolic simplification or derivation steps. It only prevents invalid numeric values from being mistaken for valid semantic results.

## 4. Verification

`SharedLibraries/EMathicaMathCore/Tests/EMathicaMathCoreTests/PlaneAlgebraGoldenValidationTests.swift` now executes the four source strings above through `AlgebraCore.analyzePlaneLatex` and asserts:

- an error diagnostic exists;
- analysis completes normally;
- a render expression remains available.

The focused regression passed. Full MathCore, MathInputKit, WorkspaceKit and generic app Debug validation must remain green before treating this boundary as closed for App migration.

## 5. Scope and Non-Goals

This change does not modify:

- Plane production services;
- GraphIntent sampling algorithms;
- FormulaKeyboard or FormulaDisplay;
- exact rational arithmetic;
- symbolic rewrite rules;
- equation solving or derivation steps.

## 6. Next Gate

The next CAS iteration can focus on a real derivation-step contract or a semantic input bridge, but App-level Plane golden execution remains a separate gate because the App test target is currently blocked by unrelated FormulaKeyboard compile errors.
