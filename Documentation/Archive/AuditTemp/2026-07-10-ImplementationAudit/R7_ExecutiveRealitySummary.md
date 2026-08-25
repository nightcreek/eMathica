# Executive Reality Summary

## 1. 当前项目阶段判断

结论：`核心工程化阶段`

不是概念阶段，也不是单纯原型阶段，原因：

1. `eMathica` App 可成功构建，且 App 启动、CoreHome、Workspace、Plane、基础 Space 已存在真实入口。
2. `SharedLibraries` 中 `MathCore`、`MathInputKit`、`WorkspaceKit`、`FormulaDisplayKit` 都已有真实源码与可运行测试。
3. Plane 基础 2D 与 Collector 样本采集都已经形成真实可操作闭环。

同时还不是“功能完善阶段”或“发布准备阶段”，原因：

1. 多个模块仍是骨架或占位（Data/Modeling/Music/Notes/Plugin/Notebook）。
2. Plane 主路径仍有 legacy/semantic 双轨并行。
3. `.emathica` 正式 package manager 仍未完成。
4. Home/Document/Collector 等关键产品链路测试很薄。

## 2. 已形成基础闭环的模块（L3+）

1. App 启动与首页/工作区导航
2. CoreHome 最近项目与创建/打开项目
3. Workspace 壳层、命令分发、选择、撤销重做
4. ProjectStore 当前本地读写实现
5. Preview 缩略图生成
6. MathInput session 与结构化编辑核心
7. Formula display core
8. Plane 基础函数闭环（explicitY / explicitX）
9. Plane 基础几何对象（point/segment/line/ray/circle/arc）
10. Space 基础 3D 几何构造（point/segment/line/plane）
11. OpenMathInkCollector 采集、草稿保存、确认、导出

## 3. 正在完善的模块（L2-L3）

1. `.emathica` 文件格式
   - 真实读写已存在，但只覆盖最小文件集合
   - 正式 package manager、migration、损坏恢复未完成

2. Parser / structured lowering
   - 基础能力已实装
   - 高级节点覆盖、错误恢复、边界一致性不足

3. Evaluator / CAS
   - 数值 evaluator 已可用
   - CAS 作为用户可触发主功能仍未闭环

4. Plane parametric / polar / implicit / dependency
   - 内核能力有实现
   - 主链路完整性与一致性不如 explicit path

5. Space module
   - 基础几何闭环已形成
   - 3D 计算器核心能力仍远未完整

## 4. 只有骨架的模块（L1）

1. PluginSystem
2. Data
3. Modeling
4. Music
5. Notes
6. Space 中的表达式驱动曲线/曲面体系
7. DocumentKit 正式 package manager

## 5. 只有规划的模块（L0）

1. Notebook
2. Plane 动画
3. OpenMathInk Recognition
4. OpenMathInkDataset 真实数据仓库
5. 视频导出
6. 图片导出
7. AI 辅助
8. 协作
9. 云同步
10. 教学系统
11. 插件市场
12. watchOS / visionOS / tvOS / Android / Windows / Linux

## 6. 风险最高的五项问题

1. Plane 主路径双轨并行
   - 同一类函数对象在 renderer / preview / hit test 间仍有 legacy 与 semantic 路径并存。

2. 文档存储体系未收敛
   - 运行时实际使用 `LocalProjectStore`，而 `DocumentKit` 中正式 package manager 还是 placeholder。

3. 模块完成度容易被占位 UI 误导
   - Data / Modeling / Music / Notes 已挂到 module catalog，但实质仍是 noop provider。

4. Space 只有基础几何，不是完整 3D 计算器
   - provider 已接进 workspace，但表达式、曲面、mesh、材质等核心能力基本未成型。

5. 产品级行为测试薄弱
   - HomeFeature / DocumentKit 几乎没有真实行为回归保护；Collector 也缺自动化验证。

## 7. 最应该优先完善的五个模块

按依赖与收益排序：

1. Plane explicit / preview / hit-test sampling 收敛
   - 这是当前最接近 L4、且直接影响用户可信度的模块。

2. DocumentKit / `.emathica` 正式文件格式
   - 不先收敛存储层，Notebook、插件、更多模块都缺稳定地基。

3. CoreHome + ProjectStore 行为测试与错误处理
   - 这是所有模块进入工作区的总入口，稳定性回报很高。

4. Space 基础几何到表达式驱动 3D 的最小桥接
   - 先把“基础几何 playground”推进到“最小计算器能力”。

5. OpenMathInk dataset/schema 正式化
   - Collector 已有真实闭环，下一步最自然的是把导出格式与数据仓库实体化。

## 8. 一句话总评

`eMathica` 现在最真实的状态不是“很多模块都完成了”，也不是“只有 demo”。它已经有一条扎实的核心主线：`App 壳层 + ProjectStore + Workspace + MathInput + Plane 基础 2D + Collector`；但在 Plane 架构收敛、正式文档格式、Space 扩展和测试体系这四个点上，仍明显处于工程化中段。

