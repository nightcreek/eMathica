# Plane Sampling 非对称见证点开发记录

## 集成修订

本记录起源于 `nightcreek/plane-sampling-witness` 的未提交工作。该分支提出在 Sampling 的均匀初始种子之后，用剩余初始样本及求值预算加入不对称内部探针。原始改动把 `.unsupported` 与 `.failure` 错误地降级为 `partial`；集成版已修正为分别传播 `.unsupported` 与 `.evaluationFailure`。`.indeterminate` 保留诊断并确保结果不能被报告为完整。

当前 Sampling 实现仅当均匀种子上的有效曲线点完全重合时，对每个种子区间至多增加一个三分之一位置探针，且探针使用实际表达式/条件的求值成本计算上限。探针进入原有点结果及自适应区间队列。没有剩余预算时不执行；探针因浮点精度无法形成严格内部参数时跳过。有限见证仅降低采样与中点同时混叠的机会，不构成全域正确性、覆盖或误差证明。公开请求和结果 API 未改变，算法 provenance 升至 53。

## 验证

- 新增三个 Sampling 回归用例：均匀种子及中点同相的高频黑盒函数、初始样本/求值预算边界、unsupported/failure/indeterminate 状态传播。
- `swift test --package-path 02-Packages/Sampling`：297 项通过，约 646 秒。
- 定向见证点测试：3 项通过；极窄 viewport 归一化回归另行定向运行，1 项通过。
- `swift test --package-path 02-Packages/PlaneFeature`：Core 107 项、Apple 61 项通过。
- `git diff --check`：通过。
- 未验证：真实 macOS 窗口中的运行时绘制行为；本算法改动不包含 UI 变更。

## 处置

该工作在临时集成分支重写、补测后提交。原始 `nightcreek/plane-sampling-witness` 工作树和分支保持不变。该分支未提交的旧版源改动不得原样合并；其设计记录已由本文件保存并修订。
