# Sampling Experiment Harness Phase 2 Recommendation

Phase 1.5 update: the harness now has feature recall, branch-aware error, viewport comparison, parameter/scalar evaluator counts and two explicit screen-initial strategies. This remains an experiment extension, not production integration.

## Decision gate

Phase 1 is sufficient to continue experiment development, but not sufficient to enter production sampling refactor.

Satisfied:

- five strategies run through one case/runner interface;
- shared budgets are serializable and enforced;
- cancellation returns an explicit state;
- deterministic hash excludes timestamp/duration;
- JSONL line encoding is valid;
- `1/x` discontinuity oracle is present;
- `sin(100x)` is measured;
- implicit circle remains on the existing implicit sampler family;
- no production sampling path changed.

Not yet satisfied:

- universal feature oracle beyond the fixed supported cases;
- safe cross-pole behavior for `tan(x)`;
- complete cusp/Lissajous topology metrics;
- stable cross-run artifact file sink.

## Recommendation

Proceed to a narrow Phase 2 experiment extension, not production integration.

Recommended next work:

1. Add stronger fixed feature oracles and branch-aware tan pole handling.
2. Add cusp-neighborhood and Lissajous self-intersection diagnostics.
3. Expand adjacent viewport/zoom sequences and common-domain geometric consistency.
4. Compare selective strategy composition under multiple equal budgets.
7. Keep all of this in the test-only harness.

## Production decision

Do not change the production default sampler yet. The Phase 1.5 data does not establish a globally superior strategy; screen-initial single-midpoint is the stronger current baseline for the tested high-frequency matrix, while multi-probe remains a conditional experiment rather than a default.
