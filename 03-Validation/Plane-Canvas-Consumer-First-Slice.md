# Plane → Canvas Consumer First Slice

日期：2026-10-11  
结果标记：`PLANE_CANVAS_CONSUMER_FIRST_SLICE_READY`  
状态：bounded consumer evidence；不修改 [D01–D06 决策状态](Architecture-Decision-Status.md)。

## 范围

验证已被 Plane 接受的二维显函数曲线如何进入只读 Canvas presentation 与 Apple offscreen renderer。Canvas 不接 Formula/FormulaUI、FunctionDefinitions、Sampling task、NumericalComputation 或 Document；PlaneFeature 在既有 ticket/basis freshness 判断后生成 CanvasCore snapshot。没有建立 SwiftUI 产品 View 或交互。

## Verified

- 正式 SwiftPM `Canvas` 包提供 `CanvasCore` 与 `CanvasApple`。CanvasCore 只依赖 Foundation；CanvasApple 只依赖 CanvasCore、CoreGraphics 和 CoreText。PlaneFeature 增加到 CanvasCore 的组合适配依赖。Canvas targets 没有数学/领域输入依赖。
- `PlaneCanvasPresentationProjection` 消费 `PlaneFunctionSamplingState`，把当前、partial、采样中、失败、fallback、无定义转成不同 presentation status。它不接收或启动任务，也不做 freshness 决定。
- 当前 result 以其被接受的 ticket/result basis 作为显示来源；partial 保留 terminal state、diagnostics 和 sampling provenance。失败尝试与 fallback 几何的 basis 分开保留。
- 新 FunctionDefinition 采样时，旧曲线仅作为 `samplingWithFallback` 显示，`target` 与 fallback source basis 不同。新结果经 Plane 接受后变成 `current`。Formula 变成 incomplete 而 accepted FunctionDefinition 没变时，Plane 仍输出同一 current result/basis；Canvas 不需要读取 Formula 状态。
- `1/x` 在本 slice 已观察到 `x=0` 未定义，产生两个 segments；投影与 CoreGraphics renderer 逐 segment 建立独立 path，不跨段桥接。结果保持 `currentPartial` 和对应 diagnostics/provenance。
- 明确删除函数后 Plane 进入 no-definition；presentation 为 `noGraph`、无 paths。Plane coordinator 仍负责取消/拒绝迟到 sampling result，Canvas 不保存自己的 graph authority。
- viewport transform 只把有限数学 x/y 转为屏幕坐标，并翻转 y 轴方向；projector 不改变输入 samples。renderer 只对绘图做 viewport clipping。空段保留为空 path，单点用 isolated-point path policy，多点段使用有序 polyline；没有 Bézier/spline 平滑。
- CoreGraphics offscreen tests 验证两个断开的 segment 中间没有连接绘制、边界方向/clipping 行为和 empty/single path 行为。renderer 的输入只有不可变 projected presentation、CGContext 与 style。
- Plane tests 覆盖 current、currentPartial、incomplete edit、fallback 转 current、failure with/without fallback、删除、late result、domain/quality/evaluator 更新、rapid update latest-wins。Formula layout 仍可在 Sampling 执行时完成。

## 实测投影 Characterization

本机 macOS arm64 SwiftPM 测试中，每种输入连续投影 5 次，报告中位数。该测量包括逐点坐标变换和 path value 构造，不含 GPU、屏幕提交、视图更新或采样本身。

| 输入 | 点数 | path 数 | 投影中位数 |
|---|---:|---:|---:|
| 当前 Plane `x²` preview | 9 | 1 | 0.0016 ms |
| `x²` high-quality 代表 fixture | 33 | 1 | 0.0025 ms |
| `1/x` current partial | 194 | 2 | 0.0120 ms |
| partial 代表 fixture | 500 | 2 | 0.0267 ms |

数字是本机微型 characterization，用于排除明显的投影开销异常，不构成 FPS/延迟 SLA 或跨平台结论。

## Unverified / Blocked Validation

- 没有产品级实时绘图 View、屏幕设备交互、gesture、zoom/pan、坐标轴/grid、命中测试、动画或 OS UI scheduling。
- 未验证除 CoreGraphics offscreen 外的平台 renderer、完整 Canvas scene/session/frame receipt、GPU、长时间大量曲线或真实设备性能。
- `CanvasCore` / `PlaneCanvasPresentationProjection` 是 DRAFT API，不能视为最终 ABI。
- 这里验证 `1/x` 的是 sampler 已观察到的 undefined point；不证明 sampler 会发现所有未采样奇点。

## Remaining Risks

- 当前 presentation 是受限的二维 polyline projection，不含通用场景、多 view/session 生命周期或产品样式。
- 每点映射和数组/path allocation 在本次规模下应由实测解释；当前数据仅覆盖 9、33、双段约 200 点及 500 点的窄 fixture。
- Canvas renderer 不负责 stale 判断；任何产品宿主必须继续只传递 Plane 已验收的 state snapshot。

## Validation

- `swift test --package-path 02-Packages/Canvas`：通过，9 tests（6 CanvasCore，3 CanvasApple）。
- `swift test --package-path 02-Packages/PlaneFeature`：通过，36 tests（包括 Formula/Layout/Plane live-sampling consumer checks）。
- `python3 03-Validation/scripts/check_architecture_decision_status.py`：通过，6 个 structured decisions 与 Markdown 同步，无 duplicate claims。
- `python3 03-Validation/scripts/validate_design_set.py`：通过，25 packages，921 local links，有向依赖图 acyclic。
