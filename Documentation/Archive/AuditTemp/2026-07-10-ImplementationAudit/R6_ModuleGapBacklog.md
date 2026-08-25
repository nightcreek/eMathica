# Module Gap Backlog

| 模块 | 当前等级 | 下一等级 | 必须完成 | 可推迟 | 阻塞依赖 | 建议优先级 |
| --- | --- | --- | --- | --- | --- | --- |
| Plane explicit functions | L3 | L4 | 统一 committed render / preview / hit test 到单一采样语义路径；补一致性测试 | 更高级自适应采样优化 | `MathCore` sampling 与 preview 收敛 | P0 |
| Project document format | L2 | L3 | 明确正式 `.emathica` layout；把实际读写从 `LocalProjectStore`/placeholder 收敛到统一 manager；补损坏恢复 | plugin/assets/notebook 子目录扩展 | DocumentKit 统一 I/O 层 | P0 |
| CoreHome + ProjectStore | L3 | L4 | 为 create/open/save/delete/rename/recent 增加真实行为测试；补 autosave/错误处理策略 | 更复杂项目管理 UI | DocumentKit 文件格式收敛 | P1 |
| Space 基础几何 | L3 | L4 | 完成对象编辑、依赖传播、命名/检查器闭环；补交互测试 | 材质/光照 | WorkspaceKit object/dependency hooks | P1 |
| Space 表达式驱动图形 | L1 | L2 | 为 curve/surface 建立真实 expression -> sampling/mesh -> render 最小路径 | 高级光照与材质 | MathCore 3D sampling 继续补全 | P1 |
| MathInput hardware keyboard | L2 | L3 | 完善 command shortcuts、IME、外接键盘焦点行为 | 更多平台个性化体验 | MathInput session/UI | P2 |
| DocumentKit | L1-L2 混合 | L3 | 从 placeholder 进入真实 package manager；补 migration/schema tests | 兼容旧版本策略细化 | ProjectStore 主路径重构 | P0 |
| PluginSystem | L1 | L2 | 至少实现 manifest discovery + load result + 安全失败路径 | install/update/community store | App extension architecture | P2 |
| Collector export pipeline | L3 | L4 | 增加样本校验、重复检测、导出行为测试 | 更复杂标签与质量审查 UI | Dataset schema 明确化 | P2 |
| OpenMathInkDataset | L0 | L1 | 建立真实 repo 结构、schema、validation scripts | 数据量扩充 | Collector export schema 定稿 | P2 |
| Notebook | L0 | L1 | 确立 package/target、document model、workspace integration skeleton | handwrite / graph embedding | DocumentKit + WorkspaceKit 边界 | P3 |
| Data / Modeling / Music / Notes | L1 | L2 | 选一个模块建立最小真实对象模型与命令链路，替换 noop provider | UI 打磨 | 取决于产品优先级选择 | P3 |
| Preview system | L3 | L4 | 拆分大文件、消除重复声明、统一 preview renderer 主路径 | 缓存优化 | Plane sampling 收敛 | P1 |
| CAS | L2 | L3 | 明确一条真实用户可触发的 CAS 能力并接入 UI 或 workspace 命令 | 更全套符号系统 | MathCore API 稳定化 | P3 |

## 最小上台阶原则

说明：

- “必须完成”只写从当前等级迈到下一等级所需的最小工作。
- 没有把长期愿景一并塞入。

