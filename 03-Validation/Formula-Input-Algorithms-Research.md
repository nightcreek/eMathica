# Formula 输入算法源码研究

状态：**源码研究报告 / 支持 Formula 与 FormulaUI 的 DRAFT 设计；不是实现、架构决策、移植许可审查或产品验证。**

研究日期：2026-10-08。8 个上游仓库以该日克隆到仓库外的 `/private/tmp/eMathica-formula-input-research/`；下文的来源链接固定到本次检出的 commit。只读检查关键实现，没有运行第三方测试或基准，也没有复制代码。

## 1. 当前设计约束与结论摘要

本报告遵循现行边界：[Formula](../02-Packages/Formula/Design.md) 拥有不可变公式记法、纯结构编辑及可追踪的语义解释；[FormulaUI](../02-Packages/FormulaUI/Design.md) 拥有排版、输入会话、平台键盘适配、命中与呈现；[MathSemantics](../02-Packages/MathSemantics/Design.md) 只处理数学值/结构语义；宿主决定作者权威、接受或拒绝候选并发布产品状态。上述文档均为 DRAFT，签名未冻结。

研究结论：

1. **最值得借鉴的是算法，不是整套编辑器。** MathLive 的语义 Atom 树、源结构位置、编辑意图分派、占位符规则、撤销分组、IME 生命周期和命中路径最完整；MathQuill 对局部树操作、结构光标和垂直移动的实现很有启发，但强耦合 DOM 与可变模型；MathKeyboardEngine.Swift 有可读的结构槽位、模板插入和跨层方向导航，可用作最小算法参考。
2. **实时编辑不能依赖 LaTeX 字符串作为可写中间状态。** SwiftMath/iosMath 的显示解析树、MathQuill 的 DOM 树、Flutter 的 TeX 节点树都为各自编辑器服务；Formula 需要维持自己的结构权威。字符串适合作为导入/导出边界，不适合作为每次按键后的主编辑状态。
3. **FormulaUI 保留瞬态输入状态，Formula/宿主保留作者状态。** IME composition 可以显示临时覆盖；结构键击形成带源版本和结构位置的操作提议。提交候选由 Formula 的纯变换产生，宿主回执确认后 FormulaUI 才更新其只读镜像。布局可以显示明确标记为 pending 的候选，但不能因此宣称已提交。
4. **增量 UI 刷新不等于增量数学权威。** MathQuill 直接修补 DOM，MathLive 对脏字段合帧后重新渲染；这些优化建立在编辑器拥有单一可变模型的前提。Next 可先采用输入合帧、纯编辑候选和布局复用/局部重排实验，必须保留公式依据与布局依据，旧计划不得命中新内容。
5. **排版项目不是输入系统替代品。** iosMath 与 SwiftMath 可以研究结构位置、占位、显示边界和字形度量到命中位置的映射；当前源码没有完整输入会话、撤销或宿主确认实现。MathKeys 提供的是通用 iOS 键盘扩展机制，不理解数学结构。

## 2. 项目、版本、许可证与维护观察

“维护观察”仅据本次检出的默认分支最近提交时间和仓库形态；不是对维护者承诺或未来维护的判断。浅克隆记录的是检出 HEAD，不代表最新发行版，也不等同于语义版本。

| 项目 | 检出版本 / HEAD / 提交日期 | 许可证（仓库声明） | 本次看到的维护信号 | 研究定位 |
|---|---|---|---|---|
| [MathLive](https://github.com/arnog/mathlive) | `master` 分支快照；`1a615a27f68f23916679f2d4621a42148e35a6eb` / 2026-09-30（未固定发行 tag） | MIT/Expat-style permissive license（仓库自定义许可文本，非 SPDX `MIT` 标识）；保留版权/许可和免责声明 | 活跃，近期持续修改 | 最完整交互编辑参考 |
| [MathKeyboardEngine.Swift](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift) | `main` 分支快照；`e0ee329e4c388d176b7aee3fc6025e33f21a641d` / 2024-03-02（未固定发行 tag） | 0BSD | 近期活动较少；仓库组织仍发布多语言版本 | 槽位树、模板和导航算法参考 |
| [MathEditor](https://github.com/kostub/MathEditor) | `master` 分支快照；`2b2a609e55aeeb5d1167fa911ac6338e299e2797` / 2018-01-22（未固定发行 tag） | MIT | 老 Objective-C/UIKit 实现，检出历史较久 | 结构命中、键盘编辑的历史案例 |
| [MathQuill](https://github.com/mathquill/mathquill) | `master` 分支快照；`1cbc1c4128ec87db3733bc99965522f7d62cde75` / 2025-06-02（未固定发行 tag） | MPL-2.0 | 仓库说明恢复活跃开发；近期有维护提交 | 可变树、DOM/布局同步、导航参考 |
| [Flutter math_keyboard](https://github.com/simpleclub/math_keyboard) | `main` 分支快照；`7ce564208809447c7da2284eb9eed0d4fb45c9a1` / 2026-09-19（未固定发行 tag） | BSD-3-Clause | 活跃，近期有功能/缺陷修订 | 轻量 TeX 树、软/物理键盘集成案例 |
| [iosMath](https://github.com/kostub/iosMath) | `master` 分支快照；`b2b19a892c54c5fd2b6cd87ee60d3339d5587550` / 2026-08-22（未固定发行 tag） | MIT；捆绑字体/资源须分别核对其许可 | 活跃维护显示/解析代码 | 只看结构与命中辅助 |
| [SwiftMath](https://github.com/mgriebling/SwiftMath) | `main` 分支快照；`1d2c90827e9c3908269d810d055fb03b7da5fd53` / 2026-06-29（未固定发行 tag） | MIT；字体文件含单独许可材料 | 活跃，Swift 改写/扩展持续提交 | 只看 MathList/Index/显示映射 |
| [MathKeys](https://github.com/lixiii/MathKeys) | `master` 分支快照；`c6cf5461757a55a65c27487d6e0b998fa7c0bd11` / 2019-11-19（未固定发行 tag） | MIT | 旧 iOS 键盘框架样例，当前检出较陈旧 | 通用自定义键盘平台适配参考 |

本次没有审计各仓库完整贡献历史、漏洞响应、依赖树或许可证对所有资源/字体的覆盖。上游代码仅用于研究；若以后考虑直接依赖或移植，需按具体文件、字体、商标和传递依赖重新做法律/安全审查。MPL-2.0 的文件级 copyleft 与其他许可不同，应优先采用行为学习或独立重写，不把“可用开源代码”理解成可无条件复制。

## 3. 逐项目算法分析

每项分为**源码证实**、**推断/建议**和**未验证**。复杂度是根据已读数据结构和循环/数组操作推导的数量级，不是基准结果；令 `n` 为公式节点数、`d` 为嵌套深度、`k` 为同一序列/分支长度。

### 3.1 MathLive — 完整交互编辑器参考

**源码证实**

- `Atom` 是拥有值/命令/类型、parent/branch、命名分支和数组 cell 分支的结构节点；节点有用于映射 DOM 的 `id` 与结构变化计数。显示 `Box` 独立从 Atom 构造。Placeholder 是明确节点并可捕获选择。模型保存 root、position、anchor、selection；`getState`/`setState` 序列化整个结构与选区。
- 命令层把操作分派给 model、mathfield 或虚拟键盘。插入/删除明确标记内容和选区变化，调用 snapshot；删除处理占位符替换、跨上下文选区、表格区域和结构父节点清理，远比字符串退格复杂。
- 横向/结构导航依赖 Atom 父子分支；数组用 row/column branch。触控流程用显示几何找近邻 Atom，再沿父链检查 `captureSelection`，最终映射为模型 offset；点击中点和方向 bias 决定落在原子哪一侧。拖动选区将 anchor 与 focus offset 分开。
- UndoManager 有 1000 项上限，以 `ModelState` 快照存 content+selection；同类 `op` 通过移除前一快照合并，selection 变化/特定命令可结束合并。撤销恢复快照并发出 historyUndo/Redo 状态。
- 输入法更新/结束被独立处理；当前实现临时在模型树里插入/更新 `CompositionAtom` 并在 composition end 移除，再交由正常输入路径处理。物理输入会把连续字符放入 inline shortcut buffer，寻找快捷命令最长匹配；快捷转换可由 backspace 撤回。虚拟键盘共用命令注册/反馈路径。
- 修改后 `requestUpdate` 用 `requestAnimationFrame` 合并脏更新；随后 `render()` 从根 Atom 构造整场公式内容并替换 mathfield 的 `innerHTML`。这是 whole-mathfield rerender，不是 subtree incremental rendering。点击/选区变化会失效 Atom bounds cache。布局计划并非持久跨版本对象。

**复杂度/风险推断**：局部结构编辑沿树路径工作，但分支 children 的插入/删除会移动同级数组项；访问 offset/序列化可能遍历大量节点。完整快照约为 `O(n)` 时间与空间，最多保留 1000 份，编辑长公式时可能成为内存/复制成本。触控命中最坏约 `O(n)`；实现会按父/分支几何边界剪枝、对数组先缩小到较近一行，并使用 query-local memo 与 Atom bounds cache，但宽重叠结构或不利几何仍可能遍历大部分节点。`requestAnimationFrame` 只负责合并/调度更新；调度后的当前 `render()` 仍重建并替换整个 mathfield 内容，不是子树增量渲染。

**可借鉴**：Formula 的命令应为带类型的结构操作；结构选区需明确 anchor/focus 与源依据；占位符/空槽要有合法模型状态；撤销应按操作语义分组；IME 组合与最终记法输入要分开；命中计划需映射为结构位置并携带公式版本。

**不应直接移植**：MathLive Atom schema/LaTeX 语义树、HTML/DOM id、offset 坐标、浏览器输入事件、整树快照策略和全局 MathLive keyboard state。它们属于另一套数据权威、平台和语义支持范围。其 composition atom 在模型中，而 Next 当前 DRAFT 把 composition 定为 FormulaUI 本地覆盖，需维持本项目既定边界。

### 3.2 MathKeyboardEngine.Swift — 结构槽位与导航参考

**源码证实**

- `KeyboardMemory` 指向一个根 `Placeholder`、当前插入位置、选区边界引用和 selectionDiff。叶节点/分支节点是类；`BranchingNode` 持有从左到右的占位槽，每个槽容纳节点数组，并反向链接到父节点。
- `insert` 将节点插入当前占位槽或当前节点之后；分支模板本身提供 `getMoveUpSuggestion`/`getMoveDownSuggestion`，通用导航向祖先逐层询问建议目标。左右移动则在当前序列和相邻槽之间推进。
- 选择用左右边界对象身份和步进差表示；删除根据当前节点、空槽/相邻结构决定删除或退出槽位。Fraction、Matrix、Power、Subscript 等有专属 branching node 和操作测试。
- 屏幕显示通过遍历树生成 LaTeX 字符串，在当前点和选择边界插入 TeX 标记；引擎自身不是布局或触控命中实现。

**复杂度/风险推断**：数组插入/删除和 `indexOf` 为 `O(k)`；向上/下导航为 `O(d)` 次父层建议查询；从树生成整个 LaTeX 为 `O(n)`。引用身份让同一进程内节点定位简单，但没有持久稳定节点键、不可变版本或宿主回执机制。删除行为有不少模板特例，扩展新结构需同步提供方向提示和编辑语义。

**可借鉴**：将垂直移动规则挂在结构类型/布局可访问槽，而非全局硬编码；一个结构模板提供必需槽位及默认落点；轻量光标路径逐层跨分支。

**局限/不移植**：其 `KeyboardMemory` 同时持有可变公式、光标、选择，编辑后生成字符串作为呈现输入；不负责数学解释、屏幕命中、撤销或宿主确认。因此借用行为规则即可，Formula 的不可变编辑结果、来源依据和位置映射需重写。

### 3.3 MathEditor — 原生结构命中历史案例

**源码证实**

- UIKit 的 `MTEditableMathLabel` 持有可变 `MTMathList` 和 `_insertionIndex`。插入索引是嵌套 path：atom index 加 subIndexType（fraction numerator/denominator、radical degree/radicand、sub/superscript、nucleus 等）。键盘直接修改列表，再设置 label 的 mathList 并更新 caret。
- `MTDisplay+Editing.closestIndexToPoint` 在当前行的 display children 中比较 bounding rect 和点的 Manhattan 距离；选出一个子显示对象后递归下钻，并将分数、根式、上下标的命中包装回结构 sub-index。caret 位置用相同的路径反查显示对象。
- 代码针对复合字符/Unicode code point 与 NSString index 做转换。Fraction 等编辑通过路径分发到嵌套 MathList；键盘输入改变键盘模式。

**复杂度/风险推断**：每层命中扫描当前行 display items，最坏全公式节点；递归深度 `O(d)`。显示与可写 `MTMathList` 是同一编辑器的模型，`insertionIndex` 以列表下标作路径，插入前后必须手工调整。报告中可见局部路径逻辑，不代表完整现代 IME/撤销体验。

**可借鉴**：LayoutPlan 应给结构位置到屏幕边界的双向映射；对可重叠的脚标/基线候选使用几何距离，并显式处理边界；编辑位置需要区分结构槽与显示字符索引。

**局限**：项目年代久、UIKit/Objective-C、输入和显示强绑定；没有观察到宿主确认/版本冲突协议或结构化撤销管理。只作命中与 caret 映射的历史案例，不能以此替代 FormulaUI 的多平台计划。

### 3.4 MathQuill — 可变树、光标与局部 DOM 同步

**源码证实**

- `tree.ts` 的 `MQNode` 使用 parent 加左右 sibling 链（以 0 为边界）；`Fragment.adopt/disown` 统一维护相邻节点、父引用和 DOM fragment，支持把连续节点范围作为单元挪动。命令节点为结构块拥有子块。
- `Cursor` 是一个 `Point`，由 parent + 左/右邻节点表示，不是文本 offset。插入/删除结构通过 Cursor 和 `Fragment` 操作树；`commands/math/commands.ts` 的分数、上下标、括号定义各自处理进入/离开子块、自动包围、选择和删除边界。
- 垂直移动时缓存源块的 Point，若目标块有缓存就恢复；否则用当前 caret 的 x 坐标调用目标块 `seek` 找横向最近位置。
- 插入/删除调用 siblingCreated/Deleted 和受影响节点 `reflow()`；DOM 被对应 node/fragment 直接更新。输入事件经过隐藏 textarea/keystroke services，鼠标服务将 DOM 几何转换到 Cursor/selection。`edit` 回调通知外部编辑已发生，但编辑器内部已持有并改写树。

**复杂度/风险推断**：`Fragment.disown()` 只改写 fragment 两端与相邻节点/父节点端点，接近 `O(1)`；`Fragment.adopt()` 会遍历 fragment 的 `k` 个节点，重设每个节点的左右邻接和 parent，因此为 `O(k)`。单个左右移动为 `O(1)`；跨父块/结构寻路为 `O(d)`。`seek` 和 DOM 几何依赖受影响视觉块。局部 DOM 更新非常响应，但将数学状态、渲染节点和事件生命周期紧耦合，难以直接替换为纯 Formula 后端或跨线程计算。

**可借鉴**：结构光标可表达为版本绑定的“相邻位置/路径”，而不是 UTF/LaTeX offset；结构节点显式拥有子块与自己的左右进出规则；局部编辑产生明确的受影响祖先链；纵向移动保存期望 x 或目标块位置，减少视觉跳动。

**局限**：DOM 即视图又是编辑操作依赖；编辑器本地树是权威，外部回调没有接受/拒绝回执；未发现专门的结构化 UndoManager（这是本次源码搜索结论，不是对所有浏览器原生行为的断言）；MPL-2.0 有文件级再分发义务。适合学习数据结构和局部更新，不适合直接依赖/移植到 Swift。

### 3.5 Flutter math_keyboard — 小型树和模板启发式

**源码证实**

- `TeXNode` 由可变 children 数组、parent 与 `courserPosition` 构成；光标作为 `Cursor` TeX 子元素插入/移除，空节点导出 `\\Box`。`TeXFunction` 有一组参数 TeXNode。控制器重新遍历全树拼出 TeX，并通过 `ChangeNotifier` 通知视图重绘。
- 插入 fraction 会从当前 cursor 向左提取分子：数字扩展到整个连续数字，括号用栈找匹配，前一项是幂时递归扩展；根据空序列、左括号和运算符判断是否创建空分子。插入 power 有相邻幂限制。左右移动会进入函数参数或跨出函数；删除也通过 `goBack(deleteMode:)` 规则处理。
- 物理键盘由 Flutter `Focus.onKeyEvent` 接收；屏幕键盘按钮调用同一 controller。Tap 目前用于 focus/打开自定义键盘，没有把点击坐标映射到公式内部 caret。显示端把拼出的 TeX 交给 `flutter_math`；表达式转换由 `math_expressions` 另行承担。
- **Accessibility / Semantics 与焦点路由**：字段以定制 `Semantics` 暴露为只读 text field，提供公式可读值/光标上下文；其内部排版字形语义被排除。键盘按键、键组、变量/函数区有可本地化语义标签。字段通过 FocusNode 打开 overlay 键盘，键盘有独立 FocusScope；普通 Tab（键盘已打开时）进入首键，Shift+Tab 保留反向焦点遍历，键内 Tab/Shift+Tab 到达边界时分别回字段或离开键盘到后续控件。Escape 会关闭键盘并按来源把焦点还给字段，避免字段焦点回调立刻重开。启用 accessible navigation 时，字段失焦不会因屏幕阅读器探索键盘而自动关闭 overlay；提交或返回手势仍可关闭。物理键盘事件与屏幕键盘按钮最终共用同一个编辑 controller；字段语义标为只读，避免系统把自定义结构输入误当普通文本输入。
- 未见一般范围选区、多选、结构撤销/重做、IME composition 与版本回执实现。

**复杂度/风险推断**：数组中间插入/删除和 `sublist`/`removeRange` 为 `O(k)`；字符串化、解析/呈现通知约 `O(n)`。分子提取是为字符级 TeX 节点补充数词/括号/幂规则，操作成本与相关前缀长度成正比；更复杂的隐式乘法、函数与选择场景会增加启发式分支。

**可借鉴**：在软键盘与物理键盘间复用同一 typed command；结构模板自动进入最常用空槽；显式分隔小数显示与规范值；为无坐标命中场景提供可访问键盘操作。

**局限/不移植**：TeX 中间树并非稳定数学 AST；函数/分式模板采用工程启发式包裹此前节点。宿主状态即 controller 可变状态，无候选确认/拒绝。可借鉴输入路由和错误案例，不应继承其分子判断作为 Formula.applyEdit 规则。

### 3.6 iosMath 与 SwiftMath — 只研究输入/排版交接

**源码证实**

- 两者提供可构造的 MathList/MathAtom、分数/根式/脚标等子结构及 placeholder atom；SwiftMath 的 `MTMathListIndex` 把 atom index 与递归 subIndex/subIndexType 组合为嵌套路径，并给出前后位置、层级进出等路径操作。
- `MathEditor` 的命中算法扩展使用 iosMath display tree 的各级边界和 index，把屏幕点映射回 MathListIndex；iosMath/SwiftMath 核心自身是解析/排版/绘制路径，不含完整数学键盘、输入会话或宿主提交协议。

**可借鉴**：嵌套结构位置使用分支种类加局部位置的 typed path；占位符保留为可见/可选编辑位置；命中与 caret 几何必须通过同一 display/layout 产物映射。

**局限**：它们的 atom 类型为 TeX 排版/书写模型，不等于 Next Formula 记法或 MathSemantics；引入渲染器会带来平台、字体与许可依赖，不在本轮建议。SwiftMath 含字体资产及第三方字体许可证，MIT 不能覆盖所有字体资源。

### 3.7 MathKeys — 通用键盘扩展，不是数学输入算法

**源码证实**：`KeyboardInputViewController` 构造通用按键视图与动作处理器；`StandardKeyboardActionHandler` 按点击/长按/重复动作，通过 `UITextDocumentProxy` 插入或删除文本并发出反馈。没有公式树、结构选区、公式位置或数学模板。

**建议与局限**：只可作为 iOS 系统键盘扩展生命周期/硬件键盘、反馈、代理调用的旧实现案例；eMathica 首期应先由 FormulaUI 内嵌键盘能力与宿主编辑会话配合，不应为了按键视图复用把结构操作压成文本代理。是否需要独立系统级键盘扩展是另一个产品决策，不由本仓库或该项目的存在推出。

## 4. 技术对照

| 方案 | 主模型/位置 | 编辑与撤销 | 命中/导航 | 更新模型 | 对 Next 的适配成本与风险 |
|---|---|---|---|---|---|
| MathLive | 多分支 Atom 树；线性 offset + 结构 selection | typed commands；完整状态快照、同类合并 | 几何到 Atom/offset；最坏 `O(n)`，有几何剪枝、数组行缩小和 cache | RAF 合帧后 whole-mathfield rerender | **中高**：行为覆盖强；Web/LaTeX 模型、可变权威与 DOM 均需重写 |
| MathQuill | parent/sibling 可变树；Point=左右邻居 | 就地拼接/删树；本次未见结构撤销管理 | 树规则 + DOM seek；垂直 x 缓存 | 局部 node/DOM reflow | **高**：局部更新优秀；树、DOM、事件混合及 MPL 风险 |
| MathKeyboardEngine.Swift | 分支节点 + 有序 Placeholder 槽；对象身份光标/选择边界 | 就地数组改动；无撤销实现 | 结构类型提供上下槽建议；无像素命中 | 序列化完整 LaTeX | **中**：Swift 概念好懂；行为特例、无版本/身份迁移/宿主协议 |
| Flutter math_keyboard | TeXFunction/TeXNode 数组树；cursor sentinel | controller 就地编辑；本次未见 undo/redo | 结构左右跨槽；tap 不定位 caret | 每次通知拼整棵 TeX 并重建显示 | **中**：软/物理输入路径有价值；解析启发式和树同步风险 |
| MathEditor | MTMathList + 嵌套 MathListIndex | 原生列表插入/移除；缺现代会话协议 | display rect 扫描并递归到结构 path | label/layout 与 caret 同步 | **高**：命中例子直观；旧 UIKit/Objective-C 强耦合 |
| iosMath / SwiftMath | MTMathList/Atom；递归 MTMathListIndex | 核心无完整编辑器 | 核心仅排版相关位置，不含完整编辑命中协议 | 排版树/显示对象 | **高**：可看结构和度量；不作为编辑内核，需审字体与平台 |
| MathKeys | 文本代理 + 键盘动作 | 文本插删 | 无公式位置 | UIKit 自定义键盘视图 | **低（仅平台）**：不覆盖公式输入语义，不应作为算法依赖 |

只读架构约束下的关键权衡：纯不可变 Formula 编辑操作易于宿主确认、撤销和冲突检查，但若每键对全量树深拷贝并做完整排版可能慢；可用结构共享/局部编辑计划与 LayoutPlan 缓存优化，前提是版本依据可检查。成熟可变编辑器显示的“零拷贝/即时 DOM”性能，不能证明其数据模型适用于异步宿主回执。

## 5. 对 Formula / FormulaUI 的建议

以下是研究建议，不修改现有 DRAFT、不冻结 API，也不创建 Package。

### Formula：结构编辑后端

1. **参考 MathLive/MathKeyboardEngine 的 typed command + Formula 纯变换。** 一个按键最终应映射为明确结构操作（插入原子/模板、填槽、删除节点或边界、移动结构位置、替换范围），而非拼接任意 LaTeX 后重解析。
2. **采用版本绑定结构路径与显式映射。** 位置可以是 `FormulaBasis + branch path + local boundary`；编辑返回旧位置到新位置的映射/失效诊断。不要把 MathQuill 的对象指针、MathLive offset、UI 像素或 LaTeX 字符索引作为跨回执稳定身份。
3. **空槽/incomplete 是一等记法状态。** 借鉴 MathLive Placeholder、MKE Placeholder 和 MathList placeholder；Formula 决定哪些槽在结构上合法，FormulaUI 决定占位如何画。它们不能隐式转成 0、空字符串语义或完整 Expr。
4. **结构编辑与语义解释分离。** 键盘插入 `sin`、幂或分数只构造书写结构；只有 Formula Interpretation 再按显式规则映射 MathSemantics。不得因渲染外观自动断言函数/乘法语义。
5. **Undo/Redo 用宿主可接纳的变更记录设计。** 从 MathLive 学习按操作类型分组和边界停止合并；优先由宿主/Document 的候选历史持有接受的公式状态。Formula 可返回逆操作/位置映射所需信息，但不增设隐藏全局撤销栈。

### FormulaUI：实时输入与显示

1. **输入解释和结构编辑拆开。** 平台键盘、虚拟键盘、快捷命令输出同一输入意图类型；FormulaUI 将其绑定会话 ID、公式 basis、选区/结构位置和序号，再请求 Formula 纯编辑候选。
2. **Composition 只作本地瞬态覆盖。** 采用现行 DRAFT 的 composition preview：输入法 update 更新 overlay，不反复提交符号；确认时形成一次结构提议，取消或来源版本变化时清理。MathLive 的 CompositionAtom 是事实参考，但其模型权威不能照搬。
3. **单在途编辑提议 + 新依据重定位。** 初始实现可保持 DRAFT 的单在途编辑回执；后续键入短队列必须按接受后新 Formula 和 position mapping 重定位。宿主拒绝、会话关闭或旧回执到达时不回滚/复活新状态。
4. **让视觉快速，状态边界明确。** 输入事件合并到帧周期；从已确认 Formula 复用布局，或给候选生成标记 basis/pending 的预览计划。只有宿主接受后更新已确认镜像；任何旧计划都不能提供新文档命中/编辑位置。
5. **共享几何映射的两条路。** `layout` 输出每个可编辑结构边界的候选 caret anchor 与 hit region；hitTest 回传结构路径和 plan basis，Formula 再核验路径。可先在低风险表达式上使用线性扫描，再用行/分支 bbox index 优化；性能门槛经真实长公式测量后决定。
6. **导航分层。** 左右/删除优先 Formula 的结构顺序；上下方向使用 LayoutPlan 几何候选（保留 x 目标，MathQuill 的 seek/cache 值得参考）；分数/根式/上下标的入槽和边界退出需有专门规则。矩阵按 cell path 与行列关系，不用扁平 offset 猜测。

### 可参考、可移植、重写、放弃矩阵

| 分类 | 算法/能力 | 后续处理建议 |
|---|---|---|
| 可参考 | MathLive typed command registry、占位符选择、操作分组合并、IME 生命周期、几何→结构 offset 流程 | 行为学习，依据 Next 的 typed Formula 操作重新设计 |
| 可参考 | MathQuill 的 Point/Fragment、子块边界规则、上下移动 x-cache、局部受影响节点传播 | 只借鉴结构和导航思想；改为纯值/版本绑定位置与 LayoutPlan |
| 可参考 | MKE 的 branching slots 与节点声明上下/下导航目标 | 转成 Formula 结构契约案例，不复制类/树 |
| 可参考 | MathEditor 的 display bounds 最近点 + 递归 sub-index，SwiftMath 的 nested index | 用作 hit/caret 契约和测试向量 |
| 有条件移植 | MathLive 的最大 undo 深度、同类编辑 coalescing 思想；键盘 action/feedback 分类 | 由宿主历史承接，阈值和分组按产品行为另定 |
| 必须重写 | Formula immutable edit + position mapping；IME overlay/会话回执；layout plan basis/version；触屏、多平台 hit testing | 所有权/生命周期必须由 Next 契约控制 |
| 应放弃 | LaTeX/TeX 拼接作为唯一实时树；屏幕/UI 拥有可写公式副本；以字符 offset 代表结构位置；渲染器 AST 充当 MathSemantics | 与 DRAFT 所有权/不完整语义冲突 |
| 不列入算法移植 | MathKeys 的文本代理式公式插入；iosMath/SwiftMath 的全量排版/字体包 | 仅平台/呈现研究，需单独需求和许可评估 |

## 6. 风险、冲突与待验证问题

### 设计冲突/风险

- **回执延迟与输入节奏**：单在途加队列守住依据一致性，但高频键入时可能产生可见延迟。不能以“UI 先写一个本地可变副本”规避；需要测量纯编辑候选耗时、宿主回执延迟、队列重定位正确率，再决定是否允许 pending 预览或批量操作提议。
- **局部布局的正确性**：分数、脚标、字体度量变化会改变父容器几何，局部刷新边界不一定是单个原子。先定义 plan dependency 与受影响祖先闭包；任何布局复用都需基于相同 font/size/width/direction/policy。
- **位置失效**：序列下标路径遇到前序插入会偏移；必须绑定来源 Formula，编辑返回 mapping，冲突后拒绝旧位置。稳定节点 ID 是否必要仍未知，不能从第三方对象引用身份直接推导。
- **输入法兼容**：macOS/iOS 触控、硬件键盘、中文/日文组合文本、VoiceOver、快捷键和系统自动重复各自有差异。桌面 web 事件实现不能证明 Apple 平台 text input contract。
- **撤销边界**：字母连打、快捷替换、模板输入、IME commit、宿主发布和 Document transaction 的 undo 分组要一致；候选拒绝不应留一条“已提交”历史。
- **许可证与资源**：MathQuill MPL-2.0；其他库的 MIT/0BSD/BSD-3-Clause 也需保留 notices；数学字体、图标、示例和传递依赖可能单独许可。算法行为重写优先，复制代码前做逐文件许可审查。

### 建议的后续验证顺序（收益/成本/风险）

| 顺序 | 建议 | 收益 | 成本 | 风险 |
|---:|---|---|---|---|
| 1 | 用 Formula 现有草案定义 6–10 个结构编辑/位置映射案例：空槽分数、选中替换、上下标边界、根式、过期位置、拒绝回执 | 高；先防止模型与交互契约错位 | 低 | 低 |
| 2 | 对 FormulaUI 的 platform intent → proposal → host reply 写状态序列图，覆盖 IME 更新/确认/取消、关闭、迟到/拒绝 | 高；锁定状态权威和生命周期 | 低中 | 低 |
| 3 | 比较嵌套路径和线性 offset 映射策略，用深层嵌套/长 sibling/cell 公式做手工复杂度和边界案例分析 | 高；直接影响导航与命中正确性 | 中 | 低 |
| 4 | 在接口可编译后构建最小交互纵切：Formula pure edit + FormulaUI fake metrics + host single-flight ack | 高；验证 Next 自己的协议 | 中 | 中 |
| 5 | 做平台输入验证（iOS/iPadOS/macOS：组合输入、硬件键盘、触控/指针、VoiceOver）与真实长公式帧/内存测量 | 高 | 高 | 中 |
| 6 | 如考虑复用第三方依赖/代码，再开展专项许可证、字体资产、平台和传递依赖审查 | 中高 | 中 | 高（若直接复制/依赖前跳过） |

本轮没有运行这些验证，不产生 PASS/失败结论。

## 7. 源码索引（commit 固定链接）

所有路径均相对链接所列仓库根目录；链接固定到本次 SHA。行号不是跨版本稳定 API，本索引以路径和符号定位。

### MathLive — `1a615a27f68f23916679f2d4621a42148e35a6eb`

- [src/core/atom-class.ts](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/core/atom-class.ts) — `Atom`、named/cell branches、parent relation：数据结构、位置与导航。
- [src/atoms/placeholder.ts](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/atoms/placeholder.ts) — `PlaceholderAtom`：空槽。
- [src/editor-model/model-private.ts](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-model/model-private.ts) — `_Model.getState/setState`、selection/offset：公式状态和恢复。
- [src/editor-model/commands.ts](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-model/commands.ts), [commands-move.ts](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-model/commands-move.ts), [delete.ts](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-model/delete.ts) — 结构编辑/导航/删除分支。
- [src/editor/undo.ts](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor/undo.ts), [src/editor/commands.ts](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor/commands.ts) — 快照、分组合并、命令路由。
- [src/editor-model/composition.ts](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-model/composition.ts), [src/editor-mathfield/keyboard-input.ts](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-mathfield/keyboard-input.ts) — 组合输入、物理键、inline shortcut。
- [src/editor-mathfield/pointer-input.ts#L351](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-mathfield/pointer-input.ts#L351) — `nearestAtomFromPointRecursive`：几何剪枝、数组行缩小、查询缓存和 hit-test。
- [src/editor-mathfield/render.ts#L20](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-mathfield/render.ts#L20), [render.ts#L157](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-mathfield/render.ts#L157) — `requestUpdate` 的 RAF 合帧及 `render()` 的整场公式重绘。

### MathKeyboardEngine.Swift — `e0ee329e4c388d176b7aee3fc6025e33f21a641d`

- [KeyboardMemory.swift](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift/blob/e0ee329e4c388d176b7aee3fc6025e33f21a641d/Sources/MathKeyboardEngine/KeyboardEngine/KeyboardMemory.swift), [Placeholder.swift](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift/blob/e0ee329e4c388d176b7aee3fc6025e33f21a641d/Sources/MathKeyboardEngine/SyntaxTreeComponents/Placeholder/Placeholder.swift) — root/current/selection、槽位与 LaTeX 序列化。
- [TreeNode.swift](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift/blob/e0ee329e4c388d176b7aee3fc6025e33f21a641d/Sources/MathKeyboardEngine/SyntaxTreeComponents/Nodes/Base/TreeNode.swift), [BranchingNode.swift](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift/blob/e0ee329e4c388d176b7aee3fc6025e33f21a641d/Sources/MathKeyboardEngine/SyntaxTreeComponents/Nodes/Base/BranchingNode.swift), [ReferenceArray.swift](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift/blob/e0ee329e4c388d176b7aee3fc6025e33f21a641d/Sources/MathKeyboardEngine/_Helpers/ReferenceArray.swift) — 节点、分支目标和引用数组。
- `KeyboardEngine/Functions/{Insertion,Deletion,Navigation,Selection}` — `insert`、`insertWithEncapsulateCurrent`、`moveLeft/right/up/down`、`deleteLeft/right`、`selectLeft/right`：操作和边界行为。
- `SyntaxTreeComponents/Nodes/BranchingNodes/{FractionNode,MatrixNode,Power,Subscript}.swift` — 结构槽位模板。

### MathEditor — `2b2a609e55aeeb5d1167fa911ac6338e299e2797`

- [MTEditableMathLabel.m](https://github.com/kostub/MathEditor/blob/2b2a609e55aeeb5d1167fa911ac6338e299e2797/mathEditor/editor/MTEditableMathLabel.m) — `_insertionIndex`、tap/caret、键盘和可变 MathList 编辑。
- [MTDisplay+Editing.m](https://github.com/kostub/MathEditor/blob/2b2a609e55aeeb5d1167fa911ac6338e299e2797/mathEditor/internal/MTDisplay%2BEditing.m) — `closestIndexToPoint`、`caretPositionForIndex`、display bounds 到嵌套 sub-index。
- [MTMathList+Editing.m](https://github.com/kostub/MathEditor/blob/2b2a609e55aeeb5d1167fa911ac6338e299e2797/mathEditor/internal/MTMathList%2BEditing.m) — 分数/根式/上下标路径的插删。
- [MTDisplayEditingTest.m](https://github.com/kostub/MathEditor/blob/2b2a609e55aeeb5d1167fa911ac6338e299e2797/Tests/MTDisplayEditingTest.m) — 几何点到公式位置的案例数据（仅源码阅读，本轮未执行）。

### MathQuill — `1cbc1c4128ec87db3733bc99965522f7d62cde75`

- [src/tree.ts](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/tree.ts) — `Point`、`MQNode`、`Fragment.adopt/disown`：双向节点关系。
- [src/cursor.ts](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/cursor.ts) — Cursor selection 和 `jumpUpDown` 缓存/seek。
- [src/commands/math/commands.ts](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/commands/math/commands.ts), [src/commands/math.ts](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/commands/math.ts) — 分数、上下标、括号结构操作与局部 reflow。
- [src/services/keystroke.ts](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/services/keystroke.ts), [src/services/mouse.ts](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/services/mouse.ts), [src/services/textarea.ts](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/services/textarea.ts), [src/controller.ts](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/controller.ts) — 键盘/鼠标/textarea/外部 edit 回调。

### Flutter math_keyboard — `7ce564208809447c7da2284eb9eed0d4fb45c9a1`

- [node.dart](https://github.com/simpleclub/math_keyboard/blob/7ce564208809447c7da2284eb9eed0d4fb45c9a1/math_keyboard/lib/src/foundation/node.dart) — TeXNode、TeXFunction、placeholder、光标 sentinel。
- [math_field.dart](https://github.com/simpleclub/math_keyboard/blob/7ce564208809447c7da2284eb9eed0d4fb45c9a1/math_keyboard/lib/src/widgets/math_field.dart) — `MathFieldEditingController.goBack/goNext/addLeaf/addFunction/addPow/addFrac/_takeNumerator`、Semantics、Focus/键盘事件、Tap、TeX 显示更新。
- [math_keyboard.dart](https://github.com/simpleclub/math_keyboard/blob/7ce564208809447c7da2284eb9eed0d4fb45c9a1/math_keyboard/lib/src/widgets/math_keyboard.dart) — overlay 键盘的 FocusScope、Tab/Shift+Tab 边界路由和 Escape 处理。
- [math_keyboard_semantics.dart](https://github.com/simpleclub/math_keyboard/blob/7ce564208809447c7da2284eb9eed0d4fb45c9a1/math_keyboard/lib/src/foundation/math_keyboard_semantics.dart) — 屏幕阅读器使用的键位、键组及键盘区语义标签。
- [tex2math.dart](https://github.com/simpleclub/math_keyboard/blob/7ce564208809447c7da2284eb9eed0d4fb45c9a1/math_keyboard/lib/src/foundation/tex2math.dart), [math2tex.dart](https://github.com/simpleclub/math_keyboard/blob/7ce564208809447c7da2284eb9eed0d4fb45c9a1/math_keyboard/lib/src/foundation/math2tex.dart) — TeX 与表达式的转换边界。

### iosMath — `b2b19a892c54c5fd2b6cd87ee60d3339d5587550`

- [MTMathList.h](https://github.com/kostub/iosMath/blob/b2b19a892c54c5fd2b6cd87ee60d3339d5587550/iosMath/lib/MTMathList.h) — MTMathAtom 子结构、MTMathList、placeholder 与 atom index。
- [MTMathListDisplay.h](https://github.com/kostub/iosMath/blob/b2b19a892c54c5fd2b6cd87ee60d3339d5587550/iosMath/render/MTMathListDisplay.h), [MTMathUILabel.h](https://github.com/kostub/iosMath/blob/b2b19a892c54c5fd2b6cd87ee60d3339d5587550/iosMath/render/MTMathUILabel.h) — 显示对象/列表和可程序化呈现入口。编辑命中扩展来自 MathEditor，而非 iosMath 核心。

### SwiftMath — `1d2c90827e9c3908269d810d055fb03b7da5fd53`

- [MTMathListIndex.swift](https://github.com/mgriebling/SwiftMath/blob/1d2c90827e9c3908269d810d055fb03b7da5fd53/Sources/SwiftMath/MathRender/MTMathListIndex.swift) — 递归子索引 path 与 prev/next/levelUp/levelDown。
- [MTMathList.swift](https://github.com/mgriebling/SwiftMath/blob/1d2c90827e9c3908269d810d055fb03b7da5fd53/Sources/SwiftMath/MathRender/MTMathList.swift), [MTMathListDisplay.swift](https://github.com/mgriebling/SwiftMath/blob/1d2c90827e9c3908269d810d055fb03b7da5fd53/Sources/SwiftMath/MathRender/MTMathListDisplay.swift) — 可构造的排版结构与显示列表。
- [MTMathUILabel.swift](https://github.com/mgriebling/SwiftMath/blob/1d2c90827e9c3908269d810d055fb03b7da5fd53/Sources/SwiftMath/MathRender/MTMathUILabel.swift), [MTTypesetter.swift](https://github.com/mgriebling/SwiftMath/blob/1d2c90827e9c3908269d810d055fb03b7da5fd53/Sources/SwiftMath/MathRender/MTTypesetter.swift) — 仅观察输入交接的 layout/label 侧，不在本轮做排版引擎完整审计。

### MathKeys — `c6cf5461757a55a65c27487d6e0b998fa7c0bd11`

- [KeyboardInputViewController.swift](https://github.com/lixiii/MathKeys/blob/c6cf5461757a55a65c27487d6e0b998fa7c0bd11/Sources/KeyboardKit/Keyboard/KeyboardInputViewController.swift), [StandardKeyboardActionHandler.swift](https://github.com/lixiii/MathKeys/blob/c6cf5461757a55a65c27487d6e0b998fa7c0bd11/Sources/KeyboardKit/Actions/StandardKeyboardActionHandler.swift) — 自定义键盘动作路由到 UIKit text document proxy；非公式 AST/编辑算法。

## 8. 验证边界

- **已核对**：Next 的架构依赖图与 Formula、FormulaUI、MathSemantics DRAFT；8 个上游浅克隆的 HEAD SHA、最近提交日期、仓库许可证文件；上述索引所列源码和数据结构。
- **未验证**：第三方项目编译/测试/性能、特定设备上的键盘或 IME 行为、跨平台输入一致性、所有上游依赖/字体/资产的完整许可证、上游当前未提交变更或远端 HEAD 后续变化。
- **未发生**：本轮未修改既有设计、应用源码、SwiftPM 配置或 Package 边界；未运行测试/基准；未复制第三方实现。
