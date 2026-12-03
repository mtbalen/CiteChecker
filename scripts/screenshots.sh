#!/bin/bash
# Remakes the README's pictures in docs/ (light and dark) from scripts/probe/screenshots.txt: the sample skeleton
# and bundle only, never a real case. Each window comes to the front for a few seconds.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p docs
for mode in light dark; do
  if [[ $mode == dark ]]; then export CITECHECKER_PROBE_DARK=1; else unset CITECHECKER_PROBE_DARK; fi
  OUT="$(scripts/probe.sh scripts/probe/screenshots.txt | tail -1)"
  grep -q '✗' "$OUT/log.txt" && { cat "$OUT/log.txt"; exit 1; }
  for name in ready report bundle; do
    suffix=$([[ $mode == dark ]] && echo "-dark" || echo "")
    # Half size: the pictures are drawn at the screen's 2×.
    sips -Z 1100 "$OUT/$name.png" --out "docs/$name$suffix.png" > /dev/null
  done
done
cp Resources/AppIcon.png docs/icon.png
ls -la docs
