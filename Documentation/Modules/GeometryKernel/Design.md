# GeometryKernel — Design

## Purpose
GeometryKernel 是 eMathica 的 Core Computation 模块，对应
`EMathicaGeometryCore`、`EMathicaGeometrySolver`、`EMathicaDependencyGraphKit` 三个包。
它提供维度感知的数学几何基础：空间、点/向量、规范几何表示与求值契约，
服务于 Plane（2D）与 Solid（3D）两大基础计算器。

契约文档：
- ContractFreeze.md（契约冻结）；
- SchemaFreeze.md（schema 冻结）；
- ModuleResponsibilities.md（模块职责）；
- Architecture.md（架构）；
- Roadmap.md（路线图）。

## Product Goal
先建立"语义对象先于消费方"的最小数学基础：
- 冻结对象与求值契约（Phase 1A/1B 已完成）；
- 再分批次实现常见语义对象（Phase 1C）；
- 工件与依赖 DAG（Phase 1D）；
- 文档/命令边界（Phase 1E）；
- 最终为采样与渲染提供可靠、可检查的几何事实来源。

## Core Concept
- **EuclideanSpace r2/r3**：维度感知的数学空间；GeometryPoint/GeometryVector 坐标用 MathCore `Expr` 精确表达。
- **三种规范表示**：ExplicitRepresentation / ParametricRepresentation / ImplicitRepresentation，
  统一以 `Expr` 承载，为采样与渲染提供统一求值入口。
- **GeometryDomain**：knownValid / restricted / unknown 三态，显式表达定义域知识，
  不隐含"空白即有效"。
- **CanonicalGeometryDefinition**：定义拥有语义类别、依赖与规范表示；
  求值经 GeometryRepresentationEvaluationAdapter，不直接执行应用 CAS 命令、采样、网格或渲染。
- **冻结求值状态**：defined / conditional / unevaluated / undefined / missingDependency / unsupported；
  对象不可变，revision 语义确定。
- **Artifact schema**：`org.emathica.geometry.artifact` v1，持久化与传输以版本化 schema 为准。
- **Single Ownership Rule**：每项能力由单一模块拥有，避免双真源。

## Architecture Idea
- **语义对象先于消费方**：先有规范定义与求值契约，采样/渲染后续作为消费者接入，
  避免为消费方局部需求塑造几何语义。
- **规范表示是降级非复制**：语义对象降级为规范表示供消费，
  而不是为每种消费方复制一套几何系统；"统一"不等于"每维度一套通用算法"。
- **三图分离**：数学依赖 DAG、Notebook provenance、render scene graph 是三种不同图，
  各自服务不同生命周期，不得混为一图。
- **定义存数据不存闭包**：几何定义以可序列化数据表达，不持有计算闭包，
  保证持久化、求值与缓存可确定性。
- **渲染器是消费者**：渲染包不承载几何语义与求值，只消费已就绪的定义与快照。

## Design Constraints
- 对象不可变；求值状态显式，"unsupported/unresolved" 是合法结果，伪造成功不可接受。
- 几何直接使用 MathCore `Expr`；v1 保证 R² 与 R³。
- 常见语义对象（点/线/圆/圆锥/曲面等）为首版需求，但实现分有界批次（Phase 1C），
  不得一次铺开。
- Phase 1D/1E（工件与依赖 DAG、文档与命令边界 spike）为规划内容，
  不得提前拉入 1A/1B 授权范围。
- GeometrySolver（ConstraintSolver/IntersectionSolver）与 DependencyGraphKit 包存在，
  能力边界按 Single Ownership Rule 归属。
