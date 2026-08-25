# Surface V3 Trace Unification & Minimal Frame Timing

**日期**：2026-08-15
**范围**：Phase 7B-1 — 将 Sampling/Renderer/Metal 已有 telemetry 统一桥接进 `[SurfaceV3Trace]` JSONL，并补上唯一缺失的 draw-callback frame timing，使 `SurfaceV3DeviceTraceAnalyzerV3` 可直接分析一次完整 v3Runtime device log。

---

## 1. Modified

| 文件 | 改动 |
|---|---|
| `EMathicaRenderingCore/Sources/EMathicaRenderingCore/RendererFrameTimingV3.swift` | **新增**：有界滚动窗口（默认 120）draw-callback interval 统计（averageFPS / average / p95 / latest），无测量时返回 nil（绝不伪造 0） |
| `EMathicaRenderingCore/Sources/EMathicaRenderingCore/MathematicalMetalViewHost.swift` | ① 每帧用 `ContinuousClock` 记录 draw-callback interval（测量每帧）；② 每 30 帧 emit `frameSummary` + `rendererTelemetry` 两个 `[SurfaceV3Trace]` JSONL（DEBUG + `EMATHICA_SURFACE_V3_TRACE=1`，避免日志泛滥）；③ 复用现有 `geometryCacheHits/Misses`、buffer `length`、`setMathematicalView` elapsed 累计为 V3 字段 |
| `EMathicaSamplingEngine/.../V3/SurfaceV3TraceV3.swift` | ① `SurfaceV3TraceRecordV3` 补 **public init**（跨模块构造，schema 未变）；② Analyzer：`frameTiming` verdict 优先读 `frameSummary`（旧 `rendererBoundary` 能力兜底）；解析 `rendererTelemetry` 全字段；接入已有 `mesh`/`sampleCache`/`progressiveReuse`/`previewAdmission`/`artifactPublication`/`generationCancellation`/`lruInvariant` 明细 |
| `EMathicaSamplingEngine/.../SurfaceV3TraceV3Tests.swift` | 新增 3 个 Analyzer fixture（frameSummary+rendererTelemetry 解析、缺失→notObserved、notObserved→fail 非 pass） |
| `EMathicaRenderingCore/Tests/.../RendererFrameTimingV3Tests.swift` | **新增** 4 个 timing 单测（空窗口 nil、常量 interval、窗口有界、p95 分位） |

## 2. Reused telemetry（EXISTING DATA → bridge，无第二套 accounting）

| V3 字段（rendererTelemetry / frameSummary） | 复用来源 |
|---|---|
| `gpuBufferReplacementCount` / `gpuResourceReuseCount` / `gpuResourceCacheHitRate` | `[MetalUpload]` geometryMisses / geometryHits（语义严格等价：每次 miss=新建并替换一个 GPU resource；raw counters 原样保留） |
| `gpuUploadBytes` / `positionBufferBytes` / `indexBufferBytes` / `normalBufferBytes` | `[MetalHost Surface Buffer]` positionBuffer/indexBuffer/normalBuffer `length` 累计 |
| `rendererCPUUpdateMs` | `setMathematicalView` 的既有 elapsed（准确命名"renderer CPU update"，非 full frame CPU time） |
| `displayCubeClipEnabled` | 既有 `displayCube != nil` 状态（与 `[SurfaceState]` 同源） |
| `frameTiming` verdict | 新 `frameSummary`；旧 `rendererBoundary.frameTiming` 保留为 shadow/旧 log 兜底 |

## 3. New instrumentation（唯一新增测量）

- `MathematicalMetalViewHost.draw(in:)` 中 `ContinuousClock` 时间戳差 → draw-callback interval（任务最低要求；**不含** CPU encoding / GPU execution duration）。
- 每帧测量、每 30 帧 emit summary（bounded 120 帧窗口，无无限数组）。
- correlation：host 用 renderer-global identity（`traceSessionID`=host 生命周期 UUID、`surfaceID="renderer-metal-host"`、`strategyVersion="metal-host-v1"`）——host 不接收也不依赖 `SurfaceSamplingIdentityV3`。

## 4. Analyzer

- **frameSummary**：`frameTiming` verdict（有数据→pass，全 notObserved→fail，无记录→回退 rendererBoundary）；`averageFPS`、`p95FrameIntervalMilliseconds`、`latestFrameIntervalMilliseconds`、`averageFrameIntervalMilliseconds`、`frameCount`、`rendererCPUUpdateMilliseconds`。
- **rendererTelemetry**：`gpuUploadBytes`、`positionBufferBytes`、`indexBufferBytes`、`normalBufferBytes`、`gpuBufferReplacementCount`（rendererTelemetry 优先、rendererBoundary 兜底）、`gpuResourceReuseCount`、`gpuResourceCacheHitRate`、`displayCubeClipEnabled`。
- **已接入的已有 category 明细**：`mesh`（rebuilt/reused fragments、tJunctionEvidence）、`sampleCache`（requests/hits/misses）、`progressiveReuse`（preview→settled reuse rate）、`previewAdmission`（observed）、`artifactPublication`（replacement count=added+replaced）、`generationCancellation`（count）、`lruInvariant`（`meshLRUNotImplemented`）。
- 全部新字段 optional——旧 log 与现有测试零破坏。

## 5. Tests

| 命令（`--disable-sandbox`） | 结果 |
|---|---|
| `swift test`（EMathicaSamplingEngine） | **513 / 85，0 unexpected failures**（含 3 新 Analyzer fixture） |
| `swift test`（EMathicaRenderingCore） | **55 / 10，0 failures**（含 4 新 timing 测试；DisplayCubeMetalClippingV3Tests 无回归） |
| `swift test`（EMathicaSurfaceRenderingBridge，`.build` 清理后） | **45 / 12，0 failures** |

fixture 覆盖：frameSummary parsed、GPU upload bytes parsed、resource reuse parsed、missing frameSummary→notObserved、missing GPU timing→notObserved/nil、frameSummary 全 notObserved→fail、`meshLRUNotImplemented` 保留 NOT IMPLEMENTED。

## 6. Remaining gaps

1. **真实 GPU duration（optional，未实现）**：`gpuCommandDurationMs` 未做——本阶段最低要求仅 draw-callback interval；command buffer `addCompletedHandler` 计时留给后续。
2. **旧 debug print 保留**（Task H）：`[MetalHost Surface Buffer]`/`[MetalUpload]`/`[SurfaceFramePerfV2]` 等 raw logs 未删除，等实机 V3 JSONL 稳定后再清理。
3. **mesh fragment LRU**：`lruInvariant` 仍为 NOT IMPLEMENTED（实现缺失，非 telemetry 缺失）。
4. **每帧 `[Metal Draw]`/`[SurfaceDraw]` print 仍在**（旧日志，非 V3 JSONL，Task H 保留）。
5. **eMathica app iOS target 无法本机编译**（pre-existing，无 iOS 26.5 平台）——host 改动无法在本机做 device 级验证；SwiftPM 依赖包（RenderingBridge）需清理 `.build` 才能感知新源文件（缓存问题，非代码问题）。

## 7. 架构合规确认

- SamplingEngine **未引入 Metal**（`RendererFrameTimingV3` 与 host telemetry 均在 EMathicaRenderingCore）。
- 未新建第二套 GPU cache / buffer byte accounting（全部复用 `[MetalUpload]`/`[MetalHost Surface Buffer]` 计数）。
- 未改 V3 sampling / topology / adaptive fidelity / renderer admission / DisplayCube clipping / V2 行为。
- telemetry emit 为 DEBUG+env 门控，每 30 帧一次——不强制每帧 flush，不影响 camera-only 不变量（emit 不触发 sampling/refresh）。
- camera-only movement 仍不触发 sampling/generation/mesh rebuild/artifact replacement（本改动仅在 `draw(in:)` 内测量与打印，不触碰 sampling 路径）。

## 8. Success Criteria 对照

一次 v3Runtime device log（含 host emit 的 frameSummary/rendererTelemetry）现在可由 Analyzer 直接回答：sampling 是否重跑（camera/sameBlock/deltaInvariant）、block 新增/复用（generationPlan）、sample cache 命中（sampleCache）、mesh 重建（mesh）、artifact 替换（artifactPublication + generationLifecycle）、GPU 上传字节（rendererTelemetry.gpuUploadBytes）、GPU resource 复用（gpuResourceReuseCount/hitRate）、renderer CPU update 开销（rendererCPUUpdateMs）、真实 frame interval/FPS/P95（frameSummary）、DisplayCube clipping（displayCubeClipEnabled + rendererBoundary.metalClipping）——无需人工同时阅读五套不同格式日志。
