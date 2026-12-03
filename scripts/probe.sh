#!/bin/bash
# Plays a probe script on CiteChecker, on screen (Sources/CiteChecker/Probe.swift lists the steps):
#
#   scripts/probe.sh scripts/probe/tour.txt
#
# Builds the app, makes sample PDFs for a bundle in the run's folder ({out}/inputs), answers Find Case Law from the
# tests' saved judgments (it never reaches the web), and prints the run's folder: log.txt, NAME.png, NAME.json. The
# window comes to the front while it runs. CITECHECKER_PROBE_LIVE=1 asks the real Find Case Law instead.
set -euo pipefail
cd "$(dirname "$0")/.."
SCRIPT="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
OUT="${TMPDIR:-/tmp}/CiteChecker probe/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT/inputs/Trial Bundle/01 Pleadings" "$OUT/inputs/Trial Bundle/02 Correspondence"
pdf() { printf '%s\n\n%s\n' "$2" "A made-up page for CiteChecker's probe." > "$OUT/inputs/page.txt"
        cupsfilter "$OUT/inputs/page.txt" > "$OUT/inputs/$1" 2> /dev/null; }
pdf "Trial Bundle/01 Pleadings/2025-10-01 Particulars of Claim.pdf" "Particulars of Claim"
pdf "Trial Bundle/01 Pleadings/2025-11-05 Defence.pdf" "Defence"
pdf "Trial Bundle/02 Correspondence/2024-03-14 Letter to Oakridge.pdf" "Letter to Oakridge"
pdf "Trial Bundle/02 Correspondence/2024-04-02 Reply from Oakridge.pdf" "Reply from Oakridge"
pdf "2024-06-01 Witness Statement of Jo Bloggs.pdf" "Witness Statement of Jo Bloggs"
rm -f "$OUT/inputs/page.txt"
scripts/build.sh > /dev/null
FIXTURES=(CITECHECKER_FIXTURES="$PWD/Tests/CiteKitTests/Fixtures")
[[ -n "${CITECHECKER_PROBE_LIVE:-}" ]] && FIXTURES=()
env "${FIXTURES[@]}" CITECHECKER_PROBE="$SCRIPT" CITECHECKER_PROBE_OUT="$OUT" \
  perl -e 'alarm 300; exec { $ARGV[0] } @ARGV' build/CiteChecker.app/Contents/MacOS/CiteChecker
echo "$OUT"
