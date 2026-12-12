# 首批评审与后续任务

本页后续内容保留首批评审记录；D01–D06 的现行阶段只以[架构决策状态表](../03-Validation/Architecture-Decision-Status.md)为准。下文的 15 包、三份详细草案和首批检查数量均指当时快照，不代表当前 26 包清单。

## 现行：从接口稿到实现证据的门禁

现阶段从扩充接口转为验证关键边界。2026-10-14 已完成两个受限源码纵切：Sampling 的显式/参数/极坐标/分段请求进入 Plane→Canvas；SymbolicComputation 通过 MathSemantics 处理 Formula 接受的表达式，并由 macOS App 提供用户触发的一阶导数候选。测试与未覆盖范围见[集成报告](../03-Validation/Sampling-and-CAS-Integration-2026-10-14.md)。下列历史门禁仍约束更广的产品纵切；不能把两项首阶段实现扩展解释为所有 26 个包或完整产品工作流已完成。

1. **统一状态来源。** D01–D06 唯一状态表位于[架构决策状态表](../03-Validation/Architecture-Decision-Status.md)；每条其他设计只记录技术语义和证据链接。
2. **验证稳定身份组合。** [Identity SwiftPM 原型](../05-Prototypes/document-identity-prototype/README.md)保留 typed ID、archive/undo 的早期证据，但其中镜像引用表不作为现行关系权威。[基础契约原型](../05-Prototypes/document-foundation-prototype/README.md)已进一步用 Geometry/Notebook 载荷验证 owner locator、领域引用提取与跨分区 copy rewrite；下一门禁是真实领域类型和 Plane/Persistence 纵切。
3. **比较 Document runtime 表示。** [bytes-based 候选 A](../05-Prototypes/document-partition-prototype/README.md)和 [value-based 候选 B](../05-Prototypes/document-foundation-prototype/README.md)均已形成隔离实验；B 的单次 release 微基准只用于确认编解码成本方向。下一轮用真实类型比较单点编辑、snapshot 并存、archive、内存和六平台，不预设胜者。
4. **把 Feature 组合边界交给 SwiftPM 检查。** 在真实 Plane 源码出现时，以 `PlaneFeatureCore` 和 `PlaneFeatureIntegration` 的 target 依赖边界作首个实验：Core 面向自己的 capability/use-case contracts，并只逐项导入必要的 provider-owned 窄 model/contract products；Integration 才连接 runtime/algorithm 实现。`Package.swift` 必须阻止 Core 直接 import GeometryAlgorithms、Numerical runtime、Sampling runtime 等具体实现，同时避免重新发明影子 DTO；只在高扇出 Feature 使用。
5. **从既有规格挑选架构门禁。** 暂停增加通用行为案例，先从现有 Document/关系契约选择约 20–40 项，覆盖三条真实纵切及错误/迟到顺序。先运行可编译契约与 target 依赖测试；真实数学、交互、平台和性能分别保留证据标签。
6. **运行三条真实纵切并同步契约文档。** A：MathSemantics→Geometry→Document→Plane；B：Document→Persistence→Reopen；C：NumericalComputation→Sampling→结果接纳。每条必须使用真实包类型与消费者。进入实现的包才建立短小 authoritative `Contract.md`；当前设计的论证进入 `Rationale.md`，历史轮次进入 `History.md`。暂不为 26 包批量拆文档。

跨包 basis/quality/partial/cancelled/unknown 等词采用[架构边界](Project-Family-and-Boundaries.md)中的共享解释；各 Package 保持自己的 Result 类型。Document 的 DocumentID/EntityID/DisplayInstanceID、Notebook 的 BlockID 只给稳定跨接口身份使用，session token 与临时索引保持局部。26 项仍是逻辑 Package 候选，不等于需要建立 26 个独立 SwiftPM 包。

验收结果必须分层记录：本地原型通过、单条纵切通过、包/平台通过、产品交互通过各自独立。已有 26 份设计文档与 90 项 Document 行为规格不能代替上述实现证据；架构门禁精选项与其余设计规格分开追踪。

## 已完成的设计整理

保留 15 个产品 Package，新增 MathSemantics、Formula、Geometry 三份详细接口草案。每份说明所有权、输入输出、失败语义、消费者责任、内部隔离、扩展要求及首个可委托任务。其余十二包仅完成总体边界规划，不能交给开发模型按“接口已冻结”直接实现。

首批交叉评审已修正以下问题：

- Formula 与 Geometry 分别依赖 MathSemantics，不形成串联依赖。
- 圆心—经过点圆只保存引用，半径派生；MathSemantics 示例改用自由点坐标，避免错误引入独立半径事实。
- Geometry 不将 Document 与 Canvas 称作共同业务根包；Feature 组织用例，Document 协调状态，Canvas 处理展示。
- 自由符号可结构合法而尚无数值赋值；公式解释不强迫所有输入立即可数值求解。
- Canvas 展示配置可持久化，派生缓存可重建；只有一个已提交状态权威。
- 设计未决不是正式数学状态；重合圆的领域规则要先决定，不能以“未决”冒充实现结果。

## 进入 Document 前的补充顺序

完整产品定位补充后，先形成[七方向产品能力覆盖图](Product-Capability-Coverage.md)，及[引用、派生、副本和快照关系契约](Cross-Feature-Object-Relations.md)，两份草案现已形成。下一步，用“双视图圆”与“同一函数用于图形、笔记和声音”共同检验下列 Document 契约；不直接从几何场景推导通用文档模型。

## 随后：Document 的两项核心契约

### 一次一致读取

读取结果应能解析对象身份、不可变领域定义、同一快照下的引用、展示/内容分区，以及当前已提交或有效候选状态的依据。取得读取视图之后发生修改，不得污染原视图的任何后续解析。

具体 payload 与分区机制仍须实验：Document 不能导入全部领域包，也不能靠可变 Any 字典放弃类型和一致性约束。领域内容校验由其 owner 提供，Document 不要求所有下游对象都能成功求值才准提交。

### 结果针对目标取得资格

目标声明服务对象/展示实例、操作目的、输入依据和质量要求。先判定结果是否适用，再按目标规则决定是否替换现有结果。不能用全局 isCurrent 或最后完成者获胜。

状态发布与不相容旧结果失去资格必须一致可观察。初期可以保守拒绝旧任务；将来证明等价后复用不能恢复已取消的候选状态。至少区分数学依据和每个视图的展示依据。

## 首个贯通接线样例

下列是行为顺序，不是已存在的 API：

1. PlaneFeature 从同一编辑上下文取得 A、B 的稳定引用，调用 `geo.circle` 生成 C 的定义候选。
2. Geometry 校验结构和角色；Feature 将 C 与两个展示实例组成候选事务，Document 原子提交。
3. 求值调用者从一个固定读取视图解析 C→A/B，接收 Geometry 的值或领域诊断；该结果仍不是文档定义。
4. Canvas 为两个视图分别产生投影请求，分别附带数学与本视图依据。完成顺序不影响共享数学状态。
5. 拖动 B 经 Feature 形成新候选，Document 发布有效状态时同步撤销不适用结果的资格。C 的构造引用保持不变。
6. 取消恢复已提交状态；产生实际提交变更才形成一次撤销记录。保存读取已提交快照，同一目标串行发布并回报确切提交版本。

Formula 接入这一用例时，Feature 先接收解释结果及来源映射，再调用几何入口。若坐标以公式为权威来源，语义表达式就是派生值；若坐标直接由几何定义拥有，公式编辑只是其编辑投影。必须在具体用例中选择一种政策，禁止两份可独立修改的事实。

## 必须先解决的缺口

| 问题 | 涉及包 | 进入实现前的证据 |
|---|---|---|
| 任意距离包含根式，当前精确值首期范围不足 | MathSemantics、Geometry、NumericalComputation | 非有理距离样例、表示与近似政策、消费者处理方式；不把有理样例通过当作任意拖动通过 |
| D01：调用方稳定引用怎样进入几何定义 | Geometry、Document | 历史门槛；当前原型证据与剩余 Plane 纵切门槛见决策状态表 |
| D02：公式源结构与语义派生权威 | Formula、各用例 | 公式编辑/几何属性编辑各一个完整来源与回写案例 |
| D03：不可变领域载荷及内容分区 | Document、Canvas、Notebook | 已有真实纵切验证；范围与后续 freeze review 门槛见决策状态表 |
| D04：未知载荷和版本兼容 | 领域 owner、Persistence | 保留、拒绝修改、重存与降级规则；不声称保留即理解 |
| D05：重合与删除行为 | Geometry、PlaneFeature、Document | 第27轮 Geometry 已提出退化零半径圆候选，仍须接口和产品验收；删除后保留失效引用政策须接线验证 |
| D06：采样需求和能力端口 | Sampling、计算包 | 最小真实消费者与 benchmark；不提前冻结完整 request/result |

## 开发模型交接要求

每次只委托一个明确的包内片段；输入是本包设计、上游契约、一个消费者与失败样例。输出必须含公开接口变更、允许依赖、验收结果和仍未验证的部分。签名实验暴露冲突时回到契约修订，不自行扩大 Shared、创建新包或穿透 internal。

后续每包文档沿用同一最小结构：职责与非职责；源状态权威；公开入口输入/输出/错误；消费者处理；内部依赖；扩展方式；生命周期与兼容；支持矩阵；失败验收；未决项与首个任务。

## 本轮验证范围

检查对象仅为文件、链接和声明依赖图：15 个唯一包名；每条依赖指向已有包；声明图无环；三份详细文档存在；本目录 Markdown 相对链接目标存在。检查记录见 `validation.json`。

这些检查不证明真实 target 闭包、Swift 签名可编译、数学正确性、异步一致性、旧格式兼容或产品交互。后续先以可控完成顺序的假求值器执行行为规格，再独立验证真实数学、投影和交互。

## 第三步进度补充

[Document 详细设计](../02-Packages/Document/Design.md)已形成，新增 12 项未执行的验收规格，并承接关系契约 R01–R14。当前详细包文档为 4 份，其他 11 包仍待逐项细化。此前本页“下一步”描述是首批推进顺序，不代表 Document 尚未起草；接口实验和实现验证仍未进行。
