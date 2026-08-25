# Plane Export Frontend Integration Audit

审计日期：2026-08-10

范围：Phase 9A 的 `PlaneExportCoordinator`、`PlaneExportSheet`、`PlaneCanvasView` 导出接入，以及 Phase 9A 相关测试和其直接调用的导出 API。

约束：本审计只读；没有修改 `PlaneRenderScene`、渲染器、采样器或导出后端服务，也没有实现修复。

## 1. Executive summary

Phase 9A 当前存在一个确定的 Swift 编译阻塞点：

| 严重度 | 文件与行 | 问题 | 结论 |
| --- | --- | --- | --- |
| Blocker | `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneExportCoordinator.swift:244–248` | `temporaryURL(for:) -> URL` 的最后一个 `appendingPathComponent` 表达式没有 `return` | Swift 把该表达式视为未使用结果，并报告 `missing return in static method expected to return 'URL'` |

另有三个尚未被 backend tests 覆盖、但会影响用户体验或导出正确性的高风险问题：

1. coordinator 把完整场景构建、采样/渲染、帧序列生成和视频编码放在 `Task { @MainActor ... }` 中；这些服务是同步 API，长导出会占用主线程。
2. `cancel()`/`reset()` 取消并清空当前 task，但没有 generation token 或完成归属检查；旧任务完成后可以覆盖新任务的状态。
3. 动画 UI 没有参数输入，coordinator 总是传 `parameters: [:]`，并且没有把时间/参数改变映射为对象快照变化；因此“动画导出”可能只是生成身份不同、图像相同的帧。

当前没有证据表明 `PlaneExportSheet` 存在必然的 SwiftUI 类型编译错误，也没有在 Phase 9A 文件中发现其他确定的“缺少 return”或不可达代码。但测试覆盖不足，且完整 app build 在本环境中未能到达源码编译阶段。

## 2. Phase 9A architecture and file inventory

```mermaid
flowchart LR
    A[PlaneCanvasView] --> B[@StateObject PlaneExportCoordinator]
    A --> C[PlaneExportSheet via sheet]
    C --> B
    B --> D[PlaneRenderSceneConstructionService]
    B --> E[PlaneExportService / PlaneSVGRenderer]
    B --> F[PlaneFrameSequenceExporter]
    B --> G[PlaneVideoExportService]
    E --> H[temporary file URL]
    G --> H
    H --> I[PlaneExportArtifact / ShareLink]
```

| File | Phase 9A role | Source status / relevant lines |
| --- | --- | --- |
| `eMathica/eMathica/CalculatorModules/Plane/Services/PlaneExportCoordinator.swift` | Main-actor observable state, static/animation actions, temp file writing and error mapping | `:43–305`; untracked in the nested app repo at audit time |
| `eMathica/eMathica/CalculatorModules/Plane/Views/PlaneExportSheet.swift` | SwiftUI format selection, validation, progress/error/completion presentation | `:26–194`; untracked in the nested app repo at audit time |
| `eMathica/eMathica/CalculatorModules/Plane/Views/PlaneCanvasView.swift` | Owns coordinator, adds export button and sheet presentation | Phase 9A diff at `:19–22`, `:47–75` |
| `eMathica/eMathicaTests/PlaneExportCoordinatorTests.swift` | Coordinator state/format smoke tests | `:8–30`; does not execute an export task |

The project uses `PBXFileSystemSynchronizedRootGroup` for the app and test roots (`eMathica.xcodeproj/project.pbxproj:80–100`), so these files are discovered from the synchronized source tree rather than requiring individual PBX file entries.

The backend files directly called by the coordinator are from earlier phases and were audited only for API compatibility: `CoreHome/Preview/PlaneExportService.swift`, `PlaneFrameSequenceExporter.swift`, `PlaneAnimationFrameRenderer.swift`, `PlaneVideoExportService.swift`, and `CoreHome/VideoEncoding.swift`.

## 3. `PlaneExportCoordinator.swift` audit

### 3.1 Confirmed compile error: missing return

At `:244–248`:

```swift
private static func temporaryURL(for format: PlaneExportFormat) -> URL {
    let filename = "eMathica-plane-" + UUID().uuidString + "." + format.fileExtension
    FileManager.default.temporaryDirectory
        .appendingPathComponent(filename)
}
```

The function has a local declaration followed by a standalone expression. The expression's result is unused, so the function has no returned `URL`. A minimal Swift probe produces both:

- warning: result of call to `appendingPathComponent` is unused;
- error: missing return in global/static function expected to return `URL`.

This is a source-level compile blocker, not a backend or test-environment artifact.

### 3.2 Return/value and helper audit

| Location | Finding | Severity |
| --- | --- | --- |
| `:244–248` | Missing `return` in `temporaryURL(for:)`; unused expression result is the same root cause | Blocker |
| `:250–254` | `writeArtifact` correctly throws from `Data.write`, then returns an artifact; no missing return | None |
| `:237–242` | `safeCanvasSize` sanitizes non-finite and sub-unit dimensions; no missing return | None |
| `:226–235` | `configuration(for:)` returns a complete `PlaneRenderConfiguration`; guide/selection policies are explicit | None |
| `:256–299` | Error mapping switches cover the currently declared cases of `PlaneExportError`, `PlaneFrameSequenceExportError`, `PlaneVideoExportError`, and `VideoEncodingError`; default fallback handles unknown errors | None |
| `:11–32` | `PlaneExportFormat.fileExtension` uses the raw value; all four cases have matching extensions | None |

No unreachable statements or invalid access-control reference were found in this file. `PlaneExportCoordinatorError` is file-private and is only matched inside the same file, which is valid.

### 3.3 Throws/async consistency

The public coordinator actions are intentionally fire-and-forget (`:87–139`, `:141–224`); they report failures through `state` rather than throwing. The task body catches `CancellationError` and all other errors, so `Task<Void, Never>` is internally consistent.

The important issue is execution isolation, not the declared return type:

```text
Task { @MainActor in
    makeScene (synchronous)
    render PNG/SVG (synchronous)
    generate all frames (synchronous loop)
    encode video (synchronous)
}
```

`PlaneFrameSequenceExporter.export` and `PlaneVideoExportService.export` are synchronous. Because the task closure is explicitly `@MainActor`, the expensive work is scheduled on the UI actor. `Task.checkCancellation()` at `:105`, `:128`, `:169`, `:200`, and `:210` cannot interrupt an in-progress synchronous call; it only observes cancellation before or after that call returns.

**Severity: High (runtime responsiveness/cancellation).** This is not a compile error, but it can make the sheet unresponsive for large frame counts.

### 3.4 Cancellation, task ownership, and stale completion

`task` is stored at `:73`, and both `reset()` and `cancel()` do:

```swift
task?.cancel()
task = nil
state = .idle
```

The task closure later unconditionally performs `self.task = nil` (`:137` and `:222`) and writes `.completed` or `.failed` before that. There is no generation ID or identity check associating a completion with the task that is currently stored.

Possible sequence:

```text
export A starts
user cancels/resets A -> state idle, task nil
user starts export B
A finishes its synchronous work -> A writes completed/failed and clears task B
```

The `[weak self]` capture avoids an initial strong capture, but `guard let self` at `:103`/`:167` retains the coordinator for the duration of the task. This is a bounded cycle while work is running because the closure eventually clears `self.task`; with synchronous work, cancellation cannot shorten that period.

**Severity: High (state corruption after cancel/restart); Medium (bounded retention).**

The existing Space pattern is more defensive: `SpaceCanvasView.swift:279–299` increments a generation and checks it after asynchronous work, while `:590–625` cancels tasks and checks both cancellation and generation before committing results.

### 3.5 URL/Data/file handling

| Location | Finding | Severity |
| --- | --- | --- |
| `:244–248` | No URL is returned until the compile error is fixed | Blocker |
| `:245` | UUID-based temp names are unique, but not deterministic. This is reasonable for a shareable frontend artifact, but it is not deterministic output naming | Low / contract clarification |
| `:250–253` | Static data is written atomically, which matches project persistence style; no cleanup policy is attached to the temp file | Medium |
| `:202–208` | Video output URL is created in the temp directory and passed to the backend; the coordinator does not verify that the encoder wrote the file before reading it | Medium |
| `:211–215` | Video `byteCount` uses `(try? Data(contentsOf: ...).count) ?? 0`; unreadable/missing output is silently represented as zero bytes while the artifact is marked completed | Medium |
| `:214` | `Data(contentsOf:)` runs on the main actor along with encoding | High |
| `:132–138`, `:217–223` | Cancellation/error paths do not remove partially written static/video files | Medium |

For comparison, `LocalProjectStore.swift:239–249` treats preview write failure as a failed side effect and removes an invalid preview. The export coordinator currently has no equivalent cleanup or output-file verification policy.

### 3.6 Animation request semantics

At `:177–183`, the coordinator builds:

```swift
PlaneAnimationFrameRequest(
    sourceRevision: scene.sourceRevision,
    frameIndex: 0,
    time: 0,
    parameters: [:],
    fixedViewport: scene.viewport,
    configuration: configuration
)
```

`PlaneFrameSequenceExporter` later changes frame index and time, but retains the empty parameter dictionary. The UI has no parameter editor; it only collects frame count and FPS (`PlaneExportSheet.swift:82–85`). `PlaneAnimationFrameRenderer` changes parameter objects only when values exist in `request.parameters` (`CoreHome/Preview/PlaneAnimationFrameRenderer.swift:237–250`). As a result, this frontend path has no user-provided animation state. For a scene without an implicit time-dependent source, all rendered images can be identical even though frame identities/timestamps differ.

**Severity: High if animated parameter output is part of the Phase 9A contract; otherwise Medium and an explicit scope limitation.**

## 4. `PlaneExportSheet.swift` audit

### 4.1 State ownership

The ownership split is structurally correct:

- `PlaneCanvasView` owns `@StateObject private var exportCoordinator` (`:20`).
- `PlaneExportSheet` receives it as `@ObservedObject` (`:27`).
- Sheet-local controls use `@State` (`:34–38`).

No missing `ObservableObject` conformance or missing `@Published` source was found. `PlaneExportCoordinator` imports Combine and declares `ObservableObject`/`@Published` (`PlaneExportCoordinator.swift:1`, `:69–71`).

### 4.2 Binding and presentation review

| Location | Finding | Severity |
| --- | --- | --- |
| `:58–64`, `:68–80` | Picker selections are bound to local state and use tags of the matching enum type | None |
| `:82–85` | Text fields bind to strings and parse in `canStartExport`/`startExport`; no type-inference issue found | None |
| `:107–124` | Failure alert binding is derived from coordinator state; dismissal resets state | Low: alert and inline failure section both present the same failure |
| `:125–129` | Sheet disappearance cancels an active export | Medium: only sheet disappearance is covered, not every parent Canvas lifecycle path |
| `:163–169` | UI validation bounds frame count to 10,000 and FPS to 1,000; coordinator validates only lower bounds and finiteness | Medium: direct coordinator callers can bypass UI upper bounds |
| `:171–191` | `startExport` silently returns if parsing fails, although the button is disabled for invalid input | Low |
| `:145–153` | Completed state uses `ShareLink(item: artifact.url)`; URL sharing is the intended frontend handoff | None on the current iOS deployment target |

The `alert` and `statusSection` are both driven by the same failed state. This is not a compile issue, but it can produce an inline error plus an alert for one failure. There is no explicit completion dismissal; the user remains in the sheet and can share the URL, which is coherent with the current UI.

### 4.3 Async lifecycle from the sheet

The sheet has no `.task`/`.onChange` loop of its own, which avoids duplicate export starts. However, the coordinator task is not tied to a request identity. Closing the sheet calls `coordinator.cancel()` (`:95–97`), but as described above, a running synchronous task can still complete and publish after dismissal.

The progress values are coarse milestones (`0.05`, `0.20`, `0.35`, `0.75`, `0.90`) rather than frame-level progress. During frame generation or encoding, the UI can remain at one value for the entire long operation. This is a product/runtime limitation, not a SwiftUI type error.

### 4.4 Imports and access control

No missing import was found for the current iOS target:

- SwiftUI supplies `View`, controls, `@ObservedObject`, `@State`, `NavigationStack`, `ShareLink`, and presentation modifiers.
- CoreGraphics supplies `CGSize`.
- UIKit is conditionally imported for the iOS-only UI block and keyboard modifiers.
- WorkspaceKit/MathCore supply `MathObject` and `CanvasState`.

The file-wide `#if canImport(UIKit)` is consistent with the coordinator's conditional definitions. On a non-UIKit target, both the sheet and coordinator declarations are excluded and `PlaneCanvasView` excludes only the export-specific properties/modifiers.

## 5. `PlaneCanvasView.swift` integration audit

### 5.1 Wiring

The Phase 9A wiring is present and type-consistent:

- state ownership: `:19–22`;
- export button overlay: `:47–56`;
- reset-before-present action: `:49–52`;
- sheet presentation and dependency snapshot: `:65–75`.

`PlaneExportEntryButton` is defined in `PlaneExportSheet.swift`, under the same UIKit condition. No duplicate symbol or missing import was found.

### 5.2 Lifecycle and interaction concerns

| Location | Finding | Severity |
| --- | --- | --- |
| `:49–52` | Button calls `reset()` before setting the sheet flag. A previous task is cancelled but not awaited; the old completion race remains | High |
| `:66–72` | Sheet receives `objects`, `canvasState`, and `proxy.size` as value inputs; an export uses the snapshot captured at action time, not subsequent live document changes | Low / expected snapshot semantics |
| `:47–55` | Button is an overlay on the gesture host; SwiftUI hit-testing should prioritize the button, but there is no explicit `zIndex` or hit-test regression test | Low |
| `:57–64` | Canvas resets interaction state on tool changes but has no `onDisappear` that directly cancels the coordinator | Medium |
| `:19–22` | `@StateObject` is correctly owned by the view, but a Canvas identity change can create a new coordinator while an old coordinator task is still running | Medium; interacts with stale completion issue |

There is no direct retain cycle in the view-to-coordinator reference: the view owns the coordinator, and the task initially captures `self` weakly. The task closure becomes strongly self-retaining after its guard, so the bounded task lifetime and cancellation race remain relevant.

### 5.3 Scene/rendering boundary

The export button does not bypass `PlaneRenderScene`. It calls only the coordinator, which calls the existing scene construction and export services. The Canvas body continues to use `PlaneCanvasSceneHost` (`:29–36`) and does not invoke samplers or export services directly. No renderer or sampler boundary violation was found in the Phase 9A wiring.

## 6. Search for similar Swift issues

The following checks were performed over the Phase 9A files and their test:

| Check | Result |
| --- | --- |
| Functions returning values without `return` | One confirmed instance: `temporaryURL(for:)` `:244–248` |
| Standalone/unused expression results | Same `appendingPathComponent` expression `:246–247`; no second instance found in the three integration files |
| Unreachable code | No unreachable statements found |
| Invalid access control | No confirmed invalid access-control reference; file-private error enum is used within its file |
| Missing imports | No confirmed missing import for iOS target |
| Enum switch exhaustiveness | Coordinator error mapping covers current backend error cases |
| Type-inference failures | No source-level type-inference failure identified by inspection; `swiftc -frontend -parse` accepted all three integration files with the iOS 26.5 SDK |
| Tests covering actual export execution | Not present in `PlaneExportCoordinatorTests.swift`; only format/state projections are tested (`:9–28`) |

The parse check is syntax-only. A full app typecheck/build could not be used as final proof because package resolution failed before source compilation in this environment (module-cache/diagnostic file permission errors and unavailable CoreSimulator service). It therefore cannot certify that no additional target-level diagnostic exists.

## 7. Comparison with existing project patterns

### Task lifecycle

`SpaceCanvasView` is the closest existing pattern:

- it increments a generation before starting work (`SpaceCanvasView.swift:279–282` and `:590–594`);
- it cancels the prior task;
- it checks cancellation and generation before committing (`:292–299`, `:617–624`);
- expensive sampling is delegated outside the SwiftUI body and, for the explicit pipeline, outside the main actor (`:283–297`).

Phase 9A coordinator state handling has the same broad “task + published state” shape, but lacks the generation/commit guard and executes all synchronous export work in a MainActor task.

### File writes

`LocalProjectStore` writes atomically and handles failed preview writes by removing the invalid file (`LocalProjectStore.swift:239–249`). The coordinator uses atomic static writes (`PlaneExportCoordinator.swift:250–253`) but does not perform equivalent output validation/cleanup for static or video artifacts.

### UI ownership

The `@StateObject` owner / `@ObservedObject` child split in Phase 9A follows standard SwiftUI ownership and does not conflict with the existing code style. The missing pieces are lifecycle generation and export-worker isolation, not the property-wrapper choice itself.

## 8. Recommended fixes (audit only; not implemented)

1. Add the explicit `return` required by `temporaryURL(for:)`, then add a compile-focused test/build path that includes this file. The current coordinator tests do not exercise the function.
2. Keep coordinator state updates on `@MainActor`, but move synchronous scene/export/encoding work to a non-UI worker boundary; return to the MainActor only to publish state.
3. Add an export generation/request token. A task may publish `.completed`, `.failed`, or clear `task` only if it still owns the current generation. Cancellation should not allow an older task to overwrite a newer request.
4. Define output-file policy explicitly: verify existence/readability and nonzero bytes, surface read errors instead of converting them to `byteCount == 0`, and remove partial files on cancellation/failure where ownership permits.
5. Tie coordinator cancellation to the Canvas lifecycle as well as sheet disappearance, or document that the sheet is the sole lifecycle owner.
6. Decide whether Phase 9A promises parameter-driven animation. If so, expose/resolve parameter values in the sheet and pass an immutable parameter snapshot; if not, document that the current UI generates a time/indexed sequence without user-editable animation state.
7. Re-run the full app target and the coordinator tests in an environment with working package/module caches and an available iOS runtime. Backend tests alone are insufficient for frontend compile coverage.

## 9. Final status

- One confirmed compile blocker exists at `PlaneExportCoordinator.swift:244–248`.
- No other confirmed missing-return, unreachable-code, invalid-access-control, missing-import, or type-inference issue was found by source inspection and syntax parsing.
- The coordinator has high-severity main-thread and stale-task lifecycle risks that backend tests do not cover.
- SwiftUI ownership and basic button/sheet wiring are structurally correct, with medium/low lifecycle and validation gaps.
- No production code was modified; this file is the complete read-only audit.
