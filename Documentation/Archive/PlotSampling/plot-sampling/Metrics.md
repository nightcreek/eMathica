# Sampling Metrics

本文是所有 Plot Sampling 实验指标的唯一长期维护定义。指标不可测时使用 `null` 或明确的 unsupported 状态，不使用无意义的零值。

## Feature Recall

统一术语为 `Feature Recall`。它比较 Oracle 定义的 Screen-resolvable Feature 与输出中观察到的 feature，不声称发现了数学对象的全部结构。

适用字段包括 zero crossing、extrema、sign interval、expected、observed、missed、recall 和 Aliasing Suspected。

## Branch-aware Error

`Branch-aware Error` 只在同一有效 branch、可见裁剪域和非 excluded interval 内比较 Reference Sampling 与候选输出。它与 `Discontinuity Safety` 分离，不能用几何误差掩盖错误连接。

## Discontinuity Safety

记录 crossed excluded interval、domain boundary、segment branch 数量、unsafe screen edge 和 asymptote proximity。Oracle 只用于实验评价。

## Evaluator Metrics

统一记录：evaluation requests、actual evaluations、cache hits、unique parameters、parameter requests、parameter cache hits、x evaluator executions、y evaluator executions、total scalar evaluator executions。

## Parametric and topology metrics

Circle 可记录 radial error、mean radial error 和 closure error。Lissajous、cusp 和其他参数曲线可记录 reference geometry、segment topology、parameter coverage；除非存在对应 Oracle，不宣称完整自交或尖点识别。

## Zoom Stability

Viewport pair comparison 记录 point distribution shift、segment topology change、stable feature retention、deterministic repeatability、nested sample reuse potential 和 common-domain geometric consistency。单次 pair 不等同于连续 zoom 稳定性证明。

## Efficiency and Aliasing

`Efficiency` 以 screen-resolvable features recovered / actual evaluations 表示，并按 zero crossing、extrema 分开。`Aliasing Suspected` 是诊断启发式，不是严格数学结论。

## Adaptive surface metrics

Surface 策略统一记录：

- leaf patch count、depth histogram、maximum neighbor depth difference；
- committed triangle count、vertex count、triangle budget utilization；
- evaluation requests、actual evaluations、unique probes、cache hit ratio；
- position interpolation error、normal variation、curvature proxy；
- refined area ratio 与 high-error-area refinement concentration；
- excluded、invalid、unresolved boundary patch count；
- T-junction、non-manifold edge、degenerate triangle 和 winding issue count；
- termination reason 与未提交的 predicted triangle delta。

平面效率以“达到 tolerance 的 triangles/evaluations”衡量；局部曲率效率需要同时报告 error 与 refinement concentration，不能只以 triangle 数量判断优劣。

## JSONL metric contract

JSONL 统一包含 Schema Version、Strategy Version、Reference Version、Oracle Version、Budget、Viewport、status、termination reason、metrics 和 Deterministic Hash。Reference Sampling 明确是实验近似，不是真值。
