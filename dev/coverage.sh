#!/usr/bin/env bash
# Line coverage with cargo-llvm-cov (Rust) and vitest v8 (admin UI): HTML
# reports plus shields.io endpoint badge JSONs, written into the given output
# directory. CI (.github/workflows/coverage.yml) runs this and publishes the
# output on the docs site (website/static/coverage, deployed by docs.yml).
#
# Usage:
#   bash dev/coverage.sh <out-dir>                       # Rust: run the suite once, write <out-dir>/html/ + badge.json
#   bash dev/coverage.sh --badge <percent> <out-dir> [label]  # write badge.json only, no tests (for checks)
#   bash dev/coverage.sh --ui <out-dir>                  # UI: vitest coverage into <out-dir>/ui/ + badge.json
# The Rust and UI modes never touch each other's output in the same <out-dir>.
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
write_badge() { # write_badge <percent> <out-dir> <label>
  local percent="$1" out_dir="$2" label="$3" rounded color
  rounded="$(round1 "$percent")"
  color="$(badge_color "$rounded")"
  mkdir -p "$out_dir"
  printf '{"schemaVersion":1,"label":"%s","message":"%s%%","color":"%s"}\n' \
    "$label" "$rounded" "$color" >"$out_dir/badge.json"
  printf '%s\n' "$rounded"
}

# Relative out-dirs resolve against the caller's directory (the cwd, not the
# repo root), matching the old --badge behaviour.
resolve_out_dir() { # resolve_out_dir <out-dir>
  case "$1" in
    /*) printf '%s\n' "$1" ;;
    *)  printf '%s\n' "$PWD/$1" ;;
  esac
}

if [ "${1:-}" = "--badge" ]; then
  { [ "$#" -eq 3 ] || [ "$#" -eq 4 ]; } \
    || { echo "usage: bash dev/coverage.sh --badge <percent> <out-dir> [label]" >&2; exit 2; }
  write_badge "$2" "$3" "${4:-coverage}" >/dev/null
  exit 0
fi

if [ "${1:-}" = "--ui" ]; then
  [ "$#" -eq 2 ] || { echo "usage: bash dev/coverage.sh --ui <out-dir>" >&2; exit 2; }
  OUT_DIR="$(resolve_out_dir "$2")"
  cd "$REPO_ROOT"
  if [ ! -d ui/node_modules ]; then
    echo "ui/node_modules is missing: install the UI dependencies first (cd ui && npm ci)" >&2
    exit 2
  fi
  if ! command -v jq >/dev/null 2>&1; then
    echo "jq is missing: install it first" >&2
    exit 2
  fi

  npm --prefix ui run coverage

  summary="$(cat ui/coverage/coverage-summary.json)"
  lines="$(jq -r '.total.lines.pct' <<<"$summary")"
  functions="$(jq -r '.total.functions.pct' <<<"$summary")"
  branches="$(jq -r '.total.branches.pct' <<<"$summary")"
  statements="$(jq -r '.total.statements.pct' <<<"$summary")"

  # The HTML report (everything except the machine-readable summary) goes
  # under <out-dir>/ui/, so <out-dir>/ui/index.html is the report's first
  # page; the Rust report stays in <out-dir>/html/.
  mkdir -p "$OUT_DIR/ui"
  cp -R ui/coverage/. "$OUT_DIR/ui/"
  rm -f "$OUT_DIR/ui/coverage-summary.json"

  rounded="$(write_badge "$lines" "$OUT_DIR/ui" "ui coverage")"
  echo "ui line coverage: ${rounded}%"

  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
      echo "## UI coverage (vitest v8)"
      echo
      echo "- lines: ${rounded}%"
      echo "- functions: $(round1 "$functions")%"
      echo "- branches: $(round1 "$branches")%"
      echo "- statements: $(round1 "$statements")%"
    } >>"$GITHUB_STEP_SUMMARY"
  fi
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

rounded="$(write_badge "$lines" "$OUT_DIR" "rust coverage")"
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
