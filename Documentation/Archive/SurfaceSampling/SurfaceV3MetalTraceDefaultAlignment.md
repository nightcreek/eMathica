# Surface V3 Metal Trace Default Alignment

**日期**：2026-08-16
**范围**：Phase 7B-2A.1 — 让 `MathematicalMetalViewHost`（`EMathicaRenderingCore` shared library）的 `frameSummary` / `rendererTelemetry` 与 app 层 `SpaceRuntimeConfiguration.surfaceV3TraceEnabled` 使用**完全相同的启用语义**：Debug 无显式 override 时默认启用（实机验证不再需要 scheme 编辑），显式 `EMATHICA_SURFACE_V3_TRACE` 值始终最高优先（含显式 opt-out），Release 永不启用、零新发行日志。本阶段只对齐 trace 门控，不改变任何采样 / 渲染 / 帧计时语义。

---

## 1. 背景

Phase 7B-2A 已把 app 层 trace 门控（`SurfaceRuntimeV3ShadowCoordinator` 的 `isEnabled:`）下沉到 Debug 默认语义（`SpaceRuntimeConfiguration.surfaceV3TraceEnabled`：显式 env 优先，无显式时 Debug 启用、Release 关闭），并在 `SurfaceV3DeviceValidationDebugDefaults.md` §7 明确记录了一个遗留缺口：

> **Metal host `frameSummary`/`rendererTelemetry`**：`MathematicalMetalViewHost`（`EMathicaRenderingCore` shared library）仍以 `EMATHICA_SURFACE_V3_TRACE=1` 显式门控 —— shared library 无法引用 app 层 `SpaceRuntimeConfiguration`……（或后续阶段把该门控下沉到 sampling engine 的 DEBUG 默认）。

本阶段（7B-2A.1）关闭该缺口：把 shared-library 侧的门控下沉到 `EMathicaSamplingEngine`（`EMathicaRenderingCore` 已依赖的最小公共位置），使两侧启用语义完全一致。

## 2. 最终行为矩阵

`frameSummary` 与 `rendererTelemetry`（共用同一个 gate）以及 app 层所有 `SurfaceV3TraceSessionV3` 创建点的最终语义：

| 场景 | `SpaceRuntimeConfiguration.surfaceV3TraceEnabled`（app 层，未改动） | `SurfaceV3TraceSessionV3.enabledFromEnvironmentOrDebugDefault()`（shared library，本阶段新增） |
|---|---|---|
| DEBUG + 无 `EMATHICA_SURFACE_V3_TRACE` | enabled | enabled |
| DEBUG + `EMATHICA_SURFACE_V3_TRACE=1/true/yes/on` | enabled（显式最高优先） | enabled（显式最高优先） |
| DEBUG + `EMATHICA_SURFACE_V3_TRACE=0/false/no/off/…` | **disabled**（显式 opt-out 最高优先，不得被 Debug 默认覆盖） | **disabled**（显式 opt-out 最高优先，不得被 Debug 默认覆盖） |
| Release + 无 env | disabled | disabled |
| Release + 任意显式值 | disabled | disabled |

选择优先级恒为：`显式 EMATHICA_SURFACE_V3_TRACE → Debug 默认（enabled）→ Release 默认（disabled）`。显式值存在时（无论 truthy 还是 falsy，包括空串）一律按显式值解析，**不会回退到 Debug always-true**。

## 3. Modified

| 文件 | 改动 |
|---|---|
| `SharedLibraries/EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/SurfaceV3TraceV3.swift` | 在 `enabledFromEnvironment` 旁**新增** `public static func enabledFromEnvironmentOrDebugDefault(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool`：`#if DEBUG` 时若 `environment` 含 `EMATHICA_SURFACE_V3_TRACE` 键则返回 `enabledFromEnvironment(environment)`（复用既有 truthy 解析：`1/true/yes/on` → true，其余含显式 opt-out 与空串 → false），否则返回 `true`；`#else` 返回 `false` |
| `SharedLibraries/EMathicaRenderingCore/Sources/EMathicaRenderingCore/MathematicalMetalViewHost.swift` | `emitV3RendererTelemetryIfNeeded()`（约 l.597）的 guard 由 `SurfaceV3TraceSessionV3.enabledFromEnvironment()` 改为 `SurfaceV3TraceSessionV3.enabledFromEnvironmentOrDebugDefault()`，并同步更新 doc comment；`frameSummary` 与 `rendererTelemetry` 共用此 gate |
| `SharedLibraries/EMathicaSamplingEngine/Tests/EMathicaSamplingEngineTests/V3/SurfaceV3TraceV3Tests.swift` | **新增** `traceDebugDefaultAndExplicitOptOut`：锁定 4 矩阵（no env→true、`=1`→true、`=0`→false、`=false`→false），Release 分支恒 false |

未修改：`SpaceRuntimeConfiguration.swift`、`RendererFrameTimingV3.swift`、`SurfaceV3DeviceTraceAnalyzerV3`、sampling/generation/mesh/topology/renderer admission、GPU upload/cache 记账、120 帧窗口、30 帧 summary 节奏、`rendererCPUUpdateMs` 语义、JSONL schema、`DisplayCube`、adaptive fidelity。未开启 `EMATHICA_SURFACE_TRACE`。

## 4. 实现说明

### 4.1 为什么放在 `EMathicaSamplingEngine`

`MathematicalMetalViewHost` 位于 `EMathicaRenderingCore`，而 `SpaceRuntimeConfiguration` 位于 app 层（`eMathica` target）。shared library 不允许建立 `RenderingCore -> eMathica app` 依赖。`EMathicaRenderingCore` 已依赖 `EMathicaSamplingEngine`（`Package.swift`：`.product(name: "EMathicaSamplingEngine", package: "EMathicaSamplingEngine")`），且 `SurfaceV3TraceSessionV3` 本就定义在该包 —— 这是两侧（app 层 shadow coordinator 与 shared library Metal host）都可引用的最小公共位置。

### 4.2 语义一致性

`enabledFromEnvironmentOrDebugDefault` 与 `SpaceRuntimeConfiguration.surfaceV3TraceEnabled` 逐行等价：

```swift
// SpaceRuntimeConfiguration（app 层，Phase 7B-2A 已实现，本阶段未改动）
if let rawValue = environment["EMATHICA_SURFACE_V3_TRACE"] {
    return surfaceEnvironmentFlag(rawValue)   // "1","true","yes","on" → true；其余 → false
}
return debugDefaultsEnabled                   // DEBUG true / Release false

// SurfaceV3TraceSessionV3（shared library，本阶段新增）
#if DEBUG
if environment["EMATHICA_SURFACE_V3_TRACE"] != nil {
    return enabledFromEnvironment(environment)  // 同一 truthy 解析
}
return true
#else
return false
#endif
```

两处都满足三条不变量：

1. **显式 opt-out 最高优先**：键存在（哪怕值为 `0`/`false`/空串）时走 truthy 解析，绝不会被 `DEBUG → true` 覆盖；
2. **Debug 默认启用**：无显式键时 DEBUG 构建直接启用，iPad Xcode Run 无需 scheme 编辑即可产出 `frameSummary` / `rendererTelemetry`；
3. **Release 零新日志**：`#else` 分支恒为 `false`，正式发行不产生任何新的 V3 trace 输出。

### 4.3 既有 gate 保持不变

`enabledFromEnvironment`（DEBUG 显式 opt-in，无键时 false）**未改动**，其语义被既有测试 `traceEnablementUsesExplicitEnvironmentFlag` 继续锁定。`emitV3RendererTelemetryIfNeeded` 外的其余渲染路径（帧计时测量 `recordDrawCallbackInterval` 每帧运行、summary 每 30 帧 emit、GPU upload/cache 记账、`rendererCPUUpdateMs`）均未触碰。

## 5. 测试

### 5.1 本阶段新增

`EMathicaSamplingEngineTests/V3/SurfaceV3TraceV3Tests.swift` → `traceDebugDefaultAndExplicitOptOut`：

- DEBUG + `[:]` → `true`（no env 默认启用）
- DEBUG + `=1` → `true`（显式 truthy 启用）
- DEBUG + `=0` → `false`（显式 opt-out 覆盖 Debug 默认）
- DEBUG + `=false` → `false`（显式 opt-out 覆盖 Debug 默认）
- Release（`#else` 分支）→ `[:]` 与 `=1` 均 `false`

### 5.2 既有锁定测试（未改动，继续守护相邻语义）

- `EMathicaSamplingEngineTests/V3/SurfaceV3TraceV3Tests.swift`：`traceEnablementUsesExplicitEnvironmentFlag`（`enabledFromEnvironment` 显式 opt-in 语义）、renderer frame/GPU telemetry 解析、notObserved 非合成、analyzer verdict 分类、JSONL round-trip
- `eMathicaTests/SpaceRuntimeConfigurationTests.swift`：`debugTraceDefaultIsEnabled` / `explicitTraceEnableWins` / `explicitTraceOptOutWinsOverDebugDefault` / `releaseTraceDefaultIsDisabled`（app 层语义已一致并被锁定）
- `EMathicaSamplingEngineTests/V3/RendererFrameTimingV3Tests.swift`：帧计时窗口（120 帧 / p95 / average）语义
- `EMathicaRenderingCore`（或对应宿主）`DisplayCubeMetalClippingV3Tests`：Metal 六面裁剪无回归

## 6. 验证

SharedLibraries 下（`--disable-sandbox`，若 SPM sandbox 可用）：

```
swift test --disable-sandbox --filter SurfaceV3TraceV3Tests
swift test --disable-sandbox --filter RendererFrameTimingV3Tests
swift test --disable-sandbox --filter DisplayCubeMetalClippingV3Tests
```

若 SPM sandbox 仍不可用（与上轮一致的验证边界），则以 pure harness 方式对 `enabledFromEnvironmentOrDebugDefault` 直接断言 4 矩阵（`[:]`、`=1`、`=0`、`=false` 各一组 DEBUG 断言 + Release 恒 false），并说明未能在共享库测试 target 内执行的边界。验证目标：三套件无回归，新增用例通过。

## 7. 保留行为（未改动）

- frame timing 计算（`ContinuousClock` 单调间隔）、120 帧窗口、30 帧 `frameSummary` 节奏 —— 全部不变
- GPU upload/cache 记账（`cumulativePositionBufferBytes` 等）与 `rendererCPUUpdateMs` 语义不变
- JSONL schema（`SurfaceV3TraceRecordV3` 字段、`linePrefix`）与 `SurfaceV3DeviceTraceAnalyzerV3` 不变
- sampling / generation / mesh / topology / renderer admission / `DisplayCube` / adaptive fidelity 不变
- `EMATHICA_SURFACE_TRACE` 不被自动开启（仍是独立开关）
- `enabledFromEnvironment`（显式 opt-in gate）与 `SpaceRuntimeConfiguration` 本身不变

## 8. 边界与遗留

- 本阶段只对齐 **启用语义**；`frameSummary` / `rendererTelemetry` 的内容、节奏、字段由既有实现继续负责，未做任何数值或 schema 变更。
- shared library 侧的 helper 与 app 层 `surfaceV3TraceEnabled` 是**两个独立实现**（各在各自包内），通过同一行为矩阵 + 两侧测试保持语义一致，不存在跨包代码引用。
- 若未来 Release 也需要受限 trace，应显式设计新的 gate，而不是放宽本 helper 的 `#else` 分支。
