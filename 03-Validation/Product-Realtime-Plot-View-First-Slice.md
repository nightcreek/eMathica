# Product Realtime Plot View First Slice

日期：2026-10-11  
结果标记：`PRODUCT_REALTIME_PLOT_VIEW_FIRST_SLICE_READY`  
范围：macOS 单函数、单图层实时绘图 View 接线；不修改 [D01–D06 架构决策状态](Architecture-Decision-Status.md)。

## 验证链

```text
FormulaUI structured intent
→ PlaneFunctionDefinitionHost applies Formula proposal
├→ Formula LayoutPlan / FormulaFrameIdentity → render
└→ interpretation → FunctionDefinition → Sampling
   → Plane freshness acceptance / presentation projection
   → Formula/graph presentation barrier
   → CanvasCore projected paths → CanvasApple render surface → AppKit window
```

语义接受不等待 Formula render callback。presentation barrier 只约束与当前 accepted FunctionDefinition 对应的 graph 何时可以替换 View 中的 graph。

`PlaneFeatureApple` 提供 Plane-owned composition 的 Apple adapter 和真实 SwiftUI/AppKit host。视图没有自有 Formula/FunctionDefinition/graph authority，也没有异步 sampling freshness policy。它显示 FormulaUIApple 的真实排版结果，转发结构化编辑事件，并消费 Plane 产出的不可变 Canvas presentation。

## 屏幕验证

使用本机 macOS validation app 在真实 AppKit window 中逐项观察：

- 初始 `x²` 以数学排版显示，并绘制一条抛物线。
- `+1` 将公式改为 `x² + 1`。host 在确认 Formula edit 后立即尝试接受 FunctionDefinition；新 Formula frame 与采样并行推进。若 graph result 先 ready，它会等对应 Formula transaction milestone 后才替换旧曲线。窗口观察到的最终顺序是新公式先显示、随后新曲线更新，但这不是语义接受的等待关系。
- 从 `x²` 插入尾随 `/` 后，屏幕显示 incomplete Formula，accepted FunctionDefinition 和原曲线 basis 未变，图状态保持 `current`，不是 fallback。
- `x² / 2` 完成后，旧曲线在新采样期间允许保留为 `samplingWithFallback`，并携带旧来源 basis；新结果接受后才成为 `current`。
- `sin(x)` 显示为 Formula typed sine 并生成对应曲线。
- `1/x` 显示两个不跨越 `x=0` 的独立 path，状态保留 `currentPartial`。
- slow evaluator 运行时继续编辑为 `x`，Formula 立即显示为 `x`；约 730 ms 的采样完成记录之后，图更新为直线。
- Delete function 后 projection 是 `noGraph` 且路径为空。测试还覆盖删除期间慢任务的迟到结果不能恢复图形。

屏幕上的 controls 是调用既有 FormulaUI structured authoring action 的验证控件，不是最终数学键盘。本报告记录时 viewport 固定为 `x ∈ [-5,5]` 及固定 y 范围；后续 viewport/zoom/pan slice 已单独记录于[Plane Viewport / Zoom / Pan 首片](Plane-Viewport-Zoom-Pan-First-Slice.md)。

## 状态与 freshness

- Formula host 确认编辑后立即安装对应 Formula layout/frame，并尝试 interpretation / FunctionDefinition acceptance；不等待 draw、AppKit transaction、Canvas frame 或 scanout。
- Formula frame 使用独立 `FormulaFrameIdentity`；Plane graph frame 使用 `PlanePlotFrameIdentity`。Formula 与 Plane 分别跟踪 desired、accepted render input 和 transaction-completed frame，迟到 callback 不能覆盖较新 identity。
- 图形显示屏障要求最新 Formula render input 已接受，且相应 AppKit/Core Animation transaction completion callback 已到达。选择 transaction completion 是因为它确认对应绘制 transaction 完成；仅 install/render-input acceptance 不足以确认绘制已完成。它不保证像素已 physical scanout。
- FunctionDefinition 接受后立即有资格创建/更新 Sampling generation。数学结果可早于 Formula frame milestone ready；此时 result 保持为 pending presentation，不拒绝定义、不取消 Sampling。Formula milestone 到达后，仅当 FormulaBasis、FunctionDefinitionBasis、SamplingBasis 仍匹配时发布候选。
- Plane coordinator 负责 supersede/cancel 与完整 Sampling request basis 校验；View 不裁定旧/新 Sampling 结果。显式删除会清除定义、当前 ticket 和屏障中待发布 graph。
- UI 可能合并 redraw，但最新 frame identity 及 Plane status/basis 决定显示资格；完成顺序不会把状态从 current 回退到 fallback。显式删除后不会因迟到 Sampling 重现 graph。
- 公式编辑中的 incomplete 状态与“新 FunctionDefinition 已接受，正在重新采样”的 fallback 状态分开。

延迟 Formula callback 的测试 fixture 将 transaction-completion milestone 人为延迟，期间语义接受及 Sampling 继续推进，结果在 barrier 暂存，随后由最新 Formula frame milestone 释放。该 harness 未单独验证真实 window hidden/occluded 生命周期；若 View 暂时无法发出 callback，数学状态仍可推进，graph 候选留在 pending，恢复后旧 identity 不能释放候选，只有最新 coherent pair 可安装。

## 本机时序观察

以下为这次 macOS validation window 的观测值，非 SLA；单次样本只用于确认阶段分离及无明显同步阻塞。

| Fixture / event | Formula layout/apply | Draw transaction | Sampling completion |
|---|---:|---:|---:|
| `x²` initial frame | — | 约 5.13 ms | — |
| `x² + 1` (`+1`) | 约 0.82 ms | 约 2.44 ms | 约 5.08 ms |
| `sin(x)` | 约 0.58 ms | 约 2.42 ms | 约 3.37 ms |
| `1/x` | 约 0.58 ms | 约 2.14 ms | 约 10.09 ms |
| slow evaluator → `x` | 约 0.56 ms | 约 4.73 ms | 约 729.67 ms |

Layout/apply 是从结构化输入到 host apply/LayoutPlan 安装的同步测量；draw transaction 计时从 frame install 到 AppKit transaction callback；sampling 数值是该 ticket settle 的总时间，不是纯 evaluator CPU 时间。测试中的慢 evaluator 是 40 ms/次 scalar evaluation 的注入 fixture。以上数字不是多个运行的统计量，不用于 FPS 或跨设备结论。

## 回归与构建

- `swift test --package-path 02-Packages/PlaneFeature`：通过，PlaneFeature 37 tests；Apple view/frame tests 5 tests。
- `swift test --package-path 02-Packages/FormulaUI`：通过，FormulaUI 40 tests，FormulaUIApple 8 tests。
- `swift test --package-path 02-Packages/Canvas`：通过，CanvasCore 6 tests，CanvasApple 3 tests。
- `swift build --package-path 03-Validation/Plane-Realtime-Plot-App`：通过。
- 屏幕验证：validation app 在真实 macOS AppKit window 运行，观察公式与曲线状态；不是 offscreen renderer-only 证据。

测试覆盖 frame freshness、Formula immediate layout、incomplete Formula 保持 current curve、慢采样期间继续编辑、新 FunctionDefinition fallback 到 current、explicit delete 清图，以及 delete 后的 late sampling completion。

## 边界

本结果证明真实 Apple View 对既有 Formula/FunctionDefinition/Sampling/Plane/Canvas 链的单函数显示接线。它不冻结公开 API，也不代表完整产品 UI 已完成。后续 viewport slice 已验证平台无关 transform、coverage 判断、projection freshness 和 AppKit handler 编译，但真实鼠标/trackpad gesture 尚未通过当前 CUA 指针注入端到端验证。正式键盘、轴/grid、自动范围、hit/selection、动画、辅助功能、多函数/图层、持久化 FunctionDefinition 与长时间压力仍未验证。详见后续 viewport 报告。

不修改 D01–D06 状态。
