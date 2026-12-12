# Formula Authoring Resolution 源码研究

状态：验证研究报告，不是批准的架构决策，也不冻结公共 API。研究范围是把当前连续输入解析成公式记法的办法；没有修改 Formula、FormulaUI、MathSemantics、Package 配置或产品源码。

## 摘要

成熟编辑器并没有一种统一的“自动识别”算法：

- MathLive 对物理键入维护可回滚的 keystroke 状态快照；识别精确 shortcut 后立即换成 LaTeX 记法，同时保留短暂可延长的 run，因此 sin 可先换成 \sin，随后 h 到达时再升级为 \sinh。
- MathQuill 没有 shortcut 输入缓冲。autoCommands 在字母节点插入时查找当前相邻字母串并替换为结构命令；operator names 则保留字母节点，只重算其 operator 呈现/序列化。sin → sinh 是局部重新分类，不是函数语义 AST。
- MathKeyboardEngine.Swift 的源码包提供树编辑/LaTeX 解析原语，没有命名 shortcut 或输入会话；虚拟键盘命令由消费者直接插入 typed nodes。
- MathEditor 接收 UIKit 的 insertText 字符串并直接映射 atom 或结构命令，没有 s → si → sin 的活动 run。其 UITextInput 的 marked-text 与范围实现为空，完整 IME 行为不能据此确认。
- Flutter math_keyboard 以结构 controller 接收实体键位；其硬件字符路由把 p 直接变成 π，不能推导出 pi 单词识别。根号等虚拟键直接调用结构编辑；当前检查的 MathField 路径没有文本输入法或粘贴解析器。

推荐 eMathica 以 FormulaUI transient active run 为唯一识别上下文；Formula 只收到明确的 notation edit，宿主仍只接受 Formula proposal。采用“歧义前缀延迟确认”：精确匹配若仍是更长候选的前缀就暂留在活动 run；遇到分隔、不可兼容字符、显式命令或导航时，选最长已完成候选并一次提交。活跃 run 显示的临时字符不是第二份可写 Formula。不要在已接受 Formula 中回扫并改写旧内容。

这能避免 sin → sinh 的第二次 Formula rewrite，减少 path mapping、host 回执和 Undo 复杂度。sin 因为也是 sinh 的前缀，确实可能需要等边界后才确认；是否采用边界而非 timeout、以及 shortcut 恢复原拼写的产品手感，仍需最小 Swift 输入会话探针验证。

## 1. 范围、基线与证据等级

本轮阅读了 Formula、FormulaUI、MathSemantics 的现有 DRAFT；未找到这些三个目录下的 Status.md 或 Development.md。已实现 Formula 首片只有纯 Formula 值与编辑接口，不包括输入 session 或 shortcut resolver。

相关既有边界：

- Formula 拥有不可变书写结构、FormulaBasis、typed position 与纯编辑；它不读取键盘事件或平台状态。数字原词面保留，sequence gap 上输入数字可能形成相邻 number nodes，DRAFT 未定义自动合并政策。
- FormulaUI 持有宿主确认 Formula 的只读镜像、输入意图、selection、IME composition overlay 和 LayoutPlan 交互；不保有第二份可写 Formula。普通文本队列必须在最新接受 basis 上重新解释，Formula proposal 由宿主接受或拒绝。
- MathSemantics 只接收明确解释请求。DRAFT 明确说名字/显示形式不是语义身份；即便 sin/cos 是候选内建语义节点，也不能从输入样式或任意 f(x) 外观自动推出函数调用。

源码事实标记为“源码确认”；基于行为的解释标记为“推断”；没有相应输入层、没有检查依赖或未运行真实 UI 的部分标记为“未验证”。第三方实现只作为算法证据，不是可直接复制的 eMathica 契约。各项目小节列出源码链接，固定 commit 见 §11。本报告读了源码和源码测试，没有运行第三方项目测试或设备实验。

## 2. 各项目实现机制

### 2.1 MathLive

**源码确认。** keyboard-input.ts 把连续可打印按键放进 inlineShortcutBuffer。每个记录保存模型状态、累计 keystrokes 与左侧 atom context；随后从最长后缀向短候选查精确 shortcut，并调用可选 onInlineShortcut。默认 shortcut 字典包含 pi → \pi、sin → \sin、sinh → \sinh、arcsin → \arcsin、sqrt → \sqrt{placeholder}、<= → \le。结构化命令和普通字母都在 MathLive 的输入/编辑层处理，Formula 形式是 atom/LaTeX，不是 MathSemantics AST。

“最长”不是完整词典 trie 的一次性最长前缀提交：代码对当前 keystroke buffer 的后缀依次做精确查找。识别 shortcut 时先恢复到候选首字母前的 ModelState，再插入 shortcut 的 LaTeX，形成 undo snapshot。因此它是立即替换加可延长回滚状态的混合算法。源码注释明确说明 sin 与 sinh 的冲突：sin 命中后不立即清 buffer，后续 h 可以让源状态回滚并命中 sinh。

inlineShortcutTimeout 默认值是 0。当前实现中 0 表示不定时清理 buffer；正值才按该毫秒数清理。inlineShortcuts 可配置，因此可以停用或替换快捷词。非可打印键、空格、结构编辑、非退格的删除、撤销/重做、选择改变和 pointer tap 会清 buffer；Backspace 对刚完成的 shortcut 特殊调用 Undo，以恢复 shortcut 转换前的键入状态。源码内还注明 issue #2733：字段删除为空后必须清 buffer，否则之后的新输入可能触发陈旧 shortcut；有对应回归测试。另有 shortcut 表内的 xi/x in、int 与 sin x 冲突注释，以及个别 TODO。

IME composition update 使用 composition atom 预览；commit 移除预览并尝试用合成 keystroke 触发 shortcut。若不能完全按 shortcut 处理，再走一般 text insertion。由此看出输入法 commit 与物理按键最终共用部分 shortcut 算法，但它们并不是在 composition update 时逐次提交 Formula。此混合 commit 路径遇到“普通字符 + shortcut”组合的行为尚未通过本轮运行验证。

粘贴另有路径：优先接收序列化 atom、MathJSON、LaTeX，再用 parseMathString 处理自动格式或 ASCII Math。ASCII Math parser 可用 inline shortcut 字典，但不复用按键 buffer、timer 或 Backspace 回滚机制。显式 virtual-key command 经命令 dispatcher 执行；virtual keyboard 的 printable keycap 若发出 keystroke 则会走 shortcut；直接 command 按钮不是逐字拼写。

来源：

- [keyboard-input.ts](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-mathfield/keyboard-input.ts#L34-L59) [shortcut loop 与 sin/sinh](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-mathfield/keyboard-input.ts#L92-L188) [shortcut 回滚、snapshot 与插入](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-mathfield/keyboard-input.ts#L429-L497) [Timeout 默认与 timer](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-mathfield/mathfield-private.ts#L1034-L1054)
- [shortcut definitions](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor/shortcuts-definitions.ts#L18-L123) [冲突注释](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor/shortcuts-definitions.ts#L149-L159)
- [selection/edit 清理](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor/commands.ts#L105-L145) [pointer 清理](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-mathfield/pointer-input.ts#L208-L214)
- [IME composition](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-mathfield/mathfield-private.ts#L2002-L2025) [composition atom](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-model/composition.ts#L4-L39) [粘贴解析](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/editor-mathfield/mode-editor-math.ts#L31-L164) [paste 中的 shortcut parser](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/src/formats/parse-math-string.ts#L199-L279)
- [issue #2733 regression](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/test/playwright-tests/physical-keyboard.spec.ts#L716-L740) [shortcut 与 fraction 之后继续输入](https://github.com/arnog/mathlive/blob/1a615a27f68f23916679f2d4621a42148e35a6eb/test/playwright-tests/physical-keyboard.spec.ts#L392-L404)

### 2.2 MathQuill

**源码确认。** MathQuill 没有 inline shortcut buffer 或 timeout。typedText API 将字符串逐字符交给 controller。插入字母时 Letter.createLeftOf 调 checkAutoCmds：收集光标左侧连续的 Letter，最多取配置的最大长度，从长到短精确查 autoCommands；命中后移除这些字母并创建对应 LatexCmds node。所以 autoCommands（例如用户配置的 pi、sqrt）是插入时立即结构化替换，不需分隔符。

operator names 使用另一机制。autoUnItalicize 收集当前同一 sibling run 的相邻连续字母，在 run 中按最长候选识别 operator name；保留 Letter 节点，只改 italic / ctrlSeq 和显示间距。每次兄弟节点创建/删除会触发重算。默认 operator-name 集包含 sin、sinh、arcsin、arcsinh 等。故 sin 输入时识别为 operator spelling，继续输入 h 会重新检查并形成 sinh；它不是一个隐藏函数调用 AST，也不是“已提交结构再做一次 Formula edit”。这项算法会检查当前局部既有字母，包括在中间插入造成的组合；这是现有模型的特征，也正是 eMathica 不该让 Formula 后端照搬的点。

autoCommands 默认关闭（最大长度为 0），必须由配置启用；autoOperatorNames 默认启用常见算子，且可配置。autoParenthesizedFunctions 是第三个功能：仅对同时在 autoOperatorNames 中的完整词插入括号。测试显示 typed sin 可变成 \sin()，但普通的 tan 若没有列入 parenthesize list 就不会加括号；在中间补齐 sin 可成为 \sin 但不自动括号。simple subscript 可配置关闭自动替换。字母节点删除/插入后重算 operator style；operator-name 保留了逐字母 Backspace 的可能，autoCommands 替换后则按结构命令节点的删除行为处理，不保存通用原始拼写副本。没有独立 timeout 或 active-run cancellation。

粘贴由 textarea/controller 的 paste 路径解析 LaTeX；源码测试明确检查 paste 时的 operator name 样式，也显示粘贴的简单下标不执行与键入完全相同的 auto-parenthesize 行为。因此“粘贴文本”不是把逐键自动化完整重放一遍。IME 的 composition-specific 事件并未在已查源码中作为独立事务机制确认，平台 textarea 是否传入合成文本需真实浏览器验证。

对 < → <=，单字符 < 先保留；下一个 = 把局部内容变成 \le。测试还确认 Backspace 从 \le 回到 <，再输入 = 可重组。这是具有局部可逆行为的复合标点转换，不是文字 shortcut buffer。

来源：

- [Letter.checkAutoCmds 与替换](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/commands/math/basicSymbols.ts#L281-L305) [插入时扫描与 longest-first](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/commands/math/basicSymbols.ts#L339-L389) [operator-name 局部重算](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/commands/math/basicSymbols.ts#L427-L432) [默认词表与配置](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/commands/math/basicSymbols.ts#L574-L650)
- [typedText 逐字符路由](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/publicapi.ts#L430-L438) [textarea input](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/src/services/textarea.ts#L133-L138)
- [operator/functions 与 Backspace 场景测试](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/test/unit/typing.test.js#L1092-L1172) [paste 场景](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/test/unit/typing.test.js#L1175-L1185) [autoCommands、sqrt、pi 与 Backspace](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/test/unit/typing.test.js#L1206-L1272) [operator-local edit 与 shortcut after cursor moves](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/test/unit/typing.test.js#L1274-L1299) [< / <= Backspace](https://github.com/mathquill/mathquill/blob/1cbc1c4128ec87db3733bc99965522f7d62cde75/test/unit/typing.test.js#L1380-L1428)

### 2.3 MathKeyboardEngine.Swift

**源码确认。** 本快照中的 Swift Package 提供 KeyboardMemory、tree nodes、insert/delete/navigation/selection 与 LaTeX parser。KeyboardMemory 保存 syntaxTreeRoot、current 与 selection 边界；insert 接收已构造的 TreeNode，按当前 Placeholder/sibling 关系插入。源码没有文本键事件、shortcut 字典、timeout 或 active text run。parseLatex 可把 LaTeX command 输入解析为结构节点，但这是明确字符串解析入口，不是 s → si → sin 的实时 authoring resolver。

DigitNode 与 DecimalSeparatorNode 是独立的 number parts；插入 branch 模板包裹某个数字 part 时，helper 会把其左侧连续的数字 part 一起纳入新 branch。它可参考数字树编辑与 placeholder/template slot 导航，但这不是实时数字 run，也不提供适用于 eMathica authoring 的 shortcut 产品政策。

由于输入层不在该 Package 源码中，物理键盘、IME、粘贴、自动识别与用户关闭 shortcut 的行为均为未验证；显式键盘命令由消费端创建并交给引擎编辑。

来源：

- [KeyboardMemory](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift/blob/e0ee329e4c388d176b7aee3fc6025e33f21a641d/Sources/MathKeyboardEngine/KeyboardEngine/KeyboardMemory.swift)
- [typed node insertion](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift/blob/e0ee329e4c388d176b7aee3fc6025e33f21a641d/Sources/MathKeyboardEngine/KeyboardEngine/Functions/Insertion/insert.swift) [LaTeX parser](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift/blob/e0ee329e4c388d176b7aee3fc6025e33f21a641d/Sources/MathKeyboardEngine/LatexParser/parseLatex.swift)
- [number parts wrapped with a structural template](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift/blob/e0ee329e4c388d176b7aee3fc6025e33f21a641d/Sources/MathKeyboardEngine/KeyboardEngine/Functions/Insertion/insertWithEncapsulateCurrent.swift#L1-L25) [number-part helper](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift/blob/e0ee329e4c388d176b7aee3fc6025e33f21a641d/Sources/MathKeyboardEngine/KeyboardEngine/Functions/_Helpers/encapsulateAllPartsOfNumberWithDigitsLeftOfIndex.swift#L1-L10) [digit node types](https://github.com/MathKeyboardEngine/MathKeyboardEngine.Swift/tree/e0ee329e4c388d176b7aee3fc6025e33f21a641d/Sources/MathKeyboardEngine/SyntaxTreeComponents/Nodes/LeafNodes)

### 2.4 MathEditor

**源码确认。** MTEditableMathLabel.insertText 收到完整 NSString：单字符走 atomForCharacter，多字符走 atomForLatexSymbolName。它不在每次字母键后保存候选词、前缀或 timer。平方根和立方根按钮传专用 Unicode 根号符号，编辑器据此建立 radical/placeholder；分数、^、_、括号等是专用处理。虚拟键盘的 log 按钮一次发送 log 字符串，再发送下标命令。

isTrigFunction 对输入的完整字符串精确比较 sin/cos/tan/sec/csc/cot，并在 atom insertion 之后插入括号。源码本身没有 s → si → sin 的识别过程，也没有列出 sinh/arcsin。多字符 atom factory 到底如何处理 "sin" 要看它依赖的 iosMath 版本实现；本轮 MathEditor 的本地源包没有包含该依赖源，故不把它描述为已验证的稳定 named-operator 功能。该版本 Podfile.lock 记录 iosMath 0.9.3 与 dependency commit，但当前 task 没有扩展为 iosMath 算法审计。

MathEditor 实现 UITextInput 外形以解决系统 dictation button 问题，但 setMarkedText、unmarkText、replaceRange、textInRange、caret/text range 查询等方法为空或返回 nil/零。由此不能推断其支持正常 IME composition。这个具体边界比 shortcut 性能更值得作为历史设计教训。

来源：

- [MTEditableMathLabel.insertText、radical 与 trig 处理](https://github.com/kostub/MathEditor/blob/2b2a609e55aeeb5d1167fa911ac6338e299e2797/mathEditor/editor/MTEditableMathLabel.m#L675-L771)
- [UITextInput / marked text 实现](https://github.com/kostub/MathEditor/blob/2b2a609e55aeeb5d1167fa911ac6338e299e2797/mathEditor/editor/MTEditableMathLabel.m#L911-L1023)
- [虚拟键盘命令发送](https://github.com/kostub/MathEditor/blob/2b2a609e55aeeb5d1167fa911ac6338e299e2797/mathEditor/keyboard/MTKeyboard.m#L73-L155) [依赖锁定](https://github.com/kostub/MathEditor/blob/2b2a609e55aeeb5d1167fa911ac6338e299e2797/Podfile.lock)

### 2.5 Flutter math_keyboard

**源码确认。** MathField 将字符和逻辑键事件交给 Focus.onKeyEvent 一类路由；字符先与当前 keyboard button configs 比较，命中时直接 controller.addLeaf/addFunction。表达式键盘中，p 直接追加 π，e 直接追加常量；用户变量按首字符匹配。因此输入 p 后模型已经是 π，后续 i 会作为另一个字符，而不是组成 pi shortcut。按钮结构 key 是 typed value，不经逐字符 shortcut buffer。

根号、fraction、script 等虚拟键走 controller 的结构节点方法；命名 operator 函数来自显式 function keyboard 配置。没有发现 s/si/sin、sin/sinh 或 sqrt 字符串前缀 recognizer，也没有快捷输入 timeout/识别回退状态。MathField 通过 onChanged 提供 TeX 形式；源码说明消费者可以用 TeXParser 转成 math_expressions。可见树编辑、TeX 输出与 semantic/calculation parsing 是不同阶段。

本快照的 MathField 使用 Focus key events 和自绘键盘，而不是 EditableText/TextInputClient 式的文本输入面；已查看代码没有粘贴或 IME composition 接入。外部 controller 可以供应用控制输入，但这不证明系统软键盘 composition 能正常与该数学树交互。故本轮将 paste/IME 记为未验证，不泛化为 Flutter 平台全局限制。

来源：

- [MathField key routing and direct p/e handling](https://github.com/simpleclub/math_keyboard/blob/7ce564208809447c7da2284eb9eed0d4fb45c9a1/math_keyboard/lib/src/widgets/math_field.dart#L519-L651)
- [MathField controller/onChanged contract](https://github.com/simpleclub/math_keyboard/blob/7ce564208809447c7da2284eb9eed0d4fb45c9a1/math_keyboard/lib/src/widgets/math_field.dart#L18-L66)
- [Math keyboard source entry](https://github.com/simpleclub/math_keyboard/tree/7ce564208809447c7da2284eb9eed0d4fb45c9a1/math_keyboard/lib/src/widgets)

## 3. 输入类型要分层

| 输入类别 | 含义 | 推荐落点 |
|---|---|---|
| 普通字符 | 字母、数字、小数分隔符等作者字符 | FormulaUI 把确定字符映射成 Formula notation edit；数字原词面不改写 |
| 命名算子识别 | sin、sinh、arcsin 等直立算子拼写 | active run resolver 产出 notation operator spelling/token；不直接产出 MathSemantics Function |
| 常量/符号 shortcut | pi → π，oo → ∞ 等 | active run 精确匹配后产出显式常量/符号 notation |
| 结构命令 shortcut | sqrt → √□、sum → 带上下限槽的结构 | 结构化 FormulaEdit；空槽由 Formula 保留，caret/selection 位置用 edit mapping |
| 显式虚拟键命令 | 用户点 π、√、分数模板、上下标键 | 直接产生 typed edit intent，绕过字符 shortcut recognizer；不能伪装成拼写 run |

各类可共享 Formula 的构造与编辑 API，但不要共享一个“字符字符串 → Formula/语义”的隐式总解析器。Formula 不需要也不应重新扫描既有节点来猜 shortcut；MathSemantics 只接显式 interpretation result。

## 4. 跨项目行为对照

| 项目 | transient run / prefix | sin / sinh 与输出 | pi / sqrt / <= | Backspace、光标、结构变化 | Paste / IME / 显式键 |
|---|---|---|---|---|---|
| MathLive | 有快照 buffer；精确 shortcut 立即替换，允许 timeout 内/默认无限延长 | sin 先替换为 \sin，后续 h 可回滚升级为 \sinh；为 notation atom | pi、sqrt、<= 有明确映射 | 刚转换后 Backspace 调 Undo；navigation、selection、结构命令及 tap 清 buffer | paste 走 parseMathString 等另一入口；IME commit 尝试模拟按键；直接 command 与 printable keycap 分开 |
| MathQuill | 无 buffer/timeout；autoCommands 即时改树，operator name 局部重算 | sin/sinh 是保留 Letter 的 operator-name 分类/序列化，不是语义函数节点 | pi/sqrt 需配置 autoCommands；<= 在 = 到来时转换且 Backspace 可还原 < | operator run 因相邻字母插删重算；光标可在已有字母中补齐 shortcut | paste 是解析路径；IME 未证实；无内置虚拟键盘会话 |
| MKE Swift | 本 Package 无输入 run/recognizer | 无 named operator shortcut | parseLatex 能读显式命令；UI 显式节点由消费者插入 | 只有 typed tree position/editing | Package 无 paste/IME/virtual keyboard |
| MathEditor | 无增量 buffer；一次 insertText 处理完整字符串 | trig helper 仅查完整字符串；底层 atom factory 的 sin 精确处理未核实 | radical 专用键；pi 不见增量快捷逻辑 | 当前结构立即 mutation；IME marked-text 方法为空 | virtual key 直接调用 insertText；IME 不可据此认定支持 |
| Flutter math_keyboard | 无命名词前缀 buffer；硬件键查当前按键配置 | 无 sin/sinh 连续字母 recognition | p 单字直接变 π；√按钮直达结构命令；没有 sqrt typed alias | controller 直接编辑树；没有待完成 shortcut 可以 flush | 定制焦点键盘；当前 MathField 源路径未见 paste/IME 文本通道 |

“没有发现”仅表示固定 commit 的相关输入路径中未找到，不是断言其他版本、宿主封装或 fork 绝无该功能。

### 4.1 已知 issue / 回归证据

| 项目 | 已确认的 issue、讨论或源码限制 | 对设计的启示 |
|---|---|---|
| MathLive | #2733：删除至空后 stale inline buffer 会让新输入误触 shortcut；#2899：fraction/root 插入后 shortcut buffer 曾忽略首字符，例如 sin、/、cos 的序列。固定快照中存在对应回归测试。早期 #2369 也记录 shortcut 后 Backspace 行为曾令人意外，后修成 Undo 转换。 | buffer 清理边界必须覆盖空内容、结构编辑、selection 和对象/session 变化；结构命令后首个字符要单测。 |
| MathQuill | #57 直接讨论 sin 自动转写会使 Backspace 的用户预期（删一字母得到 si）与结构命令删除冲突，也讨论 sinh 不能被切成 sin+h；后续实现通过可配置 autoCommands、operator-name 保留字母并重算解决。#1063 另有 typedText 对 Tab/Space/Enter 的边界行为问题，但不是命名算子问题。 | 用户可撤销自动识别与长词前缀是核心产品契约；operator-style 重算和结构 shortcut 必须分开。 |
| MathKeyboardEngine.Swift | 该 Swift Package 没有 shortcut 输入层。其上游 MathKeyboardEngine 讨论 #4 报告在多个输入框间复用旧 KeyboardMemory 的问题；这是外围 session/object 归属问题，不是 Swift Package 的 shortcut 缺陷。 | 输入 run 和 caret state 必须绑定当前 host object/session，不能跨公式复用。 |
| MathEditor | 本轮定向源码与 issue 检索未找到快捷词识别的专门 issue。已确认 UITextInput 的 marked-text、位置范围等实现为空；这是可从源码直接确认的平台输入缺口，而非推测的 issue 状态。 | 声称支持 UIKit/UITextInput 不等于支持 composition；应验证真正的 setMarkedText/commit 路径。 |
| Flutter math_keyboard | 本轮定向检索未找到 shortcut-specific issue；固定 MathField 源路径也没有命名 shortcut buffer。项目文档承认键盘定制能力有限，但这不是本文目标输入行为的 bug 报告。 | 不要从“有软键盘和硬件键盘”推断它具备通用字符短语识别或 IME 文本连接。 |

来源：[MathLive #2733](https://github.com/arnog/mathlive/issues/2733) [MathLive #2899](https://github.com/arnog/mathlive/issues/2899) [MathLive #2369 release note](https://github.com/arnog/mathlive/releases)；[MathQuill #57](https://github.com/mathquill/mathquill/issues/57) [MathQuill #1063](https://github.com/mathquill/mathquill/issues/1063)；[MathKeyboardEngine discussion #4](https://github.com/MathKeyboardEngine/MathKeyboardEngine/discussions/4)；[Flutter math_keyboard README](https://github.com/simpleclub/math_keyboard)。

## 5. eMathica 推荐分层与生命周期

### 5.1 分层

1. **Platform adapter / FormulaUI**：把 physical key、IME committed text、paste、virtual-key action 区分为不同 input event。composition update 仅更新 composition overlay。
2. **Authoring resolver / FormulaUI transient session**：仅处理从当前 canonical FormulaPosition 开始、连续输入形成的 active run。它持有原始 grapheme、候选表状态、当前 accepted basis、起始 position 与已暂缓的普通输入意图；不持有可独立修改的 Formula。
3. **Formula**：接受经过解析的 typed notation/edit intent，按 basis 与 position 验证，产生不可变 Formula、caret 和单次 mapping；不知道 sin/prefix/timer/IME/键值。
4. **Host**：只接受/拒绝 Formula proposal，保存唯一 accepted Formula 和内容历史。只有接受的候选进入作者内容和宿主 Undo。
5. **MathSemantics**：Formula interpreter 在显式作用域与政策下接受 notation，并返回明确语义/ambiguous/unsupported；从 operator notation 不隐式升级任意函数调用。

### 5.2 Active run 建议生命周期

- 开始：在合法 canonical caret 插入可参与 shortcut 的普通字符，记录精确 source basis/position/selection；空格、标点、数字与字母可按 resolver 词法规则组成不同 run。
- 更新：只修改暂存字符与候选状态。呈现层可以即时显示输入文本/候选 preview，但不能据此创建第二份可写 Formula 或虚构宿主已接受状态。
- 延迟确认：若当前字符串既是精确候选又是更长候选前缀，保留最长精确候选与尾随字符，等待更多字符或明确边界。遇到不匹配字符时，以最长已完成前缀识别后，把尾部按普通输入顺序一起发为一个 proposal。
- 结束：明确分隔符、结构命令、selection/navigation、tap、paste、IME commit、focus/session/object 切换都要封存或取消该 run；结构 edit 不能让旧 run 跨 branch 偷偷延续。
- basis 变化：host accept 后按 mapping 更新后续 run 位置；拒绝、外部替换、对象切换、会话关闭时丢弃依赖旧 basis 的 run，不能把字符写到新 Formula 的猜测位置。
- 阻止/撤销：提供可配置的 shortcut 禁用/词典覆盖；显式虚拟键绕过 resolver。未确认时 Backspace 删除 run 的最后一个 grapheme，run 为空就取消；Escape/取消输入若保留则只取消 transient run，具体键值未冻结。已确认后 Backspace 按 Formula 结构语义删除 token；宿主 Undo 撤销已接受的 edit。Undo 是否恢复原始拼写需要显式保存输入事务来源信息，不能假定 Formula mapping 能还原它。
- timeout：建议第一版不依赖时间来解决 sin/sinh 歧义；由下一个字符或语义边界封存。若产品决定加 timeout，只作为 FormulaUI 输入策略，不能改写 FormulaBasis 或让迟到 timer 覆盖新 caret/session。

### 5.3 语义分界

词典命中只回答“用户这段输入打算写哪个 notation token”。它不回答 sin(x) 是否为 MathSemantics 内建 sin、同名用户符号是否冲突、括号里的内容是否函数参数，或 sinx 是 operator+变量还是标识符。后续 interpretation 使用 Formula 的显式节点、scope、expected kind 和 policy，按 DRAFT 诊断歧义。

## 6. eMathica 行为矩阵（研究建议，未冻结）

| 输入 | active run 状态 | 封存后的 Formula notation | 语义处理 |
|---|---|---|---|
| s → si | 暂存为普通字符候选；不提前固化 operator | 若随后不是任何 shortcut，按作者字母次序提交 symbol/identifier notation | 不识别为函数 |
| sin | 是 exact match，也是 sinh 的 prefix；先暂存 | 边界封存时提交 notation-level named operator sin | 仅显式 interpretation 才映射到内建 sin；作用域冲突可 ambiguous |
| sinh | 更长精确匹配；在同 run 中优先于 sin | 提交 notation-level sinh operator | MathSemantics 若无受控规则则 unsupported/ambiguous，不从外观发明语义 |
| arcsin | 完整候选词；如存在更长候选继续等待 | 提交 operator notation | 不因字面名字推断调用 |
| sinx | x 不能延长 sin/sinh；将已完成 sin + 尾部 x 顺序提交 | operator sin 后接普通 symbol x；本任务不决定空格/乘法显示 | 不自动构造 sin(x)，也不自动解释成隐式乘法 AST |
| pi | p 暂存；i 使其命中常量快捷词 | 显式 π notation constant | 由 interpreter 按常量映射 |
| sqrt | exact structural shortcut 在无更长冲突时封存为 squareRoot + 空 slot | 下一个普通输入按当前 FormulaUI caret 进入 radicand；键入 sqrt 本身不是 semantic sqrt call | 空 slot 为 incomplete；填完后才由显式 interpretation 判断 |
| 1 → 12 → 123 | 普通数字 run 聚合当前连续输入原词面 | 一次提交 raw number lexeme 123，caret offset 对应最后边界 | 不格式化或解析成浮点近似；number grammar 仍按 DRAFT 未决 |
| < → <= | < 暂存为可继续组合的 relation candidate；= 使其成为 ≤ | 提交显式 relation notation token | 不转换成条件/真假，留给显式解释 |
| shortcut 后继续输入 | 同一 run 内不匹配尾部按顺序插入；结构命令先封存再执行 | sinx 等保留 operator 与尾部字符的顺序 | 无隐式语义调用 |
| shortcut 后 Backspace | active run 中先删原始末字，shortcut 尚未提交 | 已接受 token 的 Backspace 是正常 Formula edit | Undo 是宿主 history 行为，不依赖 Formula 语义 |
| cursor/selection 变化 | 结束或取消 run，不把新位置拼回旧 run | 从新 canonical position 创建新 run | stale basis 回执不续接旧 run |
| fraction/root/slot 插入后输入 | 显式结构命令封存旧 run；Formula mapping 给出新的槽位 caret | 新 run 只在新 branch 的 accepted/current position 开始 | 不扫描公式其他槽位 |
| paste | 作为独立 paste event；不伪装成逐字符打字 | 根据明确的 format/parser profile 构造 Formula fragment | 解析与语义解释仍分离 |
| IME update/commit | update 只显示 composition；commit 的最终文本开新/封存一个 resolver run | 一个结构 proposal，建议单个 host undo group | composition 更新不触发 shortcut、不发布 Formula proposal |
| 显式虚拟键 | 不启动文字候选；直接发 typed edit intent | 按键值插入常量/结构，不依赖其标签拼写 | 后续 interpretation 仍显式 |

**数字特别说明：** Formula 当前 DRAFT 规定 sequence gap 上输入数字会产生相邻 number nodes，不自动合并；完整数字 grammar/相邻节点语义是 UNVERIFIED。本矩阵建议只将同一次连续数字 run 聚成一个 raw lexeme，不授权回扫既有 Formula、自动合并历史 number nodes 或改写作者已有词面。这一分界需要 probe 验证并与现有 apply(.insert) 行为核对。

## 7. 延迟确认与可升级重写

| 维度 | A. 延迟确认 | B. 可升级重写 |
|---|---|---|
| 输入延迟 | 仅当 exact candidate 还有更长词形时等待；空间/边界可封存。若一定等 timeout，响应受 timer 影响 | 最快立即显示/提交短 exact；更长候选到达后再反转 |
| Undo | 一次 run 封存 = 一次 accepted edit，Undo 简单 | 短候选和升级可能跨 host proposal；需把两次 edit 合并到一条历史事务 |
| Backspace | pending 时编辑原拼写，直观；accept 后普通删 notation token | 要复制 MathLive 的转换快照/Undo 特例才能恢复键入前拼写；Undo 在 host 已接受架构下更复杂 |
| position mapping | 只对最终一次 Formula edit 做 mapping；无需在 mapping 上再 mapping | 第一次短命中和第二次升级都映射 caret/selection；第二次必须精确重基新 accepted basis |
| host transaction | 可把 run 封存成一个 proposal；符合单在途约束 | 短候选 accept/reject 可能赶在升级前；拒绝/外部更新/迟到回执造成竞态 |
| IME | composition preview 期间不识别；commit 作为一个最终 run 解析 | 对逐次 composition 更新重写会误触；即使只在 commit 升级，仍需回滚候选 |
| 实现复杂度 | trie/prefix query + transient run + 一次编辑；中等 | run rollback/snapshot、inverse mapping、Undo grouping、host acceptance 对齐；高 |
| 用户可预测性 | 歧义 token 的结构确认等到下一字符/边界；行为稳定但 sin-alone 有短暂延迟 | 字符立即显成算子，但后续 h 可能改 token；界面/Undo 历史要解释 rewrite |

**推荐 A，不默认采用 B。** 采用前缀索引/最长完整候选查找，但只在当前 authoring run 内查找。精确命中如 pi 若不是其他长 shortcut 的前缀可立即封存；sin 因 sinh 冲突暂留。没有下一字符时不要靠一个不透明 timer 把 sin 自动定案：由明确边界结算，或让用户通过显式 operator 键完成。数字 run 可即时预览，但可与其它 text run 共用同一事务封存接口，不混入 shortcut 词典。

MathLive 的混合式有高质量细节——保存 source state、最长后缀查找、Undo 反转、显式清理边界——但其 undo manager/单一现场编辑模型不等价于 Formula → host accept/reject。MathQuill 的动态 operator style 可借鉴“保留原始字母、仅改写 presentation/serialized notation”，但不要让 Formula 因插入位置扫描并重新分类既存兄弟节点。

## 8. 可借鉴与不应继承

### 值得借鉴

- 使用 finite vocabulary 的 exact match + longer-prefix 判定；维护 max candidate length，输入复杂度由当前 run 长度有界。
- 保留 active run 的原始 grapheme 与起始 source basis/position，重解析时从 run 开始而非反复修改整棵 Formula。
- 区分 operator spelling、symbol shortcut、结构命令与单步虚拟键 edit。
- 明确的分隔/导航/结构操作作为 resolver 边界；Backspace 在待定 run 内只编辑文本。
- structural shortcut 以 typed template + empty slot 进入 Formula；不要把字符串命令塞进 Formula 后端。
- 将 IME composition update 与 committed text 分离；只处理 grapheme-safe 的 commit。

### 不应继承

- 将 MathLive 的 keystroke snapshot rollback 与 Shortcut-Undo 特例直接复制到宿主确认模型。
- 将 MathQuill 的局部扫描用于重写已接受内容，或从 sin operator 样式推导语义 function call。
- 让 p 一输入就变 π 而无取消/重映射途径；Flutter 单字映射会使 pi 中 p 已无法组成两字母 shortcut。
- 用 UI 按钮标签字符串模拟命令；显式 √ 键应提交结构意图，不应伪装成用户键入 sqrt。
- 把 paste/IME 输入当成普通逐键输入重放；来源和事务边界不同。
- 在 Formula 与 FormulaUI 各保留一份可能被编辑的 Formula，或让 host 在 shortcut 尚未完成时接收不稳定语义结果。

## 9. 尚需验证的问题

1. **单词/标识符政策：** sinx 是 operator+变量、identifier，还是需显式空格？字母任意组合是否默认普通符号，哪些词有保留 shortcut？Formula 当前没有完整 identifier lexer。
2. **作用域与用户词表：** 用户自定义 operator、别名、locale、大小写如何影响词典；版本是否绑定 session；冲突提示由谁呈现？
3. **exact candidate 的结算边界：** sin 单独结束是否等用户空格/Enter/导航，还是有可配置短 timeout？无边界长时间停留是否可接受？
4. **宿主背压：** active run 封存前 UI 是否可显示暂存文本；proposal pending 期间再输入的文本怎样映射/排队；reject 后 active run 是丢弃、保留待重新确认还是显示错误？
5. **Undo 与 source spelling：** Undo 应恢复普通字母拼写还是撤销已接受 token？如果要恢复拼写，host history 需要保存什么 transaction metadata，Formula mapping 本身不能逆推出原键入文本。
6. **数字边缘：** 仅当前连续按键合成一份词面，和在已有 number leaf 末尾继续输入之间怎样接入 Formula 当前 canonical edge gap；是否需要 Formula 的新 typed edit intent？不自动合并旧 number nodes 的规则要保留。
7. **复合关系符：** <=、->、!= 等采用相同 active run 还是 dedicated punctuation recognizer；临时单字符是否作为候选预览。
8. **paste/import：** 纯文本是 raw Formula characters 还是受限 LaTeX/UnicodeMath parser；是否应用 pi/sqrt shortcut 要让 format profile 决定，不能把解析器结果伪装成键入。
9. **IME/grapheme：** IME commit 多码点字符、重复 commit、composition 中光标移动、宿主更新时取消；active run 与 composition overlay 的优先关系需在实际平台验证。
10. **已实现结构契约：** 当前 Formula position/mapping 可表达 run 封存的单次 insert/replace，但不能组合多次 mapping；probe 要确保方案不暗中要求 mapping composition。

## 10. 下一步最小 Swift probe 建议

放在临时/测试隔离目标，不改正式 Package 或 DRAFT。先将真实 Formula Package 作为依赖，写少量 test-only SessionState + resolver 候选表，不复制第三方 AST。Session state 保存 accepted Formula、canonical caret/selection、basis、active run 原始 grapheme、候选集合与一次 pending proposal 标识。

最小事件：insert grapheme、backspace、boundary/space、move caret、select、insert structural command、host accept、host reject、external basis replacement、paste、composition update/commit/cancel。Resolver 输出只允许 ordinary text fragment、notation operator/symbol token、structural edit intent、或 pending/invalid 状态。

重点序列：

1. s → si → sin（无下一键、space 结算、x 结算、backspace）。
2. sin → h 对比 sin + pause/boundary + h；确认是否产生一次 proposal、一次 Formula mapping、一个 Undo 组。
3. arcsin 与未知前缀、大小写和配置关闭 shortcut。
4. pi、p + x、sqrt + radicand；结构命令后旧 run 不跨 slot。
5. 123 一次连续输入形成单一 raw number；1 + 光标移动 + 2 是否遵守不合并边界；数字 leaf interior/edit mapping。
6. < → <= 与 Backspace，再加选区替换。
7. shortcut run 在 proposal 在途、reject、host external update、object/session switch 时不向新 basis 续写。
8. paste 的 “pi sqrt” 与 IME commit 的 “sinh” 分别验证是否按各自来源策略处理，不重放逐键 Shortcut Undo。

判定重点不是速度，而是：每个 accepted Formula 对应唯一 notation intent；proposal 的 source basis 与 canonical position 正确；同一 run 至多形成一次 accepted content edit；stale/reject 不留下半次 shortcut；semantic interpretation 尚未调用。小型 performance probe 再分别量词典大小 N 和 run 长度 k：候选查找用 trie 时应接近 O(k)，简单逐候选查找可先接受 O(k·L)，L 是词典最大 token 长度；本轮没有性能测量证据。

## 11. 固定源码快照

| 项目 | commit | 快照日期/说明 |
|---|---|---|
| MathLive | 1a615a27f68f23916679f2d4621a42148e35a6eb | 2026-09-30 |
| MathQuill | 1cbc1c4128ec87db3733bc99965522f7d62cde75 | 2025-06-02 |
| MathKeyboardEngine.Swift | e0ee329e4c388d176b7aee3fc6025e33f21a641d | 2024-03-02 |
| MathEditor | 2b2a609e55aeeb5d1167fa911ac6338e299e2797 | 2018-01-22 |
| Flutter math_keyboard | 7ce564208809447c7da2284eb9eed0d4fb45c9a1 | 固定源码 commit；未本地克隆 |

MathEditor 依赖锁文件记录 iosMath 0.9.3。未检查该依赖版本的 shortcut/atom 实现，不将它计入 MathEditor 已证实能力。除固定快照日期外，本报告不作各项目当前维护活跃度判断。

## 12. 结论

eMathica 可复用的是“当前输入 run 内做有限词典匹配、最长已完成候选、明确取消边界、普通字符与结构命令分路”的算法思想。推荐延迟确认歧义前缀，并将一个已封存 run 编成一个 Formula edit proposal；避免接受 sin 后再升级为 sinh 的双编辑路线。

typed sin/arcsin/sinh 首先是作者记法中的 operator spelling；typed pi 是显式常量记法；typed sqrt 产生根式模板与空槽。它们都不自动等价于 MathSemantics 函数调用。数字保持 raw lexeme；暂不自动并入光标前后已有数字节点。最终词表、分隔/timeout、Backspace 恢复原拼写、普通多字母 identifier 规则、粘贴 profile 与平台 IME 均需要最小 Swift probe 和产品政策确认。

本报告为 Formula/FormulaUI 设计提供研究证据；不修改上述 DRAFT，也不冻结新的 Package/API。
