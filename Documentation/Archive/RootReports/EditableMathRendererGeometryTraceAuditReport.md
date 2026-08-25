# EditableMathRenderer Geometry Trace Audit

Date: 2026-08-21  
Phase: X+9C-6A.1

## 1. Diagnostic implementation

Added `EditableMathGeometryTrace`, a DEBUG-only diagnostic observer.  It does
not participate in box measurement, layout, glyph selection, or CoreGraphics
drawing.  In Release builds its trace emission is compiled as no-op.

Tracing is enabled by either:

- The existing `Formula Rendering Debug` UI switch (`debugFramesEnabled`), or
- The Debug launch environment variable
  `EMATHICA_EDITABLE_GEOMETRY_TRACE=1`.

Every enabled trace begins with a build identity record:

```text
[EditableMathRenderer] GeometryTrace: X+9C-6A.1 build=<CFBundleVersion>
```

## 2. LayoutResult trace

For every `EditableMathLayoutNode`, the trace records its type, root-local
absolute frame, local/absolute baseline, and child placements.  It adds
structure-specific data for scripts, fractions, and radicals:

```text
[EditableMathLayoutTrace]
GeometryTrace: X+9C-6A.1
boxType: fractionBox
path: 2
frame: x=19.952, y=0.0, width=22.784, height=47.800050663948056
baseline: local=28.6800182390213, absolute=28.6800182390213
numeratorFrame: x=23.616, y=0.0, width=15.456000000000001, height=19.40002634525299
denominatorFrame: x=19.952, y=28.3760182390213, width=22.784, height=19.424032424926757
ruleFrame: x=19.952, y=24.152018239021302, width=22.784, height=1.056
centerX: 31.344
```

The same run produced, for a radical child:

```text
boxType: radicalBox
radicandFrame: x=34.8, y=31.8000182390213, width=7.936, height=16.000032424926758
radicalGlyphFrame: x=19.952, y=31.8000182390213, width=14.848, height=16.000032424926758
overlineFrame: x=34.8, y=28.3760182390213, width=7.936, height=1.056
ruleThickness: 1.056
```

For a `scriptBox`, it records `baseFrame`, `subFrame`, `supFrame`, and the
corresponding absolute baselines, so a complex fraction script can be assessed
before Canvas rendering begins.

## 3. Renderer-consumption trace

`EditableMathRenderer` now traces each node immediately before visibility
filtering/drawing, and each decoration immediately before its direct draw.
The test-driven CoreGraphics rendering trace includes:

```text
[EditableMathRendererTrace]
GeometryTrace: X+9C-6A.1
boxType: symbolBox
path: 3.2.0
layoutFrame: x=68.81599999999999, y=0.0, width=9.075000000000001, height=16.50003343820572
renderOrigin: x=68.81599999999999, y=0.0
glyphOrigin: x=68.81599999999999, y=12.37502507865429, text=𝑥
baseline: 12.37502507865429
contextTransform: layout=y-down; translate(x, baseline) once; local scale(1, -1); textPosition=(0, 0)
coordinateSource: LayoutResult absoluteFrame / absoluteBaselineY (no width or baseline recomputation)
```

Decorations are separately recorded, for example:

```text
boxType: radicalOverline
ownerPath: 2
layoutFrame: x=44.616, y=29.84852507865429, width=12.1, height=1.452
contextTransform: decoration absolute frame consumed directly; no coordinate transform
coordinateSource: LayoutResult decoration frame (no width or baseline recomputation)
```

## 4. Tests and evidence

Added `EditableMathGeometryTraceTests`:

- Verifies trace coverage for symbol, row, fraction, radical, script, and
  placeholder boxes.
- Verifies required Script/Fraction/Radical fields are present.
- Verifies Renderer trace declares the exact LayoutResult coordinate source and
  single CoreText local transform.
- Performs an actual CoreGraphics render with tracing enabled and asserts the
  input `EditableMathLayoutResult` is unchanged.

Results:

```text
EMathicaFormulaDisplayKit
  swift build -> PASS
  swift test  -> PASS (225 tests, 0 failures)

EMathicaWorkspaceKit
  swift build -> PASS
  swift test  -> PASS (including 258 Swift Testing tests)
```

## 5. Diagnosis conclusion

### Is the fault already in EditableMathLayoutEngine?

Not established for the reported device formula until its new runtime trace is
captured.  The diagnostic output will answer this directly: if `supFrame`,
`subFrame`, `ruleFrame`, or `overlineFrame` is already wrong in
`EditableMathLayoutTrace`, the fault precedes the renderer.

### Does current evidence indicate an EditableMathRenderer coordinate bug?

No for the instrumented CoreGraphics cases.  The renderer receives and uses
the same absolute frames/baselines recorded by the layout result.  It does not
derive child x/y, width, fraction-rule geometry, radical geometry, or a new
baseline.  The only glyph transform is one local y-up bridge after translating
to the recorded baseline.

### Were duplicate transforms, baseline recomputation, glyph-position
offsets, or LayoutResult/Renderer disagreement found?

No duplicate coordinate transform or baseline/width recomputation was found
in the traced route.  The trace preserves enough data to distinguish a future
glyph-outline/font or Canvas-clipping discrepancy from a layout discrepancy;
those remain unproven without a device/simulator capture of the reported
formula.

## 6. Device sampling procedure

1. Build a Debug App with `EMATHICA_EDITABLE_GEOMETRY_TRACE=1`, or enable
   **Formula Rendering Debug**.
2. In Formula Editing Display, enter each sample:

   ```text
   x²
   x^(1/2)
   (a+b)/(c+d)
   √x
   √(x²+y²)
   x_(1/2)^(3/4)
   ```

3. Copy the consecutive `[EditableMathLayoutTrace]` and
   `[EditableMathRendererTrace]` groups sharing one build identity.
4. Compare per-path `frame` / `baseline` from the layout trace with
   `layoutFrame` / `glyphOrigin` in the renderer trace.  Their equality is the
   routing boundary: a visual mismatch after equality is a glyph/canvas issue;
   a mismatch before equality is a layout issue.

No simulator/device trace is claimed in this report because the local
CoreSimulator service remains unavailable.
