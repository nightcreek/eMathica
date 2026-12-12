# eMathica Next 设计工作区

当前文稿是供评审和开发准备使用的 DRAFT；公开 API、Package 物理拆分和产品行为尚未冻结。

Data v1 已完成主线集成并以 Conditional 状态验收；构建、回归、真实 App 证据及未验证边界见[Data v1 正式集成与产品体验验收报告](DATA-V1-INTEGRATION-ACCEPTANCE.md)。

本地 `main` 是后续开发与集成的共同基线。新功能 Worktree 显式从当前 `main` 创建；开发与验收规则见 [AGENTS.md](AGENTS.md)，晋升和旧 Worktree 分类见 [基线治理报告](EMATHICA-BASELINE-GOVERNANCE-REPORT.md)，代码来源与产品验收边界见 [全工作区整合报告](EMATHICA-WORKTREE-CONSOLIDATION-REPORT.md)。

## 建议阅读顺序

1. [架构总览与建议阅读顺序](01-Architecture/README.md)
2. [产品能力覆盖](01-Architecture/Product-Capability-Coverage.md)、[Data 产品总体设计](01-Architecture/Data-Product-Design.md) 与 [跨功能对象关系](01-Architecture/Cross-Feature-Object-Relations.md)
3. [Package 总览](02-Packages/README.md)，再进入对应 Package 的 `Design.md`
4. [实施顺序与决策门槛](01-Architecture/Implementation-Sequence-and-Decision-Gates.md)
5. [验证与决策状态](03-Validation/README.md)
6. 需要追溯时再看 [历史资料](04-History/README.md) 或 [隔离原型](05-Prototypes/README.md)

## 目录说明

- `01-Architecture/`：项目边界、依赖、能力组合和跨功能关系。
- `02-Packages/`：现行 26 个逻辑 Package 的入口和逐包设计。
- `03-Validation/`：架构状态、设计核对、原型报告、机器记录和文档检查脚本。
- `04-History/`：旧版参考和逐包设计过程记录。
- `05-Prototypes/`：仅用于证明局部候选的 SwiftPM 隔离原型，不属于产品源码。

从项目根目录运行文档检查：

```sh
python3 03-Validation/scripts/check_architecture_decision_status.py
python3 03-Validation/scripts/validate_design_set.py
```
