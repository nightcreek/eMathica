# Polynomial Dispatcher Integration

日期：2026-07-25

## 当前 pipeline

现有 `CASOperationDispatcher.execute(_:)` 已经提供 `.expand`，但该分支继续使用旧的 `PolynomialExpander` 和 `PolynomialExpansionResult`，因此不能在本阶段直接替换。

本阶段新增独立 opt-in 入口：

```text
CASOperationDispatcher.executePolynomialExpansion(...)
    -> CASPolynomialExpansionCapability
    -> RewriteEngine
    -> PolynomialExpansionEngine
    -> Polynomial -> Expr
    -> RewriteEngine
    -> CASPolynomialExpansionResult
```

这使 Polynomial 进入 CAS operation boundary，同时保留既有 `execute(.expand)` 的行为和 Codable result contract。

## 接入方案比较

### 方案 A：Rewrite 后直接进入 Polynomial

适合作为执行顺序，但不足以表达 capability ownership。若所有 expand 请求都自动进入新域，会改变旧行为和失败语义。

### 方案 B：先 Polynomial detection，再 Rewrite

不推荐。Polynomial recognition 需要稳定的 AST 形状；把 canonicalization 放在 detection 后会造成重复识别和更多失败路径。

### 方案 C：CAS capability 选择后执行 Rewrite → Polynomial

本阶段采用此方案：dispatcher 暴露明确的 opt-in method，capability 内部先做 Rewrite normalization，再做 Polynomial recognition/operation。默认 dispatcher switch 不变。

## API

```swift
public struct CASPolynomialExpansionCapability
public struct CASPolynomialExpansionResult

CASOperationDispatcher.executePolynomialExpansion(
    _ expression: Expr,
    context: RewriteContext = .init(),
    budget: PolynomialBudget = .standard
) -> CASPolynomialExpansionResult
```

Result 保留：

- 原始 `input`；
- normalization 后的 `normalizedInput`；
- 最终 `expression`；
- `expanded` 状态；
- Polynomial recognition；
- 结构化 `reason`；
- 两侧 Rewrite rule 名称。

另有 request-shaped overload，只接受 `.expand`，避免误把 simplify/factor/solve 请求转交给 Polynomial capability。

## 循环与预算

一次 operation 只有单向阶段：

```text
pre-normalize
  -> recognize/operate once
  -> lower to Expr
  -> post-normalize
  -> return
```

capability 不会在 lowering 后再次调用自身，因此不存在 `Expr -> Polynomial -> Expr -> Polynomial` 的递归循环。Rewrite Engine 的 iteration/rewrite budget 与 Polynomial 的 degree/term budget 分离；Polynomial 失败时保留原始表达式和结构化 reason。

## 兼容性边界

- 未替换旧 `CASOperationDispatcher.execute(.expand)`；
- 未修改 `CASOperationResult` 的既有 Codable 枚举；
- 未修改 Simplifier、MathInput、FormulaDisplay；
- 旧 `PolynomialExpander`、factorizer 和 solver 路径继续存在；
- 新 capability 只处理精确多项式的非负整数幂。

