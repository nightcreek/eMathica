# GeometryKernel — Development

# Phase 0 — 架构冻结

```yaml
roadmap:
  id: geometry-kernel.architecture-freeze
  name: Architecture freeze
  order: 10
  status: Completed
  current: false
  steps:
    - id: geometry-kernel.architecture-freeze.contracts
      name: Geometry architecture and contract freeze
      order: 10
      status: Completed
      current: false
```

Status: Completed
Goal: 将架构修订固化为稳定实现契约，解决文档冲突后再建包。
Implementation: 产出规范 Architecture 文档、包依赖图、R²/R³ 维度策略、语义对象目录、规范表示 schema、求值结果词汇、Math Analysis 契约词汇、采样请求/输出/证书 schema、迁移矩阵与 agent 边界冻结文档；确立 Single Ownership Rule。
Validation: 契约文档获批；无未解包循环；MathCore 分析契约不含 Geometry/Sampling 类型。
Known Issues: Unknown。
Next Step: 进入 Phase 1A/1B 编码授权。

# Phase 1A — 空间、值与求值

```yaml
roadmap:
  id: geometry-kernel.phase-1a-space-values-evaluation
  name: Phase 1A space, values, and evaluation
  order: 20
  status: Completed
  current: false
  next: true
  steps:
    - id: geometry-kernel.phase-1a-space-values-evaluation.core
      name: Dimension-aware geometry values and evaluation
      order: 10
      status: Completed
      current: false
```

Status: Completed
Goal: 最小维度感知基础：空间、点、向量、对象身份、定义契约与求值契约。
Implementation: `EMathicaGeometryCore` 包；EuclideanSpace.r2/.r3；GeometryPoint/GeometryVector（坐标用 Expr）；求值上下文；defined/conditional/unevaluated/undefined/missingDependency/unsupported 结果；schema 版本基础。
Validation: 维度不匹配、精确整数/有理数/小数/符号保持、`0.333333 → 1/3` 不强制转换、条件零向量归一化、R² 叉积拒绝等测试通过。
Known Issues: Unknown。
Next Step: 进入 Phase 1B。

# Phase 1B — 规范表示

```yaml
roadmap:
  id: geometry-kernel.phase-1b-canonical-representation
  name: Phase 1B canonical representation
  order: 30
  status: Completed
  current: false
  next: true
  steps:
    - id: geometry-kernel.phase-1b-canonical-representation.language
      name: Canonical geometry representation language
      order: 10
      status: Completed
      current: false
```

Status: Completed
Goal: 仅建立表示语言，不实现语义原语、采样或渲染。
Implementation: GeometryDomain（knownValid/restricted/unknown）；Explicit/Parametric/ImplicitRepresentation（Expr 承载）；CanonicalGeometryDefinition；GeometryRepresentationEvaluationAdapter；求值诊断与域状态传播。
Validation: 表达式/变量/空间/域保持、参数与输出维度校验、受限域保持、缺失数值绑定诊断等测试通过；未新增曲线/曲面/采样/mesh/renderer API。
Known Issues: Unknown。
Next Step: 进入 Phase 1C–1E（规划）或并行准备 Phase 1.5。

# Phase 1C — 常见语义对象

```yaml
roadmap:
  id: geometry-kernel.phase-1c-semantic-objects
  name: Phase 1C common semantic objects
  order: 40
  status: Planned
  current: false
  next: true
  steps:
    - id: geometry-kernel.phase-1c-semantic-objects.constructors
      name: Typed semantic constructors
      order: 10
      status: Planned
      current: false
```

Status: Planned
Goal: 首版语义构造器：点/向量/坐标帧、线/射线/线段/折线、圆/弧/椭圆/抛物线/双曲线/一般圆锥/多边形族、空间实体（球/柱/锥/盒/棱柱/棱锥/四面体/正多面体/一般多面体有限复形）与显式/参数/极坐标曲线、显式/参数/隐式曲面。
Implementation: 规划中；每个内建对象声明语义类别与版本、操作数、规范表示选项、求值条件、采样能力、持久化往返与命令标签。
Validation: 按 Roadmap.md Phase 1 退出闸门（所有语义类别有类型化构造器与求值 fixture）。
Known Issues: 规划阶段。
Next Step: 依赖 Phase 1.5 分析契约处先做契约准备。

# Phase 1D — 工件与依赖 DAG

```yaml
roadmap:
  id: geometry-kernel.phase-1d-artifacts-dependency-dag
  name: Phase 1D artifacts and dependency DAG
  order: 50
  status: Planned
  current: false
  next: true
  steps:
    - id: geometry-kernel.phase-1d-artifacts-dependency-dag.identity
      name: Stable object identity and references
      order: 10
      status: Planned
      current: false
    - id: geometry-kernel.phase-1d-artifacts-dependency-dag.graph
      name: Typed dependency DAG and revision model
      order: 20
      status: Planned
      current: false
```

Status: Planned
Goal: 稳定对象 ID 与引用、GeometryArtifact、版本化语义载荷、前向/反向索引、环检测、确定性拓扑求值、事务与 revision 模型。
Implementation: 规划中；`EMathicaDependencyGraphKit` 已存在。
Validation: 按 Roadmap.md 的 A/B/Line(A,B) 更新、多层分支、环诊断、无关 revision 稳定、缺失输入保留等 fixture。
Known Issues: 规划阶段。
Next Step: 完成 1D 后进入 1E。

# Phase 1E — 文档与命令边界 spike

```yaml
roadmap:
  id: geometry-kernel.phase-1e-document-command-boundary
  name: Phase 1E document and command boundary spike
  order: 60
  status: Planned
  current: false
  next: true
  steps:
    - id: geometry-kernel.phase-1e-document-command-boundary.artifact-envelope
      name: Neutral artifact envelope adapter
      order: 10
      status: Planned
      current: false
    - id: geometry-kernel.phase-1e-document-command-boundary.round-trip-fixture
      name: Plane and Solid round-trip fixtures
      order: 20
      status: Planned
      current: false
```

Status: Planned
Goal: 在 Document/Command 边界验证中性工件封套：几何文档适配器原型、几何命令桥原型、Plane 与 Solid 各一个点/线往返 fixture。
Implementation: 规划中；无 UI 或渲染实现要求。
Validation: 工件封套往返不依赖字符串序列化。
Known Issues: 规划阶段。
Next Step: 进入 Phase 2（高精度数学采样）衔接。
