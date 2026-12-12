# 能力注入与Feature边界

状态：DRAFT；公开行为先行，具体Swift协议与数据形状待相应包详细设计。这里不增加新的Package。

## 1. Sampling向外要求什么

Sampling按策略实际需求声明三个独立能力端口，不能要求每个提供者实现一个全能计算服务。

| 端口 | 输入语义 | 输出语义 | 缺少能力时 |
|---|---|---|---|
| 数值求值 | MathSemantics表达式、符号绑定、精度要求及取消条件 | 点值/近似说明/未定义/不支持/失败 | 需要该能力的策略不可执行 |
| 定义域分析 | 表达式、指定数学域、分析目的 | 已知限制、奇异候选、条件、unknown及证据 | 策略明确支持无分析运行时才允许继续，并保留限制 |
| 符号辅助 | 指定变换或分析任务、表达式与假设 | 变换值及条件/证明强度或不支持 | 不自动以另一个任务结果假装完成 |

端口契约和与采样相关的请求目的归Sampling；表达式语义归MathSemantics；算法实现归计算能力。不可用、unknown、分析发现无解/空域是不同状态。不能用空数组表示三种含义。

## 2. 谁负责注入

App或Feature内部的集成target同时看见Sampling的端口和计算包的公开接口，负责映射输入输出。Sampling本身不导入SymbolicComputation/NumericalComputation。

```text
App / Feature integration
  ├─ 实现Sampling声明的数值端口 → NumericalComputation公开操作
  ├─ 实现定义域/符号端口 → 已选计算提供者的公开操作
  └─ 把所需端口提供给Sampling会话或单次请求
```

提供者能力、配置和语义假设随任务固定。任务进行中更换提供者，需要重新检查结果依据，而不是令旧结果悄然代表新方法。取消请求传递下去，但最终消费者仍执行目标适用性检查。

以下只是接线示例：

```text
ports = integration.adaptSelectedProviders(requiredBy: strategy)
if ports.missingRequiredCapability:
    return unsupportedStrategy
candidate = sampling.request(source, domain, purpose, ports)
if candidate.failed:
    return explicitDiagnostic
decision = consumer.evaluate(candidate.basis, candidate.quality, target)
documentCoordination.acceptIfStillApplicable(candidate, target, decision)
```

适配器不能丢掉条件、把估计当保证，或把未知域转为无奇异点。后续测试应提供有/无分析器、有条件数值、取消、预算不足等组合，证明只有声明支持的策略可执行。

## 3. Feature的职责

PlaneFeature、SpaceFeature、AudioFeature、ModelingFeature、DataFeature 及 NotebookUI 的宿主负责用户用例、目标政策与交互组合；Notebook 本身是纯内容后端。允许高层显式组合多个领域包；不允许借此拥有第二套数学定义或直接调用内部实现。

| 用户动作 | Feature负责 | 核心负责 |
|---|---|---|
| 创建圆 | 选择工具、确认引用角色、合并对象/展示创建用例 | Geometry定义检查；Document原子提交 |
| 拖动点 | 屏幕到数学空间映射、候选编辑动作 | Document有效状态；Geometry领域判断 |
| 修改颜色 | 请求某展示实例样式变更 | Canvas定义配置含义；Document提交值 |
| 求导 | 读取源、确定符号和条件、展示/接受结果 | Formula解释；SymbolicComputation执行 |
| 保存 | 发起保存及选择目标 | Document快照；Persistence编码与发布 |

Feature不得修改Expr内部缓冲、Geometry算法状态、Document存储容器或Canvas GPU缓存。公开入口不够时先补接口与消费案例，不能将internal改成public作为捷径。

## 4. Document防膨胀规则

Document内部区分纯Model与Session/Transaction/History及最低必要的一致性协调。包内Model不导入会话运行时。它理解对象记录、不可变载荷和提交规则，不理解圆、Cell、公式布局、Mesh、模型权重或导出格式。

领域校验由owner提供，作用于固定候选；结果选择政策由目标owner定义。Document只协调其检查和状态发布的一致性，不决定曲面采样质量或CAS证明等级。D03 已通过真实 reopen 与 macOS/Linux publication validation，将 known-active runtime 的 immutable typed-value 方向推进到纵切验证；Canvas/Notebook 的具体 host bridge 能力仍按各自消费者证据和[决策状态表](../03-Validation/Architecture-Decision-Status.md)判断。

## 5. Canvas防膨胀规则

Canvas 已细化为独立前端显示包，接收宿主适配的只读场景，内部区分模型、显示投影/命中与平台绘制。它不导入 Document、Geometry、Sampling 或数学计算包，不主动启动后端算法。宿主适配器负责消费后端结果。精确测量不能从像素或过期命中缓存推断。详见[Canvas详细设计](../02-Packages/Canvas/Design.md)。

## 6. 无环之外仍需检查

包图无环只证明声明结构；还需检查实际target依赖、公开签名引用的类型、传递依赖、静态全局对象和构建脚本。测试可使用内部访问验证实现，但产品代码不能通过测试专用入口绕过模块边界。

## 7. Feature 内静态 Integration 组合候选

未决架构决策的阶段和下一道门槛见[架构决策状态表](../03-Validation/Architecture-Decision-Status.md)，本文不重复维护 D01–D06 状态。

当前各 Feature 允许依赖多个领域能力，若每个调用处都手工适配，转换逻辑会散入用例。候选做法是在高扇出 Feature Package 内建立可由 `Package.swift` 执行的 target 围栏。Plane 首选验证 `PlaneFeatureCore` 与 `PlaneFeatureIntegration`：Core 放用例状态和能力契约，并可逐项依赖用例签名真正需要的 provider-owned 窄 model/contract target；Integration 依赖 Core、Document runtime 与实际所需的数学/计算/显示 implementation targets，构造静态 `PlaneCapabilities` 并转换窄 Port。Core 不为消除 import 而复制 Geometry、Formula 或 Document 的影子 DTO。

```text
PlaneFeatureIntegration
  ├─ depends on PlaneFeatureCore and selected provider targets
  ├─ owns explicit PlaneCapabilities fields and provider adapters
  └─ supplies narrow Document capabilities to Plane use cases

PlaneFeatureCore
  ├─ consumes PlaneCapabilities
  └─ may import narrow provider contracts, but not provider implementations
```

`PlaneCapabilities` 属于 PlaneFeature 私有组合模型，不是所有产品共同依赖的 Services、Shared 或 AppContainer。SwiftPM target 必须只声明需要的 providers，使 Core 的越界 import 在编译时失败；Integration 不得依赖 Core 的实现细节。适配仅搬运单位、类型和 basis 语义，不得丢失误差、unsupported、取消或资源寿命证据。若只有一个调用点，先用局部适配；只有重复映射或组合测试需要时才建立 integration target。竖切实验中测量字段聚合是否减少 Feature 主逻辑复杂度和 target/adapter 成本，再决定是否推广到 Space/Audio/Modeling/Data。
