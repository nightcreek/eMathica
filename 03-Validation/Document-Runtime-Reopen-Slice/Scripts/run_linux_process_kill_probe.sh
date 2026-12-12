#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
package_dir="$(cd "$script_dir/.." && pwd)"
binary="${1:-$package_dir/.build/aarch64-unknown-linux-gnu/release/PublicationProcessProbe}"
if [[ ! -x "$binary" ]]; then
  echo "missing executable: $binary" >&2
  echo "build with: swift run -c release --package-path 03-Validation/Document-Runtime-Reopen-Slice PublicationProcessProbe" >&2
  exit 2
fi

root="$(mktemp -d /tmp/d03-linux-kill.XXXXXX)"
trap 'rm -rf "$root"' EXIT

checkpoints=(duringTempWrite afterFlushBeforeReplace afterAtomicReplace)
expected=(0 0 1)

for i in "${!checkpoints[@]}"; do
  destination="$root/document.emathica"
  d1="$root/expected-d1.archive"
  marker="$root/checkpoint-$i"

  "$binary" --seed "$destination" "$d1" >/dev/null
  "$binary" --child "$destination" "${checkpoints[$i]}" "$marker" "$d1" >/dev/null 2>&1 &
  writer=$!

  for _ in $(seq 1 400); do
    [[ -f "$marker" ]] && break
    kill -0 "$writer" 2>/dev/null || break
    sleep 0.025
  done
  if [[ ! -f "$marker" ]]; then
    kill -KILL "$writer" 2>/dev/null || true
    wait "$writer" 2>/dev/null || true
    echo "checkpoint not reached: ${checkpoints[$i]}" >&2
    exit 1
  fi

  kill -KILL "$writer"
  wait "$writer" 2>/dev/null || true
  verified="$($binary --verify "$destination")"
  if ! grep -Eq '"revision":[[:space:]]*'"${expected[$i]}"'([,}])' <<<"$verified"; then
    echo "unexpected verifier result at ${checkpoints[$i]}: $verified" >&2
    exit 1
  fi
  printf '{"checkpoint":"%s","writerKilled":true,"verifiedRevision":%s,"result":"complete old-or-new archive"}\n' \
    "${checkpoints[$i]}" "${expected[$i]}"
done
