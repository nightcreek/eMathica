# eMathica Surface Sampling V3 Architecture Specification — Revision 2.1

**状态：Contract Frozen — V3 Foundation Ready（仅设计，尚未实现）**  
**范围：Surface Sampling V3；显式曲面优先，并预留参数曲面与隐式曲面**  
**非目标：本文件不修改 V2 行为、不承诺任何现有 V2 实现已满足 V3，也不选择尚未经实机 benchmark 验证的阈值。**

## 1. 目的与已确认的设计立场

V3 以“数学显示空间的可预测表示”为核心，而不是以 camera 或 screen-space LOD 驱动采样。目标是在受控预算下同时提高：数学保真度、拓扑正确性、交互稳定性和缓存复用。

已确认的主链路是：

```text
MathObject / Expr
  -> CAS Feature Analysis
  -> MathematicalFeatureMap
  -> DisplayCube + AxisTick
  -> SamplingTickScaleResolver
  -> tick-scale Sampling Blocks
  -> representation / feature / crossing classification
  -> dyadic samples and SharedBoundaryTopology
  -> deterministic or specialized meshing
  -> Surface Artifact
  -> Metal

Camera -----------------------------------------> Metal only
```

V3 不把“多采一点”当作通用修复手段：特殊数学区域首先是 topology / connectivity 问题，其次才是 density 问题。产品优化也不以降低 triangle count 为目标，而以每单位 CPU/GPU/frame budget 的有效数学保真度为目标。

## 2. 术语与坐标尺度

| 术语 | 定义 |
|---|---|
| `DisplayCube` | 当前数学显示立方体；它决定需要显示的数学范围，不是 camera frustum。 |
| `AxisTick` | UI 显示给用户的当前坐标轴主刻度；它可为 `1-2-5` 等视觉友好序列，不保证 dyadic。 |
| `SamplingTickScale` | 由 `SamplingTickScaleResolver` 从相关 `AxisTick` 和版本化 scale policy 推导的 canonical dyadic 尺度；采样 lattice、block 大小和 cache identity 使用它，而不使用 raw UI tick。 |
| `SamplingBlock` | 与 `SamplingTickScale` 网格对齐的完整采样空间。显式曲面为二维 block；隐式曲面为三维 block。 |
| `baseExponent` | quality profile 给出的起始 dyadic 指数。 |
| `refinementLevel` | 在 `baseExponent` 之上增加的整数 refinement 层。 |
| `samplingExponent` | `baseExponent - refinementLevel`；越小表示越密。 |
| `SurfaceRepresentationClass` | `Explicit`、`Parametric` 或 `Implicit`；这是对象表示维度。 |
| `BlockFeatureClass` | `Regular`、`DomainBoundary`、`Discontinuous`、`Singular` 或 `Unresolved`；这是数学 feature/topology 维度。 |
| `ImplicitCrossingState` | `notApplicable`、`none`、`candidate` 或 `confirmed`；仅描述 implicit zero set 是否穿过 block，不是 feature class。 |
| `RegularBlock` | `BlockFeatureClass = Regular` 的完整 block：单一 `samplingExponent` 且禁止内部 local subdivision。 |
| `SpecialBlock` | feature class 非 `Regular` 的完整 block：允许 local dyadic refinement field 与专用 topology solver。 |
| `Generation` | 一个可原子发布的 sampling/mesh 目标快照；旧 artifact 在新 generation 完成前继续显示。 |

### 2.1 AxisTick -> SamplingTickScale

`AxisTick` 和 `SamplingTickScale` 是不同概念。Architecture Contract 只要求 `SamplingTickScale` 为 canonical、dyadic、deterministic、以 canonical mathematical origin 为 lattice anchor，并独立于 Camera；具体量化函数是 versioned `SamplingTickScaleResolverPolicy`，不是永久架构不变量。Resolver 先选取相关轴的 UI anchor：对显式 `z=f(x,y)` 为 \(\min(A_x,A_y)\)，对 implicit `F(x,y,z)=0` 为 \(\min(A_x,A_y,A_z)\)，参数曲面由 parameter-domain anchor 提供。

初始 `SamplingTickScaleResolverPolicyV1` 使用下列 deterministic dyadic quantizer：

\[
T=\operatorname{SamplingTickScaleResolverPolicyV1}(A)=2^{\lfloor\log_2 A\rfloor}
\]

这里 \(A\) 是前述 relevant UI anchor，以同一数学单位表示；所有 resolver 输出都以 canonical world origin 为 lattice anchor。因而 UI `1 -> 2 -> 5 -> 10` 可对应 sampling `1 -> 2 -> 4 -> 8`；若 UI tick 已是 dyadic，则两者相同。Resolver policy 的 identity/version 必须进入 generation 与 cache key。未来可通过新的 versioned resolver policy 改变 quantization 或 hysteresis 行为，但不得输出 non-dyadic `SamplingTickScale`，也不得改变 V3 的 sampling contract。

Fixture：`Ax=1, Ay=0.5, Az=2` 时，显式曲面使用 \(A=\min(1,.5)=.5\)，故 `SamplingTickScale=.5`；implicit 曲面亦使用 \(A=\min(1,.5,2)=.5\)。此外 \(T=1,k=-4\) 和 \(T=.5,k=-3\) 都给出 \(h=1/16\)，所以可命中同一 canonical lattice。

参数曲面必须由**参数域的 SamplingTickScale**决定 block，而不能把 world-space Z 的变化反向用于 UV 采样。误差归一化可以使用所有相关轴的 tick；因此“参数域 resolution”和“几何 fidelity normalization”是两个独立概念。

对 `z=f(x,y)`，block 为：

\[
B_{ij}=[iT,(i+1)T]\times[jT,(j+1)T]
\]

对隐式曲面，block 为对应的 \(T^3\) cube。`SamplingBlockSize = SamplingTickScale = T`，采样步长始终为：

\[
h=T\cdot 2^k,\qquad k\in\mathbb Z
\]

例如 Balanced profile 的初始 `baseExponent = -3` 给出 \(T/8\)；更高起始 profile 可使用 `-4`，但它们只是起始档位，而不是不同的架构分支。

## 3. Active domain、Metal clipping 与 Camera 解耦

### 3.1 完整 block 激活

Active sampling domain 是与 `DisplayCube` 有交集的**完整** Sampling Blocks 的集合：

```text
DisplayCube + SamplingTickScale -> snap/intersect complete blocks -> ActiveBlockSet
```

V3 不在 CPU 端把 block 截断到显示立方体边界。完整 block 可带来稳定的 block 身份、邻接关系、shared-boundary ownership 和缓存命中；它也避免由随 viewport 变化的人造局部边界引入 crack。

数学定义域裁剪与显示立方体裁剪必须区分：

- 数学定义域边界属于 `MathematicalFeatureMap`，会改变 mesh topology；
- `DisplayCube` 边界只由 Metal 的六个 clip planes 精确裁切可见片段。

### 3.2 Camera/Sampling 完全解耦

Camera 仅负责 rotation、view/projection、光照/观察方向等渲染 uniforms。Camera rotation、视图切换（XY/YZ/ZX）和无数学显示尺度变化的 redraw：

```text
Camera revision -> Metal redraw
```

不得触发 block analysis、数学求值、自适应 refinement、mesh rebuild 或 generation replacement。`SamplingCore` 不持有 Camera 类型，也不接收 camera distance、screen scale、projection matrix 或 pixel error。

数学空间 zoom 则走另一条链：

```text
DisplayCube block-set / SamplingTickScale change -> target Generation -> background work -> atomic replacement
```

如果 DisplayCube 改变但仍覆盖同一组完整 block 且 tick 未变，Sampling Runtime 不应做任何工作。

## 4. MathematicalFeatureMap：CAS-first，sampling-capable fallback

CAS 的职责是描述数学结构，而不是直接生成 mesh。建议语义输出如下：

```text
MathematicalFeatureMap
  domain: DomainDescriptor?
  boundaries: [BoundaryDescriptor]
  discontinuities: [DiscontinuityDescriptor]
  singularities: [SingularityDescriptor]
  implicitZeroSets: [ImplicitZeroSetDescriptor]
  unresolved: [UnresolvedFeature]
  analysisCompleteness: exact | partial | unknown
```

`BlockFeatureClassifier` 仅询问“该 block 与哪些 feature 相交、结论置信度如何”，不重新解析 `Expr`。它输出与 representation 正交的 `BlockFeatureClass`：

```text
Regular
DomainBoundary
Discontinuous
Singular
Unresolved
```

`Outside` 是 domain-admission 结果，而不是 feature class。`ImplicitCrossingState` 单独由 implicit analysis / numerical validation 给出 `notApplicable | none | candidate | confirmed`。例如 `Implicit + Regular + confirmed` 合法；它表示数学 feature 正常但 zero set 确实穿过该 block，必须路由给 `ImplicitMeshingStrategy`，而不应被误写成一种数学异常。

例如 `sqrt(1-x²-y²)` 的 CAS 可产出 `x²+y²≤1` 及边界 `x²+y²=1`；远离圆盘的 block 可以 `Outside`（零数学求值），内部为 `Regular`，相交者为 `DomainBoundary`。对 `tan(x)`，不连续集合必须令跨越该集合的 lattice edge 禁止连接；对 `1/(x²+y²)`，奇点集合必须阻止跨越奇点的 triangulation。

解析能力的优先级为：

1. 精确参数化边界；
2. 精确隐式边界；
3. 精确定义域 predicate；
4. numeric root localization fallback。

CAS `partial` 时应提供已知 hints 并补数值检测；CAS `unknown` 时必须保留独立的 numeric Special detector。CAS 能力边界绝不能变成绘图能力边界。

## 5. Sampling Block 设计

### 5.1 Regular Block

Regular Block 在其完整 \(T\times T\)（或 \(T^3\)）范围中使用一个统一 `samplingExponent`。它不做空间内部细分；如需提高 fidelity，则整个 block 升一档。初版 `maxAdaptiveRefinement = +3`。

建议的初版 `BlockFidelityEstimator` 在下一层 dyadic lattice 取确定性 probe（优先中心与四个 edge midpoint；出现振荡风险时扩展 probe），并计算：

\[
E_B=\max(R_p,R_n,R_o)
\]

- `R_p`：tick-normalized positional interpolation residual；对 `z=f(x,y)` 主要是 \(|z-\hat z|/T_z\)；
- `R_n`：粗网格与 probe lattice 的 normal variation；
- `R_o`：二阶差分与一阶差分符号翻转等 oscillation evidence。

这些 probe 都处于下一层正式 dyadic lattice，故升档后可直接复用。`E_B > 1` 时 whole-block refinement；每升一级重新估计，默认最高为 `+3`。因此 base `-3` 的 Balanced interactive 上限为 `-6`。

`DomainBoundary`、`Discontinuous`、`Singular` 不得被压缩进一个普通浮点 error score：它们应先路由为 Special，再使用各自 criterion。

### 5.2 Special Block

Special Block 仍必须使用同一套 `SamplingTickScale` dyadic lattice，但可以在 block 内使用局部多级密度，而不是任意浮点采样率。初版 `maxLocalRefinement = +3`；它与 Regular 的最大精度相同，区别仅在于 Special 的 local leaves 可处于不同整数层。

\[
R(x,y)\in\{0,1,2,3\},\quad h(x,y)=T2^{k_{base}-R(x,y)}
\]

实现表示应是 anchored local dyadic tree / `SpecialRefinementField`，而不是连续 field。初版优先四叉（隐式为八叉）二分，不采用 directional split；内部相邻 leaf 应维持 2:1 balance，避免 `-3` 直接相邻 `-6`。Special block 的复杂性通过 `SharedBoundaryTopology` 泄露给邻居，邻居不需要理解特殊原因。未来 Precision / Export profile 可以把两个 `+3` 上限共同提升为 `+4/+5`；这是 versioned policy，不改变架构。

| Special 类型 | 主要策略 | 绝对禁止 |
|---|---|---|
| `DomainBoundary` | 基于解析/数值边界交点的 boundary-conforming sampling 与局部 polygon triangulation | 把 display clipping 当成定义域裁剪 |
| `Discontinuous` | `ConnectivityMask` 标记 `connected/disconnected/uncertain`；不连续集为 cut | 生成跨 cut 的 triangle |
| `Singular` | refined ring + exclusion core；记录 non-finite/growth evidence | 无限细分试图“连到”奇点 |
| `Unresolved` | 保守输出、数值验证和明确诊断 | 不确定时猜测连接关系 |

## 6. Dyadic identity、Shared Boundary Topology 与 transition triangulation

### 6.1 Sampling coordinates：strictly dyadic scaffold

Sampling scaffold 的坐标必须以规范的 dyadic coordinate 表示，而不能靠浮点累加。以下对象 MUST 使用 canonical dyadic coordinate：SamplingBlock boundaries、Regular samples、Special refinement leaves、probe samples、shared sampling nodes、canonical lattice vertices，以及 canonical lattice edge/face identity。概念上：

```text
DyadicCoordinate = normalized(integerNumerator, exponent)
SampleKey = (surfaceSemanticRevision, canonicalParameterOrWorldCoordinate, evaluatorEnvironment)
```

例如 `4×2^-2`、`2×2^-1` 和 `1×2^0` 归一化为同一坐标，从而只求值一次。Block 是访问索引，不是 sample 的唯一所有者。

### 6.2 Mathematical topology events：may be non-dyadic

dyadic lattice 定义 sampling scaffold，但真实数学 topology 不要求量化到它。exact boundary intersection、discontinuity cut position、singular exclusion boundary 和 implicit zero-set crossing 都 MAY 具有 non-dyadic resolved position。例如圆 \(x^2+y^2=1\) 与 dyadic edge 的交点可含代数数；不得为了维持 lattice 而强制移动到最近 dyadic sample。

每个 topology event MUST 归属于唯一 `SharedBoundaryTopology` entity，具有 canonical event identity，并保存足够的数学表示和定位信息：

```text
BoundaryIntersection
  owner: CanonicalEdgeID | CanonicalFaceID
  eventID: canonical descriptor + owner-local identity
  mathematicalDescriptor: boundary / cut / exclusion / zero-set
  localization: exact | algebraic | numericInterval
  resolvedParameter: exact or numeric parameter on owner
  resolvedWorldPosition: non-dyadic permitted
```

相邻 block 不得各自计算并拥有同一交点的两个版本；它们只引用 canonical event。因而 Special Block 仍是 dyadic multiresolution sampling，但 boundary/cut/singularity topology 可以精确存在于 dyadic scaffold 之间。

### 6.3 SharedBoundaryTopologyStore

共享边界的所有权独立于 block。`SharedBoundaryTopologyStore` 为每个边界实体分配唯一 canonical identity；block 只能引用，不能拥有或复制这些实体：

```text
CanonicalVertex
  id: canonical dyadic coordinate
  sampleKey: SampleKey?
  topologyEvents: ordered [CanonicalTopologyEventID]

CanonicalEdge
  id: canonical axis + fixed coordinate + dyadic interval
  endpoints: [CanonicalVertexID]
  requiredProfile: ordered dyadic density segments
  canonicalSamples: ordered [SampleKey]
  topologyEvents: ordered [CanonicalTopologyEventID]
  incidentBlocks: one or two

CanonicalFace
  id: canonical plane + dyadic bounds
  boundaryEdges: ordered [CanonicalEdgeID]
  sampleOrCrossingProfile: dyadic sampling / implicit crossing data
  topologyEvents: ordered [CanonicalTopologyEventID]
  incidentBlocks: one or two
```

显式二维参数域主要消费 `CanonicalVertex` 与 `CanonicalEdge`。例如四个二维 block 的公共中心交点只能是一个 `CanonicalVertex`，不得由四条 edge 分别生成等价 endpoint。隐式三维 block 还必须消费 `CanonicalFace`：face crossing、边界 loop 和相邻 block 不能各自生成等价但 identity 不同的 topology。

`CanonicalEdge.requiredProfile` 取两侧最高的局部密度需求（最小 \(h\)），并允许沿 edge 分段变化，所有端点均为 dyadic coordinates。Special topology event 必须挂在对应 canonical vertex/edge/face 上；因此共享边界节点、cut 与 crossing 不可能被任一 block 私有化。

### 6.4 Transition policy

Regular 路径以 deterministic transition triangulation 为主：相同 block plan、canonical boundary profile 与 vertex order 必须得到相同 indices。模板可以算法生成或预计算，并覆盖 1:1、1:2、1:4 等 dyadic ratio；不应让常规路径依赖 Delaunay/ear clipping 等不确定通用方案。

拓扑上允许任意 dyadic density gap；不存在“为消除 T-junction 必须提升邻居 whole block”的要求。粗侧通过 deterministic transition 从其 interior lattice 连到 shared high-density edge。Mesh Quality Policy 可为了避免病态细长三角形而请求辅助 refinement，但它是质量策略，不能篡改 block 的数学 fidelity 判定。

Special block 可使用专用 topology solver；但它必须消费并发布相同的 `SharedBoundaryTopology` contract。Implicit strategy 必须消费同一 `CanonicalFace` contract。

## 7. Cache、generation 与发布

缓存分层，且 LRU 的驱逐顺序应优先保留昂贵数学结果：

```text
GPU/Metal resource cache  -> aggressively evictable
Mesh / SurfaceArtifact    -> rebuildable from samples
Block plan / boundary topology metadata -> small metadata
Dyadic sample cache       -> highest retention priority
```

每一层 key 至少覆盖：source/object semantic revision、canonical expression/intent、环境值、object kind、parameter/display domain、`SamplingTickScale` 与 resolver policy version、quality/profile、strategy versions、precision/refinement/budget、FeatureMap analysis version。对象 revision 单独不足以保证正确失效。

### 7.1 Full Generation invalidation

`FullGeneration` 仅用于会改变既有 block mathematical identity 的上下文：MathObject semantic revision、evaluator environment、`SamplingTickScale`、SamplingProfile/strategy version、FeatureMap semantic result，或其他等价身份改变。其 protocol 为：

```text
activeGeneration artifact remains drawable
  -> create pending FullGeneration
  -> reuse only identity-compatible cached samples/topology/plans
  -> sample + classify + mesh in background
  -> validate complete artifact
  -> atomically publish pendingGeneration as active
  -> retain old artifact until replacement succeeds
```

取消或过期 generation 不得发布；失败也不得清空可见旧 mesh。

### 7.2 Incremental GenerationDelta

仅当 `DisplayCube` movement / mathematical zoom 改变 `ActiveBlockSet`，且 MathObject、environment、`SamplingTickScale`、SamplingProfile/strategy、FeatureMap 与已有 block identity 均未失效时，`SurfaceGenerationCoordinator` MUST 创建 `GenerationDelta`，而不得默认创建 full-surface generation：

```text
GenerationDelta
  retainedBlocks: valid existing active blocks
  addedBlocks: newly required blocks
  removedBlocks: no longer active blocks
  invalidatedBlocks: identity-invalid blocks, if any
```

例如 `[-4,4] -> [-5,5]` 必须复用 `[-4,4]`，仅生成新增 blocks；`removedBlocks` 退出 active artifact 后可 pin/retire 至 LRU，不要求立即销毁 samples/cache。`retainedBlocks` MUST 在 identity 兼容时复用有效 sampling、shared-boundary topology 与 mesh fragment；`addedBlocks` 只生成新增工作。`invalidatedBlocks` 是 generation planning/benchmark 的显式分类字段；只要它表示既有 block 的 mathematical identity 已失效，协调器 MUST 将该请求升级为 `FullGeneration`，而不得以 delta 形式部分替换。

### 7.3 Incremental publication and atomic topology groups

增量不允许发布半完成 block。每个 added block 必须完成 sampling、classification、shared-boundary reconciliation、meshing 和 validation 后才可 admitted。若新 block 改变现有共享边界需求，则该 block 与所有受影响 transition/neighbor fragment 构成一个 `AtomicTopologyUpdateGroup`；该 group 必须在 topology-consistent 的单次 publish 中进入 active artifact。

不得出现新 block 已显示、旧邻居 transition 尚未更新而暂时产生 T-junction 或 crack 的状态。Full Generation 与 GenerationDelta 都使用同一 stale/cancellation/admission 规则。

## 8. 推荐模块边界与可替换策略

| 模块 | 拥有的职责 | 不拥有的职责 |
|---|---|---|
| `SurfaceSemanticAdapter` | `MathObject/Expr` 降低为 typed surface request | Mesh/Metal 细节 |
| `FeatureAnalysis` | CAS 与 numeric fallback，产出 `MathematicalFeatureMap` | sample/triangle generation |
| `SamplingTickScaleResolver` | 由相关 AxisTicks 导出 canonical dyadic `SamplingTickScale`；提供版本化 resolver identity | Camera 或 mesh 决策 |
| `SamplingContext` | DisplayCube、AxisTicks、SamplingTickScale、profile、source/environment revision | Camera |
| `BlockPlanner` | SamplingTickScale-aligned `ActiveBlockSet`、block IDs、generation planning | 函数求值 |
| `BlockClassifier` | feature/block intersection 与 Regular/Special 路由 | triangulation |
| `DyadicSampleStore` | canonical samples、deduplication、LRU | UI state |
| `RegularSamplingStrategy` | whole-block fidelity/refinement | Special semantics |
| `SpecialSamplingStrategy` | boundary/cut/singularity/local tree plans | global artifact lifetime |
| `SharedBoundaryTopologyStore` | canonical vertices/edges/faces、profiles、events、adjacency | renderer resources |
| `MeshingStrategy` | deterministic transitions 或 special topology | CAS analysis |
| `SurfaceGenerationCoordinator` | FullGeneration/GenerationDelta 分类、cancellation、admission、atomic topology-group publish | Camera-driven LOD |
| `SurfaceRendererBridge` | artifact-to-Metal resources、six-plane clipping uniforms | math sampling decisions |

策略接口应是 typed request/result，而不是一个万能 payload：

```text
FeatureAnalyzer: SurfaceSemanticRequest -> MathematicalFeatureMap
SamplingTickScaleResolver: AxisTickContext -> SamplingTickScale
BlockSamplingStrategy: BlockSamplingRequest(representationClass, featureClass, crossingState) -> BlockRepresentationPlan
MeshingStrategy: MeshingRequest -> MeshFragment
TransitionPolicy: AdjacencyPlan -> TransitionPlan
ImplicitMeshingStrategy: ImplicitBlockRequest(representationClass, featureClass, crossingState, sharedBoundaryTopology) -> MeshFragment
```

`SamplingProfile` 作为可替换 policy，至少提供 `baseExponent`、Regular/Special 最大 refinement、probe policy、position/normal/oscillation tolerances、Special topology budgets、transition quality policy。面向用户可以暴露 Performance / Balanced / Precision；不应直接暴露底层算法名。可提供 debug research profile，在不发布多份 visible artifact 的情况下比较策略数据。

## 9. Runtime flow

```mermaid
sequenceDiagram
  participant S as Semantic/CAS
  participant G as Generation Coordinator
  participant P as Block Planner
  participant D as Dyadic Stores
  participant M as Meshing
  participant R as Metal Renderer

  S->>G: typed request + FeatureMap
  G->>P: classify full invalidation or GenerationDelta
  G->>P: DisplayCube, AxisTicks, SamplingTickScale, profile
  P->>D: resolve retained/added/removed blocks, samples and shared boundary topology
  D-->>G: cache hits + missing work
  G->>G: Regular/Special sampling and validation
  G->>M: block plans + canonical boundary profiles
  M-->>G: complete SurfaceArtifact
  G->>R: atomic artifact publish
  R->>R: six-plane DisplayCube clip + draw
  Note over R: Camera updates uniforms only
```

## 10. Implicit-surface extension

V3 的 shared principles 同时适用于 `F(x,y,z)=0`：由相关 `AxisTick` 经 resolver 得到的 `SamplingTickScale`、完整 \(T^3\) blocks、canonical dyadic samples、generation replacement、Metal DisplayCube clipping 与 camera decoupling。

隐式 block 的 `ImplicitCrossingState` 可由符号变化、CAS zero-set information 与数值局部验证共同判定；它与 `BlockFeatureClass` 正交。V3 此阶段只固定接口与拓扑契约，不固定 Marching Tetrahedra、Dual Contouring 或其他算法为唯一实现。选定的 `ImplicitMeshingStrategy` 必须：

- 消费并发布可验证的 `CanonicalVertex`/`CanonicalEdge`/`CanonicalFace` topology；
- 遵守 feature-induced cut/exclusion；
- 与显式路径共享 cache、generation 与 renderer contracts；
- 在 benchmark 中报告 watertightness、non-manifold edges、normal quality 和时间/内存。

## 11. Benchmark、验证与迁移护栏

### 11.1 初始 corpus

至少覆盖：

- `z=0`（最小工作量）；
- `z=x²+y²`（平滑曲率）；
- `z=sin(x)sin(y)` 和 `z=sin(xy)`（振荡）；
- `z=1/(x²+y²+c)`（近奇点）；
- `z=sqrt(1-x²-y²)`（解析定义域边界）；
- `tan(x)` 或 piecewise surface（不连续 cut）；
- sphere 与 cone 等隐式曲面（在产品路径支持后）。

每项分别在 front/oblique/top views、rotation、数学空间 zoom in/out 下评估；rotation 不应改变 sampling result。

### 11.2 指标与 gates

记录 generation type（`full | delta`）、retained/added/removed/invalidated block counts、reused sample count、new sample evaluation count、reused/rebuilt mesh fragment counts、shared topology update count、atomic topology update group count，以及 sample cache hit/miss、block 分类/层级直方图、vertices/triangles、transition ratio、aspect ratio、sampling/meshing/clipping/GPU upload 时间、artifact/generation replacement 数、CPU frame work 与实机 frame interval。

拓扑 gate：invalid index = 0、degenerate triangle = 0、NaN/Inf vertex = 0、T-junction = 0、non-manifold internal edge = 0；区分预期数学开放边界与非预期内部 hole。对 `sin(xy)`，必须单独检查锯齿/撕裂 perimeter 是否在 mesh 前、clip 后或 GPU 上传后首次出现。

实机结论与 build/install 必须分开：未完成指定旋转/缩放/观察流程不得报告为真实交互验证通过。至少增加以下 trace/benchmark scenarios：同一 ActiveBlockSet 内移动（sampling work = 0）；跨一个 block boundary（仅新增 blocks）；返回刚离开区域（LRU/sample reuse）；SamplingTickScale 改变（允许 FullGeneration，旧 artifact 保持可见）；Camera rotation（generation count unchanged、sample evaluation = 0、mesh rebuild = 0）。

## 12. V2 -> V3 分阶段迁移

| 阶段 | 交付物 | 与 V2 的关系 / Gate |
|---|---|---|
| 0. Contract freeze | 本规范、AxisTick→SamplingTickScale fixture、feature/block/boundary/generation fixtures、benchmark schema | 不改产品路径；确认术语与不变量。 |
| 1. V3 foundation | dyadic IDs、SamplingTickScale resolver、canonical boundary IDs、sample cache、block planner、generation coordinator 的 isolated prototype | 不接 UI；证明 canonical coordinate 与 shared boundary identity 不重复。 |
| 2. Explicit Regular path | tick-sized complete blocks、whole-block fidelity、deterministic regular meshing | 与 V2 shadow-run 对比 `z=0/x²+y²/sin(xy)`；不替换 V2。 |
| 3. Shared boundary topology | canonical vertex/edge/face profile、transition templates、topology validator | T-junction / invalid index / non-manifold gate 全绿。 |
| 4. Renderer/lifecycle integration | LRU tiers、pending/active generation、Metal six-plane clipping、camera-only redraw invariant | 设备 trace 证明 camera-only 不触发 sample/mesh/clip/GPU resource rebuild。 |
| 5. CAS FeatureMap + Special | CAS-first classification、numeric fallback、boundary/cut/singular strategies | 至少通过 sqrt、tan/piecewise、near-singular corpus；unknown 必须安全降级。 |
| 6. Implicit strategy | `ImplicitCrossingState`、可替换 implicit mesher、shared-face validation | sphere/cone 等 corpus 满足拓扑和性能基线。 |
| 7. Controlled cutover | feature flag、V2/V3 A/B metrics、回退能力 | 仅在 correctness、device visual flow 和 benchmark gates 全部达标后切换默认。 |

V2 仍是现有产品链路；V3 不得在缺少 corpus、真实 device trace 与回退开关时直接替换 V2。迁移期任何优化都必须保留“camera-only does not invalidate mathematical geometry”的既有正确性收益。

## 13. MUST / SHOULD / MAY

### MUST

- `AxisTick` 必须经版本化 `SamplingTickScaleResolverPolicy` 得到 canonical、dyadic、deterministic 且锚定 canonical mathematical origin 的 `SamplingTickScale`；具体 quantizer/hysteresis 不属于 architecture invariant，`SamplingBlockSize = SamplingTickScale`。
- Sampling lattice/sample coordinates 必须严格为 `SamplingTickScale×2^k` 的 canonical dyadic scaffold；mathematical topology event 的 resolved position MAY non-dyadic，但必须归属于唯一 `SharedBoundaryTopology` entity 并具有 canonical event identity。
- 只要 block 与 DisplayCube 相交，就完整采样/网格化；显示边界由 Metal 六平面裁剪。
- Camera 不得进入 Sampling Core，也不得仅因旋转触发数学几何重建。
- 相同 MathObject、environment、DisplayCube block set、SamplingTickScale 和 profile/version 必须得到相同 mathematical sampling result；Camera 状态不得参与该 identity。
- CAS 输出 feature semantics，不直接输出 mesh；CAS unknown 必须有 numeric fallback。
- 所有 shared boundary vertex/edge/face、samples 和 events 必须具有唯一 canonical identity；block 只引用，不拥有；不得基于浮点累加生成边坐标。
- `SurfaceRepresentationClass`、`BlockFeatureClass` 与 `ImplicitCrossingState` 必须分开表达；不得把 implicit crossing 当成数学异常 feature。
- Regular block 禁止内部 subdivision；Special block 仅允许 local dyadic subdivision。初版 Regular/Special 最大 refinement 均为 `+3`。
- Special region 必须显式表达 connectivity/exclusion；不得跨不连续或奇点强行三角化。
- DisplayCube clipping 必须只在 Metal 侧发生，不得生成 CPU-side view-dependent topology。
- generation 只在完整验证后原子替换；不得为了 loading 清空旧 artifact。
- 仅 `ActiveBlockSet` 改变且 sampling identity 未改变时，不得默认 full-surface resampling；必须使用 `GenerationDelta`，复用 retained blocks 的有效 artifact/cache。
- Incremental publish 必须将新增 block 与受影响的 shared-boundary transition 作为 `AtomicTopologyUpdateGroup` 原子发布，保持 topology correctness。
- 任何 V3 入口必须具有 source/environment/strategy/precision 等足够的 cache identity 与可取消性。
- 新实现必须用 corpus、拓扑 checks、实机交互 flow 证明，不得以 package test 或安装成功代替设备验证。

### SHOULD

- Regular block 默认使用 `position + normal + oscillation` 的 tick-normalized fidelity estimator，并将 probe 复用于 cache。
- Special block 内部保持 2:1 local balance；优先四叉/八叉局部二分。
- deterministic transition 应覆盖常见 dyadic ratio，quality remediation 以测得的 aspect-ratio/时延为依据。
- LRU 优先驱逐 GPU resources 与 mesh，尽可能保留 mathematical samples。
- quality profile 与所有阈值由可替换 policy 承载，并保存版本以保证缓存与 benchmark 可重复。
- 对 implicit 路线先比较策略，再固定 default mesher。
- removed blocks 应优先进入 LRU，而非立即销毁 mathematical samples；GenerationCoordinator 应分别记录 full/delta metrics，benchmark 应统计 added/retained/removed/invalidated blocks 及数学空间 pan/zoom 的 incremental reuse。

### MAY

- 添加一圈 guard blocks，若 benchmark 证明其对连续数学空间 pan/zoom 的命中率收益大于成本。
- 为极端 ratio 请求邻居辅助 refinement，但该请求是质量 policy，不是 topology correctness 前提。
- 在 debug/research profile 并行评估多个 fidelity/transition policy，只发布一个可见 artifact。
- 在 V3 correctness 与 lifecycle 基线已稳定后，引入 GPU sampling、GPU meshing、增量 representation 或高级 implicit strategy；它们都不是本规范第一阶段的前提。

## 14. V3 Research / Benchmark Matrix（非 Contract Freeze 阻塞项）

下列项目均为 versioned、benchmarkable、replaceable policy，不能在实现中反向改变本规范的 architecture invariants：

| 研究项 | 比较候选 | 必需证据 |
|---|---|---|
| Fidelity policy | position tolerance `.02/.015/...`、normal threshold、oscillation threshold、5/9-point probes | corpus error、sampling time、实机视觉结果 |
| Transition quality | `UnrestrictedDyadicTransition`、`BoundedDensityTransition`、1:4/1:8 ratio | aspect ratio、triangle count、meshing/frame time、视觉质量 |
| Active-domain retention | zero/one guard-block ring、LRU budgets | full/delta counts、pan/zoom cache-hit、内存、stall 结果 |
| Cache admission/eviction | GPU/mesh/metadata/sample budget、pending-generation pinning、delta retirement | memory trace、cancellation/stale-publication tests |
| Implicit meshing | Marching Tetrahedra、Dual Contouring 或其他符合接口的策略 | watertightness、normal quality、non-manifold、time/memory |
| Renderer clipping | Metal precision/interpolant implementation | clip 前/后 topology、真实设备边界与 frame trace |

V2 production integration 也必须以 shadow-run、feature flag、真实 device visual flow 和 stage-aligned Mesh -> Clip -> Metal trace 验证；package benchmarks 不能替代该证据。

## 15. Contract Frozen — V3 Foundation Ready

Architecture Contract is frozen for Phase 1 implementation. 本冻结状态不等于 V3 已实现；它表示 architecture invariants、replaceable policies 和 experimental parameters 已明确分层，且 AxisTick/SamplingTickScale、dyadic scaffold/non-dyadic topology event、shared corner/face identity、ImplicitCrossingState、Regular/Special `+3` 上限、camera independence、generation atomicity 与 transition-quality 边界均无歧义。

Fidelity thresholds、probe policy、transition quality ratio、LRU budgets、guard blocks、implicit meshing strategy、ResolverPolicy implementation/version 和 Performance/Balanced/Precision profile parameters 可由 benchmark 更新，无需解除 Contract。若实现需要改变 dyadic sampling scaffold、tick-sized SamplingBlock、Regular whole-block refinement、Special local-dyadic refinement、canonical SharedBoundaryTopology ownership、CAS-first feature semantics、Camera/Sampling separation 或 generation atomicity，则必须先显式更新本规范；不得在代码中隐式改写 V3 语义。
