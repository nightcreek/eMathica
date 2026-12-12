# Space 视口约束三维采样域架构决策记录

**状态：Space 侧设计决定已接受；上游公共契约待各自模块评审。**

**日期：2026-10-26**

**适用范围：** Space 的一参数三维曲线、二参数曲面和显式曲面视图采样域。

**实施状态：** 未授权代码、公共 API 或 Package 依赖变更；SpaceFeature 继续 blocked。

**Supersedes:** N/A

**Superseded by:** N/A

本记录确认 Space 自身的视图采样域设计，不批准 Geometry 公共凸体类型、Sampling → Geometry 依赖、三维 Sampling API 或采样器实现。该记录不改变项目 D01–D07 架构状态。

## Research findings

| Source | Verified finding / constraint |
|---|---|
| [SpaceFeature Design](../02-Packages/SpaceFeature/Design.md), [SpaceCameraControls.swift](../02-Packages/SpaceFeature/Sources/SpaceFeatureApple/SpaceCameraControls.swift) | Space 保存可恢复的透视相机姿态；SceneKit rig 以相机距离缩放。该姿态不包含采样视口或完整投影值。当前 renderer near/far 只是绘制裁剪面。 |
| [Canvas Design](../02-Packages/Canvas/Design.md), [CanvasCameraConfiguration.swift](../02-Packages/Canvas/Sources/CanvasCore/CanvasCameraConfiguration.swift) | 相机是 presentation 值；视图要求由宿主冻结并转换成数学误差与有限任务域，相机对象不进入采样算法。现有 Canvas camera value 不能直接充当包含 viewport/projection mode 的采样快照。 |
| [Sampling Design](../02-Packages/Sampling/Design.md), [Sampling Package.swift](../02-Packages/Sampling/Package.swift) | Sampling 是平台无关的纯后端，目前公开请求主要为二维曲线；三维曲线/曲面覆盖、误差证据和局部复用尚未形成可接入公共契约。其当前 Package 只依赖 MathSemantics。 |
| [Geometry Design](../02-Packages/Geometry/Design.md), [Geometry Package.swift](../02-Packages/Geometry/Package.swift) | Geometry 拥有中立数学空间与几何语义，但当前没有直接承载此有限采样凸域的已验证公开值。具体类型和 Sampling → Geometry 依赖须经 Geometry 与 Sampling 分别评审。 |

以上研究事实说明了边界和当前能力，不构成实现证据。当前权威实现状态仍由 SpaceFeature 的 [Status.md](../02-Packages/SpaceFeature/Status.md) 维护。

## 1. Goal

Space 的采样任务域应跟随当前视图变化。用户缩放、平移或旋转相机时，有限三维采样域**屏幕目标区域的投影边界**保持基本稳定，而数学世界坐标范围随投影和视图尺度变化。稳定的是采样域预先指定的屏幕目标框，不是数学对象投影到屏幕后的包围框；对象可能只部分覆盖目标框，也可能投影范围超过目标框。该设计让既有或未来共享 Sampling 算法消费有界、可度量、可报告覆盖的任务，同时让相机和视口留在视图侧。

默认目标投影区域为视口中心正方形，边长等于视口短边的 80%。比例是可配置的视图策略值，不是 Sampling 算法常量。目标区域表示用户期望稳定的可视区域；实际计算区域可在其周围扩张，以减少轻微视图移动触发的全量重采样。

## Accepted Space-side decision

Space 接受以下设计原则：

1. 保持数学原始定义域 `M`、有限参数搜索窗口 `W` 和视图驱动三维空间域 `V` 分离；无界参数域按有限窗口逐步探索，不能由有限 `V` 推断完整参数覆盖。
2. 稳定的是采样域的**屏幕目标投影边界**，并非数学对象本身的投影包围框。默认目标框是视口中心、边长为短边 80% 的正方形；比例可配置。另设带可配置像素缓冲的计算域。
3. 透视使用有限截锥，正交使用有限棱柱。两类都以观察目标前向深度 `D` 和目标正方形的世界边长 `S` 为主要尺度；深度策略随视图尺度变化，不引用 renderer `zNear`/`zFar`。深度系数与产品范围仍为待定策略。
4. 屏幕误差只可通过冻结视图映射、有限域上的投影 Jacobian 保守上界及数学几何误差界推导为保证；实验误差与未知质量分别记录。有限/密集采样本身不能证明连续几何的全局误差。
5. 曲线/曲面边界保留参数来源和 coverage 证据。Space 曲面预览目标是达到声明证据等级的可视 Mesh 裁剪；插值边界顶点不是精确数学交点。
6. Execution、Coverage、Quality 是独立维度；预算、取消、失败不能覆盖参数域/空间域覆盖信息，`outsideDefinitionDomain`、`knownUndefined`、`outsideSpatialDomain`、`notSearched` 和 `unresolved` 各自保留。
7. 相机投影与视口到数学域的转换暂归 Space 集成侧；Space 拥有结果代际、迟滞与显示生命周期。有限凸体值优先由 Geometry 承载，但具体公共类型和依赖边仍待评审。Sampling 拥有内部缓存、局部重采样及可复用数学证据。

以上为 Space 侧设计决定，不等于相关 Package 公共契约已经获批或可以开始实现。

## 2. Motivation and verified context

### 2.1 已核对事实

- Space 的 Canvas 相机文档值目前是透视相机姿态：位置、目标、上方向和垂直视场角；它不包含视口尺寸或投影类型。SceneKit 当前 rig 使用透视相机，滚轮缩放会改变相机与目标的距离。
- SceneKit `zNear` / `zFar` 是渲染裁剪值，会随相机距离更新。它们不表达数学对象的采样意图，不能直接充当采样域深度。
- Canvas 的设计要求视图适配层把视图需求转换为固定数学误差度量和有限任务域；相机对象、窗口事件和绘制资源不传入 Sampling。
- Sampling 当前公开的曲线请求/结果是二维首片。Sampling 设计已明确视图消费者负责提供有限任务域和固定数学误差度量；三维曲线、三维曲面、曲面覆盖及局部增量/缓存仍未成为已验证的公共能力。
- 当前 Geometry 源码有三维数学空间、点、方向等概念，但本轮检索未找到可以直接承载任意有限凸采样体的现有 Geometry 公共类型。是否扩展 Geometry 或新增中立值仍需评审。
- `SpaceFeature` 已同时依赖 Canvas 与 Sampling。Sampling 只依赖 MathSemantics；CanvasCore 不依赖 Sampling。不得为了让算法读取相机状态而引入反向依赖。

### 2.2 设计问题

固定世界坐标盒会在缩放时改变屏幕占比；无限视锥没有有限采样成本；按一个固定世界步长采样会在缩放后产生不稳定的屏幕误差。单纯扩大参数/世界域也会让视图缩小的任务成本无界增长。

本方案把以下对象分开：数学定义域、有限采样任务域、相机投影、目标屏幕区域、计算缓冲区域、离散候选的覆盖/误差证据。采样域裁剪只限制一次显示任务，不改变函数或曲面的数学定义域。

## 3. Mathematical concept

### 3.1 Coordinate spaces

1. **数学世界坐标**：定义中的点、参数映射和曲面所在空间。空间标识、单位和坐标约定由数学定义/Geometry 关系提供；屏幕采样不修改这些值。
2. **相机坐标**：由相机观察位置、朝向、上方向及投影类型定义的视图基底。相机朝向改变时，采样体积的平面法向随之改变。
3. **投影空间**：将相机坐标映射到归一化视口或像素的投影规则，含透视 FOV 或正交尺度、纵横比和有效视口尺寸。
4. **屏幕空间**：以设备无关或物理像素为单位的目标矩形、边界缓冲、投影误差阈值。所有像素量必须约定同一种单位，禁止混用 points 与 backing pixels。

显示尺度、SceneKit 轴重排或场景归一化属于视图映射。若数学坐标与渲染坐标不一致，转换必须显式包含在视图侧适配映射中，并能反向投影；Sampling 只处理明确声明的数学空间和度量，不读取渲染节点。

### 3.2 Target screen region

设视口有效像素宽、高为 `W > 0`、`H > 0`，目标比例为 `ρ`，默认 `ρ = 0.8` 且策略校验 `0 < ρ ≤ 1`。目标正方形边长为：

```text
L = ρ × min(W, H)
```

其中心为视口投影主点；当前 Space 主点与观察目标对齐。目标正方形随视口尺寸变化，不硬编码底层算法。对极窄视口，该正方形仍完全位于视口范围内，横向占视口比例可以小于 `ρ`。该框只规定希望采样域投影覆盖的目标屏幕范围；它不声称已知数学对象的屏幕包围框，也不保证目标框内处处有对象。

### 3.3 Camera-oriented finite volume

记相机位置为 `C`，单位朝向为 `f`，右向量为 `r`，上向量为 `u`，并满足正交归一。有限采样体积始终以这组三轴为朝向，不能用旋转后膨胀的世界轴对齐包围盒作为权威域。世界轴对齐包围盒可用于粗筛，但最终点/单元接纳按视图侧提供的凸体边界判断。

透视投影采用**有限截锥**。观察目标的前向深度定义为 `D = dot(T - C, f)`，其中 `T` 为目标点，`C` 为相机位置，`f` 为单位前向量；当前目标位于光轴时，`D` 等于相机到目标的距离。设目标屏幕正方形边长为 `L = ρ·min(W,H)`，其在目标深度处的世界边长为 `S = 2D·tan(θ/2)·L/H`。沿深度 `d` 的横截面边长按 `S·d/D` 线性变化。各截面角点由相机位置沿对应反投影射线在前向深度 `d` 上求得；两端深度面之间形成有界凸截锥。

正交投影采用**有限棱柱**。令整个视口在相机平面上的世界高度为 `V`，则目标正方形在任一深度截面的世界边长为 `S = V·L/H`。沿 `f` 的每个深度截面复用同一组视图平面坐标；有限深度在视图方向裁成两平行截面。透视和正交都以 `D`、`S` 为深度尺度，而不采用固定世界单位深度。

目标投影区域是质量目标。计算缓冲区域是目标区域向外扩张像素边距 `b ≥ 0` 后的区域；对应的第二个截锥/棱柱是实际计算域。`b` 由视图策略配置，供平移/旋转时复用边缘样本，不改变目标质量判定，也不能让目标区域外的结果被误报为已满足目标覆盖。

### 3.4 Finite depth policy

深度必须有限、正向、可验证且随视图尺度自适应；渲染 `zNear` / `zFar` 不参与数学定义。`D` 与 `S` 是透视、正交两种投影共同的主要参考。深度系数不冻结为产品默认值。

候选策略采用显式、无量纲的近远系数 `α, β > 0`：

- 透视和正交投影都以目标前向深度为中心，候选有限深度段为 `[D - αS, D + βS]`。透视域按这两个深度处的投影截面生成；正交域按相同深度端点生成平行截面。
- 若对象来源或采样定义提供更窄的已知深度包络，适配层可将任务深度与该包络求交。若没有可信包络，则仍使用有限策略深度，不能假设场景物体必定集中在目标附近。
- 深度系数 `α, β` 以及其后续产品策略保持显式待定，不设置隐含默认世界范围。

退化与数值边界：视口宽高必须为正且有限；`0 < ρ ≤ 1`；垂直 FOV 必须有限且严格位于 `(0, π)`；正交视口高度 `V` 必须有限且大于零；`D`、`S` 必须有限且大于零；`α,β` 必须有限且大于零；乘加结果必须可表示为有限数；近深度 `d₀=D-αS` 必须严格大于零并能与远深度 `d₁=D+βS` 在所用数值格式中区分；`d₁` 必须有限且大于 `d₀`。相机基向量必须可归一并保持足够非共线。任一条件失败、逆投影角点非有限、体积空/反向或数值精度不足时，适配器返回明确诊断，不静默钳制为其他语义，也不发 Sampling 请求。实现时需对乘法、减法、归一化及浮点下溢/溢出使用稳定算法；具体容限属于数值实现评审，不由 `zNear` / `zFar` 代替。

## 3.5 Mathematical domain, parameter window and spatial volume

三种域必须分别记录：

1. **数学原始定义域 `M`**：函数/参数曲线/参数曲面的声明参数域及其 Condition 限制。它可以有界、无界或断开；表达式求值仍可在 `M` 内的具体点返回 undefined，必须由独立证据记录。相机变化不改变它。
2. **参数搜索窗口 `W`**：一次有限采样任务选择的参数区间或参数矩形，且必须是有限、可计算、有界的闭/半开窗口。对一参数曲线为 `W ⊂ ℝ`；对二参数曲面为 `W ⊂ ℝ²`（通常为有限矩形或有限 patch 集）。`W` 是探索范围，不自动等于 `M`。
3. **三维空间采样域 `V`**：由本文件 3.3–3.4 定义、随相机状态变化的有限世界空间截锥或棱柱。

本次被请求探索的参数集合为 `W ∩ M`；本次视图内目标几何部分则对应其空间映射落入 `V` 的子集。对曲线 `γ`，候选参数为 `{t ∈ W ∩ M | γ(t) ∈ V}`；对曲面映射 `Φ`，候选参数为 `{(u,v) ∈ W ∩ M | Φ(u,v) ∈ V}`。缓冲计算体积可用于评估和复用，但不能扩大 `M`，也不能把 `W` 以外的参数记为已探索。

有限 `V` 不保证有限或完整的参数覆盖：无界参数映射可能反复穿越同一有限体积，也可能把无界参数集合映入有界空间。例如周期曲线可在任意大的有限 `t` 窗口多次重返视域；一个空间有界的周期映射并不能证明其整个无限参数轴已覆盖。只凭点采样、端点域外或世界域有限，不可推出没有其他参数原像。

因此每个请求必须携带有限参数窗口；超出窗口的区域标记为 `notSearched`。无界参数域使用逐步探索：生成一串有限、重叠或相邻的参数窗口/patch，每次独立记录已处理范围、重叠复用、未搜索 frontier 与停止原因。扩展策略可按参数长度、参数变换后的有限窗口或对象专属分析能力分批推进，但必须有明确的下一窗口规则和有限预算。没有能证明参数域外无遗漏的全域分析能力时，状态只能是 `exploring/partial` 或 `unknown`，不得称为完整参数覆盖。视图移动触发空间窗口变化时，旧参数窗口中的结果可复用，但不能因此默认拓展到无限参数范围。

有限定义域也需要记录 `W` 与 `M` 的关系：数学定义域外、Condition 拒绝、未定义和未搜索是不同覆盖原因。若 `M` 的范围或连续性无法判定，则对应参数区域保持 `unknown`，不得由一次点值成功推断整个区间有效。

## 4. Interface responsibilities and dependency direction

### 4.1 Responsibilities

| Layer | Responsibility | Must not own |
|---|---|---|
| Space view-side adapter / composition | 捕获不可变相机与视口快照；计算目标屏幕矩形、缓冲区、有限世界凸体和保守误差换算；构造带视图依据的采样请求；仲裁新旧结果与多视图生命周期 | 曲线/曲面底层离散算法、全局数学定义、Canvas/SceneKit 相机对象的跨模块传递 |
| Neutral Geometry contract (candidate owner) | 若适合，表达有限世界空间凸体、半空间/边界和平移/变换语义；只定义几何值和验证，不了解相机、屏幕、预算或渲染 | 视口策略、SceneKit 类型、采样算法 |
| Sampling | 消费固定数学来源、有限任务域、误差度量、边界缓冲政策与预算；返回样本、连接/面片、覆盖、边界和终止状态；由其拥有算法及可验证的采样复用语义 | Canvas、SceneKit、AppKit/SwiftUI、窗口事件、可变相机引用、用户偏好的屏幕比例 |
| Canvas | 将被 Space 接纳的几何候选投影/呈现；提供实际呈现状态；不决定数学定义或替采样器填补缺失几何 | 数学域裁剪权威、Sampler 算法 |
| App / UI | 提供视口实际像素尺寸、用户配置入口、相机交互事件与前端呈现 | 采样算法和数学域语义 |

### 4.2 Candidate dependency shape

```text
App / SpaceFeatureApple
  ├─> Canvas camera + viewport snapshot
  ├─> view-side domain / metric adapter
  ├─> neutral Geometry value (existing or reviewed extension)
  └─> Sampling facade (fixed mathematical request)
        └─> Geometry contract only if its public request needs that neutral value
```

Canvas 不依赖 Sampling。Sampling 不依赖 Canvas、SpaceFeature、SceneKit 或 UI。Space 的视图侧适配层可以依赖两侧的中立值并完成编排。若 Sampling 需要世界凸体类型，优先评估 Geometry 中已经拥有的中立空间类型；当前检索未发现可直接复用的有限凸体类型，因此这不是“直接接上现成类型”的已验证事实。

类型 owner 的优先方向：

- **优先候选 A**：由 Geometry 承载中立有限凸域；先由 Geometry owner 审查现有点/向量/空间契约能否自然表达半空间和有界性。只有在确认 Geometry 不应拥有此概念后，才评估候选 B。
- **候选 B（后备，不预先批准）**：由 Sampling 自己拥有通用 `SamplingDomain3D` 值；须证明这不会复制 Geometry 的空间语义，也不会把采样任务策略变成 Geometry 定义。
- **不采用**：Space 私有 DTO 被共享 Sampling/其他 Feature 依赖、Sampling 依赖 Canvas、传入 SceneKit 相机/矩阵对象、通过全局 service locator 隐藏反向依赖。

具体类型、Geometry 新增/复用策略及 Sampling → Geometry 的 Package/target 依赖仍须独立评审；本记录不增加 Swift 类型或 Package 依赖。相机投影适配暂归 Space 集成侧，不放入 CanvasCore 或 Sampling。

### 4.3 Conceptual adapter boundary (not a frozen API)

```text
ViewSnapshot3D = {
  cameraPose, projectionKind, projectionScaleOrFOV,
  viewportPixelSize, projectionCenter, viewIdentity, viewRevision
}

ViewSamplingPolicy3D = {
  targetFraction = configurable(0.8),
  computationMarginPixels,
  finiteDepthPolicy,
  targetScreenErrorPixels,
  evaluation/output/memory/time budgets,
  reuseAndHysteresisPolicy
}

ViewSamplingDomain3D = {
  targetScreenRegion,
  bufferedScreenRegion,
  finiteWorldVolume,
  depthInterval,
  frozenProjectionErrorMetric,
  viewBasis
}
```

`ViewSnapshot3D` and `ViewSamplingDomain3D` are descriptive roles, not proposed final type names or public signatures. Sampling receives only immutable, value-typed mathematical inputs and conservative metrics. It never receives the camera object, renderer object, UI callback, or live viewport provider.

## 5. Precision policy

### 5.1 Pixel target to a mathematical constraint

最终验收目标是屏幕投影偏差不超过 `ε_px`（单位为像素），但 Sampling 不读取屏幕。视图适配层需在冻结的有限域上，把投影误差转换为 Sampling 已支持或经未来评审加入的数学度量。三类质量证据必须分开：

| Evidence class | Meaning | Permitted claim |
|---|---|---|
| `mathematicallyBounded` | 在明确的数学前提、输入范围、舍入/求值误差界和投影映射界下，存在保守证明误差上界 | 可声明仅在该范围及条件内满足对应误差阈值 |
| `empiricalEstimate` | 通过高密度对照、随机/确定性探针或真实窗口测量得到的观测误差 | 只能报告测得场景、样本、设备和构建的估计；不能推广为连续几何全域保证 |
| `unknown` | 缺少证明条件、度量能力或足够观测，或条件失效 | 不声明误差满足；调用方按预览目标策略显示缺口/降级 |

数学误差转为像素误差的保守保证，至少需要：

1. 投影参数、视图轴、viewport 像素尺寸和目标区域作为一个不可变快照；相机变化后旧快照不再代表当前视图。
2. 对正交投影，投影是仿射映射，可由世界坐标到屏幕坐标的线性尺度将 `ε_px` 换算为相应数学坐标方向上的误差上限。
3. 对透视投影，投影导数随深度和横向位置变化。适配层在每个有限深度片/单元上计算投影 Jacobian 算子范数的保守上界 `K`，使投影在该区域内满足 Lipschitz 上界；若数学几何近似的 Hausdorff/偏差上界为 `ε_math`，则可推得 `ε_px ≤ K·ε_math`。换算关系应按所用 norm、屏幕像素纵横比和坐标变换明确推导，不能只用一个不匹配坐标方向的标量尺度。
   因此，要满足目标 `ε_px`，采样侧至少需要证明 `ε_math ≤ ε_px / K`（并将额外的 evaluator、坐标变换及投影舍入误差从总像素误差预算中扣除）。
4. Jacobian 有界的区域必须覆盖原始连续几何与其近似几何之间的相关部分，并与相机平面保持正距离；若深度趋近零、投影奇点、非有限坐标或未界定的显示尺度进入范围，上界失效，质量退为 `unknown`。每个深度片/patch 的 `K` 及适用域要与结果证据绑定。
5. 数学对象的离散误差本身需由采样策略可证明地限制。例如区间包围、导数/曲率界、经过验证的自适应误差上界或其它可证明 enclosure；只在有限点求值并用中点偏差/密集网格估计，不证明未采样位置没有尖峰、振荡或小尺度结构。
6. 必须把 evaluator 舍入/计算误差、数学坐标到显示坐标的变换误差、相机参数误差（若为近似值）和投影数值误差纳入误差预算。任一部分未界定时，不得给出端到端数学保证。
7. 若现有 3D Sampling 只支持单个全域数学误差值，则请求使用覆盖整个有限体积的保守界；若该值导致超过预算，只能返回部分覆盖或预算耗尽，不能放宽误差后仍标成满足。
8. 若采样策略仅能实测或经验估计误差，则记录 `empiricalEstimate` 和测试条件；不得凭样本数量、视觉平滑或“误差随加密下降”的观察声明连续曲线/曲面的全局保证。

依赖具体相机投影方程的 Jacobian 推导、数值稳定实现、Float/Double 映射误差及世界坐标到 SceneKit 显示尺度映射的误差合成，需要在实施前由 Geometry/Sampling/Canvas 对应所有者复核。此决策记录不把像素容差伪装成既有 Sampling API。

### 5.2 Zoom, pan and rotation

- **Zoom**：透视缩放通过相机到观察目标距离或视场角改变同一屏幕目标区域反投影出的世界宽度/高度；正交缩放通过视图高度尺度改变对应世界跨度。视图目标比例保持不变，世界坐标覆盖变化。
- **Pan**：跟随相机的观察主点/目标平移有限域；不以世界原点为中心。平移导致的缓冲区重叠可复用已验证样本。
- **Rotation**：凸体朝向随相机基底旋转。Screen target 的投影关系不变，采样对象覆盖随新朝向重算/裁剪。旋转不改变数学对象坐标。
- **Projection switch**：视图依据包含投影类型和参数；切换透视/正交时重建域和误差度量。旧结果可作为标记过期的显示候选，不可继续称满足当前视图目标。

## 6. Clipping, coverage and failures

`finiteWorldVolume` 是某次显示任务的裁剪域，不是数学定义域。边界处理必须保留对象与有限域的交集，不能因整条曲线/整块曲面部分越界而丢弃整个对象。

### 6.1 Spatial parametric curve

- 在有限参数搜索窗口 `W` 内，Sampling 以参数子区间及可用的保守曲线包络判断与凸体的关系：完全域外且有依据的子区间可排除；完全域内可继续细分；相交区间需细分并生成可视 mesh 的边界端点。
- 仅凭子区间端点在域外不能排除区间中间的快速回环或重复穿入。若无可用区间包络/连续性证据，则不能把区间判为域外；应保留为 unresolved coverage，继续细分或在预算结束时标为 unknown。
- 边界端点是视图裁剪下的近似显示点，不成为新的数学对象或作者定义。
- `W` 外的参数一律是 `notSearched`，除非有单独证明。有限三维体积内也可能存在无限多个或无界多个曲线参数原像。

### 6.2 Parametric surface

- 在有限参数窗口 `W ⊂ ℝ²` 内，以参数 patch 做可用的保守域关系判定和局部细分。已证明完全域外的 patch 可跳过；与域边界相交的 patch 继续细分到其声明投影误差等级，随后对离散候选 Mesh 做凸体裁剪，输出带参数来源的有效面片及边界。
- 本预览边界目标是**满足已声明质量证据等级的可视 Mesh 裁剪**。不要求求解真实曲面与凸体边界的解析交线。对近似 Mesh 裁剪产生的插值顶点属于离散显示表示，绝不是精确数学交点，也不应获得新的数学对象身份。
- 若保守 patch 包围能力不足，相关 patch 不能被标记为域外；保留 unresolved coverage。不得自动补洞、跨过未知 patch 连面或宣称完整曲面。`W` 外的参数区域保持 `notSearched`，有限空间域不能证明无限参数域已覆盖。

### 6.3 Explicit surface `z=f(x,y)`

- 在有限参数窗口 `W ⊂ ℝ²` 内，将 `(x,y)` 参数 patch 映射到三维，按有限凸域分类、细分，并对已声明误差等级的离散候选 Mesh 做凸体裁剪。边界三角只对其质量证据明示的可视近似负责。
- 与参数曲面相同，此预览不要求求解真实定义与凸体边界的解析交线。线性裁剪生成的边界顶点只属于近似 Mesh，不能标记为精确数学交点。
- 若要声明目标区域完整覆盖，必须同时有参数窗口覆盖依据和空间裁剪/质量依据；`W` 外未搜索区域不能被视口内网格“抵消”。
- 一个单元函数求值失败与单元位于视域外是不同状态；undefined、unsupported、未执行和域外不得合并为同一“没有面片”。

### 6.4 Coverage result semantics

**Execution、Coverage 和 Quality 是独立结果维度。** Execution 描述任务怎样停止；Coverage 描述哪些参数/空间子域已经证明处理、已知未定义、已证明空间域外或尚未搜索；Quality 描述已处理区域的误差证据。取消或预算耗尽不能替代 Coverage，任务 completed 也不能推出覆盖完整或质量满足。

#### Execution

| 状态 | 含义 |
|---|---|
| `completed` | 本次有限工作单元到达其终止条件；不声明窗口之外或未知区域完整 |
| `budgetExceeded` | 本次任务因资源限制停止；仍必须返回已知 Coverage 及未处理参数区域 |
| `cancelled` | 本次任务收到取消；仍必须返回可安全交付的已完成 Coverage 快照或明确无结果 |
| `executionFailure` | 计算/数值执行失败；不能把失败位置算作已覆盖 |
| `unsupported` | 当前策略/提供者缺少完成该任务所需能力；Coverage 可仍部分已知 |

#### Coverage

Coverage 必须相对于本次有限参数窗口 `W` 和有限空间域 `V` 报告，至少保留可定位的参数区间/patch 或其保守包围范围：

| 状态 | 含义 |
|---|---|
| `processed` | 子域已按请求策略实际处理；具体输出及 Quality 另行记录 |
| `outsideDefinitionDomain` | 有依据证明参数不属于数学原始定义域 `M` 或被其 Condition 排除；不是空间裁剪结论 |
| `knownUndefined` | 本次 evaluator 在所述点/子域明确报告源未定义；记录该证据实际覆盖范围，不从单点推广到邻域 |
| `outsideSpatialDomain` | 有依据证明该参数子域的几何像位于 `V` 外；这是空间裁剪结论，不表示数学对象未定义 |
| `notSearched` | 不在本次参数窗口，或尚未进入搜索；无界参数域的窗口外部分默认属于此状态 |
| `unresolved` | 已进入搜索但受采样能力/预算/数值问题限制，无法分类或证明边界关系 |

#### Quality

Quality 对已处理区域单独记录：

| 状态 | 含义 |
|---|---|
| `mathematicallyBounded` | 具有在本文件 5.1 所列前提下的保守数学误差证明，明确适用子域和误差量 |
| `empiricalEstimate` | 仅由指定场景的数值对照/窗口测量得到经验误差，不能外推为全域连续误差保证 |
| `unknown` | 误差未评估、推导前提失效或证据不足；不得宣称满足像素目标 |
| `doesNotMeetTarget` | 已知误差超过声明质量目标 |

一个任务可以是 `cancelled + 部分 processed + 其余 unresolved/notSearched + processed 区域 empiricalEstimate`。`outsideDefinitionDomain`、`knownUndefined` 和 `outsideSpatialDomain` 各有独立依据，不能相互折叠。有限窗口内所有参数点求值成功，也不能说明窗口外参数域已覆盖。

Space 可在目标明确允许近似预览时显示部分 Mesh，并标示 stale/partial/unknown 状态。任何 API/状态呈现都不得把 Execution 的单一终止码当成覆盖或质量结论。

## 7. Reuse, hysteresis and budgets

### 7.1 Two regions and hysteresis

目标区域用于最终可视质量；缓冲计算区域在其四边各扩展 `b` 像素。相机移动时：

1. 如果新目标区域仍处于旧计算区域内，且缓存来源身份/定义 revision、投影度量和误差证据仍满足新目标，可重新裁剪并复用，不触发全量采样。
2. 如果仅部分超出，复用重叠部分，对新增条带局部采样；已有点/patch 的度量改变时必须重新评估，不得只因坐标未变沿用旧质量声明。
3. 若变更的投影或旋转使旧的局部误差界失效，标记为不满足/未知并局部细化或重建。
4. 使用视图更新阈值与迟滞窗口合并高频微小相机事件；阈值只控制何时重算，不改变已显示结果的证据状态。上一帧可继续显示并标记 stale/refining，直到新候选满足接纳条件。
5. 视图关键输入、源 revision 或策略变化超过复用适用范围时，拒绝缓存命中并启动新任务。

Sampling 负责算法内部缓存、局部重采样及可复用数学证据，并验证旧证据在新有限参数窗口、空间域和误差度量下是否仍适用。缓存键至少关联固定数学来源及 revision、参数窗口/patch、采样策略与 evaluator 版本、必要的空间映射及误差证据；复用失败时重新计算或返回未知，不能仅凭视图区域重叠就继承质量声明。缓存条目是可丢弃的派生数据，不持久化、不成为定义权威。

Space 负责视图结果生命周期：以 `viewIdentity + viewRevision/generation + source revision + policy revision` 仲裁当前候选、旧候选和取消；控制相机事件合并/迟滞阈值，维护 stale/refining/partial 的产品状态；不拥有 Sampling 算法的缓存或局部细分树。阈值和迟滞只决定何时提交新视图请求，不提高或降低 Sampling 证据等级。

### 7.2 Explicit budgets

每个视图请求需包含有限的评价次数、最大细分深度、输出顶点/片段数、估算/实测内存、运行时间/截止策略和可取消信号。请求预算需与质量约束分开报告。缩小视图会扩展世界范围，但预算不随域体积自动无限放大；预算到达时返回未覆盖参数区域。无界参数定义通过有限 `W` 分步探索，预算不得隐式扩展 `W` 或宣称全定义域完成。

对每个稳定视图独立限制请求并发；新世代请求可取消旧世代未完成工作。相同对象在不同视图有独立质量目标和候选资格，不因 V1 相机移动全局使 V2 数学来源失效。

本阶段不指定数值预算和响应 SLA。待真实 3D Sampling 契约、代表性定义及设备性能基线存在后，再通过测量设定预算默认值；不得从现有 Space 固定网格数据直接推导 SLA。

## 8. Alternatives

### A. Fixed world-aligned cube

- 好处：简单，已有隐式预览可表达有限 XYZ box。
- 问题：缩放时屏幕比例改变，平移不跟随观察中心，旋转时轴对齐盒语义不随视角，深度/透视精度也不能由屏幕误差解释。
- 结论：不满足目标，不作为权威采样域。

### B. Infinite camera frustum

- 好处：自然覆盖所有可见空间物体。
- 问题：数学采样域无限，无法设定可预测的采样成本和有限 coverage。
- 结论：不采用；必须增加适应视图尺度的有限深度策略。

### C. Finite camera-oriented view volume with a separate compute margin

- 好处：投影占比稳定；显式区分目标显示质量与计算缓冲；可用有限体积和预算控制成本；与视图侧转换、Sampling 纯后端边界一致。
- 成本：需要明确有限深度策略、投影误差换算、边界覆盖结果及缓存适用范围；目前共享 3D Sampling 契约未具备。
- 结论：接受此方向作为 Space 侧采样域设计；不代表上游公共类型、API 或依赖获批，也不授权实现。

## Consequences

### Positive

- Space 的屏幕范围目标、数学对象范围和采样任务范围不再混为同一包围盒；相机变换可改变有限采样域而不改变数学定义。
- 无界参数对象可以逐步探索，部分/未知覆盖和误差证据能被如实保留；视图缓冲与迟滞为未来局部更新留出清晰边界。
- Space、Geometry、Sampling 的工作职责可独立审查；相机/界面细节不会渗入 Sampling。

### Negative and neutral

- 没有区间/导数/连续性等可证明能力时，曲线穿越和曲面 patch 覆盖可能只能报告 unknown；严格误差界可能保守并增加计算量。
- 有限参数窗口不能证明无界数学对象完整；Space 预览只保证它明确声明且证据达到的范围。
- 几何域类型、采样接口、预算、缓存协议和具体深度系数尚未冻结，因此设计接受不改变 Space 当前可运行能力或阻塞状态。

## 9. Migration and implementation gates

依赖顺序如下；Space 侧设计原则已接受，但实现步骤须等上游公共契约评审和发布后才可执行：

1. Geometry owner 评审现有中立空间值能否承载有限凸域；若需新增公共值，另行评审类型和兼容边界。
2. Sampling owner 评审三维请求/结果、Execution/Coverage/Quality、有限参数窗口和无界渐进探索、边界裁剪、数学/经验误差证据与预算/cancellation。
3. 若 Sampling request 需要 Geometry 凸域值，Geometry 和 Sampling 分别批准最小公共契约及 Sampling → Geometry target 依赖；本 ADR 未批准该依赖。
4. Sampling 评审并确定内部缓存、局部重采样、可复用数学证据及失效条件；Space 只实现视图结果生命周期和迟滞。
5. 在前置契约通过后，Space 集成层再设计纯值相机/viewport adapter，逐对象接入共享 Sampling 并执行本记录的验收方案。Space 当前 blocked 条件保持。

失败时保留数学定义、最后一个有效呈现候选和诊断；不把旧候选标为新相机质量已满足。回滚只退回显示消费者/适配器，不改变已保存数学对象或 archive schema。

## 10. Executable validation plan (future implementation acceptance)

本节是实现后的可执行验收计划，不表示本轮已经执行，也不要求本阶段修改测试/代码。

### 10.1 Geometry and projection checks

1. 纯值测试：视口正方形、横屏、竖屏、极窄宽高比、不同 pixel scale；验证目标区域边长 `ρ·min(W,H)`，中心和可配置比例正确。验证不同 `D,S` 下透视/正交深度端点按待定系数缩放，系数不在代码中暗藏产品默认值。
2. 正交投影：已知尺度、轴对齐与斜视相机下反投影角点可重投影至目标矩形边界；改变尺度时屏幕占比稳定、世界截面跨度按比例变化。
3. 透视投影：多个 FOV、aspect、相机距离及深度截面下，对 8 个域角点重投影；目标截锥侧面覆盖目标框，缓冲截锥包含目标截锥，深度严格有限正向。
4. 旋转 360°、相机接近 up 方向退化位形、相机朝向与 up 向量平行、零/非有限 viewport、极近/远 `D`、过大/过小 `S`、`D-αS≤0`、`D+βS` 溢出、相邻深度因精度坍缩、FOV 临界和非有限输入；域构造要么有限且方向正确，要么以诊断失败，不能产生 NaN/无穷角点。
5. 平移相机与 target 的同向偏移应令域随之平移，世界原点不应成为隐含中心。
6. 视口 resize、projection switch、camera revision 变化必须改变适用依据；仅未使用的 V2 相机不应使 V1 请求失效。

### 10.2 Geometry sampling checks

1. 无界参数曲线 `γ(t)=(cos t,sin t,0)`：反复穿越有限体积并在任意大的有限 `t` 窗口多次重返。检查每次只声明当前 `W` 覆盖，窗口外为 `notSearched`，窗口逐步扩展后只复用有证据的重叠部分。
2. 曲线对抗样例：在原有窗口采样节点之间反复穿越域边界、端点同在域外但中间进入/离开多次、切触边界。缺少保守 interval enclosure 时必须报告 unresolved，不能误删或跨界连线。
3. 参数曲面：完整位于域内、域外、边界穿越、曲率较大边界、undefined/unsupported patch，以及无界参数映射反复回到有限空间域。检查目标区域 Mesh 和参数 Coverage 分别准确，窗口外未搜索区域不伪装为空域。
4. 隐藏尖峰：在任意有限探针点之间构造窄支撑尖峰，检查仅靠密集点/中点偏差的策略不能标 `mathematicallyBounded`；只有已验证函数/导数/区间界或相应策略证明可升级为数学界。
5. 高频振荡：对 `sin(ωt)` 使用已知和未知 `ω` 的对照。已知频率超出网格可分辨率时应增加采样或报告质量不满足；未知频率不能由有限采样声称全局屏幕误差保证。
6. 显式曲面：平面、二次曲面、高曲率和边界裁剪；验证声明等级内的显示 Mesh，裁剪插值顶点保持 display-only，不能声明为精确交点。
7. 屏幕误差并列报告实验测得偏差与理论可保证上界。实验结果记录参考采样密度、设备、构建和输入范围；理论声明列出数学前提、Jacobian 上界、evaluator/transform rounding bounds。理论前提失效时标 empiricalEstimate/unknown，不能用更密的参考采样代替证明。
8. 保证失效样例：接近相机平面导致 Jacobian 无界/急剧放大、数学变换未界定、隐藏尖峰、高频无上界、Condition/连续性未知、浮点错误未计入；逐一确认不能标 `mathematicallyBounded`。
9. 预算：在最小/最大目标比例及多个 `D,S` 尺度下运行；确认评价次数、输出规模、内存和时间受限。budgetExceeded/cancelled 时分别保存已处理 Coverage 与 unresolved/notSearched 区域。

### 10.3 Interaction and performance checks

1. 真实 App 窗口连续 zoom、pan、orbit、resize 和重设相机；目标区域占比保持，采样世界域按预期变化，旧候选 stale 状态明确。
2. 用两种以上视口尺寸复测同一曲线和曲面；验证目标内没有边界空洞、错误跨界连线或整对象被丢弃。
3. 对连续小幅相机移动、阈值边界来回抖动和快速旋转记录 Sampling 内部缓存命中/失效与复用比例、Space 请求/取消/接纳数、评价数、峰值内存、请求到候选时延。迟滞只合并无效重算，不能掩盖质量未达标。
4. 比较启用/禁用局部复用的同一确定性场景，确认结果质量和 coverage 一致、性能成本可量化；所有性能结论限定设备、构建类型和场景。
5. 分开公布经验结果与理论保证：经验结果只绑定到所测场景；理论声明逐项列出前提和区间。若无法给出区间/导数或 Jacobian 上界，理论结果标 unknown，不因参考数据量大而升级。
6. 如果任一必测项因 Sampling contract 或平台工具不可用而无法执行，记录为未验证/阻塞，不以包构建或静态域计算替代实窗验收。

## 11. Architecture self-review

### 11.1 Resolved architecture direction

- 采样域不是数学定义域，裁剪不改作者函数。
- 视口比例可配置；有限深度以观察目标前向深度 `D` 和目标正方形世界边长 `S` 为主参考，系数不冻结为产品默认值，也不来自 renderer clip planes。
- 世界域随相机状态和投影变化；目标投影框与计算缓冲区分离。
- Sampling 不读取相机/窗口/平台对象；共享采样算法归 Sampling，当前实现不迁移。
- 视图投影适配暂归 Space 集成侧；有限凸体值优先由 Geometry 承载，具体类型/依赖边另评。
- Sampling 拥有算法内部缓存和可复用数学证据；Space 拥有当前视图结果生命周期、代际接纳与交互迟滞。
- 曲线/曲面预览只对满足已声明误差证据的视图裁剪候选负责；近似 Mesh 边界插值点不是精确数学交点。
- Execution、Coverage 和 Quality 是独立维度；数学未定义、空间域外、未搜索和预算/取消状态彼此区分。
- 本记录只接受 Space 侧设计原则；不变更代码、接口、Package 依赖或 Space blocked 状态。

### 11.2 Remaining shared Sampling contract questions

1. 3D 曲线、参数曲面和显式曲面的 typed request/result 如何分别表达参数窗口、空间采样域和固定来源 revision？
2. 如何在有限参数窗口中表达 `processed / outsideDefinitionDomain / knownUndefined / outsideSpatialDomain / notSearched / unresolved`，尤其是无界定义域逐步探索与多次穿越？
3. Execution、Coverage 和 Quality 的公共结果结构如何独立编码，使 cancellation/budget/failure 保留已知覆盖信息？
4. 哪些 evaluator/interval/derivative/continuity capability 可以提供可证明的 enclosure；Sampling 如何把能力不足降为 empiricalEstimate/unknown？
5. 曲线边界 crossing 与曲面 patch 包围/mesh clipping 的 3D 算法证据及资源预算如何表达？本决策明确预览不求精确解析曲面交线。
6. Sampling 的内部细分树、数学证据和缓存如何跨参数窗口/视图尺度安全复用；何时证据失效或需局部重采样？
7. Sampling 是否可消费 Geometry 提供的中立有限凸体；如是，最小 Geometry target 依赖边是什么？这项需 Geometry 与 Sampling 两方评审。

### 11.3 Independent mathematical design and verification work

以下工作不需要改变代码/API，也不依赖 Sampling 先完成 3D 契约，可作为纯数学规格/证明工作单独推进：

1. 从 `D,S,α,β` 推导透视与正交有限深度区间的无量纲条件、正向约束和退化域，给出不依赖产品默认值的符号推导。
2. 推导正交和透视投影在有限截锥/棱柱上的 Jacobian 范数上界；明确 norm、像素纵横比、主点、相机平面最小距离和数值舍入前提。
3. 构造有限探针无法证明连续误差的反例（隐藏尖峰、高频振荡），以及带 derivative/interval enclosure 时可以获得保守误差的充分条件。
4. 形式化参数窗口逐步探索状态与空间域前像关系；证明何种 enclosure 可安全标 `outsideSpatialDomain`，并为无界/周期/多次穿越示例给出 coverage 账本。
5. 为 convex polyhedron clipping 的近似 Mesh 输出界定屏幕 Hausdorff/偏差目标与真实交线语义的差别。

### 11.4 Implementation tasks that must wait for prerequisites

1. Space 相机快照到三维采样域的转换代码、相机交互触发的重采样，以及实窗缩放/平移/旋转验收。
2. Geometry 公共凸域类型或 Sampling → Geometry 依赖变更，直至两模块完成接口评审。
3. Sampling 的 3D 曲线/曲面请求、Coverage/Quality 类型、参数窗口渐进探索、边界 clipping、内部缓存和局部重采样实现，直至共享团队评审并发布契约。
4. Space 当前局部采样器到共享 Sampling 的迁移；此前置条件满足前维持现有 blocked 状态，不复制算法、不绕行公共契约。

## 12. Upstream Sampling handoff

以下是供并行 Sampling 研究工作流使用的依赖清单；仅要求评估/设计该共享契约，不授权在本 Space 任务中实现：

1. 3D curve/parametric-surface/explicit-surface request 必须分别承载有限参数窗口 `W`、有限空间域 `V`、固定来源与投影转换后可消费的数学误差要求；无界参数域支持有限窗口逐步探索，窗口外保留 `notSearched`。
2. Result 将 `Execution`、`Coverage`、`Quality` 分开；预算、取消、unsupported 和执行失败都不能抹去已完成覆盖或剩余参数区域。
3. Coverage 能区分定义域外、evaluator 已知 undefined、证明位于空间域外、未搜索和已搜索但 unresolved；无保守包络时不把端点外推成整个 patch 在域外。
4. 曲线边界 crossing、曲面 patch 分类与可视 Mesh 裁剪需保留参数来源/覆盖证据；预览不要求解析曲面交线，裁剪插值点不得是 exact intersection。无限域中重复穿越的对象不得宣称完整参数覆盖。
5. Quality 支持 `mathematicallyBounded`、`empiricalEstimate` 和 `unknown`。有限采样/中点偏差不能独自证明连续几何全局误差；Sampling 接收由 Space 视图适配转换的冻结数学度量，而不接收相机/Canvas/SceneKit/UI 对象。
6. Sampling 拥有内部细分缓存、局部重采样和可复用数学证据的校验/失效策略；budget/cancellation 结果保留参数 Coverage。若 request 需有限凸体值，Geometry 类型及 Sampling → Geometry 依赖仍需两方独立评审。

纯数学研究可在 SpaceFeature 仍 blocked 时独立推进：推导 `D,S,α,β` 深度条件与投影 Jacobian 界；构造隐藏尖峰/高频振荡反例；形式化无界参数窗口逐步探索和 mesh clipping 误差语义。它不自动解除任何 Package 接口或实现阻塞。

本记录是已接受的 Space 侧长期设计决定。对 Geometry 类型、Sampling API/依赖/缓存协议等上游公共契约，只登记待审问题，不作为已批准设计，不同步到这些 Package 的权威文档。Space `Design.md` 已同步本模块职责内的接受决定；Space `Status.md` 继续记录真实 blocked 能力。SpaceFeature 保持 blocked，直至共享 3D Sampling 请求、覆盖/质量能力和相关 Geometry 依赖完成各自评审并可接入。

## References

- [SpaceFeature Design](../02-Packages/SpaceFeature/Design.md)
- [SpaceFeature Status](../02-Packages/SpaceFeature/Status.md)
- [Canvas Design](../02-Packages/Canvas/Design.md)
- [Sampling Design](../02-Packages/Sampling/Design.md)
- [Geometry Design](../02-Packages/Geometry/Design.md)
- [Package and Target Dependencies](../01-Architecture/Package-and-Target-Dependencies.md)
- [Architecture Decision Status](Architecture-Decision-Status.md)
