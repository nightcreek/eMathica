# Surface Sampling V3 — Singularity Semantic Correctness Fix

**日期**：2026-08-15
**范围**：修复 `DirectOriginSingularityResolverV3` 的奇点数学语义误判（只读审计后续的定点修复；未触碰 transformed singularity / 任意 g(x,y)=0 solver / 非轴对齐 feature / adaptive fidelity / mesh LRU / renderer / Metal telemetry / device validation，未重构 Special architecture）。

## 1. 根因

原 `DirectOriginSingularityResolverV3.resolve` 使用**结构近似**判定原点奇点：

```swift
private func squaredParameterSet(_ expression: Expr) -> Set<Symbol>? {
    guard case let .add(terms) = expression, terms.count == 2 else { return nil }
    let symbols = terms.compactMap(squaredSymbol)
    guard symbols.count == 2, Set(symbols).count == 2 else { return nil }
    return Set(symbols)
}
```

只要分母的 `.add` 恰好含两个平方项（`x²` / `y²` 或 `x*x` / `y*y`）就返回 `resolved`。这带来两个方向的错误：

1. **漏判**：`1 / (x² + y²)^2` 的分母是 `.power(...)` 而非 `.add(...)`，被拒绝为 `.unsupported`——但它在原点确实奇异（用户要求必须识别）。
2. **结构敏感**：任何"看起来像 `x² + y²` 但带常数/未知偏移"的分母的判定完全取决于 AST 形状（扁平 vs 嵌套、`.real` vs `.decimal`），而不是数学事实。它没有"证明分母在原点为 0"的能力，也没有"证明分母在原点非零"的出口——`DefaultSpecialExplicitRequestResolverV3` 的 `.singular` 分支对非 resolved 结果一律 `deferred`，导致 `1/(x²+y²+0.1)`（数学上分母恒正、无奇点）无法回到 Regular 路径。

## 2. 修改文件

| 文件 | 修改 |
|---|---|
| `SharedLibraries/EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/AxisAlignedSpecialCutCriterionV3.swift` | 重写 `DirectOriginSingularityResolverV3.resolve` 为"origin 精确 substitution + 精确常量折叠证明"；删除 `squaredParameterSet`/`squaredSymbol` 结构匹配；新增私有 `ExactConstantValue` 精确常量折叠器 |
| `SharedLibraries/EMathicaSamplingEngine/Sources/EMathicaSamplingEngine/V3/SpecialExplicitRequestResolverV3.swift` | `.singular` 分支新增 `.noSupportedSingularity → .regular(block:)` 出口（证明无奇点时允许该 block 走 Regular，Regular admission 仍独立拒绝任何 undefined/boundary/outside 样本） |
| `SharedLibraries/EMathicaSamplingEngine/Tests/EMathicaSamplingEngineTests/V3/DirectOriginSingularityResolverV3Tests.swift` | 新增 9 个 regression 测试 |
| `SharedLibraries/EMathicaSamplingEngine/Tests/EMathicaSamplingEngineTests/V3/AxisAlignedSpecialCutCriterionV3Tests.swift` | 同步 `mathematicalDescriptors` 断言（`"x² + y² = 0"` → `"x^2 + y^2 = 0"`，新描述符基于 `ExprSerializer` 输出） |

## 3. 修复后的判定语义

```text
表达式中的所有 divide 分母
  → 对每个分母做 x -> 0, y -> 0 的精确 substitution（ExpressionSubstituter，MathCore CAS）
  → 对 substitute 结果做精确常量折叠（ExactConstantValue：integer/rational/real 有理算术，溢出→unknown）
      ├─ 折叠失败（unknown symbol / function / decimal / overflow / 除以已证零）
      │     → .unsupported → Default resolver 保持 deferred（绝不猜测 singularity）
      ├─ 折叠值 == 0（exact integer/rational 0 或精确 Double 0.0）
      │     → .resolved(origin) → Special 排除（含 1/(x²+y²) 与 1/(x²+y²)^2）
      └─ 折叠值 != 0（exact 证明）
            → 该分母无原点奇点，继续检查其余分母
  全部分母均证明非零 → .noSupportedSingularity → Default resolver 返回 .regular(block:)
```

关键保证：

- **禁止结构猜测**：不再出现 `contains x²+y² terms → resolved`。判定只看 substitute 后能否精确证明 `denominator == 0`。
- **禁止 epsilon 掩盖**：`isZero` 只识别精确 `integer(0)` / `rational(0, _)` / `Double 0.0`，绝无 `abs(value) < ε` 比较。
- **unknown 保守**：`a` 等无法证明的符号偏移 → `.unsupported` → 沿用既有 defer 路径，不猜测 singularity。
- **双保险**：即使某 block 被放回 Regular，`RegularExplicitBlockSamplerV3.classify` 仍会拒绝实际 undefined/boundary/outside 样本并路由 `requiresSpecial`。

### 行为对照

| 表达式 | 修复前 | 修复后 |
|---|---|---|
| `1/(x²+y²)` | resolved | resolved（保持） |
| `1/(x²+y²)^2` | unsupported（漏判） | **resolved** |
| `1/(y²+x²)` | resolved | resolved（保持） |
| `1/(x²+y²+0.1)` | unsupported → defer | **noSupportedSingularity → Regular**（分母恒正，正常渲染） |
| `1/(x²+y²+1)` | unsupported → defer | **noSupportedSingularity → Regular** |
| `1/(x²+y²+1/10)`（exact rational） | unsupported → defer | **noSupportedSingularity → Regular** |
| `1/(x²+y²+a)`（无法证明 a=0） | unsupported → defer | unsupported → **defer（保守，不猜测）** |

## 4. 测试结果

| 命令（`--disable-sandbox`） | 结果 |
|---|---|
| `swift test --filter DirectOriginSingularityResolverV3Tests` | 9/9 通过（新增） |
| `swift test --filter AxisAlignedSpecialCutCriterionV3Tests` | 7/7 通过（tan / piecewise / origin singularity 无回归） |
| `swift test --filter "DomainBoundarySpecialCriterionV3Tests\|SpecialExplicitTopologyV3Tests\|SpecialExplicitSurfaceRuntimeV3Tests\|MixedExplicitSurfaceRuntimeV3Tests\|SurfaceSamplingV3CorpusTests\|SurfaceSamplingCutoverGateV3Tests\|RegularExplicitSamplingV3Tests\|RegularTransitionTopologyV3Tests\|SurfaceSamplingV3FoundationTests"` | 45/45 通过 |
| `swift test`（全量） | 525 tests / 88 suites，**1 个失败**（见 §5，pre-existing 与本修复无关） |

新增 regression 覆盖：`1/(x²+y²)` → resolved；`1/(x²+y²)^2` → resolved；`1/(y²+x²)` → resolved；`1/(x²+y²+0.1)` / `1/(x²+y²+1)` / `1/(x²+y²+1/10)` / `1/(x²+y²+a)` → 不 resolved；Default resolver 对 proven singularity 产生 request、对 offset denominator 返回 `.regular`。

## 5. 额外 blocker（pre-existing，非本修复引入）

- `ImplicitSurfaceStrategyV3Tests.implicitRuntimePublishesAndRetainsOnDeferredDelta` 失败（`.incompleteTargetRequestSet`）：`ImplicitSurfaceRuntimeV3.refresh` 的 delta 契约已改为"只接受新增 block 的 request"，该测试仍传完整 request set。产品路径传参符合新契约（`blocksToPrepare = target - previousActive`），不影响产品；属 stale test，建议在后续任务中同步。
- RenderingCore 全量 51 tests / 9 suites 有 5 个 V2 stale 测试失败（`RenderingCoreTests` stale-revision 用例，surface admission 更严格后测试未同步），与本次修复无关。

## 6. 范围外（未实施，保持原状）

transformed singularity、任意 `g(x,y)=0` singularity solver、非轴对齐 feature、adaptive fidelity、mesh LRU、renderer、Metal telemetry、device validation、Special architecture 重构——均不在本任务范围内。
