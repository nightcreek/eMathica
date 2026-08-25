# eMathica Geometry Artifact Schema v1 Freeze

> Status: Phase 1A schema preparation  
> Scope: mathematical artifact persistence; no production implementation

## 1. Schema identity

```text
schemaID: org.emathica.geometry.artifact
schemaVersion: 1
```

The schema ID is stable. The integer version changes only when the persisted
contract changes incompatibly or requires a migration step.

## 2. Artifact envelope

```json
{
  "schemaID": "org.emathica.geometry.artifact",
  "schemaVersion": 1,
  "artifactID": "stable-object-id",
  "revision": 1,
  "semanticKind": "point",
  "definition": {
    "representation": "literal",
    "space": "R2",
    "payload": {}
  },
  "dependencies": [],
  "provenance": {}
}
```

The example intentionally uses a minimal point-shaped payload. It does not
implement or freeze the complete semantic catalog.

## 3. Persistence rules

Persist:

- semantic kind and typed definition payload;
- exact/symbolic expressions as MathCore-compatible encoded values;
- stable object ID and revision;
- dependency references;
- provenance and schema metadata.

Never persist as mathematical truth:

- Mesh vertices or faces;
- GPU buffers or buffer IDs;
- camera, renderer, material or scene state;
- a sampled approximation in place of the definition.

Meshes and render snapshots may be external caches owned by presentation
packages, keyed by artifact ID, revision, profile and strategy version.

## 4. Versioning and unknown versions

- v1 readers accept exactly `schemaID` plus a supported version.
- Unknown future versions are preserved as opaque document artifacts when the
  document container supports preservation; they are not guessed or silently
  downgraded.
- Unsupported versions produce an explicit `unsupportedSchemaVersion` result
  at the GeometryDocument adapter boundary.
- Every migration is a named, deterministic transformation from one version
  to the next, with round-trip fixtures where lossless migration is claimed.
- Schema migrations belong to the document/geometry adapter boundary, not to
  MathCore, SamplingEngine or Rendering.

## 5. Phase 1A scope

Phase 1A freezes the envelope, IDs, version policy and unknown-version
behavior. It does not implement Sphere, Curve, Surface, Mesh caches or a full
artifact decoder.
