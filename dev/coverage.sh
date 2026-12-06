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
# shields.io endpoint badge JSON. Prints the rounded percent on stdout, or
# `unknown` when the percent is not a plain number (empty or odd report:
# jq yields `null`, a text summary may yield `Unknown`), in which case the
# badge reads unknown/lightgrey.
write_badge() { # write_badge <percent> <out-dir> <label>
  local percent="$1" out_dir="$2" label="$3" rounded color
  mkdir -p "$out_dir"
  if ! is_percent "$percent"; then
    printf '{"schemaVersion":1,"label":"%s","message":"unknown","color":"lightgrey"}\n' \
      "$label" >"$out_dir/badge.json"
    printf '%s\n' "unknown"
    return 0
  fi
  rounded="$(round1 "$percent")"
  color="$(badge_color "$rounded")"
  printf '{"schemaVersion":1,"label":"%s","message":"%s%%","color":"%s"}\n' \
    "$label" "$rounded" "$color" >"$out_dir/badge.json"
  printf '%s\n' "$rounded"
}

# True when the argument is a plain percent number (digits with an optional
# decimal part) rather than `null`, `Unknown` or anything else awk would
# compare as a string.
is_percent() { [[ "$1" =~ ^[0-9]+(\.[0-9]+)?$ ]]; }

# Metric for the step summary: one decimal when the percent is a plain
# number, `unknown` otherwise (never calls round1 on a non-number).
summary_metric() {
  if is_percent "$1"; then round1 "$1"; else printf '%s\n' "unknown"; fi
}

# One summary bullet: "- <name>: <P>%" or "- <name>: unknown".
summary_line() { # summary_line <name> <percent>
  local metric; metric="$(summary_metric "$2")"
  if [ "$metric" = "unknown" ]; then
    printf -- '- %s: unknown\n' "$1"
  else
    printf -- '- %s: %s%%\n' "$1" "$metric"
  fi
}

# Relative out-dirs resolve against the caller's directory (the cwd, not the
# repo root), matching the old --badge behaviour.
resolve_out_dir() { # resolve_out_dir <out-dir>
  case "$1" in
    /*) printf '%s\n' "$1" ;;
    *)  printf '%s\n' "$PWD/$1" ;;
  esac
}

# The usage lines, shared by the count checks and require_out_dir.
USAGE_BADGE="bash dev/coverage.sh --badge <percent> <out-dir> [label]"
USAGE_UI="bash dev/coverage.sh --ui <out-dir>"
USAGE_RUST="bash dev/coverage.sh <out-dir>"

# Rejects an empty out-dir argument: "" would resolve to "$PWD/", and the
# later `rm -rf "$OUT_DIR/ui"` would then delete the repo's own ui/ tree.
require_out_dir() { # require_out_dir <out-dir> <usage>
  [ -n "$1" ] || { printf 'usage: %s\n' "$2" >&2; exit 2; }
}

if [ "${1:-}" = "--badge" ]; then
  { [ "$#" -eq 3 ] || [ "$#" -eq 4 ]; } \
    || { echo "usage: $USAGE_BADGE" >&2; exit 2; }
  require_out_dir "$3" "$USAGE_BADGE"
  write_badge "$2" "$3" "${4:-coverage}" >/dev/null
  exit 0
fi

if [ "${1:-}" = "--ui" ]; then
  [ "$#" -eq 2 ] || { echo "usage: $USAGE_UI" >&2; exit 2; }
  require_out_dir "$2" "$USAGE_UI"
  OUT_DIR="$(resolve_out_dir "$2")"
  # Second guard: an out-dir that IS the repository root would have the
  # source tree as its ui/ subfolder, and the rebuild below would delete it.
  # Compared physically, so `.`, `./` and the root's absolute path are caught.
  out_phys="$(cd "$OUT_DIR" 2>/dev/null && pwd -P)" || out_phys="$OUT_DIR"
  repo_phys="$(cd "$REPO_ROOT" && pwd -P)"
  if [ "$out_phys" = "$repo_phys" ]; then
    echo "refusing to write the UI report into the repository root: its ui/ subfolder is the source tree" >&2
    exit 2
  fi
  cd "$REPO_ROOT"
  if [ ! -d ui/node_modules ]; then
    echo "ui/node_modules is missing: install the UI dependencies first (cd ui && npm ci)" >&2
    exit 2
  fi
  if ! command -v jq >/dev/null 2>&1; then
    echo "jq is missing: install it first" >&2
    exit 2
  fi

  # A stale ui/coverage/ (from an earlier run) must never be read: the run
  # below fails loudly on a bad config, but a previous summary would silently
  # pass jq.
  rm -rf ui/coverage
  npm --prefix ui run coverage

  summary="$(cat ui/coverage/coverage-summary.json)"
  lines="$(jq -r '.total.lines.pct' <<<"$summary")"
  functions="$(jq -r '.total.functions.pct' <<<"$summary")"
  branches="$(jq -r '.total.branches.pct' <<<"$summary")"
  statements="$(jq -r '.total.statements.pct' <<<"$summary")"

  # The HTML report (everything except the machine-readable summary) goes
  # under <out-dir>/ui/, so <out-dir>/ui/index.html is the report's first
  # page; the Rust report stays in <out-dir>/html/. The folder is rebuilt
  # from scratch so no stale file survives in a reused out-dir.
  rm -rf "$OUT_DIR/ui"
  mkdir -p "$OUT_DIR/ui"
  cp -R ui/coverage/. "$OUT_DIR/ui/"
  rm -f "$OUT_DIR/ui/coverage-summary.json"

  rounded="$(write_badge "$lines" "$OUT_DIR/ui" "ui coverage")"
  if [ "$rounded" = "unknown" ]; then
    echo "ui line coverage: unknown"
  else
    echo "ui line coverage: ${rounded}%"
  fi

  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
      echo "## UI coverage (vitest v8)"
      echo
      summary_line lines "$lines"
      summary_line functions "$functions"
      summary_line branches "$branches"
      summary_line statements "$statements"
    } >>"$GITHUB_STEP_SUMMARY"
  fi
  exit 0
fi

[ "$#" -eq 1 ] || { echo "usage: $USAGE_RUST" >&2; exit 2; }
require_out_dir "$1" "$USAGE_RUST"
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
if [ "$rounded" = "unknown" ]; then
  echo "line coverage: unknown"
else
  echo "line coverage: ${rounded}%"
fi

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "## Rust coverage (cargo-llvm-cov)"
    echo
    summary_line lines "$lines"
    summary_line functions "$functions"
    summary_line regions "$regions"
  } >>"$GITHUB_STEP_SUMMARY"
fi
