# Plane 集合、公式与采样验收

## 当前行为
- Plane 普通输入：同行编辑 `=`、`<`、`>`、`≤`、`≥`、`≠`；分数、根式及上下标保留结构。等式按既有曲线路径处理。受支持的单条不等式按集合预览，确认后进入对象区，可以保存与重开。集合规则由类型化公式决定，不由像素反推。
- 退格在幂底数等同位置边缘跳过不可见的重复停点，一次删除前一项；到指数、分母等确有位置差异的边界时，不跨分支误删。一次删除可一次撤销。
- Mac 独立测试包可从 Plane 顶栏导出本地键盘诊断；普通 App 默认关闭记录。旧采样默认用于明确的 Plane 路径；集合/CAS 工具仍为有界测试入口，通用非线性布尔运算与通用 CAS 不在本次范围。

## 验证
- macOS Debug v9 构建通过；216 项本轮回归通过（Plane 71、公式编辑与布局 66、历史采样 17、CAS 62 含 Sage）。用户日志中的退格路径通过模拟实体按键重放。未代用户操作真实窗口。

## 下一步建议
先支持区间式链式比较：把 `0<x≤1` 解析为两个同时成立的条件，再以两条边界之间的区域呈现。第一批验收覆盖开闭边界、空区间和反向书写；不同时扩展任意集合运算或通用 CAS。

## v10 条带与隐式填充测试
- 两个同向比较记号展开为并存约束，中间操作数保留同一个输入位置。两条相对的平行轴向半平面可绘为条带，例如 `0<x≤1`：左虚右实；反向写法和水平条带同理。空条带不填；重合闭边界仅绘线。仍不猜测混合方向、等式混合或更长的链，不支持任意半平面布尔组合。
- 普通输入支持 `x²+y³<1`，也支持可归为奇次幂 y 与二次 x 多项式分离的有限子集（奇数指数 1、3、5、7、9）。用原不等式与奇次幂单调性判定填哪侧，解析定位视口交点与转折，再按显示误差局部细化，只填裁出的连通区域，不逐像素枚举。严格关系绘虚线，含等号的边界绘实线。显示是经预算约束的近似，不是通用隐式区域求解或拓扑证明。
- 85 项 Formula 和 64 项 Plane 定向测试通过。覆盖源码位置、视口裁剪、x=±1 邻域的竖直切线、负 y、两侧方向、零面积接触、对象区与存档重开。本轮没有代用户实窗操作。

## v11 复平面按模填色
从 Plane 顶栏进入「复平面测试」，不离开 Plane 工作区。二维实轴、虚轴等比例显示，支持缩放和平移。在独立入口选 `|z|` 或 `|z²+1|`，输入实数阈值，选择是否包含边界；开放虚线，包含则实线。负阈值与严格零阈值为空集，非严格零阈值仅标出零点。不会把主公式框中原有的比较偷偷改成按模比较。

边界用复映射的解析逆像描出，不扫像素。 `|z²+1|<q` 的两个分离区域限于 `0<q<1`；接触、合并的拓扑暂未接入。小于一个像素量级的显示误差只用于折线近似，不用于判成员。56 项定向测试通过，覆盖两闭环、实轴原点不着色、开闭边界、空集和单点。没有代用户启动真实窗口，不涉及任意复公式、三维输出或文档格式变更。

## v12: explicit complex modulus in the normal Plane editor

- Isolated Mac candidate from local main 8bc0926 plus existing uncommitted v10/v11, no main mutation or remote push. Delta: v12.diff in the candidate parent; validated with git apply --check against the live checkout.
- Use the existing |x| key and the letter z in the explicit formula editor. |z|<1 gives an open unit disk; |z²+1|<0.2 gives two disjoint lobes. Return confirms an editable, persisted collection object. Real and complex layers use separate displays; selecting a complex region normally shows Re/Im, and the canvas button can switch back.
- Signed rational thresholds; empty when q<0 or strict q=0, inclusive q=0 gives roots. v11 bounds retained (|z| threshold ≤16; |z²+1| threshold <1); touching/merged inverse curves and 3D are not implemented. Existing bound real z is not rebound; do not allow a new real z slider to invalidate an existing complex object.
- 22 targeted tests passed, including key intents, actual archive encode/decode, threshold edit after restore, path fills, and real regressions. The full test command is not green: the old sampling assertions and old Apple workspace fatal crash were reproduced on the unchanged v11 source mirror. No test failures in PlaneRegionLab (51 on v12, 50 on v11).
- Xcode eMathica Debug macOS arm64 build succeeded. Installed separate application ~/Applications/eMathica 复平面测试 v12.app with bundle id cc.nightcreek.eMathica.complexlab.v12; binary equality verified, v11 preserved. Did not launch the owner's windows or visually test on-device.
- Evidence in parent: plane-v12-acceptance.log, plane-v12-full.log, plane-v11-baseline.log, app-v12.log, installed-v12.sha256.

## 2026-12-13 · v21 汇入本机主线

- 上面的 v10–v12 记录是历史候选证据。现在普通输入用竖线显示和编辑复模，确认后进入对象区；上方「视图」可切换实数平面、二维复平面和三维复模。旧「集合 / CAS 测试」「复平面测试」入口不再出现在 Plane 工具栏。
- Plane 与 Space 共用 SceneKit 展示盒。进入三维时从俯视渐变到斜视；滚轮、双指缩放只改变盒内数学范围，盒的几何、相机姿态和屏幕投影不变；拖动为绕盒心旋转。数学集合和存档不受展示缩放影响。
- 工作区保存、打开使用 `.emathica`，不兼容旧 `.eMathica.json` 作品后缀；本地调试日志导出仍为 JSON。
- 以上是本机主线的有界功能，不包含任意复函数或通用隐式区域算法；现有独立 `x^x` 采样候选没有随 v21 集成，原先全量回归的历史失败也不据定向通过宣称已关闭。
- 本次从主线干净基线重建候选：原 eMathica scheme Debug arm64 构建通过；Formula 85、FormulaUI 90、Plane 72、Space 5 项通过。Plane/Space 为定向，未运行全量；实窗验收来自用户对独立 v21 测试版的反馈。
