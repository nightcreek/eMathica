# Formula Editor Core Feasibility Study

日期：2026-10-08  
状态：**局部 Swift 实验已运行；通用结构 selection / mapping、host transaction、cursor navigation / hit-test 探针通过；支持进入架构收敛，不冻结 API 或 DRAFT。**

架构决策的当前状态与证据入口见[架构决策状态表](Architecture-Decision-Status.md)。

## 1. 结论摘要

推荐继续验证“**Formula 持有不可变、结构化书写公式；Formula 纯编辑操作产出候选；FormulaUI 只持有宿主已确认值的只读镜像和瞬态交互状态；宿主接纳/拒绝候选**”的组合。规范位置候选是绑定 Formula 依据的 typed hierarchical path + sequence boundary/叶内 offset。最新探针显示：确定性树序可把任意两处已建模位置规范成范围；纯递归编辑可返回路径/叶内 offset 映射，映射不能证明时返回 stale/invalid，不猜测。普通 sibling index 由 edit mapping 重写，不把永久 node ID、屏幕坐标或字符串 offset 当唯一光标身份；matrix/cases 分支 path 所用 cell/row key 仍是尚待 DRAFT 确定的结构身份。撤销归宿主所选择的局部历史/Document 历史，纯光标移动不成为内容撤销项。

本轮 host transaction 探针进一步验证：FormulaUI 只持有确认值镜像与瞬态队列；同一会话单在途提议；提议绑定 session/object/sequence/source basis；宿主确认后再从新 basis 发出排队文本；拒绝、外部更新、关闭及旧回执不会让 UI 覆盖当前确认值。内容 Undo/Redo 只反映宿主接受项，连续输入可分为一个宿主历史组；IME update/cancel 不产生作者修改，commit 只发一次提议。该探针是字符串替身的状态机验证，不是实际 Formula/Document 集成。

本轮几何探针支持如下方向：左右移动由 Formula 的 basis 绑定结构位置顺序决定；上下移动由 Formula 结构关系限定可达分支，再由 LayoutPlan 上的 caret 几何与瞬态 preferred-x 选择落点；点击则先用统一 viewport 逆变换，再按包含点的最深结构区域限制候选，区域内取最近合法 caret stop。LayoutPlan 的 glyph、caret、selection、hit region 和 vertical stop 几何共享同一份 fixture 与 basis。人工 LayoutPlan 的 4 组 Swift 探针套件通过；真实字体、排版与设备触控仍未验证。

这不是对现有 DRAFT 的批准：本研究只证明了可控小样例中的算法性质和本机微基准趋势。不能证明真实布局、触摸命中、IME、VoiceOver、多平台交互、长公式内存/帧率或完整 LaTeX 兼容。

本次三格式实验中，标准 LaTeX 子集+扩展、自定义 eMathica LaTeX-like、版本化 tagged JSON 都完整往返了相同受控 fixtures。若需要一个可读的持久化/交换文本候选，当前更倾向**显式 eMathica LaTeX-like（方案 2）**：体积小于 tagged JSON，语法确定，结构与语义投影可分离；标准 LaTeX 扩展方案最紧凑但由 eMathica 扩展承担关键结构，JSON 则有最成熟的通用跨语言解析工具。此为待真实产品数据复核的推荐，不冻结 codec 或 D04；运行时跨 Package 仍使用 Formula typed value，不把公式转字符串来回传递。

## 2. 阅读材料与证据边界

已阅读现行 [Formula DRAFT](../02-Packages/Formula/Design.md)、[FormulaUI DRAFT](../02-Packages/FormulaUI/Design.md)、[MathSemantics DRAFT](../02-Packages/MathSemantics/Design.md)、[Package 依赖候选图](../01-Architecture/Package-and-Target-Dependencies.md)、[Formula 输入算法源码研究](Formula-Input-Algorithms-Research.md)，以及用户提供的 `1-Formula-Historical-Failure-Audit.md` 与 `2-Legacy-LaTeX-like-Format-Audit.md`。三份 Package 目录目前可见的是设计草案；草案标注未实现/未验证。历史审计为背景证据，不覆盖当前 DRAFT。

当前职责约束：Formula 持有书写记法值、纯结构编辑与语义解释；FormulaUI 持有布局/字体/屏幕命中/平台输入及受控输入会话；MathSemantics 持有数学语义值，不承担键盘或作者记法状态；宿主管理候选接受、产品状态和提交。FormulaUI 不可拥有第二份可写公式权威。

历史失败审计中特别相关的证据包括：嵌套空模板曾在投影中被清除；导入后数字中间位置需可编辑；纯 tap/cursor 操作曾清除 Undo/revision；overlay 曾另行解释排版 anchor，造成第二套几何规则；TeX-like 输入/输出词汇不对称；测试通过曾被误说成真实设备通过。旧格式审计确认旧 `MathFormula` 是结构投影而非持久 codec，旧 `.emathica` 曾并列多种字符串和编辑器快照；不完整语法、matrix/cases、空槽和未知命令不存在全域无损往返保证。

算法源索引中的固定参考：MathLive `1a615a27f68f23916679f2d4621a42148e35a6eb`、MathKeyboardEngine.Swift `e0ee329e4c388d176b7aee3fc6025e33f21a641d`、MathEditor `2b2a609e55aeeb5d1167fa911ac6338e299e2797`、MathQuill `1cbc1c4128ec87db3733bc99965522f7d62cde75`、Flutter math_keyboard `7ce564208809447c7da2284eb9eed0d4fb45c9a1`。具体路径、类型和职责见算法研究报告 §7；本报告不重复完整源码审计。

## 3. 候选方案

候选方案可组合，但必须区分**公式权威、编辑算法、编辑位置、持久/交换编码、语义解释**几个维度。下表的复杂度为结构推导，不代表本实验已比较完整实现。

| 候选 | 公式内部结构 / 编辑 | 光标、选区、Undo | 编码与语义边界 | 收益、限制和对 Next 的适配 |
|---|---|---|---|---|
| A. 不可变递归记法 AST（推荐基线） | typed sequence/分数/根式/幂/显式 slot/incomplete/opaque extension；纯 `applyEdit` 返回新值、摘要和位置映射。常规树路径 `O(d)`；数组型 sibling 更新/复制最坏 `O(k)` | `FormulaBasis + branch path + local boundary/offset`；跨 sibling 选区先规范化为结构范围；宿主存接受的内容历史，纯导航不压入。快照可共享，但路径位置必须拒绝过期 basis | 记法→Expr/Condition 是有诊断的显式 lowering；持久/交换文本候选采用 §11 的显式 eMathica LaTeX-like（待评审），LaTeX 子集是边界适配 | 与现行 DRAFT 最贴合，空槽/作者分组/未知状态可表达。代价是树变换、映射及 codec 需仔细实现；大 sibling 数组可能复制。MathLive 的 typed command/slot 和 MKE 的槽位思想可参考，具体树需重写 |
| B. 可变 arena/节点链表 + zipper | Formula 后端内部用节点 ID、parent/sibling links 和 named fields；已定位节点附近 splice 可 `O(1)`，移动/跨父级重挂约 `O(k)`；序列遍历/编码仍 `O(n)` | cursor 可指向节点 ID + boundary；range 需要结构排序/生命周期规则。Undo 可存命令逆操作或 checkpoint；稳定 ID 在删除、分叉候选及快照间需要定义 | 可由快照投影到显式 wire AST；不能让 UI arena 成为第二真相 | 高吞吐局部编辑的潜力；链接更新、ID 回收、历史分叉和持久化 checkpoint 提高实现成本。若直接取代 Formula 纯不可变接口，需改 DRAFT；若仅为 Formula 内部暂态编辑优化，仍需证明候选原子性与隔离。MathQuill `Fragment` 只可参考局部拼接算法，不能照搬 DOM 模型 |
| C. LaTeX-like 源字符串权威 + gap buffer/rope + 实时 parse | 单字符编辑接近 `O(1)`（已定位 gap）或 `O(n)`（普通 String 中段操作）；结构编辑需要 token/parse 层，完整重解析通常 `O(n)`，增量 parse 则需要语法状态与失效区间 | 光标天然是文本边界，但结构模板槽/跨层导航/选区要经过 parse 映射；Undo 文本事务简单，结构重排与规范化可能破坏映射 | 容易交换与阅读，但编辑不完整状态、槽身份、原始字面记法、未知 command 和标准 LaTeX 覆盖难兼得 | 输入文本场景有低初始成本；数学键盘模板场景需补造第二套 AST/cursor。旧格式审计已给出 parser/serializer 非对称和历史多源风险。适合作互操作边界，不推荐作独立数学编辑器的唯一权威 |
| D. MathSemantics Expr 作为可编辑公式 | 直接操作共享数学语义树 | 数学子节点位置易于消费；作者选定分组、空槽、不完整输入、词法级数字局部位置等并非 Expr 的责任 | 语义结构无法普遍反推用户记法或编辑期间状态；不透明/未知记法未必有语义 node | 可让计算消费者直接消费，但会把公式书写状态塞入共享语义包，违反职责边界并丢失作者内容。只适用于已完整 lowering 后的语义操作，不适合作编辑模型 |

### 关键算法取舍

- **结构编辑和实时光标分离。** 命令先由 FormulaUI 翻译为 typed intent，Formula 用原值依据与结构位置纯变换；宿主确认后，FormulaUI 接受新值/映射再处理后续事件。一次只有一个在途结构提议的 DRAFT 协议保留。
- **位置以 basis 约束，不承诺永久 index。** 嵌套 path 能描述 numerator/denominator/radicand/cell；数字叶需额外局部 offset 才能在 `x+123` 中落到 `2` 与 `3` 间。插入返回显式位置变换；删除/替换后无法证明映射的范围标 invalid/stale，不猜相邻位置。
- **selection 是结构范围候选，不是文本 span。** 后端探针用固定树序规范跨父范围，再由 Formula 纯递归切片；不因平台字形/Unicode offset 直接切公式节点。真实视觉上下导航及触摸命中仍须由 FormulaUI 当前 LayoutPlan 产生同 basis 的位置提议。
- **不在 FormulaUI 缓存可写副本。** 为流畅度可保留只读已接受公式、选区、输入法 composition overlay、最近布局及命中数据；overlay 不能被序列化为已提交作者公式，也不能在宿主拒绝后继续显示成功。触摸和绘制共享同一布局依据，不能分别反推 caret/hit box。
- **Undo 只记录被接受的内容编辑。** 历史采用宿主候选/Document 历史，按连续字符、结构命令和 IME commit 事务分组；纯光标移动、触摸、选区变化不清理内容历史。快照实现简单但大树成本可见；反操作节省内容但映射、组合和分组易错。优先从有限快照/差量实验起步，真实长公式再决定存储策略。

## 4. 存储、交换、语义和扩展方案比较

| 方案 | round-trip / 可编辑性 | 扩展与版本 | 成本 / 失败策略 | 结论 |
|---|---|---|---|---|
| 显式 eMathica LaTeX-like（§11 方案 2） | 对实验声明的 Formula 子集逐值往返，包括 incomplete、数字原字面、matrix/cases 身份和 opaque 扩展；不因此成为编辑 AST | 外层版本和显式节点命令可做有限迁移；自有 grammar/schema 由 eMathica 维护 | 需正式语法、跨语言 parser、历史样本 migration 和未知版本策略；实验小样本不代表真实体积 | **当前可读持久/交换文本首选候选，待评审与真实数据验证**；运行时 Package 间仍传 Formula typed value |
| 版本化 tagged 结构编码（JSON 对照） | 同一实验子集逐值往返，字段/tag/空槽表达明确；不是天然比文本更可靠 | 稳定 tag、字段缺省、unknown kind 和 migration 需形成 schema；opaque extension 可保留但不自动可编辑/解释 | 通用 JSON 工具链好；本实验 fixtures 合计 2,937 bytes，对照文本候选较大，真实性能需真实 corpus | 有强 JSON pipeline / 多语言工具消费者时可能更合适；目前不取代方案 2 的文本候选 |
| 标准 LaTeX 子集 + 少量 eMathica 扩展（§11 方案 1） | 对实验子集逐值往返且最紧凑，但 cell ID、incomplete 和 extension 依赖自有命令 | vanilla TeX 不提供 Formula schema 版本；需要明确扩展 profile 与未知命令政策 | TeX 互操作范围、扩展命名和 parser profile 提高跨实现成本 | 作为标准 LaTeX 导入/导出 profile；不作为内部编辑状态或首选永久 schema |
| Swift `Codable` enum 直接跨 Package/持久化 | 本进程互通容易；编译期字段对齐容易 | 合成编码细节和 Swift 类型重排不等于语言中立协议，未知 case 与版本演进需另行策略 | 最低初期成本，之后迁移风险高 | 可做进程内快照/实验，不作为默认持久或跨语言合同 |
| Expr/Condition 作为跨包公式格式 | 完整已解释值可交换语义结构，不保留书写树 | 扩展由 MathSemantics 及消费者共同承担；公式编辑态信息不是其扩展责任 | lowering 校验明确；还原作者记法有损 | 可作解释结果，不可取代 Formula notation |

§11 的三个 codec 是持久化/交换候选；没有一个候选替代 Formula 运行时的结构树、编辑位置或 FormulaUI 的会话状态。旧表述“版本化显式结构 codec 推荐”特指 JSON 的结论已由 §11 的对照结果细化：当前文本候选是显式 eMathica grammar，JSON 保留为有力对照/特定消费者方案。

实时编辑状态、公式作者记法值、MathSemantics 值、LayoutPlan、宿主事务状态必须分别处理。若未来需要恢复正在输入的会话，应另定义带生命周期的会话快照；不能把 cursor/selection/IME 藏进持久公式 payload，也不能误将会话存储当成共享 Formula 格式。

## 5. 最小 Swift 实验

实验源码：[main.swift](Formula-Editor-Core-Feasibility-Experiment/main.swift)、[exchange_probe.swift](Formula-Editor-Core-Feasibility-Experiment/exchange_probe.swift)、[structural_edit_probe.swift](Formula-Editor-Core-Feasibility-Experiment/structural_edit_probe.swift)、[host_transaction_probe.swift](Formula-Editor-Core-Feasibility-Experiment/host_transaction_probe.swift)、[navigation_hit_test_probe.swift](Formula-Editor-Core-Feasibility-Experiment/navigation_hit_test_probe.swift)；运行说明：[README.md](Formula-Editor-Core-Feasibility-Experiment/README.md)。五者是隔离的独立 Swift 探针，不是 SwiftPM Package、正式 API、完整 parser、编辑器或平台 UI。没有复制第三方代码。

### 实际验证内容

在 `sqrt(frac(empty numerator, x+123))` fixture 上，实验验证：

1. 层级 path `[root.radicand, fraction.denominator, sequence[2]]` 与数字叶 offset 能把 `123` 的中间插入 `9` 得到 `1923`；旧 basis 位置在新 Formula 上明确 stale 拒绝。实验填充嵌套分数空槽，并在同一 sibling sequence 内将选中范围 `x+` 替换为 `y`，selection 收缩到新位置。
2. 内容撤销快照恢复 Formula；纯导航不作为内容 history entry。此处验证的是历史模型小 helper，不是 Document 集成或完整 undo/redo UI。
3. 显式 `format/version/kind/children` 原型 JSON 编码后恢复结构；extension namespace/version/payload opaque 往返。
4. 极小 LaTeX-like 子集 `\sqrt`、`\frac`、`\square`、字母/数字/`+` 可以结构往返并导入后继续数字编辑；未实现的 `matrix` environment 明确拒绝。这个小 parser 不代表标准 LaTeX 覆盖。
5. 显式分组与未完成 slot 在 Formula notation 中有结构，不能从对应语义投影自动重建；Formula 与 Expr 不是可互换状态。

运行成功输出 `PASS`。验证命令为：

```sh
swiftc -module-cache-path /tmp/formula-editor-swift-module-cache -O \
  03-Validation/Formula-Editor-Core-Feasibility-Experiment/main.swift \
  -o /tmp/formula-editor-core-probe
/tmp/formula-editor-core-probe
```

环境：Apple Swift 6.4，arm64 macOS 27.2。初次默认 module cache 路径不可写；显式使用 `/tmp` 缓存后编译和运行成功。未改 SwiftPM 配置。

### 性能探针

以下是同一机器、优化构建、每次单样本、重复启动 5 次的中位数（只读量级线索，不是统计 benchmark）：

| 操作 | fixture | 5 次中位数 | 解读边界 |
|---|---|---:|---|
| Swift `Array` 中间插入+删除 | 已定位 50k sibling array | 0.0085 ms | 两次连续数组移动；不含 Formula path 重建 |
| arena 中已知位置 linked splice+delete | 50k cells | 0.00021 ms | 仅节点位置已知的局部指针更新；不含 ID 查找、结构遍历、快照或渲染，不等同完整编辑器 |
| Swift `String` 已定位中点插入 | 50k 字符 | 0.0043 ms | 索引计算排除在计时外；Swift String 复制/存储细节影响结果 |
| 已定位 gap buffer 的一次插入 | 50k 字符 | 约 0.0001 ms | 初始化和结果物化排除在计时外；单次耗时接近计时分辨率，不作倍率推断 |
| JSON encode | 10k 个 symbol 节点，290,081 bytes | 7.46 ms | 仅编码，不测磁盘、解码、migration 或完整 Formula 节点比例 |
| 极简 LaTeX-like parse | 20k 字符/原子序列 | 0.85 ms | 简单线性语法，无宏/矩阵/错误恢复/嵌套压力 |

中位数仅对五次运行结果取样；序列操作在微秒范围，受优化器、缓存和计时分辨率影响，gap buffer 单次样本还出现零计时结果。它支持的结论是：已定位的数组 splice 有长度相关移动，链式 splice 和 gap insertion 可降低局部变更成本，同时位置查找、遍历、序列化、布局和历史快照并未包括在这种优势内。不能据此认定 arena 或 gap buffer 的端到端交互更快。JSON 体积/编码成本随结构编码量增长，需后续以真实 Formula 节点分布、解码、读写盘及未知扩展做预算。

### 5.1 结构编辑与光标映射探针（初始范围）

源码：[structural_edit_probe.swift](Formula-Editor-Core-Feasibility-Experiment/structural_edit_probe.swift)。该探针只建模 Formula 后端的不可变值、typed path、位置/范围操作和结果映射；不包含布局、坐标命中、键盘事件、宿主或 platform API。节点身份和 `basis: Int` 是便于运行的实验字段，不是建议的产品签名。

**实际通过的结构用例**（Swift 优化构建；命令见实验 README）：

- 分式分子/分母、根式空槽、幂底数/指数的逻辑路径导航；探针约定先分子后分母、先底数后指数，矩阵按 row-major、cases 每行先 value 再 condition。这是用于验证的顺序，不冻结产品按键策略。
- 数字叶内部插入/退格和显式位置映射；保留数字节点身份及作者词面，`1.` 经退格可留下 `1` 或 `.`，不由编辑器静默规范化。
- 同一父序列反向 anchor/focus 范围替换、两端收缩到新 caret；跨父分式的“分子后缀到分母前缀”范围删除/替换，保留两个 required branch，并把两端映射到替换 caret。
- 删除选中的分式节点可收缩父序列；嵌套空根式槽可寻址、可填入、保留 slot 身份与 role。2×2 matrix 空 cell 可导航和编辑，cell ID/矩阵形状保持；cases 的 row/value/condition 身份保持。
- 旧 basis 的 caret/selection 与越界 path 被拒绝；path 加邻居 ID 的 hybrid 若邻居不吻合也被拒绝。

这些结果证实小样例中不可变路径编辑可保持结构并给出局部映射，但不构成任意公式树上的通用算法证明。此处记录最初只实现一种 fraction suffix/prefix 范围的基线；后续 §5.3 扩展了通用跨层切片和映射探针。

### 5.2 Position / selection 候选比较

| 候选 | 探针模型及解析成本 | 不可变编辑适配 | 复杂度、性能风险 | 判断 |
|---|---|---|---|---|
| **basis + hierarchical path** | typed branch path + sequence gap / leaf offset；整数分支解析 `O(d)`；若按 ID 在数组中搜索 matrix/cases branch，还要加对应 sibling 扫描 `O(k)` | 结构变换沿 path 重建；sibling 数组 splice 最坏 `O(k)`；每个结果以 mapping 或 stale 处理 | 简单、可审计；插入祖先前序列位置后路径变化，所有相关路径必须用显式 mapping 更新；直接 branch index cache 可优化 ID 搜索 | **作为 Formula 的规范位置表示**；符合 DRAFT，首轮证据最好 |
| MathQuill-style Point | parent sequence + left/right neighbor；MathQuill 可变 sibling links 下局部点接近 `O(1)` | 本探针在不可变 snapshot 上用 `ID→index` 派生索引实现 warm `O(1)`，索引构建 `O(n)` / 空间 `O(n)`；邻居被删除后需要 edit mapping | 直接指针不能跨 immutable revision；索引失效/稳定 ID 生命周期是主要成本 | 学习 gap 语义和邻居校验；不直接当跨宿主回执位置 |
| stable ID / zipper | 节点 ID + before/after，在 revision-local parent/index cache 中 warm `O(1)` | 命令可通过 zipper 聚焦局部节点，但纯值树仍需沿祖先路径重建；重建索引 `O(n)` | 删除/替换 anchor、候选分叉、复制/导入后 ID 保留策略未定；仅一个 node ID 也不能完整描述 gap | 可作 Formula 内部优化或 mapping anchor，不作为唯一公开位置 |
| **hybrid：path + 邻居 ID** | path `O(d)`（cell/row ID 数组搜索另加 `O(k)`），再用两个邻居 ID 检验边界；在早先定位探针中成功拒绝不匹配邻居 | 可用于校验某次映射是否指向同一局部 gap | 多存两组 ID；身份/复制/导入策略未定，且不能替代单次 edit mapping | 本轮 path→path/boundary 映射已覆盖目标 fixture；邻居 ID 仅是可选诊断，不是必要的位置模型或正确性条件 |

性能对比是 96 层嵌套根式、191 个 path components、20,000 次 warmed lookup 的本机微基准；Point/zipper 使用预建 identity index，不含建表。5 次进程结果的中位数见下表，数值仅代表这个 Swift 探针的查找实现，不代表端到端编辑性能。

| 定位器 | 20,000 次中位数 | 每次约 | 对应索引一次构建 |
|---|---:|---:|---:|
| path | 20.350 ms | 1.02 μs | 不需要 |
| neighbor Point | 1.091 ms | 0.055 μs | 0.038 ms |
| ID zipper | 1.151 ms | 0.058 μs | 0.038 ms |
| hybrid | 38.363 ms | 1.92 μs | 不需要 |

中位数来自 5 次独立进程：path 为 18.384–28.445 ms，Point 为 1.038–1.267 ms，zipper 为 1.095–1.322 ms，hybrid 为 35.645–40.312 ms；探针在单次完整运行中全部断言通过。

**读数限制**：索引查询便宜的前提是能复用与 Formula basis 一致的缓存；每次编辑全面重建索引的成本未用产品负载测量。该深树每个 sibling branch 只有一个 child，不测宽数组中的 ID 搜索；路径方案测了近 200 个 typed steps 的遍历，不含编辑 tree rebuild。实验使用 ASCII 词面，不包含 Unicode grapheme、行列视觉距离或多次 mutation。不可凭这组数据选择正式缓存寿命或切换 mutable arena。

### 5.3 通用结构 selection 与 position mapping

本轮把先前的局部分式范围扩展为一套纯值探针；实现仍位于隔离的 `structural_edit_probe.swift`，没有修改 Package 或 DRAFT。源码学习依据是算法研究报告 §7 固定 commit 的底层实现：MathLive [`delete.ts`](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-model/delete.ts) / [`commands.ts`](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-model/commands.ts) 的 typed structural edits、anchor/focus 与 placeholder；MathQuill [`tree.ts`](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/tree.ts) / [`cursor.ts`](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/cursor.ts) 的结构 gap 与 fragment 操作；MathKeyboardEngine.Swift 的 [`BranchingNode.swift`](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift/blob/e0ee329e4c388d176b7aee3fc6025e33f21a641d/Sources/MathKeyboardEngine/SyntaxTreeComponents/Nodes/Base/BranchingNode.swift) 槽顺序；MathEditor 的 [`MTMathList+Editing.m`](https://github.com/kostub/MathEditor/blob/2b2a609e55aeeb5d1167fa911ac6338e299e2797/mathEditor/internal/MTMathList%2BEditing.m) 子结构索引；SwiftMath [`MTMathListIndex.swift`](https://github.com/mgriebling/SwiftMath/blob/1d2c90827e9c3908269d810d055fb03b7da5fd53/Sources/SwiftMath/MathRender/MTMathListIndex.swift) 的递归 path 导航。借鉴的是可观察算法思想；探针为独立重写，没有复制第三方代码。

**源码已证实：**这些实现分别具备结构分支/占位符、anchor/focus 或结构 point、命名子结构导航与递归 path 操作。**Next 的推断/探针假设：**把这些局部结构顺序组合成一个全树 depth-first total order，并使用递归值变换产出全位置映射。上述第三方审计并未证明 Next 的这一整套总序或映射策略；本节的 fixture 结果只验证本探针算法。

**Next 探针的明确假设**（不是已冻结产品交互契约）：位置按 Formula 的 depth-first 结构序排列；fraction 是 numerator → denominator，root 遍历 radicand，power/subscript 是 base → upper/lower branch，matrix 是 row-major cell 顺序，cases 是逐行 value → condition。每个 sequence gap 与数字叶的每个字符边界都是位置。FormulaUI 仍负责从视觉上/触控上选择合法位置；此顺序不定义上下方向键、触控几何或读屏顺序。

算法过程：

1. 在当前 basis 下验证 anchor/focus，并把两者转成总序 rank；保留原方向信息，同时取 rank 较小者为编辑插入端。
2. 按 rank 区间递归裁剪不可变树。若选区完整包住某个父 sequence item 的前后边界，则删除该 item；若只进入 fraction/root/power/subscript/slot 分支，则递归裁剪分支内容并保留外层结构。matrix/cases 的交叉范围裁剪 cell 内容，但保留 cell/row 身份和形状。只选 slot 内容时保留空 slot；选中其父层完整 slot 节点时才删除 slot。
3. 插入 replacement 于规范化低端点。数字叶局部范围可替换为保留前缀、插入 fragment、保留后缀；本探针将后缀拆成另一个数字叶，并显式记录旧 offset 到新路径/offset 的映射。
4. 编辑遍历时同时生成旧 path → 新 path、每个存活 sequence gap 的新 boundary、数字叶 offset 变换。旧 caret/selection 中落在闭区间内的位置收缩到新 caret；区间外的位置仅按 edit-produced mapping 解析并验证。缺少路径/offset 记录、basis 不符或结果越界时返回 nil/诊断，不靠额外 node ID 或邻居猜测；具名 cell/row branch key 属于本探针的结构路径假设。

| fixture | 编辑结果与验证内容 | 结论 |
|---|---|---|
| sibling → nested child | 从外层 sequence gap 跨进 numerator；仅裁掉到达的前缀，分数及未选根式后缀保留 | 规范化不要求同一父节点 |
| numerator → denominator | 删除 numerator 后缀及 denominator 前缀；反向 anchor/focus 产生相同范围；也验证带 replacement 的映射 | 跨 branch 顺序、裁剪与 collapse 可组合 |
| 外层 sequence → 深层 fraction/root | 删除分数前缀和根式 radicand 的选中前缀，保留根式壳、未选 radicand 后缀及后续 denominator | 跨多层范围能保留部分命中的祖先结构 |
| base → superscript / subscript | 按声明顺序清空 base 与上标/下标的选中内容并保留 power/subscript 壳 | 上下标通过 typed branch 顺序共用范围算法 |
| slot | 删除 slot 内容后保留 incomplete slot；选择完整 slot 包装则移除该节点 | 空槽保留与结构删除有明确不同结果 |
| matrix cell → cell | 清空跨越的两格内容，保留各自 cell ID 和 matrix 形状 | 仅验证内容选区；未验证矩形区域或行列结构删除 |
| cases value → next-row condition | 按 row-major 访问行间范围，清空相交分支并保留 row identity | 不把 cases 展平成可编辑文本 |
| 完整 fraction/template 删除 | 父 sequence 删除整个子树、后续 sibling 左移；子树位置映射至删除 caret | parent contraction 和 caret 恢复通过 |
| 前置 sibling/ancestor path 改变 | 删除外层或 branch 中的前置 sibling；深层存活位置跟随 edit-produced path map 改到新 index | 不要求旧整数 index 永久稳定 |
| number `1234` 中间范围替换 | 保留 `1` 和 `4`，插入 `x`；前后 numeric offset 分别映射到前缀和新 tail | 数字叶边界纳入同一 selection 代数 |

映射完备性检查遍历了上述主要 fixture 中的每个旧 caret stop：区间内位置映到新 caret，区间外位置映到新树中可解析位置；旧 basis 明确拒绝。Swift 6.4 arm64 优化构建的全部断言通过。此处是有限 fixture 的穷举，不是对所有 Formula 变体的形式证明或性能 benchmark。

**位置模型判断：**当前 basis + typed path 足以表示端点；edit-produced path/boundary map 足以解释本轮复杂变换。探针没有引入 stable-ID / Point / zipper 作为第二种定位器，也没有发现必须改换位置模型的案例。普通 sibling path 重写仅按旧树遍历与新树重建过程产生，不依赖永久 node ID；matrix/cases 的 typed branch path 则假设 cell/row key 在一次编辑内保留。

**复杂度与性能风险：**一次编辑先线性遍历位置序列，再线性递归重建节点；数组分支的 copy/splice 成本仍随受影响 sibling 数量增长。探针为每个 caret stop 保存 path 与 rank/map，路径数组本身复制可能使辅助时间/空间达到 `O(P·D)`（P 为位置数，D 为深度；深链最坏接近二次增长）。本轮未测长公式 allocation、RSS、编辑延迟或增量索引。若真实负载证实风险，应先压缩 mapping 表示/复用 path 前缀；不据此直接改成 arena 或稳定 ID 光标。

**边界与待定政策：**tree order 需由 Formula 结构类型给出并持续验证；外层“结构前/后 gap”与首/末 branch 的“内部 gap”目前是不同 typed path，虽相邻排序但不做等价位置合并，产品需规定合法位置的规范来源。Matrix/Case 对象结构在本探针中只保留行格，不允许范围操作删除 row/cell；内部选区保持结构壳，整节点被父边界覆盖时删除结构。数字叶拆分后的节点身份、空数字词面、相邻数字合并/小数符号及 Unicode 数字边界仍需定义。未知 opaque extension 内部不可遍历时只能把其整体作为原子：进入其内部的 path 应拒绝，不能猜位置。本探针尚未覆盖 opaque extension、显式 group、矩阵矩形范围、结构节点 unwrap/merge、组合文本单元或多次连续 mapping composition。

### 5.4 源码索引与算法取舍

以下 commit、许可与维护描述沿用 [Formula 输入算法源码研究](Formula-Input-Algorithms-Research.md) 的固定快照审计；本轮未更新上游 checkout，也未运行这些项目的测试。表中的“源码事实”指已在该报告逐项跟读的代码；Next 适配结论属于本轮推断。仅移植思想，不复制第三方实现。

| 项目、固定 commit / 许可（既有审计时点） | 相关源码与关键符号 | 源码事实及对本次问题的启发 |
|---|---|---|
| MathLive `1a615a27f68f23916679f2d4621a42148e35a6eb`；MIT/Expat-style；当时活跃 | [`atom-class.ts`](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/core/atom-class.ts) `Atom` branches；[`commands.ts`](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-model/commands.ts)、[`delete.ts`](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-model/delete.ts)、[`model-private.ts`](https://github.com/arnog/mathlive/blob/1a615a27f68f2d4621a42148e35a6eb/src/editor-model/model-private.ts) | typed command 分派、命名 branch/cell、Placeholder、selection anchor/focus 和跨结构删除规则较完整。可学操作拆分、slot 与 selection 生命周期；它的状态快照/可变模型不等于宿主接受后的 Formula。 |
| MathQuill `1cbc1c4128ec87db3733bc99965522f7d62cde75`；MPL-2.0；既有审计见恢复维护 | [`tree.ts`](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/tree.ts) `Point`, `Fragment.adopt/disown`；[`cursor.ts`](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/cursor.ts) `jumpUpDown` | parent + left/right neighbor 表示结构 gap；`disown()` 端点摘除接近 `O(1)`，`adopt()` 遍历 fragment 为 `O(k)`；preferred-x/seek 提供纵向导航经验。它依赖可变 sibling links/DOM，不能原样带进纯值 Formula。 |
| MathKeyboardEngine.Swift `e0ee329e4c388d176b7aee3fc6025e33f21a641d`；0BSD；既有审计认为近期提交较少 | [`KeyboardMemory.swift`](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift/blob/e0ee329e4c388d176b7aee3fc6025e33f21a641d/Sources/MathKeyboardEngine/KeyboardEngine/KeyboardMemory.swift)、[`BranchingNode.swift`](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift/blob/e0ee329e4c388d176b7aee3fc6025e33f21a641d/Sources/MathKeyboardEngine/SyntaxTreeComponents/Nodes/Base/BranchingNode.swift)、`KeyboardEngine/Functions/Navigation` | 父链/有序 Placeholder 槽、结构节点提供方向建议、Fraction/Matrix/Power/Subscript 模板各有边界行为。适合借鉴导航责任落在结构类型；对象引用 cursor 无 basis 与宿主回执。 |
| MathEditor `2b2a609e55aeeb5d1167fa911ac6338e299e2797`；MIT；历史实现 | [`MTEditableMathLabel.m`](https://github.com/kostub/MathEditor/blob/2b2a609e55aeeb5d1167fa911ac6338e299e2797/mathEditor/editor/MTEditableMathLabel.m) `_insertionIndex`；[`MTMathList+Editing.m`](https://github.com/kostub/MathEditor/blob/2b2a609e55aeeb5d1167fa911ac6338e299e2797/mathEditor/internal/MTMathList%2BEditing.m)；[`MTDisplay+Editing.m`](https://github.com/kostub/MathEditor/blob/2b2a609e55aeeb5d1167fa911ac6338e299e2797/mathEditor/internal/MTDisplay%2BEditing.m) | 子结构位置是 atom index + 子结构类型；结构编辑按路径分派。几何递归命中在本轮排除，路径形态可与 SwiftMath 的递归 index 互证。 |
| SwiftMath `1d2c90827e9c3908269d810d055fb03b7da5fd53`；MIT，字体另核许可；既有审计当时活跃 | [`MTMathListIndex.swift`](https://github.com/mgriebling/SwiftMath/blob/1d2c90827e9c3908269d810d055fb03b7da5fd53/Sources/SwiftMath/MathRender/MTMathListIndex.swift) `prev/next/levelUp/levelDown`；`MTMathList.swift` | typed recursive sub-index path 能表达跨层进出，是 path 方案的直接参照；这是排版树位置，不承担 Formula 的作者/编辑会话权威。 |
| iosMath `b2b19a892c54c5fd2b6cd87ee60d3339d5587550`；MIT，捆绑资源需单独核许可；既有审计当时活跃 | [`MTMathList.h`](https://github.com/kostub/iosMath/blob/b2b19a892c54c5fd2b6cd87ee60d3339d5587550/iosMath/lib/MTMathList.h) `MTMathList`/atom index/placeholder | 为 MathEditor 路径及 placeholder 提供底层结构；仅作输入与排版交接参照，不扩大为排版引擎审计。 |

许可边界：优先重新实现可观察算法，不复制实现代码、注释或测试；若未来决定复制任意源码，需按文件重新检查许可义务、版权 notice、字体/图标等独立资产许可。MathQuill 的 MPL-2.0 与 SwiftMath/iosMath 的第三方字体资源不由算法思想借鉴自动消除。

**借鉴结论**：采用 MathLive 的 typed edit command、anchor/focus selection 与明确 placeholder 状态；采用 MathKeyboardEngine 的结构槽导航建议；以 MathQuill Point 和 SwiftMath/MathEditor 的嵌套 path 作为位置算法参照。Formula 内部应重写纯值变换、同/跨父范围切片、版本映射和 stale 处理。放弃把 MathQuill 的可变双链/DOM、MKE 的对象引用光标、MathLive 的整树快照/可变模型或排版项目的 `MathListIndex` 直接当作 Next 的作者状态或跨回执身份。

### 5.5 Formula host proposal / session transaction 探针

源码：[host_transaction_probe.swift](Formula-Editor-Core-Feasibility-Experiment/host_transaction_probe.swift)。它只测试输入会话与假宿主之间的回执状态；公式内容用普通 `String` 替身，不调用真实 Formula 树、`applyEdit`、布局、平台输入 API 或 Document。探针没有修改 Package 或 DRAFT。

**成熟实现对照（来自固定 commit 的既有源码审计）：**MathLive 的 `model-private.ts` / `undo.ts` 以编辑器自身模型状态快照及操作分组合并管理撤销，`composition.ts` / `keyboard-input.ts` 通过模型中的 CompositionAtom 与正常输入路径处理组合输入。其编辑器拥有可变模型，不包含 Next 所需的宿主 proposal/accept/reject 边界。Flutter math_keyboard 的 `MathFieldEditingController` 持有 TeXNode 内容，物理键盘和屏幕键盘最终共用该 controller；既有源码审计未发现 host basis 回执、Undo/Redo 或 IME composition 生命周期。可借鉴其输入事件去重与统一命令入口，不能将其内部模型当成 FormulaUI 可写副本。源码路径、固定 commit 与许可见 §5.4 及 [输入算法审计报告 §3.1 / §3.7](Formula-Input-Algorithms-Research.md)。

| 候选事务模型 | 输入在途期间 | 优势 | 与 Next 的主要问题 | 判断 |
|---|---|---|---|---|
| 编辑器乐观改写本地公式，再异步同步宿主 | 可继续直接编辑本地模型；失败时回滚 | 交互直接、内部操作简单 | FormulaUI 会暂时拥有可写公式副本；回滚、外部更新和 Undo 产生第二权威 | 不采用；MathLive / Flutter 的内部拥有权不能移植到 Next |
| 多个 proposal 同时基于当时已确认 basis 发出 | 并行等待多个接受/拒绝回执 | 吞吐潜力高 | A 接受后 B 的 path/selection 已过期，回复乱序要重放/重算；增加冲突和恢复状态 | 首期放弃 |
| 单在途 proposal + 无 basis 的有限输入意图缓冲（推荐） | 当前提议等待宿主；兼容的文本输入可合并排队，确认后按新 Formula/selection 创建下一提议 | 不产生可写影子 Formula；状态边界与 Formula basis 对齐；容易审计拒绝和失效路径 | 连续结构命令、移动光标及输入法组合不能按纯文本合并；要定义背压和取消提示 | 符合 DRAFT，可作为首期 session 算法候选 |

**探针状态与身份规则：**提议 ID 在探针中为 `sessionID:sequence`；提议同时带 `objectID`、会话顺序、`sourceBasis`、basis 内 selection、输入操作及 `inputTransactionID` 分组提示。该 ID 表示输入端的事务连续性；宿主独占决定已接受内容如何并入内容历史，不把历史写权限交给 FormulaUI。宿主接收时重新核验活动会话、对象身份、basis 与范围，再从已确认 Formula 计算候选；仅 `accept` 会改变宿主 Formula basis 和内容历史。宿主回执原样关联 proposal/session/object/sequence/source basis，accept 返回接受后的只读快照，reject 返回宿主当前确认快照和原因。探针字段只是实验结构，不是冻结接口；生产接口需与 Formula 的 candidate、selection mapping 和宿主版本模型对齐。

| 事件 | 会话处理 | 内容/history 结果 |
|---|---|---|
| 当前 pending 的匹配 accept，snapshot basis 更新 | 安装宿主快照并清 pending；从新 selection/basis 发出一条缓冲输入 | 只有宿主 accept 写内容和 history |
| 当前 pending 的匹配 reject | 安装同对象、非旧 basis 的确认快照；清 pending 和依赖缓冲 | 无 candidate history；依赖输入不自动重放 |
| basis 不匹配的 proposal | 宿主 apply 时拒绝并返回当前确认值 | 旧 candidate 不写入宿主 |
| 无 pending、已关闭、session/object/sequence 不匹配的回执 | 忽略；不得替换会话镜像或复活会话 | 宿主已完成的事务效果仍由宿主规则决定 |
| 同对象更新的外部 Formula basis | 安装新快照，清 pending、队列与 composition | 外部内容历史由宿主记录；输入端不重定位旧 proposal |
| 回执 snapshot 指向其他 object 或比提议 basis 更旧 | 忽略并清理该 pending 后续输入 | 不把另一对象/旧值绑定到当前会话 |

**已运行时序：**

1. proposal A → host accept → 收到接受快照后从新 basis 重新形成 B；旧 A 的重复回执在 B 后到达，被忽略。
2. A 在途时键入 B/C：只缓冲不绑定旧位置；同组文本合并为一个 `23`，A 接受后用 A 的新 selection/base 发送；队列达到探针上限 256 字符时返回 blocked，不丢弃已有缓冲。
3. A 被拒绝：Formula basis、内容和宿主历史不变，依赖 A 的缓冲清空；新的输入只能从宿主确认的 basis 重新发起。
4. A 的接受快照延迟到达、期间宿主已外部替换公式并把新 snapshot 通知会话：旧回执因 pending 已失效而忽略。若旧 basis 的提议在宿主外部替换后才提交，宿主再次核验 basis 并拒绝，返回最新 snapshot。
5. 会话关闭后旧接受回执不复活会话；新对象/新 session 不接收旧 session 的相同回执。
6. 两次被接受的连续数字输入共用宿主 typing group；一次 Undo 退回组前状态，Redo 恢复；光标移动仅更新 selection，不增加/清除内容历史。
7. IME update 只更新局部 composition overlay；重复 commit ID 被去重，commit 发一个替换提议并作为一条宿主历史；cancel 无 Formula/history 效果；外部公式变化取消 composition 并切换到新确认值。

**复杂度与证据边界：**proposal ID、session/basis 匹配、单飞检查及队列状态转换为 `O(1)`（不计字符串相等性/内容长度）；把多次输入合并成 String 在普通值实现中会复制与累计长度有关的数据。宿主 history group 更新在本探针中为 `O(1)`，Formula 快照、结构编辑、selection mapping、Document history 存储不在测量范围。编译命令在 README；Swift 优化构建实际通过 7 个 scenario 函数，包含上述时序子案例。结果支持该模型在有限状态中的一致性，不构成并发/所有输入事件的正确性证明。

**探针政策与剩余决策：**有限缓冲只合并可串接的普通文本；拒绝时丢弃依赖 A 的尚未解释输入，避免静默套用到用户可能已离开的上下文。当前探针在 proposal pending 时阻止 selection/navigation 及开始 composition；真实 UI 如何暂存、提示或撤销这些非文本事件尚未验证。256 字符仅是探针背压阈值，不是产品数值。异步宿主若把 Formula 内容事件与 proposal 回执从不同通道乱序送达，旧回执是否可能短暂呈现取决于主机序列化与 revision 比较；生产实现需要单调 host revision，并在同一有序状态流中处理接受回执、外部更新和 session close，或检测回执低于最新已知 revision 后拒绝安装。探针验证了“新 snapshot 已到达后忽略旧回执”，没有验证更新通知尚未到达时的跨通道排序。

### 5.6 Cursor navigation 与 hit-test 几何探针

源码：[navigation_hit_test_probe.swift](Formula-Editor-Core-Feasibility-Experiment/navigation_hit_test_probe.swift)。实验使用现有 `basis + typed path + local offset` 位置，手工列出一份嵌套公式的 Formula 逻辑停止点，再用人工 `LayoutPlan` 提供字形框、caret stop、selection fragment、结构区域和视觉行。它不使用屏幕坐标作为 FormulaPosition，也没有接入正式 Formula/FormulaUI、字体度量、真实渲染或设备输入。

**既有源码审计的事实及借鉴范围：**MathQuill [`cursor.ts`](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/cursor.ts) 保留上下移动的源位置/期望 x，再在目标块 `seek`；MathLive [`commands-move.ts`](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-model/commands-move.ts) 按 Atom 结构移动，pointer hit-test 则从几何递归映射回 Atom/offset；MathKeyboardEngine 的 `BranchingNode.getMoveUpSuggestion/getMoveDownSuggestion` 让结构模板提出跨槽目标；MathEditor [`MTDisplay+Editing.m`](https://github.com/kostub/MathEditor/blob/2b2a609e55aeeb5d1167fa911ac6338e299e2797/mathEditor/internal/MTDisplay%2BEditing.m) 递归用 display bounds 转嵌套 sub-index；SwiftMath [`MTMathListIndex.swift`](https://github.com/mgriebling/SwiftMath/blob/1d2c90827e9c3908269d810d055fb03b7da5fd53/Sources/SwiftMath/MathRender/MTMathListIndex.swift) 提供层级位置的逻辑前后/进出。它们的具体编辑树/屏幕对象不移植；以上为既有固定 commit 源码索引已确认的行为，完整路径见 §5.4 和 [输入算法研究 §7](Formula-Input-Algorithms-Research.md)。

**左右导航：Formula 结构顺序是唯一逻辑顺序。**探针以 Formula 位置序列验证 `sequence → fraction numerator → denominator → root slot → base → superscript → subscript → matrix row/cell → cases value/condition` 的完整往返遍历；数字叶内部 offset 逐一可达，slot 保持一个明确停止点。分支边界由 basis 绑定的 typed path 表示；向左/右不读取 caret x，不从 LaTeX 字符位置推断，不要求布局完成。结构顺序是本 fixture 对当前节点关系的显式假设，具体节点顺序和 slot 边界仍由 Formula 结构类型定义，本探针不冻结产品按键策略。

**上下导航候选比较：**

| 算法 | 目标选择 | 探针表现 | 主要局限 |
|---|---|---|---|
| 纯结构规则 | Formula 根据当前 branch/offset 映到 numerator↕denominator、base↕script、对应 matrix/cases 行槽 | 正确进入目标结构；目标 offset 尽量保持，目标槽较短时夹到合法边界 | 忽略字形宽度、行排版和用户点击 x；同一结构 offset 未必视觉最接近 |
| 最近几何位置 | 找移动方向上的相邻视觉行，按当前 x 取最近 stop | 单步自然；人工 Matrix 行从 x=35 → 48 → 50 | 每步更新 x，连续移动会漂移；跨区域时可能落到相邻但无关分支 |
| preferred-x | 首次上下移动捕获 plan-local x，后续各行按同一 x 选 stop | 同一 fixture 为 x=35 → 48 → 34，保持目标 x=35 | 不限定目标公式分支，重叠或紧邻布局可能跨到错误 branch |
| **结构规则 + preferred-x（推荐）** | Formula 规则限定可达 branch/cell/相邻 row；LayoutPlan 在该范围内按保存 x 选合法 stop；无结构规则时退回相邻视觉行 | Matrix 行同 cell 得到 35 → 48 → 34；分子/分母、底数/上下标、cases 对应行也能进入预期结构 | 需要 Formula 明确垂直邻接规则，LayoutPlan 暴露局部 stop 集；规则缺失时应返回无目标或走明确的几何 fallback，不能猜 branch |

preferred-x 应属于 FormulaUI 的**瞬态 cursor state**，以 LayoutPlan 本地坐标保存；它不是 FormulaPosition、公式持久内容或宿主事务身份。连续上下移动保留它；水平移动、点击命中、选区改变、输入会话切换或 LayoutBasis 改变后清除。若缩放只改变 viewport transform，plan-local x 不变；若缩放改变字号/换行/度量，则生成了新的 LayoutBasis，旧 x 与旧计划一并失效。

**点击命中策略比较：**

| 策略 | 算法 | 优点与失败风险 |
|---|---|---|
| 全局 nearest-stop | 统一局部坐标后，扫所有 caret stop，取二维距离最小者；相等时按 Formula 逻辑 rank 固定打破平局 | 简单基线，有限 fixture 的普通数字和边缘可命中；脚标、窄空白、不同 branch 重叠时可能命中视觉距离较近但结构上不符合点击区域的 stop |
| 结构区域优先（推荐） | 找包含点的最深/最小结构 region，只在该 Formula path 的后代合法 stop 中取最近点；没有结构 region 时退回最近视觉行并按横向距离选择/边缘夹取；平局按逻辑 rank | 空槽及分数、根式、脚标和表格 cell 能保持 branch 身份；区域标注/边界本身成为需校验的 LayoutPlan 输出，错误 region 会系统性限制候选 |

探针命中不同数字区域分别返回数字叶 offset 1 与 4；分子、分母、根式空槽、普通空槽、上下标、matrix cell、cases condition 与普通符号均返回对应 typed path。脚标重叠 fixture 中，点落在 superscript region，但全局最近点选择了相邻 base；结构区域优先仍选 superscript。两 stop 中点反复点击 20 次均按逻辑 rank 选择同一端；公式左右边缘空白夹到该行首/末合法 stop。矩阵与 cases 的 row/cell ID 在位置 path 中保留。

**单一 LayoutPlan 几何来源：**人工 plan 同时持有 glyph bounds/source path、每个合法 FormulaPosition 的 caret rect/视觉行、结构 branch hit regions，以及 selection fragments；caret 绘制和 point hit-test 从同一 caret stop 读取，selection 覆盖用 plan 的 fragment，vertical navigation 也只从同一 plan 的 stop 集取视觉 x/y。**最小 plan 信息候选**是：精确 Formula basis；字体/字形度量版本、字号/缩放策略、可用宽度、书写方向及排版政策组成的 LayoutBasis；glyph/fragment 几何及 source path；带 typed FormulaPosition 的 caret stop、局部边界/基线与 visual-line 归属；结构 region 的 path、bounds 和嵌套优先级；selection 的一组可绘制片段。布局产物需不可变；颜色一类非几何样式可另传，不应复制几何计算。

这条约束与 FormulaUI DRAFT 中 `layout → LayoutPlan`、计划绑定公式和度量依据、结构到片段映射，以及 `hitTest/navigate` 返回带 plan/basis 依据候选一致。用户提供的历史失败审计 **F08「overlay 重新解释排版 anchor，形成第二套几何规则」**指出，UI 应以 layout 已解析的 glyph、font、frame 和坐标为绘制依据，不再另行解释结构几何；本探针将 draw/caret/selection/hit/vertical 的几何都归在同一个 Plan，避免该失败模式。Viewport 只通过一个可逆变换把 screen point 映到 plan-local point，绘制与命中必须共用这个变换及其版本；本探针覆盖统一 scroll + scale + container translation，变换前后得到相同 FormulaPosition。Formula basis 改变或 metrics revision 更新均拒绝旧 Plan 的点击/导航/几何读取。

**复杂度和验证边界：**左右使用预建 rank 表后为 `O(1)` 查询；rank/布局数据构建为 `O(P)`。探针的全局 hit-test 和相邻行查找为 `O(P)`，region-first 额外扫描 `O(R)` 个 region 并过滤 stop，最坏仍 `O(P+R)`；真实宽公式可按 line/branch 建 bbox index，但应先测量。preferred-x 与结构规则本身没有测得独立性能优势。本机 Swift 优化构建实际通过 4 组 suite（左右遍历、垂直候选、hit-test/共享几何、stale/viewport transform），这只是手工几何 fixtures 的算法验证，不是字体测量或 FPS 结果。

**推荐结论：**Formula 用 basis + typed path + leaf/sequence boundary 提供合法逻辑相邻位置和结构垂直邻接候选；FormulaUI 用不可变、LayoutBasis 绑定的 LayoutPlan 提供视觉几何。水平由结构顺序推进；垂直优先“Formula 指定目标分支 + plan-local preferred-x 选点”；点击优先“最深结构区域限制 + 局部最近 stop”，缺少区域时采用相邻视觉行、横向最近与边缘夹取；同距按逻辑顺序稳定决胜。preferred-x 是 FormulaUI session/cursor 的瞬态局部状态。FormulaPosition 不含屏幕坐标；滚动、缩放、容器偏移由唯一 viewport transform 处理。几何 probe 与单一权威、DRAFT 的 LayoutPlan 和既有 basis/path 方向相符，足以支持进入本主题的**架构收敛**；但不冻结具体接口或证明真实平台质量。

## 6. 综合比较

| 评价维度 | A 不可变树 + typed edits | B Formula-owned mutable arena | C source buffer authority | D Expr authority |
|---|---|---|---|---|
| 结构/空槽正确性 | 强；结构和 incomplete 显式表示 | 可强；须维护 parent/field/link 不变量 | 中低；需解析恢复模板和词法边界 | 弱；作者记法/空槽不匹配 |
| 定位、嵌套编辑、selection | 规范 path 简单；新增通用 depth-first 范围探针覆盖分支裁剪与 edit-produced mapping；真实负载性能未测 | warm ID/邻居查找快；ID/快照/分支历史复杂 | 字符 caret 简单，结构 caret/selection 映射复杂 | 语义子位置，不包含作者输入位置 |
| Undo/Redo | 宿主快照/差量与纯编辑自然组合 | 内部日志快；宿主拒绝/回滚与候选隔离成本高 | 文本 undo 容易；结构化命令和 parser normalization 易脱节 | 只反映语义值变化，写作意图丢失 |
| 状态权威风险 | 低（遵守 Formula 输出、宿主接受） | 中；Formula 内部可控，UI 使用时极高 | 高；文本模型与 Formula 需双向同步 | 高；同一输入同时维护语义和作者记法 |
| 局部性能 | 常规树/数组足够；路径上 copy/映射可能是热点 | 已定位链接操作强，遍历/序列化/内存不免费 | 文本输入好；结构功能常触发解析或副结构 | 语义 lowering 与输入 UX 分层后才可用 |
| 扩展/交换 | typed node/codec evolution 有成本但边界清楚 | 内部节点可扩展，wire 仍要 codec | TeX 子集熟悉，非对称/宏支持成本高 | 共享数学节点要兼顾所有领域消费者 |
| 与 DRAFT 适配成本 | 低；填充未定细节 | 高（若改纯值接口）；中（若仅内部优化且保持外部纯变换） | 高 | 很高，责任越界 |
| 历史风险 | 需守住位置 mapping、槽 provenance、Undo 边界 | 需守住候选拒绝、无影子状态、ID 生命周期 | 重现旧字符串/解析不对称、多字段双真值问题 | 混淆记法与语义，无法无损继续编辑 |

**组合使用可行：**A 作为外部/公开公式值与算法契约；在确认实际 sibling/depth 负载确有热点后，Formula 内部可尝试暂态 arena/zipper 做一次变换，再原子投影回不可变候选，但不能使 UI 持有可写 arena，也不能改变一次宿主确认协议。LaTeX parser/serializer 作为明确子集适配；gap buffer 可用于临时文本/IME 输入 staging，确认后转换为单一结构提议；Expr 仅为 lowering 结果。不可把 A/B/C/D 同时发布成多份“等价可写公式真值”。

## 7. 建议方案与取舍

1. **Formula 结构**：先按 DRAFT 做递归 typed notation，explicit empty slot、grouping choice、incomplete state 与 opaque extension 明确区分。未知节点可以 opaque 保留，但不能假装可编辑/可解释；层数、节点数、载荷字节需有预算。
2. **位置与编辑**：规范位置先用绑定 basis 的结构路径 + 叶内局部 boundary；编辑沿旧树位置生成显式 old-path→new-path/boundary 映射。邻居 ID 可作为诊断提示，但本轮不需要它们保证映射正确。不要将 UI pixel、LaTeX UTF offset 或 Atom ID 直接当跨回执身份。跨 sibling 顺序过长后再评估持久向量/rope。
3. **状态与宿主回执**：Formula 是结构算法权威，宿主是产品状态/接受权威，FormulaUI 是只读镜像持有者。探针验证了单飞提议、session/object/sequence/source basis 匹配、有限文本缓冲重绑定、拒绝丢弃依赖输入和已送达外部更新后的旧回执失效。生产还需统一外部更新与回执排序；不得让 UI 候选变成第二份可写 Formula。
4. **撤销**：探针验证只将宿主接受的内容写入历史、连续输入按 group 合并、纯 selection 移动不进入历史，IME commit 为一个组而 update/cancel 不进入历史。Undo/Redo 仍由宿主/Document 执行；未定其正式快照/差量 schema，也未测长公式历史成本。
5. **存储 / 交换**：继续评审 §11 的显式 eMathica LaTeX-like 文本候选，并保留 tagged JSON 作为强对照；结构完整/空槽/未知扩展有 round-trip 约束。标准 LaTeX 输入/输出按能力表报告 `supported / unsupported / lossy`；拒绝无声降成 plain string。编辑会话若需恢复另行编码，不放进持久 Formula。
6. **语义**：FormulaInterpretation 在显式预期类型和政策下生成 MathSemantics Expr/Condition 与来源映射/诊断。Expr 不含 UI 状态，MathSemantics 不处理键盘事件。
7. **渲染与命中**：FormulaUI 的布局计划应服务 draw/caret/selection/accessibility/hit-test 一致映射；旧计划不命中新 basis。先保证全量重排/绘制正确，再以可测的局部布局缓存减少工作；不要把 MathLive RAF 合帧误说成子树增量渲染（算法研究报告已核实当前该实现为整场重绘）。

## 8. 后续实施顺序（按收益优先；本报告不执行正式开发）

| 顺序 | 下一步 | 收益 | 成本 | 主要风险/退出条件 |
|---:|---|---|---|---|
| 1 | 将 §5.3 的 tree order、结构裁剪、slot/父结构收缩和映射失败行为整理为受限 Formula 契约原型 | 高，利用已通过算法探针进入 Formula 后端实现 | 中 | 本轮顺序及收缩政策是实验约定，需明确审阅；不直接冻结公共 API |
| 2 | 在真实 Formula 节点类型上验证映射覆盖：group、opaque extension、矩阵/cases 身份及连续编辑映射；加入 adversarial/fuzz fixture | 高，验证探针以外的树形和映射全域性 | 中高 | 映射缺失时报 stale/unsupported，不靠重定位猜测 |
| 3 | 将本节假 host 流程接到实际 Formula 候选/映射与宿主版本事件，再验证回执和外部更新的统一排序 | 高，确认协议与真实结构编辑的交界 | 中 | 当前探针用字符串替身；跨通道竞态与真实历史未测 |
| 4 | 用获准的真实 Formula corpus 对三格式跑 round-trip/体积分布；评审 custom grammar 草案并让第二种语言独立实现同一 fixtures；补连续历史版本迁移 | 高，决定持久载荷是否真适用 | 中高 | codec 不能成为第二份可写 AST；schema 未评审前不加生产 codec |
| 5 | 在真实 FormulaUI 字体度量/排版上生成不可变 LayoutPlan，验证 caret、selection、hit-test 与垂直目标共用几何，再接入各支持平台 | 高 | 高 | 本轮仅手工几何；区域索引、真实字体/换行和平台坐标差异尚未测 |
| 6 | 对真实长公式做 release 性能/分配/帧测量，再决定 Array COW 是否够用，是否在 Formula 内部引入 arena/rope/增量布局 | 中高 | 高 | 不用本微基准阈值冻结实现；任何内部快路径须与纯编辑输出等价 |
| 7 | 逐目标平台验证 IME、触摸/指针、物理键盘、Accessibility/Semantics、读屏器和窗口焦点，再做宿主纵向集成与存储重开 | 高，接近产品体验 | 高 | Mac 单机结构原型不能代表 iOS/Android/Windows/Linux |

## 9. 未通过、未验证与剩余风险

### 已验证（本实验范围）

- `main.swift` 的 Swift 6.4 arm64 优化构建 PASS：嵌套结构插入/空槽填充、同层选区替换、数字局部编辑、basis stale 拒绝、内容快照 Undo、结构 JSON round-trip、opaque extension retention、受限 LaTeX 子集 round-trip、未知矩阵环境拒绝、notation/semantic 区别。
- `exchange_probe.swift` 的三个独立候选 parser/encoder 均对相同五个 Formula fixtures 精确 round-trip；包含 matrix/cases/cell ID、语义 sidecar、原始数字和 opaque 内容。一个窄 v0→v1 slot migration 与未知版本拒绝均通过。
- `structural_edit_probe.swift` PASS：除既有数字、路径、matrix/cases、空槽和局部编辑外，新增通用树序规范化、numerator→denominator、外层→深层 root、base→subscript、跨 cell、跨 cases row、slot 内容/包装删除、整模板收缩、ancestor/preceding sibling path rebase、数字叶跨 offset 替换，以及对代表性 fixture 的所有 caret stops 逐个验证映射目标有效或落入被选范围。旧 basis 与非法位置拒绝；既有 path、Point、zipper、hybrid 定位比较仍通过。
- `host_transaction_probe.swift` PASS：proposal/source basis 绑定；accept → 按最新确认 selection/source basis 发送下一提议；拒绝恢复确认值并丢弃依赖队列；兼容快速文本合并与 256 字符背压；旧重复回执、外部更新后的已接受旧回执、过期 basis 提交、closed/object switched 回执；宿主接受内容 Undo/Redo 分组；纯 selection 移动不进历史；IME update/commit 去重/cancel 及外部变化打断 composition。
- `navigation_hit_test_probe.swift` PASS：basis + typed path 的嵌套左右遍历；分数、根式槽、上下标、matrix/cases 的位置；结构/nearest/preferred-x/混合垂直算法；连续 Matrix 行移动的 preferred-x 漂移比较；数字叶内 offset、fraction/root/slot/script/matrix/cases/symbol 命中；重叠 superscript 区域优先、midpoint 固定 tie-break、边缘夹取；stale Formula/Layout basis 与字体度量版本拒绝；统一 viewport inverse 变换保持 FormulaPosition；同一 plan 提供 glyph/caret/selection/hit/vertical 几何。
- 5 次独立进程级查找微基准取中位数，数据如 §5。探针成功运行，不是统计显著性能证明。

### 未通过 / 明确拒绝

- `main.swift` 极简 LaTeX parser 拒绝 `matrix` 环境；后续 `exchange_probe.swift` 的专用 parser 则按其声明 grammar 成功读写 matrix/cases fixtures。两者都不宣称通用 TeX 支持。
- 首次使用系统默认 Swift module cache 编译被 sandbox 写权限阻断；改用 `/tmp/formula-editor-swift-module-cache` 后成功。不是源代码编译失败。

### 未验证 / 剩余风险

- Formula / FormulaUI / MathSemantics 均未在正式 Swift Package 中实现；本研究不验证 Package 可编译接口、依赖闭包或公开 API。现有三份 DRAFT 的所有规格仍需按其状态看待。
- 通用 selection/mapping、host transaction、navigation/hit-test 仍只由有限人工 fixture 验证，不是全树或全交互性质证明。未覆盖矩阵矩形 selection、row/cell 插删、结构节点 unwrap/merge、opaque extension 内部位置、复杂 group provenance、位置映射连续组合、backspace 跨结构策略、异步 host event channel 乱序、Document history 分支/持久化、非文本事件在 proposal pending 时的排队政策、真实字体/换行布局、glyph shaping、复杂 bidi/Unicode grapheme、触控采样、多指 selection 或平台 IME。mapping 表长深度成本、真实 hit index 内存与命中延迟未测。
- host transaction 探针用字符串替身且所有事件在单线程手动推进；未验证真实 Formula `applyEdit`/selection mapping、宿主事务并发、通知重排、撤销边界与产品会话生命周期。新 Formula 快照只在已知接受/外部更新通知后替换 UI 镜像；通知未送达的跨通道因果顺序仍是产品集成风险。
- 导航与命中探针用人为给定的 Legal stop 顺序、branch region 和矩形；它证明同一 Plan 内可闭合这些映射关系，但没有证明真实排版器能为所有 Formula 节点正确产出这些几何或结构区域。viewport 只测了 uniform scale + translation/scroll；旋转、嵌套 view transform、平台像素取整和 zoom-triggered reflow 仍待真实适配器/设备验证。
- 本机单次编辑/JSON encode/parser timings 未测 RSS、allocation、decode、存储 I/O、冷启动、长嵌套、实际 Formula node 分布和 60/120 FPS 帧预算；不能选择数据结构阈值。
- JSON 编码只是实验 envelope，没有完成规范化字段顺序要求、schema migration、未知核心节点、跨语言消费者、数字精确字面值策略或安全载荷预算。
- `main.swift` 的小 LaTeX 子集不处理宏、`\left/\right`、matrix/cases、双向文本、导入词法来源、原样空白、复杂 delimiter、标准环境或所有未知命令。`exchange_probe.swift` 只支持并测试其定义的 `\left/\right`、matrix/cases 子集，不能取代独立 parser/serializer coverage 审计。
- 第三方算法可参考但不复制：MathQuill MPL-2.0 的文件级义务需特别核验；MathLive 仓库许可文本属 MIT/Expat-style；MKE Swift 0BSD；Flutter math_keyboard BSD-3-Clause。实际依赖、字体/资源/传递依赖的完整许可证仍未审计。实验源码为本次新写的最小探针。
- 由于验证环境只运行 macOS，iOS/iPadOS/Android/Windows/Linux 输入、触摸、读屏、系统键盘及焦点行为全部未验证。

## 10. 最终判断

**位置模型的综合首选：basis 绑定的 typed hierarchical path 为规范位置；纯 Formula 编辑在返回新 Formula 时，同时返回由递归重建产生的 path/gap/leaf-offset mapping。**本轮复杂 fixture 表明，该方案可规范任意两处已建模 caret stop、裁剪跨层范围，并映射所有被检查的选区内外位置；不需要把 Point、stable-ID zipper 或 neighbour anchor 升为第二种位置权威。若 edit-produced mapping 没有目标路径/边界，映射必须 stale/invalid。path 地址数组与全位置映射在深树可能有 `O(P·D)` 辅助成本；真实公式上的压缩策略和性能仍待测。

**与最新交换格式结果一致的整体候选：不可变 Formula typed tree + basis/path 位置和显式映射 + 宿主接受/拒绝及内容历史 + FormulaUI 只读已确认镜像/瞬态组合 + 显式 eMathica LaTeX-like 作为可读持久/交换候选 + 有损范围明示的标准 LaTeX 边界适配。**JSON 是已经公平验证的结构对照，适合未来有强通用工具链需求时重开比较；它不是本轮推荐的文本首选。Package 间运行仍使用 Formula typed value，不把持久 codec 当编辑树或第二个可写公式权威。

**Formula 结构模型是否足以进入正式实现：就 Formula 后端的通用结构 selection 与单次编辑后 position mapping 算法，答案为“可以进入受限实现阶段”。**DRAFT 已给出的不可变记法值 + basis/path 位置边界足以承载该算法；本轮递归生成 path/gap/leaf mapping 能处理所列复杂 fixture，失败时不猜。无需为解决这些案例另建 Point/zipper 位置模型。

**Host transaction 对双权威的判断：**推荐模型下没有结构性双权威：Formula 执行纯结构变换；宿主独占接受后的 Formula、产品状态和内容 Undo/Redo；FormulaUI 只镜像宿主确认值并保存 selection、输入意图队列和 composition overlay。探针未让 FormulaUI 生成或保存可写 Formula candidate。拒绝清队列、旧回执按 session/object/sequence/basis 失效、host basis 在应用时复核，避免 UI 通过乐观镜像“先提交”。这只是受限时序验证；若后续 UI 将未确认 candidate 当作可编辑真值，或 Document 与局部 host history 各自独立提交同一内容，双权威风险会重新出现。

**是否足以进入 Formula 后端正式实现：足够，但范围限于受限的纯 Formula 值、结构编辑与位置映射实现。**host 状态机探针为纯编辑输出与宿主接受/拒绝之间提供了可行边界，不要求 Formula 持有会话或历史。它不足以冻结 FormulaUI / 宿主生产回执接口，也不足以开始真实平台输入纵切；进入这些阶段前应把探针接到真实 Formula candidate/mapping，并验证有序 host revision、Document history 和平台 IME 生命周期。

**Cursor navigation / hit testing 是否足以进入架构收敛：足够收敛职责和算法方向，未到冻结签名或平台实现。**FormulaPosition 保持 `basis + typed path + local boundary/offset`；Formula 定义逻辑相邻与结构垂直可达分支；FormulaUI 的 LayoutPlan 绑定 Formula 与度量/约束依据，并作为 glyph、caret、selection、hit-test 与垂直目标的共同几何事实；preferred-x 只留在 FormulaUI 瞬态 cursor state；屏幕坐标先通过唯一 viewport transform 转成 plan-local 点。人工 fixtures 已区分最近点的漂移/跨 branch 风险，并验证结构区域约束和 stale 拒绝。实现前仍要以真实 Formula 节点和真实度量证明 Plan 可完整生成这些 stop/region；设备测试决定触摸容差、动态字体、辅助技术和多平台变换策略。

这不表示可冻结全部公开 API 或开始 FormulaUI 产品纵切。**当前 DRAFT 的具体 node schema 仍不足以直接实现此前结构实验的所有 fixture：**matrix/cases 仍标记为需独立节点提案；slot/cell/row identity、subscript 与选区边界策略也须由 Formula 记法结构明确。这些节点不参与本轮 host transaction 状态机，也不阻塞所述受限 Formula 后端工作；它们仍是实现对应结构编辑案例的前置设计。本结论是位置表示和算法组合可行，不是批准这些节点进入正式 Formula。

实现前需明确并随后验证：树序对所有记法节点的定义；内部 branch 选区保壳、父边界整节点删除、slot 与 incomplete 的保留策略；matrix/cases 的 cell/row 身份与结构删除规则；数字词面拆分、offset 单位及空 token 规则；未知 extension 的原子命中行为；长公式 mapping 表成本；跨多次接受编辑的 mapping 生命周期。宿主仍接纳/拒绝候选并持有已接受状态，FormulaUI 仅消费已接受值与映射，MathSemantics 不接收键盘或结构 selection。

本结论不更改 DRAFT 或 Package 边界。MathSemantics 继续只承接显式解释结果，不处理键盘/编辑位置；Formula 是纯结构编辑权威；宿主接受/拒绝并拥有产品状态和已接受历史；FormulaUI 只负责会话、输入适配、排版和触控命中，不维护第二份可写 Formula。

## 11. 三种语义交换格式的公平对照实验

本节是本次新增的 codec 可行性探针；替代 §5 中“核心编辑探针”所附的极简 LaTeX parser，不能把先前小 parser 当作自定义格式代表。源码为 [exchange_probe.swift](Formula-Editor-Core-Feasibility-Experiment/exchange_probe.swift)，与 `main.swift` 一样是临时隔离实验，不是正式 codec/Package。

### 三个实际实现的格式候选

1. **标准 LaTeX 子集 + 少量扩展**：`\frac`、`\sqrt`、`^`/`_`、`\left...\right`、matrix/cases 环境；eMathica 扩展负责版本标记、slot/incomplete、cell/row identity、opaque extension、语义投影引用。无需宏展开或通用 TeX 引擎，但解析器实现了本试验声明的完整子集。
2. **明确结构命令的 eMathica LaTeX-like**：`\emFormula{version}{...}` 外层，内部使用 `\emFrac`、`\emRoot`、`\emSub`、`\emSup`、`\emGroup`、`\emSlot`、`\emIncomplete`、`\emMatrix`、`\emCases`、`\emOpaque` 等确定节点命令；`emSemanticProjection` 是单独的、绑定来源 basis 的语义快照 sidecar，不替代 Formula 记法。
3. **版本化 tagged 结构编码**：compact JSON envelope (`format/version/root/semantics`)，节点用稳定 `kind`、命名 attributes 和 children 编码；矩阵显式维度、cell IDs 和 opaque payload 均保留。

三种候选输入完全相同的五个 Formula fixtures：`core`（分数、根式、上下标、显式括号分组、`1.00`/`001.20` 原记法，以及一条带 FormulaBasis 的 Expr 符号引用 sidecar）；`incomplete`（分母嵌套 slot + incomplete 原因）；2×2 `matrix`（四个 cell ID、原始数字和空 cell）；多行 `cases`（row ID、值、条件与不完整条件）；`extension`（unknown extension namespace/version/payload）。sidecar 仅在 `core` 存在，并在三格式中一致编码/解码；它携带 `sourceBasis/resultKind/symbolDeclarationID`，不是第二个可写公式根。

### 往返、迁移与版本结果

Swift 6.4 arm64 macOS 优化构建成功。五个 fixtures 的 Formula 结构在**三个实现中均逐值相等往返**，包括数字原字面、分组、命名 slot、incomplete reason、matrix dimensions/cell IDs、cases row IDs 与 opaque payload；sidecar 也逐字段相等。每种格式另测一条 `v0 → v1` slot 命令迁移（`eEmpty → eSlot`、`emHole → emSlot`、tagged `empty → slot`），全部通过；版本 `99` 被三种 decoder 明确拒绝。

这证明：自定义 eMathica LaTeX-like 在**明示的 Formula 子集**上可作无损结构交换候选，文本载体不会天然导致有损。它没有证明通用公式语法、完整 Expr/Condition snapshot、未知未来版本无损转存或真实持久层迁移。迁移证据只包含一个节点 alias，不是 schema migration 覆盖结论。

### 体积与编解码成本

以下 bytes 是每个独立 payload 的 UTF-8 字节数（JSON 为编码字节数）；每个候选都包含相同版本头/sidecar政策。组合五个 fixture 的结果：

| Fixture | 标准 LaTeX + 扩展 | eMathica LaTeX-like | tagged JSON |
|---|---:|---:|---:|
| core（含语义 sidecar） | 173 | 300 | 1,157 |
| incomplete | 81 | 92 | 301 |
| matrix | 125 | 170 | 597 |
| cases | 148 | 160 | 584 |
| extension | 93 | 109 | 298 |
| **合计** | **620** | **831** | **2,937** |

在这些 fixtures 上，自定义 eMathica 文本比标准+扩展大约 34%，但比 tagged JSON 小约 72%；JSON 约为标准+扩展体积的 4.7 倍。数字是此实验 grammar/JSON 表达的实际体积，不可外推为用户文档平均压缩比。

编解码在同一 `core` fixture 上各执行 5 个 trial，每个 trial 100 次；表中为同一进程 5 trial 中位数、单位 ms/100 次。程序重复运行后趋势一致：

| 候选 | Encode ms/100 | Decode ms/100 | Fixture node/字节规模 |
|---|---:|---:|---|
| 标准 LaTeX + 扩展 | 0.421 | 1.189 | core + semantic sidecar；UTF-8 173 bytes |
| eMathica LaTeX-like | 1.200 | 1.019 | core + semantic sidecar；UTF-8 300 bytes |
| tagged JSON | 3.354 | 2.929 | core + semantic sidecar；1,157 bytes |

这是实验 parser、编码器与数据形状的微基准，不是格式固有复杂度证明：两个文本 parser 是本文件专用递归下降实现；JSON 每次创建 `JSONEncoder/JSONDecoder` 并完整构造 typed wire nodes；没有测磁盘/压缩/大批量、冷启动或多语言解析。可确认的只是本实现绝对成本很小，且无理由因字节数单独排除某候选。

### 可读性、跨语言成本、扩展和风险

| 维度 | 标准 LaTeX 子集 + 扩展 | eMathica LaTeX-like | tagged JSON |
|---|---|---|---|
| 人类可读性 | 常见公式最自然、最短；扩展区域能看懂但不是标准宏 | 命令较长，但 `emFrac/emSlot/emMatrix` 明示结构角色；不是通用 TeX 文档 | 标签可读、字段冗长；适合工具检查而非直接数学书写 |
| 解析确定性 | 子集语法可确定；standard TeX parser 仍需 profile 和扩展 hooks | 命令 grammar 最直接；须维护自己的语法规范和 parser | JSON tokenizer/decoder 广泛存在；需要额外 typed schema 校验 |
| 跨语言实现成本 | 中高：TeX lexical rules、extension macro、环境、delimiter 和版本 profile | 中：一个小型、规范化递归 grammar；每种语言需要实现/生成相同 AST mapping | 低到中：语言有 JSON 库，tag/arity/unknown policy 仍要复刻；生成工具成熟 |
| 版本/迁移 | vanilla TeX 无统一 Formula schema version；扩展 profile 能标版但旧命令迁移需表驱动 | 外层版本直观，node command alias 可迁移；命令改名需兼容窗口 | envelope 与节点 kind 容易显式迁移，字段缺省/未知 kind 仍要定策略 |
| 主要风险 | 把 eMathica 扩展误称成普通 LaTeX；扩展前缀、版本协商、未知命令策略 | 自定义生态依赖自有 grammar/schema；别把读起来像 LaTeX 等同标准 TeX 互操作 | JSON 可 parse 不等于结构合法/语义可解释；体积和泛化 schema 演进仍需预算 |

**推荐（待评审）**：若任务目标是 eMathica 自己维护一个人可读、精确保留 Formula 结构的持久/交换文本，采用方案 2 的显式命令 grammar 做下一步真实数据可行性验证。它用较短、无歧义的命令保存同一子集，结构、incomplete 和 semantic snapshot 独立表达；实验中的体积/成本均可接受。方案 1 保留为标准 LaTeX-like 导入/导出 profile，不作为内部永久 schema，因为关键槽、cell identity、extension 和语义依据仍依赖 eMathica 命令。方案 3 若未来存在多语言文档工具/通用 JSON pipeline 等强消费者，可能更优；本实验不能证明其体积开销在真实文件中重要。

这个建议不冻结文字命令或 wire compatibility；D04 状态和后续门槛见[架构决策状态表](Architecture-Decision-Status.md)。Package 间运行时用 Formula typed public values；序列化格式只在持久化/外部交换边界调用。语义快照若纳入 payload，需作为独立派生字段绑定 Formula basis、scope/version/result kind；旧快照不能用名字重绑到新来源。Formula source 是作者权威，MathSemantics 是解释结果；编码两者不意味着两者可独立修改。

### 未验证项目

- semantic sidecar 只验证单个 symbol declaration reference，没有编码真实 MathSemantics.Expr/Condition 节点树、绑定范围、多来源 source map、诊断、作用域失效或迁移。
- v0 迁移只覆盖一个 slot 命令/tag alias；没有历史实际文件、连续多版本、缺字段、删字段、未知 kind 重存、降级读取或 round-trip-after-migrate corpus。
- 自定义 grammar 没有正式 ABNF/文法文档、独立第三方语言实现、fuzz/坏输入深度测试或兼容 fixture corpus；实验 parser 的 PASS 只对自己产出的合法小子集成立。
- 不覆盖一般根指数、脚本组合书写差异、matrices/cases 高维/不规则行、分隔符/宏、数学字体/Unicode normalization、精确有理/浮点/literal policy、用户扩展命名冲突和安全资源预算。
- 本实验不测真实 `.emathica` 文件体积/公式数量/读取频率/持久化 I/O。需要从获准的脱敏样本统计真实节点 mix、扩展和不完整 Formula 比例后才能决定字节开销是否重要。
- 版本 `99` 拒绝证明 fail-closed 分支可工作，不代表系统能无损保留未知未来 schema；unknown node 保留规则仍须指定。

**下一步顺序**：先从历史/产品样本抽取同意使用的 Formula corpus，跑三种 codec 做全量 round-trip/大小分布；其次把 custom grammar 写成可审阅的版本草案并由第二种语言独立实现相同 fixture corpus；随后验证真实历史版本 migration 与 unknown round-trip；最后在代表性长文档上测读写、峰值内存与解析时延。完成这些前不进入生产 codec 实现。
