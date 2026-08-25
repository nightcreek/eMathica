# Phase 1.5 Viewport and Zoom Stability

`SamplingExperimentRunner.compare(_:with:)` compares two otherwise identical cases with different viewports. It reports:

- point-density L1 shift across fixed screen bins;
- segment topology change;
- deterministic repeatability;
- potential reuse of equal parameter samples;
- feature retention when an oracle is available.

The comparison does not compare point arrays by index. More points after zooming are not automatically classified as instability. A topology change or a large density shift is the stronger diagnostic.

Phase 1.5 covers `standard → zoomedIn` in automated tests and retains the full viewport matrix for later pairwise runs. A continuous 1.00/1.10/1.25/1.50/2.00 zoom sweep remains a follow-up experiment rather than a production claim.
