# Editor Preview Formula A/B Manual Verification

This phase does not require Codex to drive Simulator UI. Use the existing Debug-only menu:

`Developer`
→ `Read-only Formula Backend`
→ `Legacy` or `SwiftMath`

## Verification Steps

1. Launch the Debug app build.
2. Open any workspace that exposes the inline formula input dock.
3. Enter: `x^2+\sqrt{x}`
4. Capture:
   - `EditorPreview_Legacy.png`
   - `EditorPreview_SwiftMath.png`
5. Switch the simulator to Dark Mode and capture:
   - `EditorPreview_SwiftMath_Dark.png`

## Expected Checks

- Editor Preview follows the same backend toggle already used by ObjectPanel and Inspector.
- Default backend remains `legacy`.
- Switching backend updates only the read-only preview layer.
- Cursor placement, selection, and editing interactions continue to come from `FormulaEditorView`.
- Unsupported SwiftMath markup still falls back:
  - SwiftMath success → SwiftMath
  - SwiftMath failure → Legacy
  - Legacy failure → plain text

## Suggested Stress Inputs

- `x`
- `x^2`
- `x^2+1`
- `\frac{x^2+1}{2}`
- `\sqrt{x^2+1}`
- `\begin{pmatrix}1&2\\3&4\end{pmatrix}`
- `\mathscr{L}`

## Focus Areas

- superscript baseline
- fraction line position
- sqrt left boundary
- matrix row height
- closed-dock preview rendering
- live refresh while typing
- no cursor/hit-testing regression
