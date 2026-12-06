#!/usr/bin/env bash
# Rust line coverage with cargo-llvm-cov: an HTML report plus a
# shields.io endpoint badge JSON, written into the given output directory.
# CI (.github/workflows/coverage.yml) runs this and publishes the output on
# the docs site (website/static/coverage, deployed by docs.yml).
#
# Usage:
#   bash dev/coverage.sh <out-dir>                    # run the suite once, write <out-dir>/html/ + badge.json
#   bash dev/coverage.sh --badge <percent> <out-dir>  # write badge.json only, no tests (for checks)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# Round a percent to one decimal (the badge's <P> format).
round1() { awk -v p="$1" 'BEGIN { printf "%.1f", p }'; }

# Percent (one decimal) -> shields.io colour.
badge_color() {
  awk -v p="$1" 'BEGIN {
    if (p >= 90)      print "brightgreen"
    else if (p >= 80) print "green"
    else if (p >= 70) print "yellowgreen"
    else if (p >= 60) print "yellow"
    else if (p >= 50) print "orange"
    else              print "red"
  }'
}

# Rounds the percent to one decimal, maps it to a colour and writes the
# shields.io endpoint badge JSON. Prints the rounded percent on stdout.
write_badge() { # write_badge <percent> <out-dir>
  local percent="$1" out_dir="$2" rounded color
  rounded="$(round1 "$percent")"
  color="$(badge_color "$rounded")"
  mkdir -p "$out_dir"
  printf '{"schemaVersion":1,"label":"coverage","message":"%s%%","color":"%s"}\n' \
    "$rounded" "$color" >"$out_dir/badge.json"
  printf '%s\n' "$rounded"
}

if [ "${1:-}" = "--badge" ]; then
  [ "$#" -eq 3 ] || { echo "usage: bash dev/coverage.sh --badge <percent> <out-dir>" >&2; exit 2; }
  write_badge "$2" "$3" >/dev/null
  exit 0
fi

[ "$#" -eq 1 ] || { echo "usage: bash dev/coverage.sh <out-dir>" >&2; exit 2; }
OUT_DIR="$1"
case "$OUT_DIR" in
  /*) ;;
  *) OUT_DIR="$PWD/$OUT_DIR" ;;
esac

cd "$REPO_ROOT"

# The embedded UI must be built before any cargo command (rust-embed
# compiles ui/dist into the binary and ui/dist is gitignored); the script
# does not build it.
if [ ! -f ui/dist/index.html ]; then
  echo "ui/dist/index.html is missing: build the UI first (cd ui && npm ci && npm run build)" >&2
  exit 2
fi

if ! command -v cargo >/dev/null 2>&1 || ! cargo llvm-cov --version >/dev/null 2>&1; then
  echo "cargo-llvm-cov is missing: install it (cargo install cargo-llvm-cov --locked)" >&2
  exit 2
fi
if ! command -v jq >/dev/null 2>&1; then
  echo "jq is missing: install it first" >&2
  exit 2
fi

# One test run; cargo-llvm-cov writes the HTML report into <out-dir>/html/.
cargo llvm-cov --locked --html --output-dir "$OUT_DIR"

# Totals from the same run, without re-running the tests.
report="$(cargo llvm-cov report --json --summary-only)"
lines="$(jq -r '.data[0].totals.lines.percent' <<<"$report")"
functions="$(jq -r '.data[0].totals.functions.percent' <<<"$report")"
regions="$(jq -r '.data[0].totals.regions.percent' <<<"$report")"

rounded="$(write_badge "$lines" "$OUT_DIR")"
echo "line coverage: ${rounded}%"

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "## Rust coverage (cargo-llvm-cov)"
    echo
    echo "- lines: ${rounded}%"
    echo "- functions: $(round1 "$functions")%"
    echo "- regions: $(round1 "$regions")%"
  } >>"$GITHUB_STEP_SUMMARY"
fi
