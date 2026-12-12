# Data 第一条纵切验证宿主

该 SwiftPM executable 是 DataAnalysis 的验证入口，不是最终 DataFeature 产品 UI。它通过独立宿主连接 DataAnalysis、DocumentModel 的快照值和 Persistence 的当前实验性 archive，以便运行真实数据流程而不让 DataAnalysis 后端依赖 Document/Persistence。

从本目录运行：

```sh
swift test
swift run DataAnalysisDemo Examples/students.csv --number score --set 2:score=95 --save /tmp/data-analysis-demo.emd3 --chart /tmp/data-analysis-demo.svg
```

`--number` 声明数值列；未声明的列按文本导入。空字段保留为 missing，不能解析为有限数值的值保留为 invalid。`--set` 行号从 1 开始。默认统计排除 missing/invalid 行；可用 `--missing reject` 改为拒绝。`--variance` 接受 `population` 或 `sample`。

命令生成的 `.emd3` 使用验证阶段 Persistence archive，不是最终原生作品格式或具备 Document durable publication receipt 的保存实现。SVG 图仅展示可计算数值行，摘要会同时报告被排除行数。
