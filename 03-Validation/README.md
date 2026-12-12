# 验证与决策

本目录区分“当前决策状态”“设计材料检查”和“局部原型证据”。这些证据不能互相替代。

| 内容 | 用途 |
|---|---|
| [架构决策状态](Architecture-Decision-Status.md) | D01–D07 的唯一人类可读状态视图 |
| [设计阶段核对](Design-Stage-Audit.md) | 说明 26 份设计文稿覆盖了什么，以及哪些实现仍未验证 |
| [Document 原型报告](Document-Foundation-Prototype-Report.md) | 记录已执行的 Swift 原型案例和限制 |
| [Document Runtime / Persistence Reopen 首片](Document-Runtime-Persistence-Reopen-Slice.md) | 真实 Notebook/Expr 载荷、独立进程磁盘重开、A/B/C Release 延迟/内存与初始 Symbol identity 限制 |
| [Semantic Symbol Identity Persistence Integration 首片](Semantic-Symbol-Identity-Persistence-Integration.md) | MathSemantics resolved Symbol 的 persisted reference、受控 restore context、缺失/重复/owner 错误拒绝及 Plane 跨进程 reopen；不冻结 D01 或 wire schema |
| [Geometry Identity & Persistence Consumer 首片](Geometry-Identity-Persistence-Consumer-First-Slice.md) | 正式 Geometry point/circle 引用图、Document-owned EntityID、删除与同文档 copy rewrite、typed snapshot、live-instance freshness 及独立进程 Persistence reopen；后续跨文档政策见下一条 |
| [Geometry Cross-Document Copy Policy 首片](Geometry-Cross-Document-Copy-Policy-Slice.md) | 选择 closed-subgraph-only / reject-external policy；验证 internal rewrite、partial-copy rejection、stale source 和 D2 独立 reopen；不修改 D01 状态或引入跨文档 live link |
| [Formula 输入算法源码研究](Formula-Input-Algorithms-Research.md) | 固定上游 commit 的数学输入算法研究、源码索引和 Formula/FormulaUI 建议；不构成实现或已接受架构决策 |
| [Formula → MathSemantics Interpretation 首片报告](Formula-Semantic-Interpretation-First-Slice-Report.md) | 10-09 的 M1/M2 初始验证快照；Symbol scope 后续状态见新报告 |
| [MathSemantics Symbol Identity & Scope 首片](MathSemantics-Symbol-Scope-First-Slice-Report.md) | resolved Symbol 身份、flat immutable scope、strict Formula interpretation 与双 basis 失效验证 |
| [Plane Formula semantic consumer 首片](Plane-Formula-Semantic-Consumer-First-Slice.md) | PlaneFeature 的 domain-first Expr input、FormulaUI editing projection、scope/domain stale、Condition capability gap 与 D02 第二类消费者证据 |
| [Plane Viewport / Zoom / Pan 首片](Plane-Viewport-Zoom-Pan-First-Slice.md) | Plane-owned typed viewport、math↔screen transform、即时重投影、coverage-based resampling 与 view/frame freshness；真实指针事件注入仍未验证 |
| [Sampling & CAS Integration](Sampling-and-CAS-Integration-2026-10-14.md) | 4B.1 / D06 证据边界、Sampling→Plane 绘制链、纯 Swift CAS 决策、Formula/App typed candidate 接线及分层验证结果 |
| [Space 视口约束三维采样域架构决策记录](Space-Viewport-Constrained-Sampling-Domain-Decision.md) | 已接受的 Space 侧 M/W/V、D/S 视图尺度、两级区域、裁剪及结果生命周期原则；Geometry/Sampling 公共类型、依赖和 3D Sampling contract 仍待上游评审，Space 保持 blocked |
| [Formula Authoring Resolution Probe](Formula-Authoring-Resolution-Probe-Report.md) | 真实 Formula Package 上的 transient run、shortcut、host proposal 与生命周期隔离探针；产品词法政策仍未冻结 |
| [Formula Editor Playground 首片](Formula-Editor-Playground-First-Slice-Report.md) | macOS Debug-only 的 Formula/FormulaUI/MathKeyboard 独立编辑宿主；不连接 Plane/CAS，分别记录自动集成测试与真实窗口输入证据 |
| [Formula / Layout Performance Characterization](Formula-Layout-Performance-Characterization.md) | 真实 Formula + FixedLayoutMetrics 的 Release 阶段计时、复杂度增长与 test-only 对照；不构成产品性能优化或真实字体验证 |
| [Formula Editor Core 可行性研究](Formula-Editor-Core-Feasibility.md) | 多候选公式编辑核心研究、隔离 Swift 探针、实测结果及待验证风险；推荐待评审，不改变 DRAFT |
| `architecture-decisions.json` | 决策状态机器源，与人类可读表同步 |
| `validation-summary.json` | 文档范围与原型测试的机器可读记录 |
| `scripts/` | 检查决策同步、Package 图和文档本地链接 |

从项目根目录运行：

```sh
python3 03-Validation/scripts/check_architecture_decision_status.py
python3 03-Validation/scripts/validate_design_set.py
```

产品 Package、交互和跨平台纵切尚未由这些检查证明。
