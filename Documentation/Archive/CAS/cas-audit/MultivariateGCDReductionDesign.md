# Multivariate GCD Reduction Design

Phase 1 uses multivariate division as an exact-proof tool, not as a replacement for a multivariate Euclidean GCD.

## Reduction flow

```text
A, B
 |
content + common monomial extraction
 |
primitive A', B'
 |
try A' / B' exactly
 |
try B' / A' exactly
 |
linear non-divisor proof
 |
supported result or structured unsupported
```

For `x²-y²` and `x-y`, the second exact division has quotient `x+y` and zero remainder, so `x-y` is returned. For `x²+y²` and `x+y`, neither division is exact; because `x+y` is linear, failure proves it is not a factor and the result is `1`.

The general case is deliberately not inferred from a nonzero multivariate remainder. No formula matching, string comparison, or display ordering participates.

