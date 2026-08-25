# SurfaceRuntimeRepresentationConsumerV2 Compile Error Audit

审计日期：2026-08-10
审计范围：`SurfaceRuntimeRepresentationConsumerV2`、Space V2 runtime 调用链，以及最近加入的 Set membership cache 代码。
约束：本审计只读，不修改生产代码、不修改采样器、GraphClassifier 或 persistence。

## 1. Executive findings

| 报告的诊断 | 当前源码证据 | 结论 |
| --- | --- | --- |
| `Cannot find 'membershipCacheStore' in scope` | 唯一同名符号是 `SetRepresentationGeneration.swift:911–920` 的 `private` helper；当前 `SurfaceRuntimeRepresentationConsumerV2.swift` 没有该标识符 | 如果某个未同步/旧版本的 Space 文件调用了它，这是跨文件/模块可见性和依赖边界错误；不是当前 WorkspaceKit helper 的定义缺失 |
| `Generic parameter 'Subject' could not be inferred` | 当前相关源码没有 `Subject`、`withObservationTracking` 或显式 Observation 泛型调用；`WorkspaceState` 仅在 `@Observable` 宏入口使用 Observation | 当前工作树无法定位到用户级泛型调用的确切行；最可能是 Observation 宏展开或 stale/incremental diagnostic 的传播。需要完整 Xcode 文件/行号或宏展开结果才能确认 |

这两条错误不属于同一个依赖链。Set membership cache 代码没有使用 Observation，也没有定义名为 `Subject` 的泛型，因此没有证据表明 membership cache 直接导致 `Subject` 诊断。

## 2. Current architecture

### 2.1 Set membership and sampling path

```mermaid
flowchart LR
    A[Set semantic artifact] --> B[SetSemanticToMembershipGenerator]
    B --> C[SetMembershipRepresentation]
    C --> D[SetMembershipCacheStore]
    D --> E{"membershipCacheStore<br/>file-private helper"}
    E --> F[SetMembershipToSamplingGenerator]
    E --> G[SetMembershipToAdaptiveSamplingGenerator]
    F --> H[RegionSampler2D]
    G --> I[RegionCellTree / adaptive sampling]
    H --> J[SetArtifactRepresentationBox]
    I --> J
```

The cache is an upstream Set-evaluation concern. A representation generator extracts or reconstructs a cache store, passes it to `SetMembershipEvaluator` as a metrics recorder, and wraps the evaluator in `CachedSetMembershipEvaluator`. The helper does not form a public service or an injectable Space dependency.

### 2.2 Space surface representation path

```mermaid
flowchart LR
    W[Workspace / Space view context] --> F[SurfaceRuntimeFacadeV2]
    F --> C[SurfaceRuntimeControllerV2]
    C --> S[SurfaceSamplingSessionV2]
    S --> SS["SurfaceSamplingSnapshotV2<br/>region snapshots"]
    SS --> R[SurfaceRuntimeRepresentationConsumerV2]
    R --> M[SurfaceRepresentationRuntimeManagerV2]
    M --> B[SurfaceRepresentationRenderingBridgeV2]
    B --> V[Viewport clipper]
    V --> G[Mathematical3DView]
```

The current Space path has no edge from `SetMembershipCacheStore`, `SetArtifactMembershipResolver`, or `SetRepresentationGeneration` into `SurfaceRuntimeRepresentationConsumerV2`. The consumer receives immutable surface snapshots and viewport clip bounds; it does not receive a Set definition, membership evaluator, or cache.

## 3. File locations and symbol ownership

| File | Relevant symbols | Ownership / visibility |
| --- | --- | --- |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetRepresentationGeneration.swift:134–171` | `SetSemanticToMembershipGenerator` | Creates `SetMembershipRepresentation` with a new `SetMembershipCacheStore` |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetRepresentationGeneration.swift:174–235` | `SetMembershipToSamplingGenerator` | Extracts cache and builds cached evaluator for regular sampling |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetRepresentationGeneration.swift:252–?` | `SetMembershipToAdaptiveSamplingGenerator` | Extracts cache and builds cached evaluator for adaptive sampling |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetRepresentationGeneration.swift:636–?` | spatial representation generator | Also uses the cache when it must derive a 2D spatial representation from membership |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetRepresentationGeneration.swift:911–920` | `membershipCacheStore(from:artifactKey:)` | `private`; visible only within this source file |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetArtifact.swift:27–118` | `SetMembershipCacheStore` | Public runtime-only bounded cache class; snapshot is the serializable artifact data |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetArtifactRepresentation.swift:58–138` | `SetMembershipRepresentation` | Stores optional runtime `cacheStore` and materialized cache snapshot |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetArtifactMembershipResolver.swift` | `SetArtifactMembershipResolver` | Workspace/Set-reference resolver; owns stores keyed by source object ID, not Space runtime injection |
| `SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift:7–13` | `Observation`, `@Observable`, `WorkspaceState` | Observation macro entry point; no membership cache property |
| `eMathica/eMathica/CalculatorModules/Space/Services/SurfaceRuntimeRepresentationConsumerV2.swift:13–177` | `SurfaceRuntimeRepresentationConsumerV2` | Receives snapshots and viewport bounds; no cache dependency or `Subject` symbol |
| `eMathica/eMathica/CalculatorModules/Space/Services/SurfaceRuntimeControllerV2.swift:15–177` | `SurfaceRuntimeControllerV2` | Owns sampling sessions/snapshots; no membership cache injection |
| `eMathica/eMathica/CalculatorModules/Space/Services/SurfaceRuntimeFacadeV2.swift:41,96–108` | `SurfaceRuntimeFacadeV2` | Constructs the consumer with its default initializer and passes snapshots only |

## 4. Error 1 — `membershipCacheStore` not found

### 4.1 Exact definition

The only exact identifier match in the current workspace is:

```swift
// SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/SetRepresentationGeneration.swift:911–920
private func membershipCacheStore(
    from box: SetArtifactRepresentationBox,
    artifactKey: SetArtifactKey
) -> SetMembershipCacheStore {
    guard case .membership(let representation) = box.payload else {
        return SetMembershipCacheStore(artifactKey: artifactKey)
    }
    return representation.cacheStore
        ?? SetMembershipCacheStore(
            snapshot: representation.materializedCacheSnapshot,
            artifactKey: artifactKey
        )
}
```

This is a file-private free function. It is not a member of `SurfaceRuntimeRepresentationConsumerV2`, not exported by `EMathicaSamplingEngine`, and not a public API of `EMathicaWorkspaceKit`. The cache type itself is separate:

```swift
// SetArtifact.swift:42
public final class SetMembershipCacheStore: ...
```

The current Space consumer contains neither a property nor a call named `membershipCacheStore`; its stored dependencies are the runtime manager, rendering bridge, viewport clipper, and revision dictionaries (`SurfaceRuntimeRepresentationConsumerV2.swift:13–25`).

### 4.2 Intended dependency path

The current Set integration establishes this path:

1. `SetSemanticToMembershipGenerator.generate` creates a `SetMembershipRepresentation` and places a `SetMembershipCacheStore` in its runtime-only `cacheStore` field (`SetRepresentationGeneration.swift:160–165`).
2. The regular, adaptive, and spatial Set representation generators retrieve that store with the file-private helper (`SetRepresentationGeneration.swift:215`, `293`, `666`).
3. Each generator creates a `SetMembershipEvaluator`/`CachedSetMembershipEvaluator`, using the store for bounded lookup and metrics, then emits a Set representation.
4. `SetArtifactMembershipResolver` is a separate resolver that can create per-artifact stores from persisted cache snapshots. It is not part of the Space facade/controller initializer chain.

There is no constructor parameter or property carrying `SetMembershipCacheStore` through:

```text
SurfaceRuntimeFacadeV2
  -> SurfaceRuntimeControllerV2
  -> SurfaceSamplingSessionV2
  -> SurfaceRuntimeRepresentationConsumerV2
```

The consumer's default construction is `SurfaceRuntimeRepresentationConsumerV2()` (`SurfaceRuntimeFacadeV2.swift:41`), and the consumer's `apply` input is limited to surface/region snapshots, viewport bounds, and a `Mathematical3DView` (`SurfaceRuntimeRepresentationConsumerV2.swift:31–37`).

### 4.3 Was the recent Set cache integration the source?

**Architectural assessment: likely, but only if the reported error comes from a different or stale revision of the Space file.**

The Set integration introduced a helper with a deceptively general name, but kept it `private` in a WorkspaceKit implementation file. A patch that copied a call such as `membershipCacheStore(from:artifactKey:)` into `SurfaceRuntimeRepresentationConsumerV2` would fail for two independent reasons:

- Swift file-private visibility prevents the Space source file from seeing the helper, even if both files were compiled in the same app target.
- The Space target does not import the Set representation-generation API as a dependency, and the consumer has no `SetArtifact`/`SetArtifactKey` input from which the helper could operate.

That would be a missing dependency introduced by an incomplete cross-layer integration, not a missing initialization of the existing Space consumer. The correct ownership boundary, as evidenced by current code, is for Set membership caching to remain upstream of surface representation consumption. The consumer should consume already-produced immutable surface geometry/sampling data and should not evaluate Set membership or reach into the Set artifact cache.

**Important current-tree qualification:** `rg` finds no `membershipCacheStore` reference in `SurfaceRuntimeRepresentationConsumerV2.swift`, and the current WorkspaceKit helper compiles in its own package target. Therefore the exact reported diagnostic cannot be reproduced from the checked source snapshot. It most likely refers to an uncommitted/older file, stale DerivedData, or a diagnostic captured during a partial integration.

## 5. Error 2 — `Generic parameter 'Subject' could not be inferred`

### 5.1 What is and is not present

The current Space consumer, facade, controller, and Set cache files contain no source-level occurrence of:

- a type or declaration named `Subject`;
- `withObservationTracking`;
- an explicit Observation `access`, `willSet`, `didSet`, or `withMutation` call;
- Combine `Subject` types such as `PassthroughSubject`.

The only relevant Observation source entry point in the inspected path is:

```swift
// SharedLibraries/EMathicaWorkspaceKit/Sources/EMathicaWorkspaceKit/WorkspaceState.swift:7–13
import Observation

@MainActor
@Observable
final class WorkspaceState { ... }
```

The Observation SDK exposes internal/generated APIs whose signatures include a generic `Subject` parameter. `@Observable` expands into access/mutation tracking code that uses those APIs. A compiler diagnostic referring to `Subject` can therefore be emitted from macro expansion even when the user source does not spell `Subject`.

### 5.2 Exact inference failure supported by current evidence

The exact source expression that failed to infer `Subject` is **not present in the current workspace snapshot**. No compiler log containing a file/line for this diagnostic was found, and a source search produces no explicit generic call to inspect. Consequently, it is not evidence-backed to assign the error to a particular line in `SurfaceRuntimeRepresentationConsumerV2`.

The strongest source-level explanation is:

```text
@Observable expansion / Observation tracking call
    -> generated generic operation with Subject
    -> compiler cannot determine the observation subject/key path
    -> diagnostic is surfaced at the macro use site or an apparently related caller
```

If the original Xcode highlight is inside a changed Observation closure, the unconstrained item is normally the observation root/return subject (or a key-path/member used by the tracking operation). That is a diagnostic interpretation, not a confirmed call site in this tree. The current evidence does not justify claiming that the Space consumer itself is missing a `Subject` type parameter.

### 5.3 Root-cause boundary

The `Subject` error is most consistent with one of these source-state conditions, in descending likelihood:

1. An Observation macro expansion failure in `WorkspaceState` or another `@Observable` type, surfaced through incremental compilation at a related Space file.
2. A stale DerivedData/module artifact compiled against a different Observation or Swift language mode than the current source.
3. An uncommitted source revision that added an unconstrained Observation call or generic closure and is not present in the current checkout.

It is **not** explained by the Set membership cache integration: the cache files import Foundation/MathCore/SamplingEngine, do not import Observation, and have no `Subject` references.

## 6. Read-only validation performed

| Check | Result | Interpretation |
| --- | --- | --- |
| Search for exact diagnostics in workspace and `/private/tmp` | No matching compiler log found | Reported diagnostics are not preserved in the checked tree |
| Search for `membershipCacheStore` | Matches only Set representation generation, including helper at lines 911–920 | No current Space consumer reference |
| Search for `Subject` / Observation tracking calls in relevant Swift sources | No explicit user-level matches; `WorkspaceState` has `@Observable` | Supports macro-expansion/stale-diagnostic hypothesis |
| `swift test` in `SharedLibraries/EMathicaWorkspaceKit` | Package target compiled; test run had four unrelated behavioral failures in collection/sequence suggestion tests | Set membership cache sources are syntactically/type-correct in their package target; this is not a full app build |
| Full app `xcodebuild` | Not available in this environment because the requested iOS 26.5 simulator/runtime destination is missing | Cannot use app build to corroborate the two reported diagnostics |

The manual isolated `swiftc` probes are not used as app evidence: they were affected by package module language-version/artifact mismatch and Observation macro sandbox/plugin availability. They do not establish a production compile failure.

## 7. Recommended next diagnostic phase (no fixes implemented)

1. Capture a clean Xcode build diagnostic with the complete absolute file path and line/column for each error. In particular, distinguish the current checked file from any generated or stale source revision.
2. Clean the app's DerivedData/module cache and rebuild the same target, then record whether `membershipCacheStore` is still highlighted. This separates a stale dependency graph from a source-level reference.
3. If `membershipCacheStore` is highlighted in Space code, inspect the exact diff that introduced that call. Confirm whether the call crossed from WorkspaceKit Set generation into Space representation consumption; that is the boundary violation identified above.
4. If `Subject` is highlighted at `@Observable` or an Observation closure, request the macro-expanded source/diagnostic notes from Xcode before assigning a fix. The current tree has no concrete generic invocation to audit.
5. Re-run the full application target after the correct simulator/runtime is available. The WorkspaceKit package result alone cannot prove the app target's generated Observation code or package linkage.

## 8. Final status

- `membershipCacheStore` ownership and visibility are identified: file-private Set representation-generation helper at `SetRepresentationGeneration.swift:911–920`; public cache type at `SetArtifact.swift:42`.
- No intended dependency-injection path exists from Set membership cache into `SurfaceRuntimeRepresentationConsumerV2`; current Space architecture deliberately passes snapshots, not cache/evaluator objects.
- The likely missing-dependency scenario is a partial or stale cross-layer Set cache integration, but the current consumer source does not contain the offending reference.
- The exact `Subject` generic call site is not recoverable from the current source/logs. The evidence points to Observation macro expansion or stale incremental diagnostics, not Set cache code.
- No production code was modified by this audit.
