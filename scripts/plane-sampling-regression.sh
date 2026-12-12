#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
configuration="${1:-debug}"
case "$configuration" in
  debug|release) ;;
  *)
    printf 'usage: %s [debug|release]\n' "$0" >&2
    exit 2
    ;;
esac

swift test \
  --package-path "$repo_root/02-Packages/PlaneFeature" \
  -c "$configuration" \
  --filter 'PlaneCurveSamplingConsumerTests|PlaneLiveFunctionSamplingTests|PlaneParameterizedSamplingPresentationTests|PlanePlotFrameFreshnessTests|planeNativeContractPathPreservesLegacyGeometryAndReportsPairedCost'
