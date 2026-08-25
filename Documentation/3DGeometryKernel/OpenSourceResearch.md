# eMathica 3D Geometry Kernel — Open Source Architecture Research

> **Research input retained:** The project findings remain source material, but
> their eMathica architecture implications are now governed by the canonical
> [Mathematical Geometry & Sampling Architecture](../GeometryKernel/Architecture.md).

> Status: Phase 1 research deliverable  
> Scope: architecture research only; no production implementation  
> Research snapshot: 2026-07-27

## 1. Executive conclusion

eMathica should build an independent, small, Swift-native 3D geometry kernel.
The reusable ideas are not complete external kernels, but five narrow patterns:

| Source | Pattern to adopt | Pattern to reject |
| --- | --- | --- |
| GeoGebra 3D | explicit construction inputs/outputs, dependency DAG, topological cascade, defined/undefined state, inspectable construction history | large mutable `GeoElement` inheritance tree and coupling of mathematics, presentation, interaction, persistence, and update state |
| Open CASCADE Technology (OCCT) | distinguish mathematical geometry from finite domains/connectivity and from tessellation | B-Rep `Vertex/Edge/Wire/Face/Shell/Solid`, CAD tolerancing, healing, manufacturing-oriented topology |
| FreeCAD | linked inputs, dirty propagation, topologically ordered idempotent recomputation, immutable-looking feature lineage | single-solid `Body` semantics, a global “Tip” as mathematical truth, CAD feature/sub-element history |
| VTK | implicit function → bounded scalar field → isosurface extraction → triangle data; explicit pipeline stages | VTK’s large runtime/type system as an embedded dependency and mesh/data-object-first public API |
| Blender | separate logical grouping, transform parenting, dependency evaluation, and time animation | editable-mesh scene database, generalized content-authoring data blocks, frame-centric animation as kernel truth |

The resulting eMathica flow should be:

```text
Expr / object references
        ↓
Mathematical Geometry Definition
        ↓
Dependency Evaluation
        ↓
Numeric Geometry Snapshot
        ↓
Sampling / Tessellation
        ↓
Renderable Primitives / Geometry Buffers
        ↓
Metal Renderer
```

Mesh data is a disposable, revisioned rendering product. It is never the
authoritative representation of a point, curve, surface, equation, dependency,
or notebook result.

This does not mean treating rendering or modeling-software practice as
secondary. eMathica is a mathematical art application: it should adopt
non-destructive modeling workflows, object/data separation, instances,
evaluated scene snapshots, viewport/final quality profiles, animation inputs,
and a continuously responsive renderer. “Mathematical objects first” and
“real-time viewport first” are compatible when the viewport consumes derived,
revisioned snapshots instead of becoming the source of truth.

## 2. Research method and boundaries

This report uses official manuals, official API references, and upstream source
trees. It does not copy source code. The research asks only:

1. What is the authoritative object?
2. Where are dependencies recorded?
3. How are changes propagated?
4. Where does exact or symbolic meaning end and sampled data begin?
5. Which mechanisms fit a mathematical visualization system rather than CAD or
   content creation?

Versions and documentation sites move independently. Links below identify the
source inspected on the research date; the architectural conclusions do not
depend on a particular minor release.

---

## 3. GeoGebra 3D

### 3.1 Object model

GeoGebra uses `GeoElement` as the broad common object abstraction. The 3D
package specializes it into concrete types including:

- `GeoPoint3D`
- `GeoLine3D`
- `GeoPlane3D`
- `GeoCurveCartesian3D`
- `GeoSurfaceCartesian3D`
- `GeoQuadric3D`
- conics, polygons, polyhedra, rays, segments, and loci

The important observation is not the exact inheritance path of every class.
It is that a geometric item is a live construction element: it has identity,
defined state, coordinates or equations, style/visibility behavior, and links
to algorithms that produce or consume it. For example, current
`GeoPoint3D` is a mutable 4D homogeneous-coordinate object with path/region and
transform behaviors rather than a small immutable coordinate value.

Source:

- [GeoGebra 3D geometry class directory](https://github.com/geogebra/geogebra/tree/main/source/shared/common/src/main/java/org/geogebra/common/geogebra3D/kernel3D/geos)
- [`GeoPoint3D`](https://github.com/geogebra/geogebra/blob/main/source/shared/common/src/main/java/org/geogebra/common/geogebra3D/kernel3D/geos/GeoPoint3D.java)
- [`GeoLine3D`](https://github.com/geogebra/geogebra/blob/main/source/shared/common/src/main/java/org/geogebra/common/geogebra3D/kernel3D/geos/GeoLine3D.java)
- [`GeoPlane3D`](https://github.com/geogebra/geogebra/blob/main/source/shared/common/src/main/java/org/geogebra/common/geogebra3D/kernel3D/geos/GeoPlane3D.java)
- [`GeoQuadric3D`](https://github.com/geogebra/geogebra/blob/main/source/shared/common/src/main/java/org/geogebra/common/geogebra3D/kernel3D/geos/GeoQuadric3D.java)
- [`GeoSurfaceCartesian3D`](https://github.com/geogebra/geogebra/blob/main/source/shared/common/src/main/java/org/geogebra/common/geogebra3D/kernel3D/geos/GeoSurfaceCartesian3D.java)

This gives GeoGebra a uniform live-object system, but the same object hierarchy
also accumulates many roles. That is appropriate for a mature interactive
application with long compatibility history; it is not the right starting
point for a small Swift package.

### 3.2 Algorithms and dependencies

`AlgoElement` is the key dependency mechanism. An algorithm declares `input`
and `output`. Its dependency setup registers the algorithm with each input and
connects outputs to their parent algorithm. GeoGebra’s own source comments
require this registration to occur in topological order.

Each `GeoElement` maintains direct dependent algorithms and an update set sorted
in construction/topological order. A changed object can therefore update itself
and cascade through downstream algorithms. Batched cascade methods merge update
sets so a dependent algorithm is not repeatedly evaluated for every changed
input.

Source:

- [`AlgoElement`](https://github.com/geogebra/geogebra/blob/main/source/shared/common/src/main/java/org/geogebra/common/kernel/algos/AlgoElement.java)
- [`GeoElement`](https://github.com/geogebra/geogebra/blob/main/source/shared/common/src/main/java/org/geogebra/common/kernel/geos/GeoElement.java)

A conceptual construction:

```text
A ──┐
    ├── AlgoLineTwoPoints ──→ line l
B ──┘
```

is therefore both:

- a visible mathematical object graph, and
- an executable graph of construction algorithms.

Changing `A` marks the line-producing algorithm downstream, recomputes `l`, and
continues through anything depending on `l`.

### 3.3 Construction protocol

`Construction` stores an ordered list of construction elements as well as
algorithm lists and label indexes. The public Construction Protocol presents
the construction step by step. Reordering is constrained by minimum/maximum
positions implied by dependencies. Deleting a step also affects dependent
objects.

Source:

- [`Construction`](https://github.com/geogebra/geogebra/blob/main/source/shared/common/src/main/java/org/geogebra/common/kernel/Construction.java)
- [GeoGebra Construction Protocol manual](https://geogebra.github.io/docs/manual/en/Construction_Protocol/)

This makes construction history more than an undo log: it is inspectable
mathematical provenance.

### 3.4 What eMathica should adopt

1. **Explicit definitions and references.** `Line(A, B)` must retain references
   to `A` and `B`; it must not retain only the current numeric endpoints.
2. **Forward and reverse dependency indexes.** Fast invalidation needs both
   “what this object reads” and “what reads this object.”
3. **Topological, batched recomputation.** One edit produces one deterministic
   downstream evaluation transaction.
4. **First-class non-success states.** Missing input, invalid construction,
   conditional definition, no solution, and unsupported operation must be
   structured states rather than `nil` or a fabricated mesh.
5. **Construction provenance.** Notebook cells and commands should be able to
   explain which operation and inputs produced an object.

### 3.5 What eMathica should not adopt

1. **A deep mutable class hierarchy.** Swift value types and closed enums are
   better for persistence, testing, concurrency, and exhaustive switching.
2. **Per-object evaluator ownership.** Persisting closures or mutable algorithm
   instances inside every object complicates `Codable`, `Sendable`, caching,
   and deterministic replay. Persist data definitions; dispatch evaluators
   through services.
3. **Presentation inside the mathematical object.** Style, selection, camera,
   and renderer handles must not define mathematical equality.
4. **Construction order as the only dependency truth.** eMathica should store a
   DAG and keep notebook order as provenance/presentation. The DAG determines
   valid evaluation order.
5. **Unlimited legacy object breadth in the foundation.** Phase 1 core needs a
   deliberately small closed vocabulary.

---

## 4. Open CASCADE Technology

### 4.1 Geometry/topology separation

OCCT distinguishes:

- **Geometry:** coordinate and parametric descriptions such as points, curves,
  and surfaces.
- **Topology:** connectivity and bounded use of geometry, such as a vertex
  corresponding to a point, an edge supported by a curve, and a face supported
  by a surface and bounded by wires.

The official modeling data overview describes a B-Rep shape as geometry
aggregated within topology. Its hierarchy continues through `Vertex`, `Edge`,
`Wire`, `Face`, `Shell`, and `Solid`.

Source:

- [OCCT Modeling Data overview](https://dev.opencascade.org/about/modeling_data)
- [OCCT Modeling Data user guide](https://dev.opencascade.org/doc/overview/html/occt_user_guides__modeling_data.html)
- [OCCT `Geom` package reference](https://dev.opencascade.org/doc/refman/html/package_geom.html)

This separation solves real CAD problems:

- one infinite curve may support a finite edge;
- one surface may support a bounded face;
- multiple topological entities may share underlying geometry;
- adjacency, orientation, shells, and solids remain distinct from analytic
  equations;
- tessellation approximates a shape without replacing the B-Rep.

### 4.2 Does eMathica need the same layering?

It needs the **separation principle**, not the B-Rep model.

The useful simplified layering is:

```text
Mathematical Geometry
Point / Line / Plane / Curve / Surface / Sphere
        ↓
Domain or Boundary
parameter interval / UV domain / optional boundary loop
        ↓
Sampled Representation
point sprites / polyline / triangle mesh
```

Examples:

- `Line3D` is infinite mathematical geometry; a viewport-clipped line segment
  is a rendering product.
- A parametric `Curve3D` owns an optional parameter interval; its polyline is a
  cache.
- A `Surface3D.parametric` owns a UV domain; a triangle grid is a cache.
- A `Surface3D.implicit` is a level set; a marching-cubes mesh is a cache.
- A future `SurfacePatch3D` may refer to an underlying surface plus a UV domain
  and boundary loops without introducing a solid model.

### 4.3 Simplified eMathica topology

No topological types are required in the first coding tranche. When trimmed
objects are needed, add only:

```text
CurveDomain1D
    closed/open parameter bounds

SurfaceDomain2D
    rectangular or predicate-defined UV domain

CurveSegment3D
    underlying Curve3D + CurveDomain1D

SurfacePatch3D
    underlying Surface3D + SurfaceDomain2D + optional boundary curves
```

Do not add `Wire`, `Shell`, or `Solid` until a concrete mathematical
visualization use case requires them. An implicit sphere may classify
inside/on/outside without becoming a CAD solid.

### 4.4 What eMathica should adopt

- Mathematical geometry must survive independently of tessellation.
- Finite domains and trimming must not mutate the underlying curve or surface.
- Sharing underlying definitions is preferable to copying sampled vertices.
- Rendering precision and sampling density must not affect mathematical
  equality.

### 4.5 What eMathica should not adopt

- industrial B-Rep ownership and orientation rules;
- sewing/healing/tolerance stacks;
- STEP/IGES manufacturing semantics;
- Boolean solid modeling as a foundation requirement;
- a large C++ runtime and Swift interop boundary for objects eMathica can model
  directly with `Expr`.

---

## 5. FreeCAD

### 5.1 Parametric document model

FreeCAD’s document contains `DocumentObject` instances with properties.
Link properties connect one object to another. The document maintains
dependencies as an adjacency list, can request a topologically sorted
dependency list, detects cycles, and recomputes touched objects.

Source:

- [FreeCAD `App::Document` reference](https://freecad.github.io/SourceDoc/d8/d3e/classApp_1_1Document.html)
- [FreeCAD `App::PropertyLink` reference](https://freecad.github.io/SourceDoc/d4/d77/classApp_1_1PropertyLink.html)
- [FreeCAD document-object execution guide](https://freecad.github.io/Addon-Academy/Guides/Code/Document-Objects/)

The document-object guidance is especially relevant: derived state is rebuilt
in `execute()`, and execution should be idempotent and should not mutate other
document objects directly. This is a strong model for safe recomputation.

### 5.2 Parametric history

PartDesign stores sequential features inside a `Body`. Each feature builds on
earlier state. The `Tip` is the feature exposed externally as the current final
shape, while earlier features remain available as history.

Source:

- [FreeCAD PartDesign Body](https://github.com/FreeCAD/FreeCAD-documentation/blob/main/wiki/PartDesign_Body.md)
- [FreeCAD feature editing](https://github.com/FreeCAD/FreeCAD-documentation/blob/main/wiki/Feature_editing.md)

The pattern:

```text
Primitive
    ↓
Transform
    ↓
Boolean
    ↓
Result / Tip
```

is a CAD feature history. It is useful because each feature is editable and
downstream shapes recompute.

### 5.3 Mapping to eMathica Notebook

The transferable form is:

```text
Notebook Cell
    ↓ produces
Geometry Object A
    ↓ referenced by
Transform Definition
    ↓ produces
Geometry Object B
```

For eMathica:

- a transformation should normally create a new object referencing the source;
- the source object remains valid mathematical provenance;
- a cell edit replaces definitions transactionally and invalidates downstream
  objects;
- the visible “latest result” is a notebook/application presentation choice,
  not kernel truth;
- history may branch, so it is a DAG rather than a single linear feature stack.

Example:

```text
Cell 1: S = Sphere((0,0,0), 1)
                    │
          ┌─────────┴─────────┐
Cell 2: T = Translate(S, v)  Cell 3: U = Scale(S, 2)
```

FreeCAD’s single `Tip` cannot express both `T` and `U` as equally valid
mathematical results without additional structure. The notebook DAG can.

### 5.4 What eMathica should adopt

- stable object identity plus linked inputs;
- dirty/touched propagation;
- topological recomputation;
- deterministic, idempotent evaluation;
- transaction boundaries for multi-object changes;
- explicit cycle rejection;
- provenance that can be inspected or replayed.

### 5.5 What eMathica should not adopt

- `Body` as a single contiguous solid;
- CAD sub-element naming and face/edge identity;
- implicit replacement of every previous result by one `Tip`;
- mutable feature objects that directly update peers;
- Boolean solid operations as a foundational notebook metaphor.

---

## 6. VTK and scientific visualization

### 6.1 Implicit functions

VTK’s `vtkImplicitFunction` models a real-valued function
`w = F(x, y, z)`. The core operations are evaluating the function and its
gradient at a point. A level set separates inside, on-surface, and outside
regions.

Source:

- [VTK `vtkImplicitFunction`](https://vtk.org/doc/nightly/html/classvtkImplicitFunction.html)

This is a close conceptual match for eMathica:

```text
Surface3D.implicit(
    field: Expr,
    variables: (x, y, z),
    isoValue: Expr
)
```

The mathematical surface should exist without a mesh and without fixed sample
dimensions.

### 6.2 Sampling pipeline

`vtkSampleFunction` evaluates an implicit function on a bounded structured
point set. `vtkMarchingCubes` then accepts a volume of scalar values and emits
one or more isosurfaces as polygonal data.

Source:

- [VTK `vtkSampleFunction`](https://vtk.org/doc/nightly/html/classvtkSampleFunction.html)
- [VTK `vtkMarchingCubes`](https://vtk.org/doc/nightly/html/classvtkMarchingCubes.html)
- [VTK `vtkFlyingEdges3D`](https://vtk.org/doc/nightly/html/classvtkFlyingEdges3D.html)

The important pipeline is:

```text
F(x,y,z), iso value, bounds, quality policy
        ↓
Structured scalar field
        ↓
Isosurface extraction
        ↓
Vertices + indices
        ↓
Normals / bounds / diagnostics
```

VTK also demonstrates that each stage should have an explicit input and output
data contract. `vtkFlyingEdges3D` shows how the extraction stage can later be
replaced by a more scalable implementation without changing the implicit
function abstraction.

### 6.3 Requirements for an eMathica implicit sampler

An implicit mathematical object may be unbounded, but a sampling request must
provide:

- finite 3D bounds;
- an iso value, normally zero;
- a resolution or error budget;
- cancellation and revision identity;
- maximum cell/triangle budgets;
- a finite-value policy;
- a normal policy: symbolic/analytic gradient when available, finite
  differences otherwise.

The sampler must report rather than hide:

- missing bounds;
- non-finite evaluations;
- cells skipped because evaluation is undefined;
- budget exhaustion;
- ambiguous or degenerate surface cases;
- empty isosurface in the requested bounds;
- cancellation or supersession by a newer revision.

### 6.4 What eMathica should adopt

- pure, replaceable pipeline stages;
- explicit spatial bounds and sampling policy;
- scalar-field buffers separate from triangle buffers;
- analytic gradient as part of the implicit-surface contract;
- pipeline-level progress, cancellation, and diagnostics;
- future substitution of a faster contouring algorithm behind one protocol.

### 6.5 What eMathica should not adopt

- VTK’s whole data-object and object-factory runtime;
- a public API in which the sampled volume or mesh is the mathematical object;
- unconditional dense sampling for every edit;
- triangle generation without revision checks and budgets;
- a large cross-platform C++ dependency solely for first-party Apple rendering.

---

## 7. Blender

### 7.1 Scene organization and object hierarchy

Blender distinguishes several relationships that are often incorrectly
collapsed into one “scene graph”:

- Collections logically group objects and do not imply transform inheritance.
- Parenting gives a child a transform relationship to a parent.
- Objects reference content data and have their own transforms.
- The dependency graph determines evaluation order for constraints, modifiers,
  parenting, drivers, animation, and other derived state.

Source:

- [Blender Collections manual](https://docs.blender.org/manual/en/latest/scene_layout/collections/collections.html)
- [Blender Parenting Objects manual](https://docs.blender.org/manual/en/latest/scene_layout/object/editing/parent.html)
- [Blender dependency-graph source directory](https://projects.blender.org/blender/blender/src/branch/main/source/blender/depsgraph)

The central lesson is separation:

```text
logical grouping ≠ transform hierarchy ≠ evaluation dependency
```

eMathica must not use a render-node parent relationship to mean
“mathematically depends on.”

### 7.2 Animation system

Blender stores animation in Actions. Property channels are evaluated by
F-Curves over time; each curve addresses a property by data path and array
index. Keyframes and interpolation determine the value at a frame.

Source:

- [Blender Actions manual](https://docs.blender.org/manual/en/latest/animation/actions.html)
- [Blender F-Curve properties](https://docs.blender.org/manual/en/latest/editors/graph_editor/fcurves/properties.html)

For eMathica, the useful abstraction is not Blender’s property-path system. It
is the idea that **time is an evaluation input**, and animation data is
separate from the static mathematical object.

An eMathica object may contain `Expr` values that reference a time parameter.
The evaluation context supplies that parameter. A timeline invalidates only
objects whose scalar-symbol dependencies include time, then sampling and
render buffers update by revision.

### 7.3 What eMathica should adopt

- separate mathematical dependency DAG from scene transform hierarchy;
- separate object identity from sampled render resources;
- object/data separation so many instances can share evaluated geometry;
- explicit local and world transforms;
- time as an evaluation-context value;
- reusable animation curves as optional producers of parameter values;
- evaluated scene snapshots distinct from editable/source definitions.
- dirty tagging, revision fences, and incremental evaluated-scene publication;
- viewport-quality and final-quality evaluation profiles;
- non-destructive typed operation chains analogous to modifiers, while keeping
  every operation mathematically defined;
- a focused appearance layer for mathematical color fields, transparency,
  line/point style, and procedural art.

### 7.4 What eMathica should not adopt

- Blender’s editable mesh as a primary authoring model;
- arbitrary property-string paths as the kernel API;
- arbitrary plug-in modifiers, physics, unrestricted shader graphs, and the
  full generalized asset-datablock system;
- frame number as a mathematical primitive;
- scene objects that own both mathematical truth and renderer lifecycle.

---

## 8. Cross-project architectural synthesis

### 8.1 Three graphs, not one

eMathica should explicitly distinguish:

| Graph | Edge meaning | Owner |
| --- | --- | --- |
| Mathematical dependency graph | definition reads another object or symbol | `EMathicaGeometry3DCore` |
| Notebook/provenance graph | a cell or command produced an artifact | Notebook/application adapter |
| Render scene graph | transform/group/visibility relationship | Rendering/application layer |

The graphs can refer to the same stable object IDs, but must not share mutation
semantics.

### 8.2 Four representations

| Representation | Example | Authoritative? |
| --- | --- | --- |
| Symbolic definition | plane coefficients as `Expr` | yes |
| Evaluated geometry | numeric plane with finite normalized normal | derived |
| Sampled primitive | clipped grid lines or triangle mesh | derived cache |
| GPU buffer | packed `Float` vertices and indices | disposable cache |

### 8.3 State model

Every evaluated object needs a structured state:

```text
defined
conditional(conditions)
undefined(diagnostic)
missingDependency(ids)
unsupported(capability)
```

This is more important than adopting any particular class hierarchy. Dynamic
mathematics must preserve why an object cannot currently be rendered.

### 8.4 Recommended adoption matrix

| Capability | GeoGebra | OCCT | FreeCAD | VTK | Blender | eMathica decision |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| Symbolic mathematical source | strong | analytic but not CAS-first | property/expression driven | weak | weak | first-class `Expr` |
| Dependency DAG | strong | not central | strong | pipeline DAG | strong | small typed DAG |
| Ordered provenance | strong | weak | strong | weak | weak | notebook/command provenance |
| Geometry/topology split | limited | strong | inherited from OCCT | data topology | mesh topology | simplified domain/boundary split |
| Sampling pipeline | renderer-specific | tessellation | tessellation | strong | evaluated mesh | independent package |
| Render scene hierarchy | view-specific | visualization layer | view providers | renderer pipeline | strong | rendering-only |
| Animation | sliders/parameters | not central | limited | temporal pipeline | strong | time in evaluation context |

### 8.5 Modeling software as a continuing research track

The first report intentionally studies only bounded subsystems, but modeling
software should remain an ongoing source of architecture patterns:

| Research theme | Question for eMathica |
| --- | --- |
| non-destructive operations | how can transform, trim, deform, repeat, and field-driven operations remain typed and inspectable? |
| evaluated data | how are editable definitions converted into immutable snapshots without blocking the viewport? |
| instancing | how can repeated mathematical forms share buffers while varying transforms, time, and appearance? |
| viewport scheduling | how are dirty work, cancellation, coarse previews, and refinement prioritized? |
| selection and picking | how does a rendered primitive map back to a mathematical object, parameter, or construction step? |
| animation | how do timelines and parameter curves feed `GeometryEvaluationContext` without making frames kernel truth? |
| appearance | how can scalar/vector expressions drive color, opacity, width, displacement, and other artistic attributes safely? |
| export | how does a settled, reproducible high-quality render reuse the same definition as the interactive viewport? |

The adoption test is not “does Blender/FreeCAD have this feature?” It is:

1. Does the pattern improve mathematical creation or real-time feedback?
2. Can it be expressed with typed Swift APIs and stable object IDs?
3. Does it preserve `Expr` and construction provenance?
4. Can the renderer remain a derived consumer?
5. Can it be implemented without importing a CAD/DCC runtime wholesale?

---

## 9. Direct answers

### 9.1 Does eMathica need an independent Geometry Kernel?

Yes. Geometry has semantics that neither CAS nor rendering should own:

- typed mathematical objects and valid/invalid conditions;
- construction references and dependency propagation;
- conversions between analytic, parametric, and implicit forms;
- intersection and measurement contracts;
- sampling requests and diagnostics;
- stable identity and notebook provenance.

CAS remains the expression/algebra engine, while rendering consumes only
evaluated and sampled outputs.

### 9.2 Why not use Blender or OCCT directly?

Blender is a general 3D content-creation scene database centered on objects,
editable data, modifiers, animation, and rendering. OCCT is an industrial CAD
geometry/B-Rep kernel centered on precise topology, tolerances, modeling
algorithms, and solid workflows. Both solve a much larger and different
problem, introduce a substantial C/C++ integration boundary, and do not make
eMathica’s `Expr` the authoritative scalar representation.

Their architectural separations are valuable. Their complete runtimes are not
appropriate foundations for a Swift-first mathematical visualization system.

### 9.3 What is the minimum viable object set?

The first compiling foundation should contain:

- `Point3D`
- `Vector3D`
- `Line3D`
- `Plane3D`
- `GeometryObject` protocol
- a closed, Codable geometry value/definition enum
- `GeometryObjectID` and record/revision types
- `GeometryEvaluationContext`, results, and diagnostics
- the dependency DAG

`Sphere`, `Curve3D`, and `Surface3D` belong in the designed public model but can
land after the foundation contracts are proven.

### 9.4 What is the essential integration rule?

```text
MathInput lowers to Expr
    ↓
Command describes intent
    ↓
Geometry backend computes a typed object/effect
    ↓
Application applies Document/Notebook mutation
    ↓
Dependency transaction evaluates
    ↓
Sampling produces buffers
    ↓
Renderer displays
```

No geometry package parses raw text or LaTeX. No command backend mutates
`WorkspaceState`. No renderer evaluates CAS expressions.

## 10. Research references

### GeoGebra

- [Source repository](https://github.com/geogebra/geogebra)
- [3D geometry objects](https://github.com/geogebra/geogebra/tree/main/source/shared/common/src/main/java/org/geogebra/common/geogebra3D/kernel3D/geos)
- [Algorithm dependency base](https://github.com/geogebra/geogebra/blob/main/source/shared/common/src/main/java/org/geogebra/common/kernel/algos/AlgoElement.java)
- [Common geometry element](https://github.com/geogebra/geogebra/blob/main/source/shared/common/src/main/java/org/geogebra/common/kernel/geos/GeoElement.java)
- [Construction model](https://github.com/geogebra/geogebra/blob/main/source/shared/common/src/main/java/org/geogebra/common/kernel/Construction.java)
- [Construction Protocol](https://geogebra.github.io/docs/manual/en/Construction_Protocol/)

### OCCT

- [Modeling Data overview](https://dev.opencascade.org/about/modeling_data)
- [Modeling Data guide](https://dev.opencascade.org/doc/overview/html/occt_user_guides__modeling_data.html)
- [`Geom` package](https://dev.opencascade.org/doc/refman/html/package_geom.html)

### FreeCAD

- [`App::Document`](https://freecad.github.io/SourceDoc/d8/d3e/classApp_1_1Document.html)
- [`App::DocumentObject`](https://freecad.github.io/SourceDoc/d2/de4/classApp_1_1DocumentObject.html)
- [`App::PropertyLink`](https://freecad.github.io/SourceDoc/d4/d77/classApp_1_1PropertyLink.html)
- [Document object execution](https://freecad.github.io/Addon-Academy/Guides/Code/Document-Objects/)
- [PartDesign Body and Tip](https://github.com/FreeCAD/FreeCAD-documentation/blob/main/wiki/PartDesign_Body.md)

### VTK

- [`vtkImplicitFunction`](https://vtk.org/doc/nightly/html/classvtkImplicitFunction.html)
- [`vtkSampleFunction`](https://vtk.org/doc/nightly/html/classvtkSampleFunction.html)
- [`vtkMarchingCubes`](https://vtk.org/doc/nightly/html/classvtkMarchingCubes.html)
- [`vtkFlyingEdges3D`](https://vtk.org/doc/nightly/html/classvtkFlyingEdges3D.html)

### Blender

- [Collections](https://docs.blender.org/manual/en/latest/scene_layout/collections/collections.html)
- [Parenting Objects](https://docs.blender.org/manual/en/latest/scene_layout/object/editing/parent.html)
- [Actions](https://docs.blender.org/manual/en/latest/animation/actions.html)
- [F-Curve properties](https://docs.blender.org/manual/en/latest/editors/graph_editor/fcurves/properties.html)
- [Dependency graph source](https://projects.blender.org/blender/blender/src/branch/main/source/blender/depsgraph)
