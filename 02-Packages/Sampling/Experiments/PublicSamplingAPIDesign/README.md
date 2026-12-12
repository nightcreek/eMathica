# Public Sampling API Design Prototype

This isolated SwiftPM package type-checks a restricted candidate public value model for Plane curves, piecewise curves, and future parameterized Space surfaces.

It depends only on `MathSemantics`; it does not import the production `Sampling`, `PlaneFeature`, `Geometry`, or `SpaceFeature` packages. It contains no sampling algorithm and is not a second runtime contract. The public declarations let a separate test target check that representative request/result call sites compile without `@testable` access.

The prototype exercises typed domains and goals, frame/view identity, bounded work limits, branch-specific domains with one total limit, parameter-to-position correspondence, explicit curve spans, coverage dispositions, independent execution and quality outcomes, evidence levels, and result provenance. It deliberately does not authenticate evidence, validate a complete coverage complex, produce geometry by sampling, prove floating-point error bounds, or guarantee global surface embedding.

Run from the repository root:

```sh
swift test --package-path 02-Packages/Sampling/Experiments/PublicSamplingAPIDesign -c debug
swift test --package-path 02-Packages/Sampling/Experiments/PublicSamplingAPIDesign -c release
```

The package is design evidence only. Public names and ABI remain unfrozen, and no production API or consumer path is changed by this prototype.
