# Notebook 详细设计

状态：**DRAFT / 2026-11-06 当前基线还包括每页通用的 NotebookCanvas 对象集合、统一空间变换、多对象选择变换与笔迹局部圆形擦除。App 已有 Audio library 与 embedded media 的 host 存储，以及通过注入 resolver 接收 Plane typed function inputs 的 adapter；当前 composition 尚未连接真实 Document entity store。DocumentHistory 暴露 live current/undo/redo 内容供宿主构造本会话资源保留集合，但跨工作区/持久化历史的完整索引、通用 Document/domain 事务、崩溃持久性及识别模型仍未完成。** 本包只拥有工作空间数据后端，NotebookUI 是独立前端。

当前实现状态见[Status.md](Status.md)，实施与验证证据见[Development.md](Development.md)。

### Product reference study (2026-11-06)

The current reference set is [GeoGebra Notes](https://www.geogebra.org/notes), its [Notes capability overview](https://help.geogebra.org/hc/en-us/articles/10449195076893-Notes), and the [Learn Notes tutorial](https://www.geogebra.org/m/fp7bctpr). The published overview groups the product around writing/annotation, media, text/table/equations, mind maps/diagrams, embedded calculator apps, multiple pages, background rulings, object selection/style/size, and basic shapes. The tutorial outline separates toolbar, canvas, page overview, saving/opening and specific content workflows. This informed the type coverage and separation of page content from UI/viewport decisions here; it is a capability and workflow reference only. No GeoGebra assets, source or layout have been copied. The reference pages do not specify eMathica's persistence or semantic ownership, so those remain governed by the local Document/Formula/module contracts.

## 0. 当前实现基线（优先于下方历史方案）

任务目标明确 Notebook 是综合工作空间与模块容器，因此本节定义当前实现方向。下方第 1–13 节保留此前内容中心设计的历史决策与约束；其中只要与本节冲突的“只拥有平坦块内容”“不拥有工作空间/codec”等结论，均不再描述当前公开 API。Formula block 内容仍然是有效的内容首片，但不再是 Notebook 的完整边界。

- Notebook 拥有 `NotebookWorkspace`、`NotebookPage`、`NotebookModuleInstance`、对象/资源引用、显式依赖、可选布局元数据、模块配置和原始手写样本值。它不实现布局引擎或任何计算器的计算。嵌入计算器窗口的页面位置、尺寸、旋转和层级只由对应 `NotebookCanvasObject` 的 transform/z-index 决定；`NotebookModuleInstance.layout` 当前只做验证、往返保存和复制保留，没有代码解释为页面几何，不得当作第二份窗口几何状态使用。
- 每个 `NotebookPage` 拥有一个 `NotebookCanvas`。所有画布对象共用稳定对象 ID、单位正方形局部坐标到页面坐标的缩放/旋转/平移、z-index 和可选 group ID；更大的 z-index 表示更高的视觉层，同值对象的绘制顺序由宿主决定。payload 可为 text、Formula、styled handwriting、基础 shape、media resource、embedded calculator instance reference、table 或 mind map。页面背景与网格也由该值拥有。Canvas 返回不可变候选，支持传入 ID 集合或已有 group ID 的统一多对象变换/删除；handwriting 支持显式 stroke ID 集合或 stroke group 的变换/删除。嵌入窗口引用的实例必须与模块实例放置在同一页面；跨页移动模块时，所有引用其身份的窗口值一起移动并保留对象 ID 与空间状态，同页重排不移动窗口。删除模块时，其嵌入窗口随之删除，并返回资源引用清理候选；Document 历史与宿主全域引用盘点决定资源是否可实际释放。Canvas 不处理手势、渲染或计算；Formula 和各计算器仍保有各自语义权威。
- 操作返回不可变候选值；DocumentRuntime 的 `DocumentHistory` 拥有提交 revision 与撤销/重做。Notebook 不依赖 DocumentRuntime；宿主使用 `DocumentHistory<NotebookWorkspace>` 管理提交、revision、撤销与重做。App 的 `AudioNotebookPersistenceCoordinator` 先写不可变 Audio 版本，再以准确的 Notebook 基础快照替换作为可见提交点；它也把 undo/redo 候选写成新的 Notebook revision。此路径只覆盖单个 Audio library 更新，不提供通用 Document 分区事务、跨进程 CAS 或 fsync durable save。
- `NotebookWorkspaceChangeSet` 为同一 Notebook 的候选快照生成稳定 ID 差异；`NotebookDependencyRouter` 接收宿主提供的源修订变化，仅路由 `.followSource` 边；`NotebookDependencyEventHub` 提供有界的按 consumer 事件流，溢出时要求 resync 并在显式确认后恢复。它们不运行领域计算、不自动观察领域源，也不替 pinned source 保存源字节。
- `NotebookModuleCatalog` 是宿主为会话/操作提供的固定目录，不是全局注册中心。Notebook 只能经适配器公开契约创建、校验、加载、释放、观察外部模块实例；除逐实例调用外，catalog 也按页面保存顺序提供批量加载/释放和带显式保留策略的页面 transition；它不改变可见 UI 页，也不持有跨转场缓存策略。加载要求宿主对保存的 Document entity 与资源引用逐一返回解析结果，缺失、未知或不完整的资源恢复为 unavailable。共享引用复制必须经 catalog 检查 `.sharedReferenceCopy`；领域对象独立复制仍由声明 `.independentCopy` 的适配器产生。Notebook 包不内置计算器 adapter；eMathica App 提供 Plane viewport/document-reference adapter、Audio library resource adapter 及实现公开 `NotebookMediaResourceProvider` 契约的 embedded media 字节 store；Notebook 同时定义 `NotebookMediaLinkProvider`，让平台宿主以 opaque reference 保存链接并通过临时 lease 处理外部权限。App host 提供基于 Foundation bookmark/security-scoped lease 的 file store 与 opaque webpage URL store；访问 picker、媒体解码/呈现仍归未来平台宿主，前端通过 capability injection 取得 provider。Plane adapter 接受 host 返回的 `PlaneFunctionDownstreamInput` 并只在运行时会话保留。App 已有由 `PlaneRealtimePlotModel` 持有、使用 `PlaneFunctionDefinitionHost` 的实时 Plane authoring host；但其 `AuthoringObjectIdentity` 与会话内 `DocumentHistory<FunctionDefinition?>` 不是持久的 `DocumentModel.EntityID` 映射或权威 entity store。Notebook loaded input 已通过 App-owned `PlaneNotebookEmbeddedSamplingSession` 接入 PlaneFeature 的 `PlaneLiveFunctionSamplingCoordinator`，由宿主提供当前采样策略与 evaluator capability；生产 Document resolver 仍未连接。Data/Space adapter 仍未实现。
- `NotebookWorkspaceArchive` version 2 contains the page-owned canvas contract; its decoder accepts version 1 and migrates pages whose canvas field is absent to an empty canvas. Earlier development archives that already wrote canvas values under version 1 remain readable and retain those values. Encoding always emits version 2; `NotebookWorkspaceFileStore.load` does not rewrite the file, so a migrated value is published as version 2 on the next normal committed save. Versions outside 1 and 2 fail explicitly. `NotebookContentArchive` and `NotebookHandwritingArchive` remain bounded version-1 value codecs. FormulaBasis is a Formula runtime basis and is not persisted; reload creates a fresh basis. `NotebookWorkspaceFileStore` provides host-directed local snapshot creation/replacement/read/copy/delete; `.replaceExact(expectedSnapshot:)` requires the complete disk snapshot to match its base before atomic replacement. Mutating adapter operations coordinate through a persistent local BSD `flock` sidecar across independent store instances/processes targeting the same path. This is advisory coordination and does not cover direct writes that bypass the adapter or guarantee semantics on every filesystem. Writes provide atomic visibility but no fsync durability. The file store does not choose sandbox/security-scope policy or replace general multi-partition Document transactions.
- 手写识别仅提供 stroke 样本、请求/状态/候选值、异步 Provider 契约、明确的 unavailable Provider，以及绑定同一 candidate ID 的确认来源值。当前没有模型；候选必须经使用者确认后再交给 Formula/Expr 接入路径，Notebook 不解析或提交候选表达式。
- 结构化 API 目前覆盖页面、模块实例、依赖、配置及顺序的候选编辑，支持未来 AI 调用这些 API 的方向；当前没有 AI Agent、操作日志或富文本编辑器。

实现位置为 `Sources/Notebook/NotebookWorkspace.swift`、`NotebookModuleCatalog.swift`、`NotebookWorkspaceArchive.swift`、`NotebookWorkspaceFileStore.swift` 和 `NotebookHandwriting.swift`。自动化覆盖位置为 `Tests/NotebookTests/`。逐个接口、调用语义、错误、测试与未实现项见 [NOTEBOOK-FRONTEND-API.md](NOTEBOOK-FRONTEND-API.md)。

D04 阶段与下一道门槛见[架构决策状态表](../../03-Validation/Architecture-Decision-Status.md)。

## 1. 职责与依赖修订

Notebook 拥有笔记的内容结构、块身份、顺序、文本/公式内容、嵌入关联及其纯编辑变换。它接收一个一致内容值，返回候选内容、变化摘要、引用/资源清单和诊断，不持有可写文档全局状态。

唯一允许的产品依赖为 DocumentModel 和 Formula.Notation 等公开后端产品。不依赖 Canvas、FormulaUI、ProductUI、SymbolicComputation、NumericalComputation、Geometry、Export 或平台 UI。原候选中将 Notebook 内容与 Feature/UI 合并的方案由本文替代。

Document 管理事务、文档身份和历史；Notebook 管理块内容含义。NotebookUI 将负责页面布局、编辑交互和嵌入展示；计算由宿主组合调用领域包。没有“运行任意 Cell”总线，不把所有领域塞进 Notebook。

## 2. 状态与身份

| 内容 | 权威与规则 |
|---|---|
| Notebook 内容值 | 不可变有序块结构，存入 Document typed 分区 |
| Block ID | 笔记内容作用域内稳定；移动保留，复制产生新身份，不等于 Entity ID |
| 文本/公式块 | 拥有作者文本/Formula值；解释或计算结果不是另一份可写源 |
| 对象嵌入块 | 引用文档对象；可携带不透明展示关联键，不 import Canvas 类型 |
| 固定内容块 | 指向被持久保留的制品/语义快照及必要来源，不只有历史版本号 |
| 选择、焦点、页码缓存、布局 | 前端/会话派生内容，不进入数学定义 |
| 作者展示意图 | 例如嵌入尺寸偏好可作为结构化配置保存；实际屏幕坐标/分页属前端 |

首期平坦块序列，允许块内部文本段和公式片段；复杂嵌套文档树、多人合并和自动执行顺序留后续真实需求。块位置基于稳定邻接锚点及内容依据，不以屏幕页码定位。

## 3. 五类公开入口

| 操作 | 输入 | 输出 | 失败与消费者责任 |
|---|---|---|---|
| `readContent` / `readBlock` | 冻结内容、块身份/范围 | 只读块及顺序、内容依据 | 缺失块明确返回，不去其他版本查找 |
| `validateContent` | 候选内容、同一状态的受限引用解析 | 结构/身份/角色诊断与未知覆盖 | 结构损坏拒绝；合法失联引用不等于损坏 |
| `proposeChange` | 基础内容、插入/移动/删除/替换意图和预期依据 | 新候选、位置映射、变化摘要 | stale、重复身份、非法片段或不支持操作原子拒绝 |
| `enumerateRelationsAndResources` | 固定内容 | 分类引用、必需资源、完整性说明 | 未知片段不能被当作没有引用/资源 |
| `prepareCopy` | 固定范围、复制政策及外部身份映射 | 新块候选、内部重映射和待满足的领域复制需求 | 不负责复制领域定义；闭包不完整不能声称独立副本 |

不内置保存/撤销/渲染入口。宿主把候选交 Document 会话；proposeChange 返回成功仅表示内容候选合法，不表示已经提交。

## 4. 文本、公式与源定义政策

文本保存结构化文字及必要的作者标记，不能把 HTML/Markdown 显示结果作为唯一作者源。首期格式范围须声明；剪贴板富文本转换由边界适配器报告损失，不能混入平台属性对象。

公式块使用 Formula 的不可变记法值。合法不完整公式可按用例保留并标记诊断；Notebook 不要求先能计算才允许保存。结构位置及解释依据由 Formula 契约约束。

公式产生可被其他功能引用的函数时，宿主必须建立明确作者政策：由公式作为定义源并派生语义，或将 Formula 作为既有函数的编辑投影。Notebook 不同时拥有第二个独立 Expr，也不根据块在上面/下面就自动建立变量作用域。

计算结果可由宿主作为固定结果、来源记录或持续派生对象插入；只有显式用例建立更新关系。删除或移动普通文本块不能触发未知的数学重算。

## 5. 嵌入的四种关系

- **引用**：两个块可指向同一对象，各有自身展示关联。删一个块不删源对象；源删除后保留块身份及缺失诊断。
- **持续派生**：块引用由其领域拥有的派生作品，生成定义与来源关系不放在 Notebook 通用块里重新解释。
- **复制**：复制块本身默认新 Block ID、保留源对象引用，操作名称明确为“复制块并共享来源”。要求独立对象副本时由宿主收集领域闭包并传入新对象映射，Notebook 只重写已知嵌入引用。
- **快照**：保存固定制品及必要素材，源变化不改内容；快照刷新是新内容操作，不原地改掉所有旧引用。

导航关联、嵌入关联和数学依赖分别枚举。笔记互相导航可以成环，但不能无限递归展开；前端需展开预算/占位策略，Notebook 不把导航环当求值环删掉。

跨文档 live 链接不是首期支持。跨文档复制要求宿主提供目标文档作用域及完整引用映射，不能直接复制源文档 EntityID 后碰巧绑定同名对象。

## 6. 编辑、组合事务与未知内容

插入/移动定位到同一基础内容中的邻接锚点。锚点已失效时返回冲突，不静默追加末尾。移动保留 Block ID；删除只改变所选内容，是否清理独占展示配置由宿主用例决定，不能擅自删除共享对象或资源。

插入嵌入块和创建展示实例/领域对象必须在一个 Document 事务内验证并提交。任一分区失败不发布“半个嵌入”。宿主可以预分配身份，但未提交对象不得对外冒充已存在。

未知块载荷可按 D04 保存为有界不透明内容。只有已知外壳保证不涉及内部身份语义时才允许原块移动；复制、内部编辑和独立重写必须有领域能力。无法枚举的引用/资源报告 incomplete，不能承诺安全删除源或完整导出。

本包不维护独立撤销栈。宿主局部编辑预览和 Document 历史负责撤销；内容变换 noChange 不产生历史。长任务返回的结果需再查原块和源依据，块已删除不能因结果迟到被重建。

## 7. 未来领域嵌入接口

| 领域 | Notebook保存/输出 | 外部能力负责 |
|---|---|---|
| 平面/空间 | 对象引用、实例关联、作者说明 | Geometry/采样结果、Canvas显示及工具交互 |
| 音频 | 声音作品引用或固定音频制品、显示偏好 | 合成、播放、波形前端；块出现不自动播放 |
| 建模 | 模型引用/固定模型素材及来源 | 拓扑、重建、模型预览与编辑工具 |
| 数据实验 | 数据/实验引用或固定结果内容 | 训练/统计、列含义、图表呈现；Notebook不猜数组语义 |
| 识别 | 用户接受的公式/文本及来源关联 | 批次识别与确认，迟到候选不能覆盖作者块 |
| 导出 | 有序块、明确关系模式和资源清单 | 格式转换、可编辑性与损失报告 |

这些类型通过有限嵌入描述和领域引用接入，而不是把音频缓冲、Mesh内部结构、模型权重塞进中央 Cell 枚举。新的嵌入内容需要版本、关系/资源枚举与拒绝规则；显示支持不足可以显示诊断，但不能丢弃作者载荷。

## 8. 内容后端与前端的消费合同

NotebookUI（已有草案，未实现）可依赖 Notebook、FormulaUI、Canvas 和宿主交互能力；具体允许依赖见该包设计。Notebook 本身不依赖这些前端包。

前端接收只读内容，输出带内容依据的编辑意图。宿主解析意图后调用 proposeChange 并组织 Document 事务，再回传接受内容/拒绝诊断；前端不直接改块容器。

```text
view = document.read(effective)
content = notebookAdapter.readPartition(view)
proposal = notebook.proposeChange(content, insertReference(sourceRef, anchor))
displayProposal = host.prepareDisplayAssociation(sourceRef)
transaction.preview(proposal + displayProposal)
transaction.commit()
```

Export适配器读取固定内容序列，按每个块的关系模式取得领域内容；导航标题、缩略图或旧缓存不能替代真实源。Persistence codec只编码作者值和资源，不保存排版或运行任务。

## 9. 生命周期、扩展及迁移

所有结果都是不可变值；引用解析绑定同一读取视图。旧内容在新编辑发生后仍可按原顺序读取，不能内部回查最新状态。内容缓存不得改变块身份或引用。

扩展内容种类需说明结构、作者权威、编辑原子性、关系/资源枚举、复制重写、未知版本及前端/导出处理。不能只注册渲染器就宣称内容完整支持。

旧 NotebookCore 和 sidecar 仅作内容案例，不能继承并行双写为新保存架构。迁移必须经领域codec和原子恢复，不从截图或旧渲染树恢复定义。

## 10. 验收规格（全部 NOT_RUN）

| ID | 场景 | 断言 |
|---|---|---|
| B01 | 两块引用同一对象 | 源身份相同，显示关联可不同 |
| B02 | 移动/删除块 | 移动保留身份，删除不删源 |
| B03 | 源删除后保存重开 | 块和引用保留，明确缺失诊断 |
| B04 | 过期插入锚点 | 冲突拒绝，不追加末尾 |
| B05 | 嵌入块及展示联合提交失败 | 无部分作者状态 |
| B06 | 不完整公式保存 | 结构合法则按政策保存，不要求可求值 |
| B07 | 普通复制与独立复制 | 新块共享引用与闭包复制明确区分 |
| B08 | 未知块复制/资源枚举 | 不支持或不完整，不隐瞒引用 |
| B09 | 旧读取及后台结果迟到 | 旧内容自洽，删除块不复活 |
| B10 | 来源导航环 | 不当成数学求值环；展开受控 |
| B11 | 音频/模型/数据嵌入 | 后端无播放器、网格算法、统计或显示类型 |
| B12 | 导出遍历 | 顺序/关系模式保留，不以缩略图替代作者内容 |
| B13 | 跨文档复制 | 必需映射缺失时拒绝，不误绑身份 |
| B14 | 依赖与公共签名 | 仅DocumentModel/Formula后端，无Canvas、UI、计算包 |

先验证Text/Formula/对象引用的不可变模型与变换，再用假Document及显示关联适配器验证联合事务，最后接真实前端。模拟通过不证明真实输入/排版或领域计算正确。

## 11. 未决及后续

typed分区和块schema、文本标记范围、嵌入描述/展示键的编码、未知内容可移动条件需编译与往返实验。首期不实现协作、跨文档持续链接或自动Cell求值系统。

第 9 轮之后 NotebookUI 已形成独立前端草案；原先的“下一轮”顺序是历史记录。本包的内容契约、codec往返、跨领域嵌入及真实前端交互仍需验证。

## 12. 第46轮：块关系模式与权威输出

Notebook 的公开内容输出应让消费者对每个块回答：块自己拥有何种作者内容、它引用哪个外部对象或固定制品、来源变化是否应更新、哪些资源是保存必需、当前解析是否成功。`readContent/readBlock` 返回固定内容顺序和块身份，不读取最新 Document 补齐失联源。宿主若要呈现“当前函数 F”，必须用同一个一致读取解析 F 并另行取得领域结果；Notebook 不从 Formula 字符串或 Canvas 缩略图反推数学定义。

| 块内容/关系 | 作者权威 | 源变化或缺失时 | 输出给前端与存储的最低内容 |
|---|---|---|---|
| 作者文本/Formula | 块自身的文本/记法结构 | 不因其他对象变化自动改写；Formula 可合法不完整 | 原内容、结构诊断、块身份和顺序；计算解释另有依据 |
| 持续对象引用 | 领域对象定义在源分区；块拥有引用和展示偏好 | 跟随新有效状态；缺失保留原键和诊断 | 对象角色、稳定引用键、展示关联与解析状态 |
| 固定语义/媒体快照 | 捕获的实际内容与必要资源 | 不随原源改变；源删除仍可读固定内容 | 快照内容身份、用途、来源版本/说明、必需字节与资源清单 |
| 导航/来源说明 | 块关系或历史来源 | 不参与数学求值；导航可成环 | 关系角色及可恢复目标；不可冒充数学依赖 |

同一函数 F 可被 Plane、Notebook 块 N 和 AudioCreation 作品 S 引用：修改 F 不修改 N 的作者引用或 S 的音频映射，却让它们后续跟随求值重检；已固定试听或笔记快照仍属于旧版本。删除 N 只删嵌入，不删 F；删除 F 保留 N/S 的身份和失联引用，不按同名新函数重绑。Notebook 输出这些关系状态，但不计算函数或合成声音。

## 13. 变更、复制与未知内容的最小契约

`proposeChange` 以冻结内容、具名操作、块/邻接锚点及预期依据为输入，返回完整新内容、身份/位置映射、关系与资源变化摘要或拒绝。移动保留 Block ID；复制产生新 Block ID；删除仅移除该块及其专属内容，不擅自级联领域对象。锚点失效、重复键、无效 Formula 片段和不支持的未知块内部编辑均原子拒绝。Document 宿主一次提交 Notebook 内容、必要的新展示实例及被明确创建的领域对象，任一方失败不发布半份嵌入。

普通“复制块”继续引用原对象；“固定快照”需要捕获真实内容和资源；“独立复制对象及块”要求宿主从同一读取收集领域闭包、预分配身份并取得各领域的重写结果。Notebook 只重写自身已知嵌入引用与块内部身份，不猜测模型、音色或数据定义中的引用。闭包缺失、符号重写失败、未知块可能含引用时，独立复制失败；用户之后可以另行选择共享引用操作，不能在本次请求里自动降级成交付半份“独立”副本。

未知块具有可保留外壳与不透明载荷并不意味着可安全删除其源、复制内部结构或无损导出。`enumerateRelationsAndResources` 必须返回覆盖范围和完整性；空列表只有在已证明完整时才意味着没有关系。未知资源清单无法保留时，Persistence 应拒绝无损保存承诺；Notebook 不把未知载荷转成空文本以求继续编辑。

## 14. Formula、Recognition 与派生计算的接收

Notebook 作者公式可以保存合法的未完成 Formula；这是一份书写内容，不因此成为函数定义。若用户明确把某公式建立为可跨功能引用的函数，宿主需选择“书写为源、语义为派生”或“Formula 为既有函数编辑投影”的单一权威政策，并把必要符号声明、Expr/Condition 与块关系在一次 Document 事务中提交。Notebook 不自行解释 `f(x)=...`，也不维持另一份可写 Expr 与 Formula 自动双向同步。

Recognition 返回的候选须先由用户确认和更正，再经宿主提交到块。确认时可以把图片来源记录在块上，或固定原图为必需资源；旧识别任务之后晚到不能覆盖已提交 Formula。用户再次识别并要求替换块时，须核对块自请求以来是否变化；高置信候选也没有越过确认的写权限。

计算结果若插入笔记，要明确是持续引用领域对象、固定结果快照，还是一次性的说明文本。固定结果保留输入版本、方法/质量和实际字节；它不是可以重新求值的数学定义。插入/刷新是显式内容操作，不把后台结果回调当块写入命令。计算过期、领域不支持、渲染失败分别交给宿主与 NotebookUI 呈现，Notebook 后端不实施 CAS、Sampling、绘图、播放或训练。

## 15. 保存、导出与跨平台内容边界

原生保存从 Document 的已提交读取取得完整块顺序、块身份、作者文本/Formula、引用关系、展示偏好与固定快照的必需资源；活动输入法组合、屏幕页码、滚动位置和派生帧不混入。已提交块可以含合法失联引用；承诺自包含的固定图片、音频或模型字节缺失则不能报告完整保存成功。恢复后重建布局和运行结果，保留块身份、引用键及固定内容，撤销历史不要求跨重开。

Export 获取**完整内容序列**和每个块的关系/资源清单。格式能力需逐块报告文本、Formula 可编辑性、数学对象引用、音频/模型/数据嵌入、未知内容的保留或损失；不能截当前屏幕或用缩略图冒充原生数学内容。Word/PDF 等目标的页面布局由导出适配器处理，Notebook 后端不输出分页、字体度量或平台视图。若目标只支持静态图像，明确丢失交互/数学可编辑性，不把文件生成成功当无损作品恢复。

Notebook 的公共合同保持平台无关，前端接收只读块、顺序、展示偏好与结构化状态，输出编辑/导航意图；AudioFeature、ModelingFeature、DataFeature 等领域前端通过宿主受控嵌入，不让 Notebook 后端依赖这些前端包。跨文档 live 链接及任意 Cell 执行仍不在首期承诺内。

## 16. 第46轮行为规格（全部 NOT_RUN）

以下 B15–B32 补充 B01–B14。使用假 Document、领域解析器、快照资源和 Export 消费者验证内容关系；真实公式输入、显示与导出格式另行验证。

| ID | 初始状态与控制顺序 | 必须观察到 |
|---|---|---|
| B15 | 同一 F 被两个笔记块、Plane 和声音 S 引用，修改 F | 块/S 作者关系不改，跟随结果重检；固定快照保持旧版本 |
| B16 | 删除笔记块 N，另一个块仍引用 F | 只删除 N 与专属配置，不删除 F 或另一块 |
| B17 | 删除 F 后新建同名函数，保存重开 | 块保留旧键与失联诊断，不按名重绑 |
| B18 | 同一读取读块及其 F 引用，随后 F 提交新定义 | 旧读取仍自洽，新读取见新 F |
| B19 | 移动块、复制块、独立复制引用对象 | 前者保留块键；后两者给新块键，独立复制还需领域闭包重写 |
| B20 | 独立复制时音频 S 的外部函数引用无法重写 | 本次原子失败；用户另发共享引用意图才可继续，不称独立副本 |
| B21 | 插入嵌入块成功，但展示实例候选失败 | Document 无部分块/实例发布 |
| B22 | 旧锚点被删除后移动块 | stale 拒绝，不静默追加末尾 |
| B23 | 未知块关系摘要为空但覆盖不完整，尝试删除可能被引用源 | 返回影响未知，不把空清单当无依赖 |
| B24 | 未知块可保留但资源清单无法保证无损重存 | 加载与可保存能力分开；不静默丢资源 |
| B25 | Notebook 保存合法 incomplete Formula | 作者书写可恢复；不自动生成 Expr 或零填槽 |
| B26 | 公式被提升为跨功能函数，Expr 可解释但 Condition/声明提交失败 | 单一权威事务整体失败，不留下双写状态 |
| B27 | 识别候选确认后，旧高分任务迟到 | 已确认块不被覆盖；旧候选仅待审 |
| B28 | 后台计算完成时目标块已删除或来源已变 | 不自动重建块；结果按明确关系/目标重新检查 |
| B29 | 快照来源已删但固定音频字节仍在 | 快照可读且标原版本；不自动转为 live 引用 |
| B30 | 固定快照只保存历史版本号，实际资源已清除 | 捕获/保存失败，不宣称自包含 |
| B31 | 1000块仅10块在屏幕，要求整本导出 | Export 从完整有序内容读取，不只截可见块 |
| B32 | 包依赖与公共类型审计 | Notebook 仅依赖 Document/Formula 后端；无 Canvas、UI、计算或平台类型 |

所有新增规格未执行。假端只能验证内容与事务边界，不能证明真实排版、输入法、音频/模型嵌入或目标格式可编辑性。

## 17. 第64轮：领域宿主交给 Notebook 的最小内容描述

本轮只细化 Notebook 的内容后端。新增音频、模型、数据或未来计算器的嵌入，不要求 Notebook import 其领域包或建立“所有领域对象”的中央枚举；理解源领域的宿主适配器先从同一次 Document 一致读取固定来源，再给 Notebook 一份**有限内容描述**。描述至少说明块身份/插入锚点、内容 schema 与角色、关系模式、来源对象或固定内容身份、必需资源与覆盖完整性、展示偏好、未知版本处理。具体语言类型和编码由接口原型决定。

| 关系模式 | Notebook 作者内容实际保存 | 来源变化后的行为 | 接收方不能假定 |
|---|---|---|---|
| 持续引用 | 源对象键、期望角色、块自身展示偏好与稳定展示关联 | 块不变；宿主重新解析新源并按用途取得结果，缺失时保留原键 | 引用里已复制完整函数/模型/音色定义 |
| 固定语义结果 | 完整结果值或持久资源身份、输入/方法/质量依据及用途 | 原源变化不改固定内容；刷新是显式块变更 | 结果仍能以新输入重算或变成作者定义 |
| 固定媒体快照 | 实际图片/音频/模型字节、格式、资源闭包、来源说明 | 源删改后仍按原固定内容读取 | 缩略图可替代完整素材或快照天然可编辑 |
| 独立复制 | 新块身份及领域重写后的新对象/资源映射 | 后续与原源独立，仍保留可选来源说明 | 只换 Block ID 就完成了领域复制 |

外部领域提供者可以声明本次嵌入**可保存、可显示、可交互、可导出**四种不同能力；Notebook 只记录作者内容和可验证资源，不将其中任一种成功推导成其他能力。若音频解码器或模型显示后端缺席，块仍可在资源完整时原样保留并报告当前不可呈现；不能为使界面看起来完整而丢弃原载荷。

## 18. 插入、刷新、复制与删除的原子边界

插入持续引用块时，宿主在同一 Document 候选中创建块、必要的展示实例及明确新建的源对象；任一分区失败则全部不发布。固定快照要先从 committed 捕获固定内容和必需字节，确认长期资源寿命，再提交引用这些资源的新块；不能把短寿命预览租约或 Canvas/GPU 缓冲直接存成持久块。若源改变发生在准备期间，快照仍归原捕获；宿主在提交前显示该版本差异，并按用户选定的固定关系继续或重新捕获，不能后台混入新旧内容。

刷新固定块不是自动更新引用。宿主提出明确 `refreshSnapshot` 意图，绑定原 Block ID、预期块内容及新的固定来源；Notebook 产生完整替换候选，Document 原子提交。旧快照的必需资源若被历史、导出或其他块引用，不能因刷新直接清理。后台计算或识别结果晚到时若块已移动、修改、删除或新请求取代旧请求，须重新核对预期内容；它不能自行写入块。

复制块并共享来源只产生新 Block ID，引用同一个源；独立复制必须有领域提供的完整身份/符号/资源重写闭包。来源可能包含函数、生成模型、音色与数据实验的内部依赖，Notebook 不能只递归遍历自己认识的 Block 结构后宣称独立。删除嵌入块仅删除该块和明确独占的展示配置；是否删除源实体、固定制品或跨块共享资源必须由宿主经 Document 的影响分析和资源策略决定，不由 Notebook 自动级联。

## 19. 解析、输出与整本捕获

`readContent/readBlock` 返回块顺序、身份、作者内容和关系/资源摘要；持续引用的当前解析须由宿主在**同一个 Document 读取**内完成，并把存在、角色不符、缺失、领域能力未知、当前求值失败分别带给前端。Notebook 后端不因某幅图能显示就认定数学定义有效，也不因为当前缺少播放器就把声音块改为空块。固定快照只按自己的来源版本解释，不能被当前同名对象重新绑定。

对每个块，`enumerateRelationsAndResources` 应说明分类关系和完整性：数学依赖来自领域定义、Notebook 引用来自块、展示关联来自实例配置、固定资源来自快照。未知块外壳可保存不表示引用摘要已完整；完整性未知时 Document 删除影响分析与独立复制不能把空清单当无引用。资源字节缺失时，可报告块仍存在但完整保存/导出受阻，不能以缓存截图补造固定素材。

整本原生保存取得同一 committed 捕获的全部块、作者配置、源引用和必要资源；活动输入法组合、局部页码和未提交编辑不混入。整本导出也以完整有序块清单为输入，不受 NotebookUI 虚拟窗口影响。Export 按目标格式逐块确认文本、公式记法、数学语义、交互、音频/模型/数据嵌入与未知内容的保留/损失；Notebook 只交内容与来源，不输出平台版面或“已无损导出”的结论。

## 20. 后端与前端的长期隔离

Notebook 公开的纯内容值和变更提案应可在无窗口环境使用。NotebookUI/Canvas/FormulaUI 可以通过宿主取得块内容并渲染，输入法、布局、滚动、音频设备和模型画面保持前端/设备职责。DataAnalysis、AudioCreation、Modeling、Sampling 等后端既不导入 NotebookUI，也不为嵌入而返回 Canvas 场景。未来领域的接入审查必须先回答：谁拥有作者定义、块关系是什么、哪些资源必需、复制如何重写、缺失与未知如何保留、Export 能声明什么损失。只注册一个显示组件不能算完成嵌入支持。

## 21. 第64轮嵌入交付行为规格（全部 NOT_RUN）

以下 B33–B48 用假 Document、领域适配器、资源持有和完整导出消费者验证；真实排版、设备、计算与格式兼容另验。

| ID | 初始状态与控制顺序 | 必须观察到 | 禁止出现 |
|---|---|---|---|
| B33 | 同一 F 在两个块持续引用，F 修改 | 两块保留原引用；宿主分别按同一新读取解析 | Notebook 写第二份 F 定义 |
| B34 | 持续模型引用存在但 Modeling 能力未装入 | 块及原键可保存，当前呈现受限可诊断 | 缺显示能力导致载荷被删 |
| B35 | 固定音频快照只有预览租约，未有长期字节 | 插入持久快照失败或要求正式捕获 | 短寿命 PCM 句柄成为作者内容 |
| B36 | 准备 D0 快照期间源改到 D1 | 快照仍属 D0；提交前关系/版本明确 | 部分资源偷换 D1 |
| B37 | 新嵌入块成功、展示实例校验失败 | 整个 Document 候选拒绝 | 半份块可见 |
| B38 | 刷新固定快照时旧资源仍被另一块引用 | 新块内容原子替换，旧资源安全保留 | 刷新即删除共享旧字节 |
| B39 | 旧识别/计算结果在块被修改或删除后返回 | 不自动覆盖/复活块；提供失效诊断 | 异步回调获得作者写权 |
| B40 | 普通复制块与独立复制带函数/模型闭包 | 前者共享源，后者经领域完整重写后新身份 | 只换 Block ID 称独立副本 |
| B41 | 独立复制遇未知块可能含资源/引用 | 拒绝独立承诺或要求完整能力 | 把未知摘要空列表当完整 |
| B42 | 删除一个音频块，另一块仍引用同作品 | 只删目标块/独占展示配置 | 级联删除共享源或 PCM |
| B43 | 删除 F 后新建同名 F2 | 旧块保留旧键和失联诊断 | 按名字重绑 |
| B44 | 块可显示缩略图但固定模型资源缺失 | 报告内容/保存不完整 | 缩略图替代必要模型字节 |
| B45 | 笔记 1000 块，只加载屏幕 10 块，要求整本保存/导出 | 完整有序内容和资源进入捕获/导出 | 只处理可见 10 块 |
| B46 | 导出目标只支持静态图像，块含可编辑公式与音频 | 逐块声明记法/交互/媒体损失；按政策拒绝或降级 | 图片成功被称无损笔记 |
| B47 | 固定数据实验结果与持续实验引用并列，源更新 | 前者保持旧方法/结果，后者重新解析 | 两种关系合成一份 current 标志 |
| B48 | 依赖与公共类型审计 | Notebook 仅有 DocumentModel/Formula 后端依赖；无 Canvas/UI/设备/算法显示类型 | 后端嵌入实现带入前端源码 |

假端通过只证明内容、关系和资源交接行为；真实公式输入、图形/音频/模型嵌入、整本格式兼容和跨平台保存仍需要各自证据。

## 65. 公式块内容首片（2026-10-10）

实际 target `Notebook` 仅依赖 `DocumentModel` 和 `Formula`。首片的不可变 `NotebookContent` 只含 `.formula(FormulaBlock)`；每个块有独立 `NotebookBlockID` 并保存唯一作者值 `Formula`。`replacingFormula` 校验 block 存在、source FormulaBasis、Formula 产生的 mapping/caret 与 target basis，返回待提交 Notebook 候选；它不提交 Document，也不持有 FormulaUI/MathSemantics/LayoutPlan 状态。

已运行的 3 项 `NotebookTests` 覆盖重复 block ID 拒绝、Formula replacement 保持 block identity 和 mapping、stale Formula basis / 已删除 block 拒绝。Notebook 与 Document 的关系在首片只经过只读/快照 Model；事务和历史由宿主交 DocumentRuntime。首片允许 Formula 契约定义的 incomplete notation 原样保留，是否能解释由 Formula interpretation 单独决定。

一般 text/rich-text block、embedded object、block move/copy、Notebook 全内容统一格式封装、资源引用摘要、完整 validation/changeset、跨平台与长期持久化仍未验证。当前已有工作空间和公式内容的分离 version-1 值编解码器，不是 Notebook 全内容的原子存储或迁移方案。此首片不扩展 Formula canonical node contract。
