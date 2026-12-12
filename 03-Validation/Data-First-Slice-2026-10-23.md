# Data 首轮后端纵切记录

## Problem

按 [Data 产品总体设计](../01-Architecture/Data-Product-Design.md) 建立统一产品分层，并在 DataFeature/App 接线尚不存在时交付真实可运行的 DataAnalysis 后端首片。范围包括数据表构造与编辑、缺失/无效状态、基础统计、图表数据和领域值编码往返。排除 UI、文件导入适配、Document/Persistence 公共契约、概率/抽样和 ML/AI 算法。

## Root Cause

代码现状确认 `02-Packages/DataAnalysis` 与 `DataFeature` 只有设计文稿；Xcode App 目前以 Plane/CAS/MathKeyboard 为入口，未引用 Data 包。DataAnalysis 的现有文稿已确定稳定行列键、缺失与解析失败分离、统计逐项报告 n 与排除量、总体/样本方差区分，以及图表数据不是数学或统计权威。因此可在其包边界内实现一个 typed 数值数据纵切，无需改 Document、Persistence 或 NumericalComputation 的共享契约。

## Change

- 新增 `02-Packages/DataAnalysis/Package.swift`，含 `DataAnalysis` library、可运行 `data-analysis-demo` 和 package tests。
- 新增不可变、Codable 的数值 `DataTable`，使用稳定表/行/列身份；表构造检查重复键、行宽及非有限数，编辑产生新 revision。解码重新通过同一不变量检查。
- 明确保留 numeric、missing、invalid 三种单元状态；统计调用必须选 `.reject` 或 `.exclude`，回执分别报告数值、缺失和无效数量。
- 以 Welford 累计计算均值、总体方差和样本方差；空/单样本的不可定义状态单独表示。
- 新增 `ScatterSeries` 数据输出，保留源 revision、行键和排除计数，不含图表布局/颜色/像素。
- CLI 支持逗号分隔的用户数值输入；`NA` 是显式缺失标记，其他无效输入原样记录。默认数据只用于无参数时的启动样例。
- 增加 Data 总体设计并让 DataAnalysis/DataFeature 设计链接至其能力分层与路线。未建立新存储格式或全局调度契约。

## Architecture Impact

- **Mathematical semantics:** 本首片只接受有限 Binary64 数据，统计为近似值；未扩展 MathSemantics 或把结果写回 Expr。
- **Object identity and lifecycle:** 编辑保持行列键并递增表 revision。该 package 没有 Document 生命周期；Codable 只提供领域值往返能力。
- **Module boundaries:** DataAnalysis 当前不依赖 UI、Document、Persistence 或数值实现。图表仅返回带来源的散点数据。
- **Consumers and compatibility:** DataFeature 和 App 尚未连接，不改变现有消费者或公开共享契约。
- **Technical debt or temporary paths:** CLI 是后端可运行入口，不是产品 UI/文件导入；有限数值 cell 尚未涵盖精确整数/有理数、文本、类别或单位。

## Validation

- **Tests:** 10 个 Swift Testing 用例，覆盖手算均值/方差、缺失和无效分别统计、拒绝策略及完整诊断计数、空/单样本、稳定身份编辑、图表来源映射、临时 JSON 文件写入/重开、解码时重新校验身份约束，以及 NaN 输入拒绝。
- **Build:** DataAnalysis SwiftPM package 成功构建。
- **Runtime:** 运行默认 CLI，并以用户传入样例、空输入和无效单元输入执行后端。
- **Unverified:** App/UI 交互、CSV/外部文件导入、Document 原子提交、Persistence 正式保存/独立重开、跨平台运行、长任务取消、热资源管理、概率分布与抽样。

## Validation Evidence

### Evidence Level

- Current highest validation level: SwiftPM package tests plus command-line runtime; no App or product acceptance.

### Verified

- `swift test`：10 tests passed。
- `swift run data-analysis-demo`：4 rows，3 numeric，1 missing；mean 70；population variance 66.66666666666667；sample variance 100；3 scatter points，1 row excluded。
- `swift run data-analysis-demo '1,2,3,NA,not-a-number'`：5 rows，3 numeric，1 missing，1 invalid；mean 2；population variance 0.6666666666666666；sample variance 1；3 scatter points，2 rows excluded。
- `swift run data-analysis-demo ''`：0 rows；mean 与两种方差均报告 `undefined(noNumericValues)`；0 scatter points。
- 临时 JSON 文件写入后重新读取，表值、序列化统计结果、散点数据及来源 revision 相等，且重新计算结果与存档一致；非法重复行身份在解码时被拒绝。这是 DataAnalysis 值级往返，不是 Persistence 发布或作品重开验证。

### Blocked Validation

- DataFeature UI、导入/保存操作、Document/Persistence 产品纵切尚未验证。

### Blocking Reason

- 当前 App 和宿主未接入 DataFeature/DataAnalysis；项目中也没有 Data 文件导入或持久化接线。

## Remaining Risks

- Binary64 无法表达数据设计中的精确有理数和输入不确定度证据；首片明确只报告近似统计。
- CLI 的逗号序列是运行入口，不是带 CSV quoting、地区数字格式、类型映射和原始字节保留的导入格式。
- Codable 往返验证不是 Persistence 发布、资源闭包或独立进程重开验证。
- DataFeature 尚无实现；用户不能通过当前 App 窗口操作新表或呈现图表。

## Knowledge to Preserve

- Decision and reason: 首先以稳定身份数值表、显式缺失政策和手算描述统计建立真后端；图表输出只携带样本数据和依据。
- Rejected alternatives: 不在 DataAnalysis 内实现表格 UI/图表绘制、CSV 语义猜测、正式作品保存或全局调度器。
- Follow-up evidence: 下一阶段应把 DataAnalysis 接入 DataFeature 与 Document/Persistence，完成真实导入、编辑、图表显示和原生保存恢复纵切；随后优先实现具名概率分布和可复现抽样。
