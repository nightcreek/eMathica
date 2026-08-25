# Surface V3 Device Validation Debug Defaults

**日期**：2026-08-15
**范围**：Phase 7B-2A — 为第一次 Surface Sampling V3 iPad 实机验证提供 Debug-only 自动测试配置：Debug 构建在无显式 override 时自动进入 V3 验证配置（`v3Runtime` + V3 trace enabled），Release 行为不变。本阶段只改测试/Debug 默认参数，不改变采样算法。

---

## 1. 目标

此前每次实机测试都需要手动在 Xcode Scheme 里设置：

```
EMATHICA_SURFACE_RUNTIME_MODE=v3Runtime
EMATHICA_SURFACE_V3_TRACE=1
```

本阶段让 **Debug build 在没有任何显式 override 时**自动进入当前 Phase 7B-2 所需的 V3 验证配置，实机验证不再需要 scheme 编辑。显式环境变量仍然最高优先。

## 2. Modified

| 文件 | 改动 |
|---|---|
| `eMathica/CalculatorModules/Space/Services/SpaceRuntimeConfiguration.swift` | ① `resolveSurfaceRuntimeMode` 增加带 `debugDefaultsEnabled` 参数的纯函数重载；env/persisted 均缺省时 Debug → `.v3Runtime`（`source=.builtInDefault`，**不持久化**）、Release → `.v2Validation`；② 新增 `debugValidationDefaultsEnabled`（`#if DEBUG` true / else false）；③ 新增 `surfaceV3TraceEnabled`（显式 `EMATHICA_SURFACE_V3_TRACE` 优先，含显式关闭；无显式时 Debug 默认启用、Release 关闭）；④ `surfaceRuntimeMode` 的 DEBUG 分支调用一次性 `[SurfaceV3DeviceValidation]` startup banner |
| `eMathica/CalculatorModules/Space/Services/SurfaceRuntimeV3ShadowCoordinator.swift` | 4 处 `SurfaceV3TraceSessionV3` 创建（显式/隐式 entry + 2 处 previewAdmission 临时 session）的 `isEnabled:` 由 `SurfaceV3TraceSessionV3.enabledFromEnvironment()` 改为 `SpaceRuntimeConfiguration.surfaceV3TraceEnabled` |
| `eMathicaTests/SpaceRuntimeConfigurationTests.swift` | **新增**：覆盖 Debug 默认、四种 explicit override、Release 默认、persisted 优先级、trace 默认/显式 opt-out/Release 关闭、implicit 默认不持久化 |

## 3. 行为矩阵

| 场景 | 结果 |
|---|---|
| DEBUG + 无 `EMATHICA_SURFACE_RUNTIME_MODE` + 无 persisted selection | `v3Runtime`（`source=.builtInDefault`，不写入 `UserDefaults`） |
| DEBUG + `EMATHICA_SURFACE_RUNTIME_MODE=v3shadow` | `v3Shadow`（`source=.processEnvironment`，persistence 行为不变） |
| DEBUG + `...=legacy` | `legacy` |
| DEBUG + `...=v2validation` | `v2Validation` |
| DEBUG + `...=v3runtime` | `v3Runtime` |
| DEBUG + 无显式 `EMATHICA_SURFACE_V3_TRACE` | V3 trace **enabled** |
| DEBUG + 显式 `EMATHICA_SURFACE_V3_TRACE=1/true/yes/on` | trace enabled（显式最高优先） |
| DEBUG + 显式 `EMATHICA_SURFACE_V3_TRACE=0/false/...` | trace **disabled**（显式 opt-out 覆盖 Debug 默认） |
| Release + 无显式 debug 机制 | `v2Validation` + V3 trace **disabled**（正式发行行为不变） |

选择优先级恒为：`环境变量 → persisted Debug selection → Debug 默认 → v2Validation`。显式 env 存在时仍写入 `UserDefaults`（既有 persistence 语义保留）。

## 4. Startup confirmation

Debug 启动时仅输出**一次**（由 `deviceValidationBannerPrinted` guard 保证，`surfaceRuntimeMode` 虽被多次求值但不会每帧输出）：

```
[SurfaceV3DeviceValidation] mode=v3Runtime v3Trace=enabled surfaceTrace=disabled build=DEBUG
```

- `mode`：实际解析出的 runtime mode
- `v3Trace`：`SpaceRuntimeConfiguration.surfaceV3TraceEnabled` 的实际值
- `surfaceTrace`：仅反映 `EMATHICA_SURFACE_TRACE` 环境变量（本阶段**不自动开启**该开关）

## 5. 保留行为（未改动）

- `previewBaseExponent = -2`、settled `RegularBlockFidelityPolicyV3` 默认 `baseExponent = -3`（`InteractivePreviewPolicyV1` 未动）
- adaptive fidelity（`previewMaxRegularRefinement=1` / `previewMaxSpecialRefinement=1`）保持冻结，不进入产品路径
- `EMATHICA_SURFACE_TRACE` 不被自动开启
- 四种 runtime mode 与现有 explicit-selection persistence 不变
- implicit Debug 默认（`source=.builtInDefault`）永不写入 persisted setting（persistence 仅对 `source == .processEnvironment` 发生）

## 6. 测试

`SpaceRuntimeConfigurationTests`（Swift Testing，`@testable import eMathica`，14 用例）：

- **Debug 默认**：`debugDefaultResolvesToV3Runtime`、`debugBuildWithNoOverrideResolvesToV3Runtime`（2-arg 版本走真实 Debug 路径）
- **四种 explicit override**：`explicitV3ShadowWins` / `explicitLegacyWins` / `explicitV2ValidationWins` / `explicitV3RuntimeWins`
- **Release 默认**：`releaseDefaultResolvesToV2Validation`
- **优先级**：`environmentBeatsPersistedSelection`、`persistedSelectionUsedWhenEnvironmentAbsent`
- **不持久化**：`implicitDebugDefaultIsNeverPersisted`（`source != .processEnvironment` 且为 `.builtInDefault`）
- **trace**：`debugTraceDefaultIsEnabled`、`explicitTraceEnableWins`、`explicitTraceOptOutWinsOverDebugDefault`、`releaseTraceDefaultIsDisabled`

验证：`xcodebuild test -project eMathica.xcodeproj -scheme eMathica -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:eMathicaTests/SpaceRuntimeConfigurationTests`

## 7. 边界与遗留

- **Metal host `frameSummary`/`rendererTelemetry`**：`MathematicalMetalViewHost`（`EMathicaRenderingCore` shared library）仍以 `EMATHICA_SURFACE_V3_TRACE=1` 显式门控 —— shared library 无法引用 app 层 `SpaceRuntimeConfiguration`，且本阶段明确不修改 Metal。实机验证若需要 frame timing 段，仍需在 scheme 保留 `EMATHICA_SURFACE_V3_TRACE=1`（或后续阶段把该门控下沉到 sampling engine 的 DEBUG 默认）。
- **共享 scheme**（`eMathica.xcscheme`）现有显式 env（`EMATHICA_SURFACE_RUNTIME_MODE=v3Runtime`、`EMATHICA_SURFACE_V3_TRACE=1` 等）未改动；它们与 Debug 默认结果一致，且验证了"显式 override 仍最高优先"。移除这些 scheme env 后 Debug 默认即可生效。
- 未触碰 sampling / topology / renderer / Metal / Analyzer / cache / adaptive fidelity。
