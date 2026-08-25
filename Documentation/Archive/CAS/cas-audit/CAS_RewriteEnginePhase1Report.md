# CAS Rewrite Engine Phase 1 Report

日期：2026-07-25  
范围：`SharedLibraries/EMathicaMathCore`  ���
约束：未修改 `MathInput`、`FormulaDisplay`；未替换现有 `ExpressionSimplifier`；未添加单公式特判。

## 1. 已完成内容

### 1.1 最小 Rewrite Engine

新增：

- `CASCore/RewriteEngine.swift`
- `Tests/EMathicaMathCoreTests/RewriteEngineCoreTests.swift`

核心 API：

- `RewriteRule`：结构化 `Expr` pattern/replacement、显式 pattern variables、condition、priority；
- `RewriteContext`：`AssumptionSet`、iteration/rewrite budget；
- `RewriteEngine`：叶到根递归、规则优先级、固定点迭代、最大重写数/迭代数限制；
- `RewriteResult`：表达式、应用规则名称、迭代数、是否触达限制。

规则匹配直接遍历 `Expr`，不读取 LaTeX、显示字符串或 debug printer。加法/乘法 pattern 使用结构化无序匹配，避免把 `x+0` 和 `0+x` 当成两套数学规则。

### 1.2 独立 Canonical Normalizer

新增：

- `CASCore/RewriteCanonicalNormalizer.swift`

它只由 Rewrite Engine 使用，不改变旧 `ExpressionNormalizer` 的行为，原因是旧调用者和 derivation trace 可能依赖原有操作数顺序。

当前提供：

- 递归结构归一化；
- 加法/乘法操作数稳定排序；
- 嵌套加法/乘法扁平化；
- 相同乘法因子分组：`x*x -> x^2`、`x*x*x -> x^3`。

它没有实现分配律、幂乘法、分式约分或函数恒等式，因此不会把域算法误塞入规范化层。

### 1.3 当前规则结果

统一入口 `RewriteEngine().rewrite(...)` 已覆盖：

| Input | Result |
|---|---|
| `x + 0` / `0 + x` | `x` |
| `x * 1` / `1 * x` | `x` |
| `x^1` | `x` |
| `x + x` | `2*x` |
| `x*x` | `x^2` |
| `x*x*x` | `x^3` |
| `x^0`，无假设 | 保持 `x^0` |
| `x^0`，已证明 `x != 0` | `1` |
| `(x+y)^n` | 保持幂结构，不错误展开 |
| `(x+y)^(-1)` | 保持负幂结构 |
| `(x+y)^(1/2)` | 保持有理幂结构 |

`a^0` 的条件性是本阶段的安全边界：unknown 不当作 proven，避免把未定义的 `0^0` 静默改成 `1`。

## 2. 尚未迁移的内容

现有 `ExpressionSimplifier` 仍负责：

- 旧 API 的简化结果和 derivation steps；
- 整数常量折叠；
- 有理数规范化；
- assumptions-aware `powerZero`；
- 旧的兼容行为。

本阶段没有把 `CASOperationDispatcher.simplify` 改成直接调用新 engine，也没有迁移：

- 通用同类项收集；
- `x^a*x^b -> x^(a+b)`；
- 分配律和一般多项式展开；
- 因式分解、分式约分；
- `sin^2+cos^2`、`ln(ab)` 等函数恒等式。

这些能力需要独立的条件语义或 polynomial/function domain，不能作为低风险 pattern 继续堆叠。

## 3. 并行审查产物

- [RewriteEngineArchitecture.md](RewriteEngineArchitecture.md)：接入方案、规则分层、预算和迁移边界；
- [NormalizationCanonicalFormProposal.md](NormalizationCanonicalFormProposal.md)：规范化排序与重复因子边界；
- [PolynomialDomainProposal.md](PolynomialDomainProposal.md)：`PolynomialDomain`、`PolynomialTerm`、`CoefficientDomain` 提案；
- [RewriteEngineTestingPlan.md](RewriteEngineTestingPlan.md)：规则覆盖、泛化、固定点和回归测试计划。

共同结论是：保留 `Expr` 为语义树，Rewrite Engine 作为中间层，PolynomialDomain 作为独立领域算法；不要把通用多项式或函数恒等式伪装成少量 case rules。

## 4. 验证

已运行：

```text
swift test --filter RewriteEngineCoreTests
```

结果：7 项通过。

覆盖：默认规则、非零假设、显式 Expr pattern variables、预算终止、交换律稳定性、重复项/因子和符号/负/有理幂保持。

完整 MathCore 已完成运行：

```text
swift test
```

结果：432 项通过，0 failures；其中包含 Graph/Sampling 相关测试。

FormulaDisplayKit 的边界回归运行通过，输出为 181 项、0 failures。MathInputKit 的并行验证已进入测试并显示既有测试套件通过；随后重复运行受到本机 SwiftPM/Clang ModuleCache 权限限制，未将该环境错误归因于本阶段代码。当前新层没有对 MathInput/FormulaDisplay 的源码依赖。

## 5. Phase 2 建议

1. 将 `RewriteResult` 与现有 `DerivationStep`/`ExprDiagnostic` 对齐，形成统一审计轨迹；
2. 将 pattern variable 从“规则声明的 Symbol”演进为内部 typed binding，避免公共 API 依赖特殊符号命名约定；
3. 建立 canonical comparator 的更完整节点覆盖和 scalar/non-commutative 边界；
4. 设计参数化 `PolynomialDomain`，再将高次数展开和同类项收集接入 domain algorithm；
5. 在 shadow mode 比较新 engine 与旧 simplifier 后，再考虑迁移 dispatcher 的 simplify 分支。

## 6. 最终判断

Phase 1 已建立可独立运行、可限界、基于 `Expr` 的 Rewrite Engine 基础设施，且没有破坏现有 Simplifier API。它完成的是架构地基，不是完整 CAS 功能扩展；后续数学能力应通过明确 domain algorithm 和条件契约接入。
