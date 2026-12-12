# AudioFeature Status

状态：**DRAFT / 有界精确键 PCM LRU、谐波/单音轨/整曲 typed render service、committed `AudioLibrarySnapshot` timbre 编辑候选/提交、committed song/track capture、回调新鲜度校验及AudioPlayback接线、用户指定一周期区间的函数到 Fourier 分析适配器、私有 Document preview runtime 与 playback controller 的 owner-scoped preview 播放协调、带进度/取消/缓存复用的 fixed-preview render job，以及显式 sample peak/DC 数值准则评估；完整 Audio Calculator use-case orchestration 未实现。**

## Current Stage

- Song renderer and exact cache key include explicit `removeDC`; default `true` preserves prior output, while `false` includes each timbre's DC under its note envelope and gain.

- `AudioRenderCache` 缓存完整 mono PCM 值，按精确 `AudioRenderCacheKey` 命中并受 entry/frame 数限制；支持 LRU、单键/全量失效统计。
- `renderOrReuse` 只缓存成功完整结果；失败、取消及容量拒绝的结果不冒充已缓存。缓存不捕获 Document、目标或播放权限。
- `AudioRenderService` 将单系列、单音轨和整曲请求连接到 AudioCreation 可取消 render job 与精确键缓存；调用者取消会通过 job 的 `value()` 路径取消工作。返回完整 PCM，不提供独立进度流。
- `AudioCommittedSongCapture` 与 `AudioCommittedTrackCapture` 从 `DocumentHistory<AudioLibrarySnapshot>` 固定已提交 song 或指定 track、父 song 时间参数和 timbre；渲染结果绑定来源并支持 currentness 检查，可进入相同的 host playback handoff。
- `AudioPreviewSongCapture` 与 `AudioPreviewTrackCapture` 从 `DocumentAuthoringRuntime` 提供的已接纳 `DocumentPreviewCapture<AudioLibrarySnapshot>` 固定候选 song 或指定 track/timbre 与父 song 时间参数；对应 render job 提供进度、取消、精确缓存及预览许可验证。候选替换、commit、cancel、runtime close 后旧 capture 被拒绝。该值首片不捕获外部资源闭包；`AudioPreviewPlaybackCoordinator` 在其私有 runtime/controller 内序列化许可撤销和启播，不代表 app-wide 设备协调。
- `AudioPreviewPlaybackCoordinator.startPreviewSongRender` 和 `startPreviewTrackRender` 分别返回对应 render job 与有界 newest-one 帧进度流；固定 capture 绑定候选依据，替换候选或结束作者会话会取消活动 job，只有完整且许可仍当前的 PCM 才进入精确键缓存。`validateCurrentness(of:)` 供消费前再次检查私有 runtime 的预览资格；仍不替代质量目标接纳。
- `AudioPCMQualityTarget` 核对调用方指定的 sample rate/frame count，并可评估离散 sample magnitude（上限零可用于数字静音）、absolute mean 和相邻样本最大步长；每项独立返回 pass/fail/unknown/notChecked。空/单样本窗的相邻步长目标为 unknown；此能力不证明连续时间平滑、跨缓冲区连续性、连续峰值、响度、频谱质量或完整用途质量，也不自动准入播放/导出。App composition 可把同一个 host-owned `AudioPlaybackController` 注入 preview coordinator，以统一 committed/preview transport ownership；硬件/route/audible behavior 尚未验证。AudioFeature 当前 47 项 Swift Testing 通过。
- `AudioTimbreEditCandidate` 从已提交 audio library 建立不可变单音色 proposal，显式调用 `commit(into:)` 才提交；替换时保留 timbre ID，运行时/revision 改变后拒绝迟到提交，丢弃 proposal 不改变作者内容。
- `AudioLibraryAuthoringSession` 以一个 Document revision author whole `AudioLibrarySnapshot` proposals，可在同一显式 commit 中提交多个 timbre/song 修改；支持异步校验、可撤销 preview capture、cancel/commit、undo/redo 与 committed-only save capture/acknowledgement。实现委托给 `DocumentAuthoringRuntime`，AudioCreation 仍只负责数学/音乐值与计算。
- `AudioCommittedPlaybackCandidate` 将完整 committed render 编码为 WAVE 播放资产；`prepareAndStart` 在主 actor 按“检查版本→prepare→再检查→start”调用宿主提供的 `AudioPlaybackController`。Receipt提供来源/资产绑定的 session，可控制并观察进度；旧 session 不会控制被替换的资产，取消观察不会停止播放。真实设备和许可撤销/停止屏障仍未接线。
- `FunctionSourceFourierAnalyzer` 使用 FunctionDefinitions + NumericalComputation 对显式指定的一个周期区间有界采样，对条件仅作采样点观察，再复用 AudioCreation Fourier 分析；同步入口外还提供进度流和采样/Fourier 两阶段取消 job。结果没有连续定义域/函数周期证明或物理单位映射。
- 本包 47 项 Swift Testing 通过。当前没有完整音质目标接纳、app-wide 设备协调或保存/导出协调入口。

## Completed

- Exact-key request representation for harmonic/song render inputs and relevant work budgets.
- Bounded LRU and result/request sample metadata validation.
- Frontend cache-first render reuse and explicit invalidation.
- Typed harmonic-series, single-track, and song render calls through cancellable AudioCreation jobs and exact-key cache.
- Committed song/track capture from `DocumentHistory<AudioLibrarySnapshot>`, fixed-source render results, and runtime/revision revalidation.
- Single-timbre immutable edit proposal with identity-preserving replacement, explicit commit, and stale runtime/revision rejection.
- Typed complete-library authoring session with whole-value asynchronous preview validation, revocable capture, explicit multi-field commit/cancel, history, and save-capture forwarding.
- Committed-render WAVE asset bridge through host-supplied AudioPlayback controller with currentness checks before prepare and start, plus source/asset-bound session controls and bounded state observation.
- Accepted Document preview value capture for a selected song or track/timbre, cache-backed progress/cancellable PCM rendering, and `AudioPreviewPlaybackCoordinator` for owner-scoped permit-checked playback and revocation ordering; track playback candidates retain typed source provenance.
- Bounded typed function-source sampling with pointwise condition observation and AudioCreation Fourier analysis.
- Explicit finite-window sample-peak, absolute-mean, and adjacent-sample-step criteria with separate passed/failed/unknown/notChecked outcomes; not a comprehensive use-case quality policy.

## Developing

- Full `openAudio`, `handleEdit`, `requestAudition`, `observePresentation`, A/B, preset, Document target qualification and lifecycle coordination remain unimplemented.
- Geometry source mapping, comprehensive target-quality acceptance, and save/export host handoffs are not wired. Preview rendering now exposes progress and cancellation and rechecks candidate currentness; the coordinator enforces start/revocation ordering only for calls routed through its private authoring runtime and its configured playback controller. The App composition factory supplies its shared controller, but app-wide source selection/orchestration and real-device behavior are unverified.

## Blocked

- No cache implementation blocker. Document now supplies an actor-owned author-session and whole-value preview-capture first slice. It does not yet provide per-section reads, resource closure leases or comprehensive quality-qualified result targets/events. The AudioFeature preview coordinator supplies an owner-scoped start/stop arbiter and cancellable progress job for self-contained `AudioLibrarySnapshot` values; application-wide host ownership remains absent. Geometry radial mapping and full use-case composition remain unimplemented.

## Next

- Integrate the tested owner-scoped preview coordinator only after the host defines target quality, app ownership, and source capture; do not infer current-target status from cache-key equality or claim real device behavior from fake-engine ordering tests.
