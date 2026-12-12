# AudioCreation Status

状态：**DRAFT / 可独立验证的 Fourier-series、基础音色/作曲值、受预算保护的离线合成与分析首片；源函数/几何接线及跨目标 AudioFeature 协调尚未实现。**

## Current Stage

- Fourier C/S 与振幅/相位转换、单周期 Fourier 系列分析、重建和样本误差可调用。
- 提供 `AudioTimbre`、音色 ADSR 与逐音符 ADSR 覆盖/线性 gain、音符/音轨/乐曲、拍号/BPM/tuning、LoopRegion、预设和有界 version-1 JSON library snapshot；旧音符归档缺少新可选字段时保留默认语义。
- 支持按稳定 ID 移动音轨和用精确排列重排多轨乐曲。
- `AudioTrack.copy(as:)` 与 `AudioSong.copy(as:title:)` 为副本生成新的 track/note/song 身份，同时保留共享 timbre 引用和音乐参数。
- `AudioLibrarySnapshot.independentCopy()` 为整个音色库重新生成 timbre/song/track/note 身份，并将 track timbre references 重映射到新音色库；副本可与源值共同存入一个容器且渲染 PCM 相同。持久化/Notebook 发布仍由 host 负责。
- 支持同步与可取消离线谐波/整曲混音渲染；进度有界/coalesced；帧、音符、运算预算和 Nyquist 边界显式验证。
- 提供直接单音符同步与可取消渲染入口，并复用乐曲调度器的音乐时间、tuning、ADSR/override、velocity、note gain、DC 与预算语义。
- 提供直接单音轨同步与可取消渲染入口，保留乐曲相对时间位置，并复用乐曲调度器的时值、音色校验、包络、Nyquist 与预算语义。
- 整曲渲染暴露 `removeDC`，默认去除音色 DC、保持旧输出；关闭时 DC 按 note envelope/velocity/gain 混合，并通过 AudioFeature 缓存键区分。
- 提供通用窗直接 DFT（不是 Fourier series/PSD）和波形 min/max envelope 摘要。
- `WaveFileEncoder` 输出单声道 Float32 RIFF/WAVE 字节；App host 的 `AudioWaveFilePublisher` 可以将完整制品原子发布到调用方选择的本地 URL，AudioCreation 本身仍不执行文件 I/O。
- App target 的 `AudioNotebookLibraryFileStore` 为 `AudioLibrarySnapshot` 提供 UUID-keyed versioned JSON 文件保存、精确版本读取、追加新版本和删除；旧 Notebook resource reference 保持可读取。App `AudioNotebookPersistenceCoordinator` 为单个 Audio library 更新提供 Notebook 快照可见性提交路径。这是 host-owned integration，不是 AudioCreation package 的文件 I/O，不提供 fsync、跨进程 CAS 或通用多领域 Document 事务。最新聚焦 App suites 有 19 个通过测试；没有跨架构数值或音频设备播放证据。

## Completed

- Fourier harmonic、series、one-period analyzer 和分析误差/重建。
- Sampled AC-peak normalization preserves DC and has a known-grid test; it is not a continuous-time peak guarantee.
- Timbre、ADSR、musical-time score 与 polyphonic offline renderer。
- Bounded versioned value snapshot, preset definitions, WAVE byte encoding, waveform/spectrum readout data.
- Cancellable Fourier and render jobs with typed terminal errors and completed-prefix evidence.
- `AUDIO-FRONTEND-API.md` documents current public APIs, the App-owned library persistence route, and marks unimplemented integration routes.
- `PCMBuffer.levelMeasurements(maximumSampleMagnitude:)` computes non-mutating finite-window sample peak, DC estimate, RMS, adjacent sample step, and caller-limit exceedance count; zero is accepted for exact digital-silence checks. Tests cover empty/single windows, silence threshold, and invalid limits.

## Developing

- Source-capture, FunctionDefinitions evaluator, Geometry centroid/radial mapping, and AudioFeature result qualification remain unimplemented or unavailable at this package boundary.
- External WAVE decoder compatibility, fsync durability/cross-process publication, FFT/PSD, and continuous peak/anti-aliasing guarantees are not verified.
- Audio library persistence is implemented only in the eMathica App host store; Document transaction coordination, fsync durability, and cross-process revision checks remain unimplemented.

## Blocked

- No code blocker. Geometry radial provider and authoritative current MathInput/Generator contracts are missing from this checkout; dependent integration cannot be claimed.

## Next

- Keep AudioCreation deterministic and platform-independent. Add only algorithm/model work whose semantics and budget/error policy are settled.
- Route source mapping, Document qualification, playback coordination, and persistence publication through their owning packages/host adapters.
