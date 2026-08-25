# S7 Vendoring Architecture Proposal

## 1. Recommended target shape

Proposed package structure:

```text
EMathicaFormulaDisplayKit/
├── Sources/
│   ├── EMathicaFormulaDisplayCore/
│   ├── EMathicaFormulaDisplaySwiftUI/
│   └── EMathicaFormulaDisplayVendor/
│       └── SwiftMath/
├── Resources/
│   └── Fonts/
└── Tests/
    ├── EMathicaFormulaDisplayCoreTests/
    ├── VendorCompatibilityTests/
    └── FormulaInteractionTests/
```

## 2. Import boundary

Recommended rules:

- `EMathicaFormulaDisplayVendor`
  - can import vendored SwiftMath source
- `EMathicaFormulaDisplayCore`
  - can depend on `EMathicaFormulaDisplayVendor`
  - exposes only eMathica-owned types
- `EMathicaFormulaDisplaySwiftUI`
  - depends only on `EMathicaFormulaDisplayCore`
- `EMathicaWorkspaceKit`, `Plane`, `Notebook`
  - must not import vendor target directly

This matches current package layering:

- `EMathicaFormulaDisplaySwiftUI` already depends only on `EMathicaFormulaDisplayCore`
  - Evidence: `SharedLibraries/EMathicaFormulaDisplayKit/Package.swift:26-39`

## 3. Public API rule

Third-party types must remain internal to the vendor boundary.

Do not expose in public eMathica API:

- `MTMathUILabel`
- `MTMathList`
- `MTMathListDisplay`
- `MTMathAtom`
- `MathFont`

Public eMathica surface should remain:

- `FormulaDisplayMarkup`
- `FormulaDisplayEngine`
- `FormulaRenderPlan`
- eMathica-owned geometry/hit-region structs

## 4. Adapter design

Recommended split inside `EMathicaFormulaDisplayCore`:

- `FormulaDisplayMarkup`
  - stays as external input boundary
- `FormulaDisplayProjection`
  - continues to serialize eMathica AST/edit state into controlled markup
- `SwiftMathAdapter`
  - internal
  - transforms controlled markup into either:
    - plain LaTeX for read-only path
    - package-internal `MTMathList` with extra cursor/placeholder atoms for interactive path
- `SwiftMathGeometryExtractor`
  - internal
  - walks display tree and emits eMathica-neutral geometry structs

## 5. Migration-period renderer strategy

Recommended dual-path period:

- keep current self-rendered `FormulaRenderPlan` path alive
- add vendor-backed render plan path under feature flag

Suggested flags:

- `useVendorSwiftMathForPreview`
- `useVendorSwiftMathForObjectPanel`
- `useVendorSwiftMathForEditorSurface`

Why:

- preview/object-panel are lower-risk than editor interactions
- allows A/B visual comparison without breaking current cursor tests immediately

## 6. Suggested rollout order by surface

1. formula preview / read-only small formulas
2. object panel formulas
3. workspace preview strip / notebook read-only formulas
4. interactive editor display
5. export / thumbnail path

## 7. Third-party governance layout

When formal integration starts, two-layer governance required:

- in actual using repo:
  - `SharedLibraries/EMathicaFormulaDisplayKit/THIRD_PARTY_NOTICES.md`
  - `SharedLibraries/EMathicaFormulaDisplayKit/ThirdParty/Licenses/SwiftMath/...`
- in Hub:
  - project-family overview entry

Vendor file records must include:

- upstream repo
- full commit
- file mapping
- local modifications
- font license mapping

## 8. Why not direct SPM dependency

This audit does not recommend direct external SPM dependency as the main path.

Why:

- eMathica needs controlled third-party governance with local license texts
- editor interactions likely need package-internal adjustments
- fixed-source vendoring improves reproducibility and patch control
- current policy explicitly emphasizes controlled source vendor management

## 9. Final architecture recommendation

Recommended shape:

- **use SwiftMath as a vendored internal rendering engine**
- **keep eMathica AST, cursor state, placeholder state, serializer, and public API**
- **expose only eMathica-owned render plans and hit regions**
