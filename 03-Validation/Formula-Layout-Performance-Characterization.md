# Formula / Layout Performance Characterization

日期：2026-10-09  
结论：**`LAYOUT_READY_FOR_REAL_METRICS_PROBE` 已达到（受限、单行范围）**。Formula canonical-position traversal 与 Plan visual-line stop index 已消除本报告确认的两个 O(n²) 阻塞。10,000 节点 Plan 由约 10.40 s 降至 19.117 ms；10,000-stop fallback 查询为 0.250 μs median / p95。递归 place/measure 现在是 Plan 的主要成本，仍归类为 `MEASURED_OPTIMIZATION`，没有在本轮实现 measured-tree。

## 范围与方法

测量使用真实 `Formula`、`FormulaLayoutEngine` 和 `FixedLayoutMetrics`。宽公式节点数组在计时前生成；Formula 构造计时只包括 `Formula(content:)` 验证，LayoutPlan 计时不包含 Formula 构造。Release build 使用 `-O`。阶段计时与 measure 访问计数仅在 `FORMULA_PERFORMANCE_PROBE` 编译条件下启用。before run 没有修改 public API；本次修复增加暂定的只读 `Formula.logicalPositions()`，不改变 Package 边界或 edit/mapping/selection 语义。

运行方式：

```sh
swift test --package-path 02-Packages/FormulaUI -c release \
  -Xswiftc -D -Xswiftc FORMULA_PERFORMANCE_PROBE \
  --filter LayoutPerformanceProbeTests
```

探针源码：[LayoutPerformanceProbeTests.swift](../02-Packages/FormulaUI/Tests/FormulaUITests/LayoutPerformanceProbeTests.swift)。每个 fixture 报告 node/stop/fragment/region 数和最大结构深度。宽公式 100–1,000 节点各重复 7 次，5,000 与 10,000 节点各重复 3 次；深度 fixture 重复 7 次；混合 fixture 10/50 次重复 5 次，100 次重复 3 次。Plan 阶段和 fixture 表为中位数。before fallback 10,000-stop 查询只执行 1 次；修复后 Plan/index fallback 查询均重复 101 次并报告 median/p95，避免极短查询落入 0.001 ms 的显示精度。

Instrumentation 把 Plan 的初始 measure、place 阶段（包含其当前递归重测）、Formula stop traversal 和 finalization 分开计时；Plan 最终化、stop dictionary 与 production visual-line index 等工作计入 finalization。计时会有轻微探针开销。尝试启动 `xcrun xctrace list templates` 时，Instruments CLI 因不能写入用户 `Library/Caches/com.apple.dt.InstrumentsCLI` 而失败；本报告因此使用计时代码和访问计数，不声称有采样 profiler 或 allocation profile 证据。

环境：Apple Silicon arm64e、macOS 27.2、Apple Swift 6.4；测试 bundle 的 deployment target 为 macOS 14。以下保留修复前 Release 数据，并与 2026-10-09 修复后的同一 Release fixtures / build command 并列。修复后 probe 两个测试通过；宽/deep/mixed fixture 重复次数沿用前次，fallback 查询改为 101 次并将结果报告为微秒，以量测修复后的短查询。当前普通 `swift test --package-path 02-Packages/Formula` 与 `swift test --package-path 02-Packages/FormulaUI` 分别通过 23、26 项测试。设计集校验结果见本报告结尾。

## Before-fix Release 结果（历史基线，保留）

### 宽公式

fixture 按 symbol、operation、2/4 位 raw number 混合构造；所有节点在根 sequence。单位：毫秒。

| Nodes | Stops | Fragments | Regions | Max depth | Formula init | Plan total | Measure | Place | Stop enumeration | Finalization | Place 内 measure node visits / 总 visits |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 100 | 181 | 180 | 0 | 0 | 0.001 | 1.291 | 0.005 | 0.098 | 1.107 | 0.073 | 300 / 400 |
| 500 | 901 | 900 | 0 | 0 | 0.004 | 27.075 | 0.028 | 0.519 | 26.211 | 0.321 | 1,500 / 2,000 |
| 1,000 | 1,801 | 1,800 | 0 | 0 | 0.005 | 106.258 | 0.054 | 1.028 | 104.547 | 0.645 | 3,000 / 4,000 |
| 5,000 | 9,001 | 9,000 | 0 | 0 | 0.012 | 2,664.512 | 0.288 | 5.051 | 2,655.790 | 3.478 | 15,000 / 20,000 |
| 10,000 | 18,001 | 18,000 | 0 | 0 | 0.029 | 10,395.957 | 0.552 | 10.210 | 10,377.709 | 7.072 | 30,000 / 40,000 |

Plan 时间几乎全由 stop enumeration 支配。输入从 100 到 500 节点（5×），Plan 增长 21.0×；500→1,000（2×）增长 3.9×；1,000→5,000（5×）增长 25.1×；5,000→10,000（2×）增长 3.9×。这是稳定的 O(n²) 趋势，不是计时噪声。Formula 构造本身在本 fixture 中保持近线性且远小于布局耗时。

### 深嵌套公式

沿 root、fraction、group、superscript 层级交替嵌套；fraction/script 同时含有小型 sibling。结构深度达到 100 后，Plan 总时间由深度 10 的 0.165 ms 增至 14.686 ms；在各 2× 深度区间，增长约 4.0–4.3×。stop enumeration 和 place 都有稳定的深度相关超线性增长。深度 100 时 place 对 151 个 Formula nodes 执行 34,353 次 measure node 访问，说明祖先布局不断重复递归测量后代。

| 结构深度 | Nodes | Stops | Fragments | Regions | Plan total (ms) | Measure (ms) | Place (ms) | Stop enumeration (ms) | Finalization (ms) | Place / total measure visits |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 10 | 16 | 32 | 16 | 25 | 0.165 | 0.002 | 0.077 | 0.067 | 0.018 | 416 / 432 |
| 25 | 38 | 76 | 38 | 62 | 0.852 | 0.005 | 0.380 | 0.398 | 0.066 | 2,279 / 2,317 |
| 50 | 76 | 152 | 76 | 125 | 3.416 | 0.010 | 1.457 | 1.735 | 0.211 | 8,816 / 8,892 |
| 100 | 151 | 302 | 151 | 250 | 14.686 | 0.020 | 5.684 | 8.329 | 0.744 | 34,353 / 34,504 |

深度到 100 已出现稳定的明显增长，因此最终串行 Release 探针在此停止继续加深。一次早期并行探索曾尝试深度 200/400，在输出深度 100 后进程以 signal 10 退出；当时另一个重负载测试也在并行运行，无法把退出归因于深度或确认栈阈值，因此不把它当作可复现栈失败。深度大于 100 的栈安全仍未验证。

### 混合数学形状

每个根节点为 fraction；numerator 含 group、数字、superscript；denominator 含 root、空 radicand slot、数字、operation 和 subscript。该组最大结构深度为 3。

| 顶层 fraction 数 | Nodes | Stops | Fragments | Regions | Formula init (ms) | Plan total (ms) | Measure (ms) | Place (ms) | Stop enumeration (ms) | Finalization (ms) |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 10 | 140 | 261 | 150 | 150 | 0.001 | 4.001 | 0.013 | 0.287 | 3.586 | 0.108 |
| 50 | 700 | 1,301 | 750 | 750 | 0.005 | 87.761 | 0.065 | 1.331 | 85.709 | 0.620 |
| 100 | 1,400 | 2,611 | 1,510 | 1,500 | 0.013 | 426.226 | 0.137 | 3.450 | 418.965 | 1.540 |

混合公式的 10→50→100 结果继续符合 stop 数约平方增长（分别约 21.9×、4.9× Plan 时间）。在接近数学编辑的结构中，1,400 Formula nodes / 2,611 stops 已需约 426 ms；因此问题不局限于刻意构造的平铺序列。

## After-fix Release 结果与 before/after 对照

同一 Release fixture、同一计时阶段定义；Plan total 不含 Formula 构造。每个阶段单元格为 **before → after (ms)**。最终测试命令与环境见本报告开头。Array/index 建立成本进入 finalization；stop stage 计时 `Formula.logicalPositions()` 调用。

### Wide

| Nodes / stops | Formula init | Plan total | Measure | Place | Stop traversal | Finalization |
|---:|---:|---:|---:|---:|---:|---:|
| 100 / 181 | 0.001 → 0.000 | 1.291 → 0.195 | 0.005 → 0.006 | 0.098 → 0.101 | 1.107 → 0.009 | 0.073 → 0.081 |
| 500 / 901 | 0.004 → 0.001 | 27.075 → 0.919 | 0.028 → 0.031 | 0.519 → 0.520 | 26.211 → 0.037 | 0.321 → 0.332 |
| 1,000 / 1,801 | 0.005 → 0.002 | 106.258 → 1.834 | 0.054 → 0.061 | 1.028 → 1.033 | 104.547 → 0.071 | 0.645 → 0.664 |
| 5,000 / 9,001 | 0.012 → 0.011 | 2,664.512 → 9.456 | 0.288 → 0.306 | 5.051 → 5.157 | 2,655.790 → 0.369 | 3.478 → 3.622 |
| 10,000 / 18,001 | 0.029 → 0.018 | 10,395.957 → 19.117 | 0.552 → 0.600 | 10.210 → 10.508 | 10,377.709 → 0.739 | 7.072 → 7.263 |

100→500、500→1,000、1,000→5,000、5,000→10,000 的 Plan 增长分别约 4.7×、2.0×、5.2×、2.0×；相应输入规模为 5×、2×、5×、2×。stop traversal 的增长约 4.1×、1.9×、5.2×、2.0×，符合近线性，而非原来的约平方增长。10k stop traversal 为 0.739 ms；Plan 不再由它主导。10k Plan 改善约 544×。

### Deep

| Max depth / nodes / stops | Plan total | Measure | Place | Stop traversal | Finalization |
|---:|---:|---:|---:|---:|---:|
| 10 / 16 / 32 | 0.165 → 0.101 | 0.002 → 0.002 | 0.077 → 0.075 | 0.067 → 0.002 | 0.018 → 0.021 |
| 25 / 38 / 76 | 0.852 → 0.459 | 0.005 → 0.005 | 0.380 → 0.372 | 0.398 → 0.006 | 0.066 → 0.076 |
| 50 / 76 / 152 | 3.416 → 1.673 | 0.010 → 0.010 | 1.457 → 1.417 | 1.735 → 0.013 | 0.211 → 0.232 |
| 100 / 151 / 302 | 14.686 → 6.339 | 0.020 → 0.020 | 5.684 → 5.538 | 8.329 → 0.047 | 0.744 → 0.747 |

Depth 100 时 place 占新 Plan 总时长约 87%；嵌套 shape 的 superlinear 增长仍清晰可见。Formula stop traversal 已不再是主成本。

### Mixed mathematical shape

| Top-level fraction count / nodes / stops | Formula init | Plan total | Measure | Place | Stop traversal | Finalization |
|---:|---:|---:|---:|---:|---:|---:|
| 10 / 140 / 261 | 0.001 → 0.001 | 4.001 → 0.442 | 0.013 → 0.014 | 0.287 → 0.280 | 3.586 → 0.015 | 0.108 → 0.134 |
| 50 / 700 / 1,301 | 0.005 → 0.003 | 87.761 → 2.217 | 0.065 → 0.066 | 1.331 → 1.359 | 85.709 → 0.074 | 0.620 → 0.722 |
| 100 / 1,400 / 2,611 | 0.013 → 0.007 | 426.226 → 4.972 | 0.137 → 0.143 | 3.450 → 2.760 | 418.965 → 0.154 | 1.540 → 1.597 |

Mixed 100 Plan 改善约 86×；当前主要阶段为 place (2.760 ms)，其次 finalization (1.597 ms)。

### No-region fallback query

相同 wide stop counts 和 plan-local query point。before 数据沿用历史对照；after 对 Plan hitTest 与独立 test-only index 各取 101 次样本。`Plan hitTest` 中位数在各宽度下为 0.208–0.250 μs，p95 为 0.209–0.250 μs；test-only index build 是单独计时，不加到查询时间里，其生产同类建索引成本已包含在 Plan finalization。

| Nodes / stops | Before query (ms) | After Plan query median / p95 (μs) | Test-only index build (ms) | Test-only indexed query median (μs) |
|---:|---:|---:|---:|---:|
| 100 / 181 | 1.276 | 0.208 / 0.209 | 0.032 | 0.125 |
| 500 / 901 | 30.344 | 0.208 / 0.209 | 0.077 | 0.125 |
| 1,000 / 1,801 | 117.063 | 0.208 / 0.250 | 0.147 | 0.125 |
| 5,000 / 9,001 | 2,841.704 | 0.209 / 0.250 | 1.045 | 0.166 |
| 10,000 / 18,001 | 11,400.530¹ | 0.250 / 0.250 | 1.462 | 0.208 |

¹ 修复前 10k fallback 是单次查询。caret-stop fallback 没有随单行 stop 数表现 O(n²)；production index 使用已有 geometry，每行按 x 排序、logical rank 决胜并做二分查找。构建约 O(S log S)，单行 stop 查询约 O(log S)。visual line 数增加时逐行选最近 y 的当前实现为 O(L log S + log S)，多行增长仍需真实换行 fixture 验证。若无 region hit 发生在仍有其他 structure regions 的 Plan 中，既有 containment 预筛仍是 O(R)；本轮没有改变该预筛。

混合 30 结构公式（约 781 stops）no-region hitTest 从修复前 22.403 ms median / 22.574 ms p95 降为 0.417 μs median / 0.542 μs p95。region hit 仍由原路径处理，为 2.750 μs median / 3.292 μs p95。Selection geometry 混合 50 为 0.289 ms median / 0.344 ms p95；fraction vertical candidate 为 0.004 / 0.004 ms，与修复前基线量级一致。

## Before-fix A/B 局部对照与分类（历史记录）

对照代码只在 test target 内。它们验证可能的接口/实现收益，不会被 FormulaUI 产品代码调用。

### Stop enumeration：当前 neighbor loop 与单遍 canonical position traversal

A 是修复前 Plan 的 `logicalNeighbor` stop enumeration；下表 A 取修复前同 fixture 的阶段中位数。B 在当时的 test target 中单遍访问 FormulaNode 并生成 canonical `FormulaAddress`，随后调用现有 `Formula.position(at:)` 生成 positions，并断言顺序与真实 Plan 的全部 stops 完全一致。B 枚举时间为多次样本中位数；该对照已被真实 Formula `logicalPositions()` traversal 取代。

| Nodes / stops | A current stop enumeration p50 (ms) | B one-pass traversal + Formula validation p50 (ms) |
|---:|---:|---:|
| 100 / 181 | 1.107 | 0.016 |
| 500 / 901 | 26.211 | 0.083 |
| 1,000 / 1,801 | 104.547 | 0.165 |
| 5,000 / 9,001 | 2,655.790 | 0.820 |
| 10,000 / 18,001 | 10,377.709 | 1.601 |

B 相对 A 的收益从 100 节点约 69× 增至 10,000 节点约 6,480×。B 的增长接近 O(n)，且没有绕过 `Formula.position(at:)`；它只是 test-only 重复了树序遍历思想。结果明确支持 Formula 提供最小只读 canonical position iterator/visitor 的契约，让 Formula 继续拥有 tree order、FormulaUI 只消费已排序的合法 `FormulaPosition`。不建议把 B 的树遍历永久复制进 FormulaUI，也不据此冻结 API 签名。

### Measure/place：当前递归与 measured-tree box 对照

B 在 test-only `MeasuredTree` 中按 typed path、scale 和 sequence/node 类型缓存已测 box；它先做一次 postorder box 构造，再按当前布局对各节点/分支的测量请求模式模拟缓存查找。宽公式 B 的测量树与所有请求都与实际 Plan 的 bounds、baseline 一致；深层和混合 fixture 也通过相同尺寸断言。

| Fixture | A 当前 place 阶段 (ms) | B measured-tree build + 对应 box lookup (ms) | B build / lookup (ms) |
|---|---:|---:|---:|
| wide 100 | 0.098 | 0.060 | 0.051 / 0.009 |
| wide 500 | 0.519 | 0.153 | 0.104 / 0.049 |
| wide 1,000 | 1.028 | 0.307 | 0.208 / 0.099 |
| wide 5,000 | 5.051 | 1.534 | 0.995 / 0.539 |
| wide 10,000 | 10.210 | 2.959 | 1.918 / 1.041 |
| deep 100 | 5.517 | 1.330 | 0.725 / 0.605 |
| mixed 100 | 2.676 | 1.076 | 0.669 / 0.406 |

**限制：**B 没有发出 fragment、stop 或 structure-region geometry；所以该表不是端到端 LayoutPlan 加速比，B 时间是测量/box-lookup 子问题的局部结果。宽公式 B 为单次探索性计时；deep100 使用 5 组配对样本、mixed100 使用 3 组。访问计数与 A/B 尺寸一致性足以确认当前递归重复工作，并证明 measured-tree 可消除重复 box 递归，但不足以冻结正式缓存结构或精确预测完整 Plan 加速比。

### Hit-test fallback：逐次扫描与 build-time visual-line stop index

A 为修复前 `LayoutPlan.hitTest` 的无 region fallback；B 在 test-only index 中预先按 `visualLine` 分组、按 x 和 Formula logical rank 排序，再二分选择左右候选。该路径只索引 Plan 已有 caret stops，不生成第二套公式几何。时间单位为 ms；查询值输出精度为 0.001 ms。该 test-only index 后由 Plan finalization 内的轻量 production index 取代。

| Nodes / stops | A current fallback query | B index build | B indexed query |
|---:|---:|---:|---:|
| 100 / 181 | 1.276 | 0.034 | <0.001 |
| 500 / 901 | 30.344 | 0.086 | <0.001 |
| 1,000 / 1,801 | 117.063 | 0.156 | <0.001 |
| 5,000 / 9,001 | 2,841.704 | 0.754 | <0.001 |
| 10,000 / 18,001 | 11,400.530¹ | 1.481 | 0.002 |

¹ 单次查询。前四种规模 A 分别使用 7、7、7、3 次查询；10,000-stop 单次耗时已超过 11 秒，未再重复。A 的输入翻倍/扩大 5 倍时耗时约呈平方增长；B 的索引成本在本实验中接近 O(n log n)，单次查询为对数级。实际产品需保留每行 stop 的 Formula 顺序以稳定处理等距 tie。

## Before-fix selection 与 vertical navigation 基线

| 操作 | Fixture | Stops / 其他规模 | Median | p95 | 结论 |
|---|---|---|---:|---:|---|
| Structure-region hit | mixed 30 | 约 781 stops，有 node/branch regions | 0.003 ms | 0.003 ms | 本 fixture 中不是热点 |
| No-region fallback | mixed 30 | 约 781 stops | 22.403 ms | 22.574 ms | 修复前 fallback 二次风险基线 |
| Full-range selection geometry | mixed 50 | 1,301 stops / 750 fragments | 0.285 ms | 0.298 ms | 可作为真实度量探针基线 |
| Vertical candidate | fraction numerator→denominator | 小型 fraction / number leaves | 0.004 ms | 0.005 ms | 仅基线，不代表长 branch |

Selection 的 normalize 与 fragment range 处理在该 fixture 没有出现显著热点；verticalTarget 样本太小，不能外推到长结构分支。Formula.verticalTarget 单次构造并筛选 position order，源码层面是 O(n)，本轮未测出意外二次趋势。

## Before-fix 结果分类与建议（历史记录）

下表及本节建议记录这次修复前的结论；修复后的现行分类与最终判断见本报告末尾。

| 问题 | 分类 | 依据与决策 |
|---|---|---|
| `formulaOrderedStops()` 每 stop 调 `Formula.logicalNeighbor` | **`MEASURED_BLOCKER`** | stop 阶段占 Plan 绝大多数；10,000 nodes / 18,001 stops 约 10.38 s。先为 Formula 增加只读一遍 positions 的能力，再由 FormulaUI 消费。 |
| 无 region `hitTest` fallback | **`MEASURED_BLOCKER`** | 当前先寻找 line，却在 `min` 比较器中反复扫描全部 stops；500 nodes 已约 30 ms，1,000 nodes 约 117 ms，10,000 nodes单次约 11.4 s。Plan build 时预建轻量 visual-line stop index。 |
| recursive measure/place 重测子树 | **`MEASURED_OPTIMIZATION`** | 宽公式是线性但每 node 在 place 再访问约 3 次；深度 100 有 34,353 次重测访问。MeasuredTree 子实验在不发 geometry 的前提下显示 box 子问题约 2.9–5.2× 改善潜力。先解决两个阻塞路径，再决定是否在真实度量前把单遍 measured tree 纳入 LayoutBuilder。 |
| region hit、selection、vertical candidate | **`ACCEPTABLE_FOR_REAL_METRICS_PROBE`** | 命中 region、1,301-stop selection 和小 fraction vertical 查询的固定度量基线为微秒至亚毫秒级；大 branch selection / vertical 仍需后续验证。 |
| 高于深度 100 的递归栈安全、分行和真实字形 | **`SOURCE_RISK_NOT_REPRODUCED`** | 本轮未覆盖超过 100 深度、真实字体、line wrapping、bidi 或平台布局；不能从固定 metrics 推导其性能。 |

### 修复前的 Formula API 建议

当时建议 Formula 增加只读、保持当前 basis 的 canonical logical positions traversal，只暴露 FormulaPosition，不向 FormulaUI 暴露内部 node traversal 或新增 node ID。此建议现已由 Formula 的暂定 `logicalPositions() -> [FormulaPosition]` 实现；遍历直接复用 Formula 内部顺序权威，不改变 edit/mapping、selection 或 `logicalNeighbor` 语义。命名及数组容器仍未冻结。

后续建议按收益/成本排序：

1. **最高收益 / 低到中成本：** Formula 提供只读 canonical-position traversal；LayoutPlan 一次取得合法顺序 stop。它先清除 Plan 构造主瓶颈。
2. **高收益 / 低成本：** Plan finalization 同时建立按 visual line 与 x 排序的 stop index，复用同一组 caret geometry 做 fallback hit-test；不建立通用空间索引。
3. **中收益 / 中成本：** 用局部 measured-tree/box table 取代递归重复 measure；先限定 path+scale key、固定一个 Plan 生命周期，不建立长期缓存或 incremental layout。
4. **随后测量：** 重新运行相同 Release fixtures，再接真实度量 provider，分别报告结构算法耗时和 metrics provider 成本。

## 修复后的现行分类与结论

| 问题 | 当前分类 | 依据与结论 |
|---|---|---|
| Formula canonical position traversal | **已解决；`LAYOUT_READY_FOR_REAL_METRICS_PROBE` 的必要条件通过** | `logicalPositions()` 与旧 neighbor walk 的位置、顺序逐项一致；宽式 10k stop traversal 为 0.739 ms，输入规模翻倍时约 2× 增长。Formula 仍是 tree-order authority。 |
| No-region visual-line fallback | **已解决；单行行为接近 O(log n)** | Build-time index 只使用现有 caret stops / geometry；10k stops hitTest 为 0.250 μs median / p95。没有通用空间树或第二套 geometry。 |
| Recursive measure/place | **`MEASURED_OPTIMIZATION`，不是当前 blocker** | Wide 10k 的 place 为 10.508 ms，Plan 最大阶段；deep100 place 为 5.538 ms，占 Plan 约 87%，并有 34,353 次 place-time node measure 访问。Measured-tree 仍有潜在收益，但未实现，也不是受限真实 metrics probe 的前置门槛。 |
| Selection / vertical / structure-region hit | **`ACCEPTABLE_FOR_REAL_METRICS_PROBE`（固定度量范围）** | 修复前后耗时均为微秒至亚毫秒量级；仅是当前有限 fixture 的基线。 |
| 多行 line selection、真实字体、超深递归与平台布局 | **`SOURCE_RISK_NOT_REPRODUCED` / `UNVERIFIED`** | 当前 Plan 单行且不换行，真实 font shaping、bidi、深度 >100 和设备几何没有运行证据。 |

**最终判断：** 两个 measured blocker 已消除，达到 **`LAYOUT_READY_FOR_REAL_METRICS_PROBE`（受限单行范围）**。Plan 在 wide/mixed/deep 的新主要成本为递归 place/measure，现阶段保持 `MEASURED_OPTIMIZATION`。本轮没有实现 measured-tree、真实字体、换行、bidi 或平台 UI；没有改 Package 边界。普通包测试通过 Formula 23 项、FormulaUI 26 项；Release performance probe 两个测试通过；`python3 03-Validation/scripts/validate_design_set.py` 通过，具体文档/链接计数以本次校验输出为准。

## FormulaUI first-stage consumer-alignment Release regression（2026-10-10）

本次新增 typed π / sine / cosine / comparison / allOf / isDefined dispatch 后，重跑固定度量 Release fixtures 与既有隔离 CoreText probe。Formula `FormulaResourceBudget.firstStage` 当前限制单 sequence 最多 256 个 children、结构深度 32。因此旧平铺 wide 500–10,000 与旧 deep 50/100 输入已不能合法构造；探针现在明确打印 `SKIP`，不绕开 Formula 构造或修改 Formula 预算。可用的最大平铺宽度为 256，近深度上限 fixture 为 requested depth 31。

固定度量 Release 总 Plan 时间（中位数）：

| Fixture | Nodes | Stops | Plan ms | Measure ms | Place ms | Traversal ms | Finalization ms |
|---|---:|---:|---:|---:|---:|---:|---:|
| wide 100 | 100 | 181 | 0.197 | 0.029 | 0.073 | 0.012 | 0.082 |
| wide 256 | 256 | 461 | 0.465 | 0.072 | 0.193 | 0.026 | 0.174 |
| wide-grouped 500 | 502 | 905 | 1.096 | 0.145 | 0.501 | 0.054 | 0.394 |
| wide-grouped 1,000 | 1,004 | 1,809 | 2.147 | 0.290 | 0.993 | 0.097 | 0.755 |
| wide-grouped 5,000 | 5,020 | 9,041 | 11.270 | 1.485 | 5.022 | 0.523 | 4.198 |
| wide-grouped 10,000 | 10,040 | 18,081 | 22.627 | 2.929 | 10.281 | 1.008 | 8.316 |
| deep 10 | 16 | 32 | 0.056 | 0.006 | 0.024 | 0.004 | 0.022 |
| deep 25 | 38 | 76 | 0.180 | 0.016 | 0.082 | 0.007 | 0.075 |
| deep 31 | 47 | 94 | 0.245 | 0.019 | 0.111 | 0.008 | 0.106 |
| mixed 10 | 140 | 261 | 0.340 | 0.045 | 0.135 | 0.019 | 0.137 |
| mixed 50 | 700 | 1,301 | 1.690 | 0.231 | 0.632 | 0.091 | 0.735 |
| mixed 100 | 1,400 | 2,611 | 3.426 | 0.468 | 1.303 | 0.180 | 1.477 |

平铺 wide 100→256 输入扩大 2.56×，Plan 增长约 2.36×。在分组 wide 5,000→10,000 中总 Formula nodes / stops 约翻倍，Plan 约 2.01×；mixed 50→100 同样约 2.03×。新 typed dispatch 没有表现出数量级回退。深度31时 place 为 0.111 ms，10k grouped 时 place 为 10.281 ms、finalization 为 8.316 ms，仍是既有递归布局/计划构建阶段；本次没有升级 measured-tree 优化或增加性能架构。

相同有效形状的 CoreText Release probe（旧独立 probe，固定与真实数据分别记录）：

| Fixture | Nodes | Fixed Plan ms | CoreText Plan ms | Shape calls | Shape time ms |
|---|---:|---:|---:|---:|---:|
| wide 100 | 100 | 0.207 | 1.384 | 100 | 1.012 |
| wide 256 | 256 | 0.486 | 3.600 | 256 | 2.677 |
| wide-grouped 1,000 | 1,004 | 2.152 | 14.218 | 1,008 | 10.265 |
| wide-grouped 5,000 | 5,020 | 11.320 | 71.033 | 5,040 | 50.878 |
| deep 25 | 38 | 0.189 | 0.556 | 32 | 0.309 |
| deep 31 | 47 | 0.251 | 0.706 | 40 | 0.383 |
| mixed 10 | 140 | 0.342 | 1.629 | 110 | 1.070 |
| mixed 50 | 700 | 1.742 | 8.182 | 550 | 5.428 |

Shape calls 对应需要文字 shaping 的 notation fragments；结构规则和 branch gap 不额外调用 shaping。旧 CoreText 性能输入 wide 1,000/5,000 与 deep 50/100 也因相同 Formula 预算明确 skip。新 comparison/operator/name/empty-branch 几何有正确性与绘制验证，本次没有单独测量每种 typed node 的微基准。

固定/真实性能命令：

```sh
swift test --package-path 02-Packages/FormulaUI -c release \
  -Xswiftc -D -Xswiftc FORMULA_PERFORMANCE_PROBE \
  --filter LayoutPerformanceProbeTests

swift test --package-path 03-Validation/FormulaUI-Real-Metrics-Probe -c release \
  -Xswiftc -D -Xswiftc FORMULA_PERFORMANCE_PROBE \
  --filter testPerformanceCharacterization
```

两组 Release probe 均通过。性能结论只覆盖 Formula 当前可构造的 bounded fixtures；更宽公式若未来通过分行/结构分块表达，需要在相应合法结构与真实布局策略下另测。
