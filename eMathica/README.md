# eMathica macOS App composition

The Xcode App target lives in `eMathica.xcodeproj`. Its local SwiftPM dependencies include `PlaneFeature` and `PlaneFeatureApple`, `SpaceFeatureApple` for the Space route, `Persistence` and `PersistenceFileSystem` for the App-owned Space document host, direct `MathSemantics` and `SymbolicComputation` products for the App-owned typed CAS adapter, and `MathKeyboard` for the App-owned Debug playground. The test target directly links the products its tests import.

```text
eMathica App
├── PlaneFeatureApple
    ├── PlaneFeature
    │   ├── DocumentModel / DocumentRuntime
    │   ├── Formula / FormulaUI
    │   ├── FunctionDefinitions / MathSemantics
    │   ├── NumericalComputation / Sampling
    │   └── CanvasCore
    ├── FormulaUIApple → FormulaUI
    ├── MathKeyboardApple → MathKeyboard → FormulaUI
    └── CanvasApple → CanvasCore
└── SpaceFeatureApple
    ├── SpaceFeature
    │   ├── Formula → MathSemantics
    │   ├── NumericalComputation
    │   ├── Geometry
    │   └── CanvasCore
    ├── GeometryPersistence → Geometry
    ├── DocumentModel / DocumentRuntime
    ├── FormulaUIApple → FormulaUI
    └── MathKeyboardApple → MathKeyboard → FormulaUI
```

Space is an experimental sibling route in the App, mounted through the `SpaceFeatureApple` product. `SpaceFeature` owns Formula-to-`MathSemantics.Expr` interpretation and numerical requests; it consumes Geometry and CanvasCore without importing UI frameworks. `SpaceFeatureApple` composes explicit `z=f(x,y)` surfaces, shared-parameter `(x(t), y(t), z(t))` curves, parametric surfaces and implicit `F(x,y,z)=0` previews with SceneKit. Space directly uses `MathKeyboardApple.MathKeyboardView` and `MathKeyboard.MathKeyboardFormulaUIAdapter` for input, plus FormulaUI / FormulaUIApple for structured formula layout, preview and editing through `FormulaAuthoringSurface`; it contains no PlaneFeature dependency. Plane shares these underlying packages and Formula layout/rendering primitives, while its graph overlay and glass container are PlaneFeature-owned. Geometry points, author definitions and camera configurations live in the Space-owned Document history. `MacSpaceDocumentHost` owns AppKit panels, activated security-scope leases, and PersistenceFileSystem archive publication; Space validates and installs restore candidates and acknowledges saves only after a durable receipt. `DocumentPartitionPayload` is the neutral transfer value in DocumentModel, while Persistence retains the archive representation. Regular surface grids, curve polylines, parametric surfaces and implicit meshes remain local display approximations; they are not shared adaptive Sampling results, topology guarantees, or persisted mathematical authority.

```text
App-owned CAS action
├── PlaneFeature (accepted Formula/FunctionDefinition source and basis)
├── MathSemantics (typed Expr, Symbol and Condition)
└── SymbolicComputation (typed derivative candidate)
```

`PlaneCompositionView` owns one `PlaneWorkspaceModel` for the Plane destination lifetime and passes it to `PlaneFormalWorkspaceView`. The feature owns the rows, drafts, viewport, function definitions and sampler tasks. The App admits the workspace through the shared compute coordinator and awaits sampling cancellation before releasing the session. `SpaceFeatureHomeView` owns the Space working session and shared Geometry point store for the feature lifetime, and routes to its explicit surface, parametric curve, parametric surface and implicit surface views. It receives the narrow `SpaceDocumentHost` port; the App implements file panels and archive access without taking Space domain state. The Plane Apple product composes FormulaUI, MathKeyboard, sampling coordination, and Canvas presentation. Explicit `y=f(x)`, parametric `x(t), y(t)`, and polar `r(θ)` inputs use the same Formula/MathKeyboard authoring surface; accepted component definitions are composed into a structured Sampling definition before Plane result acceptance and Canvas projection. Identity, revision, condition, and view basis remain part of result freshness. The typed CAS adapter retains its source identity/revision and never replaces the accepted Formula automatically. The temporary derivative panel is no longer displayed. Piecewise Sampling is available at package level but does not yet have Plane authoring semantics or UI.

The App opens one workbench with Data, Plane and experimental Space. Material Lab and Formula Editor Playground are Debug destinations. Data and Plane share the App-owned compute coordinator.

At startup, the App constructs and injects `AudioNotebookBackendStartupState`. The backend registers Audio and Plane Notebook adapters, provides versioned library, media and Plane definition storage, and retains typed startup failures. AudioFeature, AudioCreation, AudioPlayback and Notebook are linked into the App. Notebook and Audio have no navigation destinations; the injected services are available to future views. `ProductUI` is not linked because its directory currently has only a Design document and no SwiftPM product. No target references `03-Validation`, and no package source is copied into the App.

The App target and its test targets use macOS 14.0, matching the existing Plane realtime validation executable's declared platform. Package tests and the `eMathicaTests` unit-test target pass for the scope listed in the [Sampling & CAS integration report](../03-Validation/Sampling-and-CAS-Integration-2026-10-14.md); the full scheme's UI-test runner could not initialize in this environment. This does not establish every package workflow or the full product document lifecycle.

In Debug builds, the app also exposes **Formula Editor Playground**. It composes the existing Formula value, FormulaUI authoring/layout/renderer, and MathKeyboard UI in an App-owned host so structural input can be exercised without a Plane function definition or CAS interpretation. The host owns only the playground editing session and local undo/redo history; it does not mirror Plane state or introduce another Formula tree. This route is compiled out of Release builds and is a development/validation surface, not a product feature.
