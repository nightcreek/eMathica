# OpenMathInk Dataset Core

This package defines a Foundation-only handwriting dataset format for the
OpenMathInk Collector. It records structured traces, not screenshots.

```
InkPoint -> InkStroke -> InkSample + InkSampleLabel -> JSON dataset export
```

Points retain coordinate, timestamp, pressure, altitude, and azimuth. The
model uses InkML-compatible trace concepts while remaining Codable JSON for
local collection and dataset export. Labels carry raw LaTeX plus an optional
opaque MathInput-compatible source/AST payload; this package never parses it.

The package intentionally does not import PencilKit, Notebook, MathObject,
CAS, OCR, or ML frameworks. A Collector UI adapter may translate a platform
stroke capture into these public types later.
