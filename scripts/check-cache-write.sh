#!/usr/bin/env bash
# Repository-wide capacity check before saving a dl or ccache entry,
# run after surplus pruning. Toolchain saves are exempt: skipping one
# costs a cold rebuild next run, while a skipped dl falls back to the
# same-run artifact and a skipped ccache only loses one generation.
#
# Usage: check-cache-write.sh <estimated_entry_bytes>
# Writes allowed=true|false to GITHUB_OUTPUT. Fail-open: if usage
# cannot be verified, the save proceeds, because this guard only
# trims the peak when the repository is verifiably near quota; it is
# not a reservation and other writers can still race it.
set -uo pipefail

warn() { printf '::warning title=Cache write guard::%s\n' "$*" >&2; }
decision() { printf 'allowed=%s\n' "$1" >> "${GITHUB_OUTPUT:?GITHUB_OUTPUT required}"; }

ESTIMATE="${1:-}"
BUDGET=9500000000
if [[ ! "$ESTIMATE" =~ ^[0-9]+$ ]] || [ "$ESTIMATE" -eq 0 ]; then
  warn "Invalid size estimate '${ESTIMATE}'; allowing save."
  decision true
  exit 0
fi

if ! INVENTORY=$(gh cache list --limit 1000 --json sizeInBytes) ||
   ! USED=$(printf '%s\n' "$INVENTORY" | jq -er '
     if type == "array" and length < 1000
        and all(.[]; .sizeInBytes | type == "number" and . >= 0)
     then (map(.sizeInBytes) | add // 0)
     else error("invalid or capped inventory") end'); then
  warn "Repository cache usage could not be verified; allowing save."
  decision true
  exit 0
fi

echo "Cache write check: used=${USED} estimate=${ESTIMATE} budget=${BUDGET} bytes"
if [ $((USED + ESTIMATE)) -gt "$BUDGET" ]; then
  warn "Skipping save: repository cache usage plus estimate exceeds budget."
  decision false
else
  decision true
fi
