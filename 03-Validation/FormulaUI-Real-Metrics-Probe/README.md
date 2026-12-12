# FormulaUI Real Metrics and Renderer Probe

This isolated macOS SwiftPM test package uses CoreText/CoreGraphics/Foundation only from its test target. It depends on the repository's Formula and FormulaUI products; it does not change either package manifest or import platform frameworks into FormulaUI core. The CoreText provider emits FormulaUI's platform-neutral resolved shaped-run values, reads the tested OpenType MATH constants, and reports single-glyph radical limits. A test-only offscreen renderer consumes the resulting LayoutPlan glyph IDs/positions and platform-side CTFont resource lease without reshaping. Neither component is a production font backend or renderer.

Run from this directory:

```sh
swift test
swift test -c release -Xswiftc -DFORMULA_PERFORMANCE_PROBE --filter RealMetricsProbeTests/testPerformanceCharacterization
swift test -c release -Xswiftc -DFORMULA_RENDERER_PERFORMANCE_PROBE
```

The performance-only FormulaUI instrumentation is enabled by the compiler define. Font identity and OpenType MATH values are discovered from the current macOS installation at runtime; the report records the exact font and OS used. No font files are copied into this package.

The current probe compares the measured-tree/shaped-run implementation with the original Release baseline recorded in `../FormulaUI-Real-Metrics-Contract-Probe-Report.md`. Shaping/MATH results are in `../FormulaUI-Shaping-and-Math-Metrics-First-Slice-Report.md`; offscreen renderer and font resource lease results are in `../FormulaUI-First-Renderer-Probe-Report.md`.
