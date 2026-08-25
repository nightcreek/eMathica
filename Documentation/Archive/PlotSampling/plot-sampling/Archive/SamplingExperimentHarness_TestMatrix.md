# Sampling Experiment Harness Test Matrix

## Curves

代码 fixture catalog 已登记：

- constant、linear、quadratic、sine、sineK10、sineK30、sineK100；
- highFrequencySine、chirp、oscillationNearZero；
- reciprocal、tangent、logarithm、squareRoot；
- absoluteValue、rootCusp、cubeRoot；
- circle、Lissajous、cusp、nonUniformSpeedCircle、selfIntersectingCurve；
- implicitCircle。

当前 `ExprEvaluator` 不支持 `cbrt`，因此 `cubeRoot` 已进入 fixture enum，但没有伪造为可执行 evaluator case；这是明确的 existing evaluator limitation。

## Viewports

已实现并可 Codable round-trip：

- `standard`
- `zoomedIn`
- `zoomedOut`
- `offOrigin`
- `nonSquare`
- `asymmetricScale`

## Strategy matrix

一维曲线在 Phase 1.5 使用五种策略：

| Curve family | Uniform | Single midpoint | Multi-probe | Screen + single | Screen + multi |
|---|---:|---:|---:|---:|---:|
| explicit scalar | yes | yes | yes | yes | yes |
| parametric | fixture/evaluator ready | fixture/evaluator ready | fixture/evaluator ready | fixture/evaluator ready | fixture/evaluator ready |
| implicit | no | no | no | no |

`implicitCircle` 单独调用当前 `ImplicitCurveSampler2D`，作为已有隐式 family 的 baseline，不强行接入一维策略。

## Budget matrix

默认 `balanced` case：

- initial intervals: 16；
- maximum evaluations: 512；
- maximum output points: 256；
- maximum segments: 32；
- maximum subdivision depth: 8；
- screen tolerance: 0.75 logical points；
- maximum screen segment length: 32；
- evaluation cache: enabled。
- minimum resolvable spacing: 4 logical points；
- reference density: 1024；

另有 `tight`、`dense`、`precise` budget fixture，用于后续比较；本阶段结果表使用同一 `balanced` budget。
