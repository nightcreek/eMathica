# Documentation Authority Cleanup Audit

## 1. Scope

本报告是只读审计：识别当前有效规范、长期参考、历史记录、上下文风险和后续整理动作。

范围：Documentation 下全部 Markdown（160 个）；AI Engineering、development、CAS audit、Formula Keyboard RFC/audit、Plot Sampling、Surface Sampling、Architecture、Validation、Audit 文档；当前 Codex Skill 环境中的 SKILL.md。

排除：不审计源码行为；不移动、删除、重命名或修改既有文档；不修改 Skill；本报告是唯一新建文件。

验证边界：结论基于静态文件、标题、路径、状态声明、Archive 结构、README 索引和显式引用；不代表运行时、构建、设备或产品行为证据。

## 2. Documentation Inventory

### 2.1 Inventory summary

| Category | Count | Meaning |
| --- | ---: | --- |
| A — Active Authority | 3 | 当前应优先读取、定义规则或冻结契约 |
| B — Active Reference | 97 | 有长期价值，需结合 A 类和当前代码 |
| C — Historical Archive | 60 | 保留追溯价值，不进入默认上下文 |
| D — Delete Candidate | 0 | 本次没有确认可安全删除的文件 |
| Total | 160 | 完整 Markdown inventory |

### 2.2 Complete file-level inventory

每行对应一个实际 Markdown 文件；分类不是删除授权。

| Path | Title | Purpose | Current relevance | Dependencies / validation source | Category |
| --- | --- | --- | --- | --- | --- |
| AI Engineering/eMathica-Agent-Skill-Stack-Design.md | eMathica Agent Skill Stack Design | Agent Skill 分层与冲突优先级 | 当前 Agent 行为规则 | eMathica Development Skill 与 Skill inventory | A |
| Archive/SurfaceSampling/AdaptiveSurfaceIncrementalAssemblyReport.md | Adaptive Surface Incremental Assembly Report | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| InteractiveRenderingLayerArchitectureAudit.md | eMathica 3D Calculator 交互层架构审计（第一阶段：只读） | 专题架构/实现/诊断/验证记录 | 历史审计 | 生产代码、测试、V3 或 RFC | C |
| SetCollectionFrontendIntegrationAudit.md | Set & Collection Frontend Integration Audit | 专题架构/实现/诊断/验证记录 | 历史审计 | 生产代码、测试、V3 或 RFC | C |
| SetExpressionEditingUIArchitectureAudit.md | Set Expression Editing UI Architecture Audit | 专题架构/实现/诊断/验证记录 | 历史审计 | 生产代码、测试、V3 或 RFC | C |
| SurfaceSamplingV3ArchitectureSpecification.md | eMathica Surface Sampling V3 Architecture Specification — Revision 2.1 | Surface Sampling V3 冻结架构契约 | V3 设计权威 | SurfaceSampling、GeometryCore、RenderingCore、Metal | A |
| SurfaceSamplingV3DevelopmentStatus.md | Surface Sampling V3 Development Status | Surface Sampling V3 实施状态 | 状态参考 | V3 specification、生产代码、验证 | B |
| SurfaceSamplingV3GreenBaselineCleanup.md | Surface Sampling V3 — Green Baseline & Legacy Sampling Cleanup | 专题架构/实现/诊断/验证记录 | 历史审计 | 生产代码、测试、V3 或 RFC | C |
| SurfaceSamplingV3ImplementationAudit.md | Surface Sampling V3 实现审计报告（只读） | 专题架构/实现/诊断/验证记录 | 历史审计 | 生产代码、测试、V3 或 RFC | C |
| SurfaceSamplingV3SingularitySemanticFix.md | Surface Sampling V3 — Singularity Semantic Correctness Fix | 专题架构/实现/诊断/验证记录 | 历史审计 | 生产代码、测试、V3 或 RFC | C |
| SurfaceV3DeviceValidationDebugDefaults.md | Surface V3 Device Validation Debug Defaults | 专题架构/实现/诊断/验证记录 | 历史审计 | 生产代码、测试、V3 或 RFC | C |
| SurfaceV3DeviceValidationProtocol.md | Surface Sampling V3 — Device Validation Protocol | Surface V3 设备验证协议 | 平台验证参考 | V3 contract、Metal trace、设备证据 | B |
| SurfaceV3MetalTraceDefaultAlignment.md | Surface V3 Metal Trace Default Alignment | 专题架构/实现/诊断/验证记录 | 历史审计 | 生产代码、测试、V3 或 RFC | C |
| SurfaceV3TraceUnificationAndFrameTiming.md | Surface V3 Trace Unification & Minimal Frame Timing | 专题架构/实现/诊断/验证记录 | 历史审计 | 生产代码、测试、V3 或 RFC | C |
| cas-audit/AlgebraicNumberArchitecture.md | Algebraic Number Architecture | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/AlgebraicNumberArithmeticDesign.md | Algebraic Number Arithmetic Design | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/AlgebraicNumberPhase1Report.md | Algebraic Number Phase 1 Report | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/BuchbergerAlgorithmDesign.md | Buchberger Algorithm Design | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CASMultivariatePolynomialCapabilityAudit.md | CAS Multivariate Polynomial Capability Audit | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/CASPolynomialIntegrationPhase1Report.md | CAS Polynomial Integration Phase 1 Report | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/CASRationalDomainPhase1Report.md | CAS Rational Function Domain Phase 1 Report | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/CAS_AssumptionAwareOperationPipeline.md | CAS Foundation — Assumption-Aware Operation Pipeline | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_AssumptionCanonicalizationAndFractionMigration.md | CAS Foundation — Assumption Canonicalization and Legacy Fraction Migration | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_CapabilityAuditReport.md | CAS Capability Audit Report | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/CAS_CurrentArchitectureAudit.md | eMathica CAS Current Architecture Audit | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/CAS_DifferentiationAbsoluteValueContract.md | CAS Differentiation — Absolute Value Contract | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_DifferentiationAssumptionAggregationContract.md | CAS Differentiation — Assumption Aggregation Contract | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_DifferentiationDivisionAssumptionContract.md | CAS Differentiation — Division Assumption Contract | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_DifferentiationLnAssumptionContract.md | CAS Differentiation — `ln` Assumption Contract | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_DifferentiationResultSemanticsAudit.md | CAS Differentiation Result Semantics Audit | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_DifferentiationSemanticResolutionLayer.md | CAS Differentiation Semantic Resolution Layer | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_DifferentiationSqrtAssumptionContract.md | CAS Differentiation — Structured `sqrt` Assumption Contract | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_DifferentiationStructuredAssumptionContract.md | CAS Differentiation — Structured Assumption Contract | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_MathematicalGeneralityAudit.md | CAS Mathematical Generality and Hard-Coded Capability Audit | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/CAS_P0.5_B3B_NumericDelegation.md | CAS P0.5-B3-B — Numeric Entry-Point Delegation | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_CASPreparationSymbolEnvironment.md | CAS P0.5 — CAS Preparation Consumes Workspace Symbol Environment | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_CanonicalPresentationSolutionBoundary.md | CAS P0.5 — Presentation 的 canonical real solution boundary | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_CanonicalSymbolEnvironment.md | CAS P0.5 — Canonical Symbol Environment | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_DelegationReadiness.md | eMathica CAS P0.5-B2.75 — Delegation Readiness and Validation Gate | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_DerivationSteps.md | CAS P0.5 — Structured Simplification Derivation Steps | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_DiagnosticSemanticAdapter.md | eMathica CAS P0.5-B2 — Diagnostic Semantic Adapter | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_DifferenceOfSquaresFactorization.md | eMathica CAS P0.5 — Exact Factorization Slice | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_DomainConditionFormula.md | CAS P0.5 — DomainConditionFormula Boundary | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_DomainConditionSet.md | CAS P0.5 — DomainConditionSet Boundary | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_EquationSolutionSetRealProjection.md | CAS P0.5 — EquationSolutionSet 到 RealSolutionSet 的兼容投影 | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_EvaluatorContractBaseline.md | eMathica CAS P0.5-B1 — Evaluator Contract Baseline | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_ExactApproximateEvaluation.md | CAS P0.5 — Exact / Approximate / Unevaluated Evaluation Boundary | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_ExactFractionDomainConditions.md | eMathica CAS P0.5 — Exact Fraction Reduction and Domain Conditions | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_ExactPolynomialCoefficients.md | eMathica CAS P0.5 — Exact Polynomial Coefficients | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_ExactQuadraticEquationSolving.md | eMathica CAS P0.5 — Exact Quadratic Equation Solving | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_FunctionDomainPolicy.md | CAS P0.5 — Shared Real Function Domain Policy | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_FunctionRegistry.md | CAS P0.5 — Shared Function Registry Contract | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_GraphIntentCanonicalization.md | CAS P0.5 — GraphIntent Canonical Symbol Boundary | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_LinearRelationSolutionSets.md | CAS P0.5 — Exact Linear Relation Solution Sets | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_MathInputCASAdapter.md | CAS P0.5 — MathInput Semantic CAS Adapter | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_NonFiniteAnalysisBoundary.md | CAS P0.5 — Non-Finite Analysis Boundary | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_OperationBoundary.md | eMathica CAS P0.5 — Unified Operation Boundary | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_OperationIntentBridge.md | CAS P0.5 — Operation Intent Bridge | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_PlaneExplicitSamplingDelegation.md | CAS P0.5 — Plane Explicit Sampling Delegation | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_PlaneGoldenValidation.md | CAS P0.5-B3-A.5 — Plane Golden Validation and Delegation Policy | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_PlaneHitTestSemanticConsumer.md | CAS P0.5 — Plane Hit-Test Semantic Consumer | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_PlaneIntegrationContract.md | eMathica CAS P0.5-B2.5 — Plane Integration Contract and Legacy Failure Containment | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_PolynomialDerivationSteps.md | eMathica CAS P0.5 — Polynomial Derivation Steps | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_PolynomialInequalitySignPartition.md | CAS P0.5 — Polynomial Inequality Sign Partition | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_RealSolutionSetBoundary.md | CAS P0.5 — RealSolutionSet 语义边界收口 | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_RealSolutionSetConditionBridge.md | CAS P0.5 — RealSolutionSet 与 DomainConditionFormula 桥接 | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_RuntimeValueEnvironment.md | CAS P0.5 — Structured Runtime Value Environment | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_SemanticAndNumericUnificationPlan.md | eMathica CAS P0.5-A — Semantic Entry and Numeric Evaluation Unification Plan | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_SourceAnalysisNonFiniteContainment.md | CAS P0.5 — Source Analysis Non-Finite Containment | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_StructuredAlgebraEvaluationFacade.md | eMathica CAS P0.5-B3-A — Structured Algebra Evaluation Facade | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_SymbolBindingNormalization.md | CAS P0.5 — Explicit Symbol Binding Normalization | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_SymbolEnvironmentResolution.md | CAS P0.5 — Structured Symbol Environment Resolution | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_SymbolicDifferentiationSteps.md | CAS P0.5 — Structured Symbolic Differentiation Steps | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_SymbolicDomainConditions.md | CAS P0.5 — Symbolic Domain Conditions in Evaluation Results | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_SymbolicSubstitution.md | CAS P0.5 — Structured Symbolic Substitution | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_WorkspaceDelegationContract.md | CAS P0.5 — Workspace Delegation Contract | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_P0.5_WorkspaceSemanticEnvironment.md | CAS P0.5 — Workspace Semantic Environment Adapter | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/CAS_RewriteEnginePhase1Report.md | CAS Rewrite Engine Phase 1 Report | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/CAS_StructuredAssumptionsAndConditionalTransformations.md | CAS Foundation — Structured Assumptions and Conditional Transformations | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/EliminationDesign.md | Polynomial System Elimination Design | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/FactorizationRoadmap.md | Polynomial Factorization Roadmap | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/GroebnerBasisArchitecture.md | Groebner Basis Architecture | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/GroebnerBasisPhase1Report.md | Groebner Basis Foundation Phase 1 Report | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/MonomialOrderDesign.md | Multivariate monomial order foundation | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/MultivariateDivisionDesign.md | Multivariate Division Design | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/MultivariateGCDArchitecture.md | Multivariate GCD Architecture | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/MultivariateGCDPhase1Report.md | Multivariate Polynomial GCD Foundation Phase 1 Report | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/MultivariateGCDReductionDesign.md | Multivariate GCD Reduction Design | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/MultivariatePolynomialArchitecture.md | Multivariate Polynomial Architecture | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/MultivariatePolynomialPhase1Report.md | Multivariate Polynomial Foundation Phase 1 Report | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/MultivariateRationalCancellationRoadmap.md | Multivariate Rational Cancellation Roadmap | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/NormalizationCanonicalFormProposal.md | Normalization and Canonical Form Proposal | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/PolynomialArchitecture.md | Polynomial Domain Architecture | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/PolynomialDispatcherIntegration.md | Polynomial Dispatcher Integration | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/PolynomialDomainPhase1Report.md | Polynomial Domain Phase 1 Report | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/PolynomialDomainProposal.md | Polynomial Domain Proposal | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/PolynomialFactorizationArchitecture.md | Polynomial Factorization Architecture | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/PolynomialFactorizationPhase1Report.md | Polynomial Factorization Phase 1 Report | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/PolynomialFactorizationRoadmap.md | Polynomial Factorization Roadmap | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/PolynomialGCDArchitecture.md | Polynomial GCD Architecture | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/PolynomialGCDPhase1Report.md | Polynomial GCD Phase 1 Report | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/PolynomialGCDValidationReport.md | Polynomial GCD Deep Validation Report | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/PolynomialRewriteIntegration.md | Polynomial / Rewrite Integration | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/PolynomialRewriteIntegrationPhase1.md | Polynomial / Rewrite Integration Phase 1 | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/PolynomialSystemSolverArchitecture.md | Polynomial System Solver Architecture | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/PolynomialSystemSolverPhase1Report.md | Polynomial System Solver Phase 1 Report | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/RationalFunctionArchitecture.md | Rational Function Domain Architecture | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/RationalRewriteIntegration.md | Rational / Rewrite Integration | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/ReducedGroebnerBasisArchitecture.md | Reduced Gröbner Basis Architecture | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/ReducedGroebnerBasisPhase1Report.md | Reduced Gröbner Basis Phase 1 Report | CAS 能力、阶段报告、路线图或状态审计 | 专题历史/状态参考 | EMathicaMathCore、Plane、CAS 调用点 | C |
| cas-audit/RewriteEngineArchitecture.md | Rewrite Engine Architecture | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| cas-audit/RewriteEngineTestingPlan.md | Rewrite Engine Testing Plan | CAS 语义、求值、假设、边界和集成设计 | CAS 专题架构参考 | Expr、CASCore、Evaluation、Plane consumers | B |
| development/EngineeringDevelopmentPrinciples.md | eMathica Engineering Development Principles | Reality First、生产路径和验证原则 | 当前审计/开发规则 | eMathica Development Skill、生产代码、运行时证据 | A |
| formula-keyboard-audit/FormulaKeyboard_AccessibilityReadinessAudit.md | FormulaKeyboard Accessibility Readiness Audit | Formula Keyboard 架构/无障碍/技术债审计 | 历史审计 | RFC、生产调用点和测试 | C |
| formula-keyboard-audit/FormulaKeyboard_CurrentArchitectureAudit.md | FormulaKeyboard Current Architecture Audit | Formula Keyboard 架构/无障碍/技术债审计 | 历史审计 | RFC、生产调用点和测试 | C |
| formula-keyboard-audit/FormulaKeyboard_ExecutionRoadmap.md | FormulaKeyboard Execution Roadmap | Formula Keyboard 架构/无障碍/技术债审计 | 历史审计 | RFC、生产调用点和测试 | C |
| formula-keyboard-audit/FormulaKeyboard_FrameworkMigrationProposal.md | FormulaKeyboard Framework Migration Proposal | Formula Keyboard 架构/无障碍/技术债审计 | 历史审计 | RFC、生产调用点和测试 | C |
| formula-keyboard-audit/FormulaKeyboard_TechnicalDebtReport.md | FormulaKeyboard Technical Debt Report | Formula Keyboard 架构/无障碍/技术债审计 | 历史审计 | RFC、生产调用点和测试 | C |
| formula-keyboard-rfc/FormulaDisplayPreparedContent_MinimalContract.md | FormulaDisplay Prepared Content Minimal Contract | Formula Keyboard 模块/命令/显示/Workspace 设计 | 跨模块设计参考 | SharedLibraries、FormulaDisplay、MathInput、Workspace | B |
| formula-keyboard-rfc/FormulaKeyboard_PackageIntegrationPlan.md | Formula Keyboard Package Integration Plan | Formula Keyboard 模块/命令/显示/Workspace 设计 | 跨模块设计参考 | SharedLibraries、FormulaDisplay、MathInput、Workspace | B |
| formula-keyboard-rfc/FormulaKeyboard_Phase0_5DecisionSummary.md | Formula Keyboard Phase 0.5 Decision Summary | Formula Keyboard 模块/命令/显示/Workspace 设计 | 跨模块设计参考 | SharedLibraries、FormulaDisplay、MathInput、Workspace | B |
| formula-keyboard-rfc/FormulaKeyboard_Phase1ImplementationSlices.md | Formula Keyboard Phase 1 Implementation Slices | Formula Keyboard 模块/命令/显示/Workspace 设计 | 跨模块设计参考 | SharedLibraries、FormulaDisplay、MathInput、Workspace | B |
| formula-keyboard-rfc/FormulaKeyboard_Phase1TypeDesign.md | Formula Keyboard Phase 1 Type Design | Formula Keyboard 模块/命令/显示/Workspace 设计 | 跨模块设计参考 | SharedLibraries、FormulaDisplay、MathInput、Workspace | B |
| formula-keyboard-rfc/FormulaKeyboard_SharedLibrariesTargetStructure.md | Formula Keyboard SharedLibraries Target Structure | Formula Keyboard 模块/命令/显示/Workspace 设计 | 跨模块设计参考 | SharedLibraries、FormulaDisplay、MathInput、Workspace | B |
| formula-keyboard-rfc/MathInputEditorCommand_MinimalContract.md | MathInputEditorCommand Minimal Contract | Formula Keyboard 模块/命令/显示/Workspace 设计 | 跨模块设计参考 | SharedLibraries、FormulaDisplay、MathInput、Workspace | B |
| formula-keyboard-rfc/RFC-00_SharedLibrariesModuleOwnership.md | RFC-00: Formula Keyboard SharedLibraries Module Ownership | Formula Keyboard 模块/命令/显示/Workspace 设计 | 跨模块设计参考 | SharedLibraries、FormulaDisplay、MathInput、Workspace | B |
| formula-keyboard-rfc/RFC-01_MathInputCommandBoundary.md | RFC-01: MathInput Command Boundary Normalization | Formula Keyboard 模块/命令/显示/Workspace 设计 | 跨模块设计参考 | SharedLibraries、FormulaDisplay、MathInput、Workspace | B |
| formula-keyboard-rfc/RFC-02_FormulaDisplayPreparedKeyContent.md | RFC-02: FormulaDisplay Prepared Key Content Boundary | Formula Keyboard 模块/命令/显示/Workspace 设计 | 跨模块设计参考 | SharedLibraries、FormulaDisplay、MathInput、Workspace | B |
| formula-keyboard-rfc/RFC-03_StructuralSemanticSnapshot.md | RFC-03: Structural Semantic Snapshot Boundary | Formula Keyboard 模块/命令/显示/Workspace 设计 | 跨模块设计参考 | SharedLibraries、FormulaDisplay、MathInput、Workspace | B |
| formula-keyboard-rfc/RFC-04_WorkspaceKeyboardHostBoundary.md | RFC-04: Workspace Keyboard Host Boundary | Formula Keyboard 模块/命令/显示/Workspace 设计 | 跨模块设计参考 | SharedLibraries、FormulaDisplay、MathInput、Workspace | B |
| plot-sampling/Archive/PlotSampling_CurrentArchitectureAudit.md | Plot Sampling Current Architecture Audit | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/PlotSampling_CurveTypeAnalysis.md | Plot Sampling Curve-Type Analysis | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/PlotSampling_ExperimentPlan.md | Plot Sampling Experiment Plan | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/PlotSampling_ImplementationRoadmap.md | Plot Sampling Implementation Roadmap | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/PlotSampling_ProposedBoundaries.md | Plot Sampling Proposed Boundaries | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/PlotSampling_RiskRegister.md | Plot Sampling Risk Register | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/PlotSampling_StrategyTaxonomy.md | Plot Sampling Strategy Taxonomy | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/PlotSampling_ThreeTrackModel.md | Plot Sampling Three-Track Model | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/README.md | Plot Sampling Archive | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_Architecture.md | Sampling Experiment Harness Architecture | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_BranchAwareError.md | Phase 1.5 Branch-Aware Error | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_FailureMatrix.md | Sampling Experiment Harness Failure Matrix | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_FeatureRecall.md | Phase 1.5 Feature Recall | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_FirstResults.md | Sampling Experiment Harness First Results | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_HybridComparison.md | Phase 1.5 Hybrid Strategy Comparison | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_ParametricMetrics.md | Phase 1.5 Parametric Metrics | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_Phase15FailureMatrix.md | Phase 1.5 Failure Matrix | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_Phase15Results.md | Phase 1.5 Results | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_Phase2Recommendation.md | Sampling Experiment Harness Phase 2 Recommendation | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_ProductionReadinessGate.md | Phase 1.5 Production Readiness Gate | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_Schema.md | Sampling Experiment Harness Schema | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_StrategyDefinitions.md | Sampling Experiment Harness Strategy Definitions | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_TestMatrix.md | Sampling Experiment Harness Test Matrix | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/Archive/SamplingExperimentHarness_ZoomStability.md | Phase 1.5 Viewport and Zoom Stability | 历史阶段/实验/冻结材料 | 历史参考 | 对应专题当前文档与实验产物 | C |
| plot-sampling/ExperimentFramework.md | Experiment Framework | Plot Sampling 长期架构、实验、指标和生产门禁 | 采样架构参考 | SamplingCore、Evaluator、Renderer-neutral samples | B |
| plot-sampling/Metrics.md | Sampling Metrics | Plot Sampling 长期架构、实验、指标和生产门禁 | 采样架构参考 | SamplingCore、Evaluator、Renderer-neutral samples | B |
| plot-sampling/ProductionReadiness.md | Production Readiness | Plot Sampling 长期架构、实验、指标和生产门禁 | 采样架构参考 | SamplingCore、Evaluator、Renderer-neutral samples | B |
| plot-sampling/README.md | Plot Sampling Documentation | Plot Sampling 长期架构、实验、指标和生产门禁 | 采样架构参考 | SamplingCore、Evaluator、Renderer-neutral samples | B |
| plot-sampling/SamplingArchitecture.md | Sampling Architecture | Plot Sampling 长期架构、实验、指标和生产门禁 | 采样架构参考 | SamplingCore、Evaluator、Renderer-neutral samples | B |
| plot-sampling/StrategyEvaluation.md | Strategy Evaluation | Plot Sampling 长期架构、实验、指标和生产门禁 | 采样架构参考 | SamplingCore、Evaluator、Renderer-neutral samples | B |


### 2.3 Skill-related inventory

SKILL.md 是 Skill 规则入口；nested packaged copy 不应解释为第二套独立规则。

| Path | Role | Authority |
| --- | --- | --- |
| /Users/night_creek/.codex/skills/.system/imagegen/SKILL.md | Codex 系统/Skill 管理 | 非 eMathica Documentation authority |
| /Users/night_creek/.codex/skills/.system/openai-docs/SKILL.md | Codex 系统/Skill 管理 | 非 eMathica Documentation authority |
| /Users/night_creek/.codex/skills/.system/plugin-creator/SKILL.md | Codex 系统/Skill 管理 | 非 eMathica Documentation authority |
| /Users/night_creek/.codex/skills/.system/review-agent/SKILL.md | Codex 系统/Skill 管理 | 非 eMathica Documentation authority |
| /Users/night_creek/.codex/skills/.system/skill-creator/SKILL.md | Codex 系统/Skill 管理 | 非 eMathica Documentation authority |
| /Users/night_creek/.codex/skills/.system/skill-installer/SKILL.md | Codex 系统/Skill 管理 | 非 eMathica Documentation authority |
| /Users/night_creek/.codex/skills/architecture-decisions/SKILL.md | 架构/审查/代码库调查 | Layer 2/3 辅助 |
| /Users/night_creek/.codex/skills/code-review/SKILL.md | 架构/审查/代码库调查 | Layer 2/3 辅助 |
| /Users/night_creek/.codex/skills/codebase-discovery/SKILL.md | 架构/审查/代码库调查 | Layer 2/3 辅助 |
| /Users/night_creek/.codex/skills/creating-metal4-shader-pipelines/SKILL.md | 平台实现/验证 | Layer 4 辅助 |
| /Users/night_creek/.codex/skills/debugging-protocol/SKILL.md | 工程/验证 | Layer 3/5 辅助 |
| /Users/night_creek/.codex/skills/debugging-rendering-issues/SKILL.md | 工程/验证 | Layer 3/5 辅助 |
| /Users/night_creek/.codex/skills/eMathica-Development-Skill/SKILL.md | eMathica 领域 Skill | Layer 1 最高领域权威 |
| /Users/night_creek/.codex/skills/explore/SKILL.md | 架构/审查/代码库调查 | Layer 2/3 辅助 |
| /Users/night_creek/.codex/skills/geometry-expert/SKILL.md | 工程/验证 | Layer 3/5 辅助 |
| /Users/night_creek/.codex/skills/hatch-pet/SKILL.md | 通用工具/工件 | 非 eMathica Documentation authority |
| /Users/night_creek/.codex/skills/ios-accessibility/SKILL.md | 平台实现/验证 | Layer 4 辅助 |
| /Users/night_creek/.codex/skills/managing-metal4-resources/SKILL.md | 平台实现/验证 | Layer 4 辅助 |
| /Users/night_creek/.codex/skills/managing-metal4-synchronization/SKILL.md | 平台实现/验证 | Layer 4 辅助 |
| /Users/night_creek/.codex/skills/performance-profiling/SKILL.md | 工程/验证 | Layer 3/5 辅助 |
| /Users/night_creek/.codex/skills/refactoring/SKILL.md | 工程/验证 | Layer 3/5 辅助 |
| /Users/night_creek/.codex/skills/swift-api-design-guidelines-skill/SKILL.md | 工程/验证 | Layer 3/5 辅助 |
| /Users/night_creek/.codex/skills/swift-concurrency-pro/SKILL.md | 工程/验证 | Layer 3/5 辅助 |
| /Users/night_creek/.codex/skills/swift-concurrency-pro/skills/swift-concurrency-pro/SKILL.md | 工程/验证 | Layer 3/5 辅助 |
| /Users/night_creek/.codex/skills/swift-testing-pro/SKILL.md | 工程/验证 | Layer 3/5 辅助 |
| /Users/night_creek/.codex/skills/swift-testing-pro/skills/swift-testing-pro/SKILL.md | 工程/验证 | Layer 3/5 辅助 |
| /Users/night_creek/.codex/skills/swiftui-pro/SKILL.md | 工程/验证 | Layer 3/5 辅助 |
| /Users/night_creek/.codex/skills/swiftui-pro/skills/swiftui-pro/SKILL.md | 工程/验证 | Layer 3/5 辅助 |
| /Users/night_creek/.codex/skills/tdd/SKILL.md | 工程/验证 | Layer 3/5 辅助 |
| /Users/night_creek/.codex/skills/unit-testing/SKILL.md | 工程/验证 | Layer 3/5 辅助 |
| /Users/night_creek/.codex/skills/using-gpucapture/SKILL.md | 通用工具/工件 | 非 eMathica Documentation authority |
| /Users/night_creek/.codex/skills/using-gpudebug/SKILL.md | 通用工具/工件 | 非 eMathica Documentation authority |


## 3. Authority Classification

### Category A — Active Authority

默认优先读取：

1. /Users/night_creek/.codex/skills/eMathica-Development-Skill/SKILL.md：数学语义、对象身份、Renderer-as-Consumer、Notebook 和验证边界的最高项目领域权威。
2. Documentation/development/EngineeringDevelopmentPrinciples.md：Reality First、生产路径优先、审计先于修改和证据要求。
3. Documentation/AI Engineering/eMathica-Agent-Skill-Stack-Design.md：Skill 层级、组合方式和冲突优先级。
4. Documentation/SurfaceSamplingV3ArchitectureSpecification.md：仅在 V3 任务中作为 Contract Frozen 设计契约；不证明已实现。

A 类专题文件不能覆盖 eMathica Development Skill；设计冻结不能证明生产接通；工程原则不能把静态文档升级为运行时事实。

### Category B — Active Reference

主要包括 plot-sampling 根目录长期文档、formula-keyboard-rfc、CAS 语义契约、V3 状态/验证文档和专题架构文档。读取顺序应为 A 类 authority → 当前代码与测试 → B 类参考。B 类不能独立证明已实现、已生产启用或已设备验证。

### Category C — Historical Archive

包括 Documentation/Archive、plot-sampling/Archive、formula-keyboard-audit、CAS Phase/Report/Roadmap/Audit/Validation 文档，以及根目录一次性实现、清理、trace 和诊断记录。C 类保留决策来路和失败证据，但不能默认作为当前规则。

### Category D — Delete Candidate

本次没有确认可安全删除的文件。静态审计无法证明没有外部引用、历史价值或未提交实现关联；删除需单独引用搜索、Git 历史确认、负责人批准和可恢复备份。

## 4. AI Context Risk Analysis

| Document / family | Conflict source | Risk | Recommendation |
| --- | --- | --- | --- |
| eMathica Development Skill vs 历史 audit/report | 当前领域规则与旧状态/未合并方案混在一起 | Critical | 始终先加载 Skill；报告只作证据或背景 |
| SurfaceSamplingV3ArchitectureSpecification vs DevelopmentStatus/实现审计 | Contract Frozen 容易被误读为已实现 | High | 同时读取状态与代码/测试，分离设计/实现/运行时证据 |
| plot-sampling/README vs plot-sampling/Archive | 旧策略和实验结论可能进入默认上下文 | High | README 作为入口；Archive 仅显式加载 |
| CAS CurrentArchitecture/Phase/Roadmap 文档 | dated snapshot 或阶段目标被误读为当前能力 | High | 以当前代码、测试和最新契约复核 |
| formula-keyboard-audit vs formula-keyboard-rfc | 不同阶段的边界和迁移意见可能冲突 | Medium-High | RFC 作设计参考，audit 作历史证据 |
| Surface V3 Metal/Device 文档 | 平台验证材料可能被误读为数学规则 | Medium | 只用于平台验证，不能改变语义或 Renderer ownership |
| CAS exact/approximate/domain 文档 | 局部契约被推广成完整 CAS 能力 | High | 确认适用阶段、实现状态和消费者 |
| Skill stack vs SwiftUI/Metal/performance Skill | 通用优化越过领域边界 | High | 遵循 eMathica → Architecture → Engineering → Platform → Optimization |

核心风险是时间维度缺失：多数文件没有统一 Status、Owner、Last verified、Supersedes 或 Superseded by 元数据。Current、Phase、Architecture 这些文件名不能单独决定权威性。

## 5. Authority Ranking

1. Current Skill files：先读取 eMathica Development Skill，再按任务加载 Architecture、Engineering、Platform、Validation Skill。
2. Active Authority Documentation：EngineeringDevelopmentPrinciples、Skill Stack Design 和任务相关冻结契约。
3. Active Architecture / Domain Reference：Plot Sampling、Formula Keyboard RFC、CAS 语义边界、V3 状态/验证。
4. Historical Archive：Documentation/Archive、plot-sampling/Archive 和 Phase/Audit/Roadmap/Report 材料。
5. Historical Conversations / Reports：仅在追溯决策、失败模式或验证来源时显式加载。

Archive 不应作为默认 AI 指导来源；加载 C 类文件时应声明其为历史证据，并寻找当前 authority 或代码证据。

## 6. Archive Recommendation

### Keep

保留：Skill Stack Design、EngineeringDevelopmentPrinciples、SurfaceSamplingV3ArchitectureSpecification、plot-sampling 长期文档、formula-keyboard-rfc、cas-audit（先索引）、现有 Archive 目录。

### Archive

建议后续人工批准后评估：根目录一次性 Surface V3 audit/debug/trace 文件移至 Documentation/Archive/SurfaceSampling；formula-keyboard-audit 移至 Documentation/Archive/FormulaKeyboard；CAS Phase reports、roadmaps 和旧 capability audits 移至 Documentation/Archive/CAS。plot-sampling/Archive 已在适当位置。

### Delete

没有确认删除项。只可在独立清理任务中评估已完全合并且无引用的重复 Phase 报告、一次性 prompt/实验输出和无独立证据的中间文件。

## 7. Delete Candidates

当前清单：0 个确认可删除文件。未来清理必须先搜索 Documentation 与源码引用、检查 Git history/分支/未提交状态、确认 A/B 文档完整吸收、保存可恢复副本并取得负责人批准。本报告不执行。

## 8. Missing Documentation

1. Documentation Authority Rules：A/B/C/D、默认加载、冲突处理、Status、Supersedes、Owner。
2. Documentation Index：当前 authority、专题入口、Archive 入口和领域加载顺序。
3. Skill Loading Policy：eMathica、Architecture、Engineering、Platform、Optimization 的触发与组合。
4. Current Architecture Map：数学语义、对象模型、CAS、Sampling、Renderer、Notebook、UI 的生产路径和验证状态。
5. Status / Evidence Metadata Convention：Status、Owner、Last verified、Evidence level、Supersedes、Superseded by、Scope、Known gaps。
6. Archive and Deprecation Policy：归档、保留、删除与历史引用规则。
7. CAS / Sampling / Formula Keyboard Current-State Index：专题文档到当前实现、生产调用点和未决问题的映射。

## 9. Final Cleanup Plan

1. 建立 Documentation Authority Index。
2. 补充统一状态、所有者、验证日期和替代关系元数据。
3. 建立当前入口文档到历史材料的显式链接。
4. 评估根目录审计与 Formula Keyboard audit 的分区归档。
5. 为 CAS audit 建立专题索引，区分契约、实现、阶段设计、实验和历史报告。
6. 固化 Skill → Active Authority → task-specific Reference → explicit Archive 的默认加载规则。
7. 另开授权清理任务执行移动或删除；本任务不执行。

### Audit conclusion

Documentation 具备丰富的工程与数学架构知识，但仍是专题文档集合，不是完全可排序的 AI 知识库。首要动作不是立即删除，而是建立权威索引、状态元数据、当前实现映射和 Archive 加载边界。

Confirmed fact：扫描发现 160 个 Markdown 文档，且 Plot Sampling Archive README 明确区分长期维护文档和历史材料。

Recommendation：先建立 Documentation Authority Rules、Index 和 Status Metadata，再进行任何批量归档或删除。

## Read-Only Boundary

- Code or behavior changed during this audit: No.
- Existing documents modified: No.
- Existing Skills modified: No.
- Files moved, renamed, or deleted: No.
- New file created: Documentation/AI Engineering/Documentation-Authority-Cleanup-Audit.md。
- Claims are limited to static documentation and Skill-file inspection。

