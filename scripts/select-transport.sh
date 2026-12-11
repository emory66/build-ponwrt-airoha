#!/usr/bin/env bash
# Single source of truth for cache-vs-artifact transport decisions.
#
# Usage:
#   select-transport.sh dl        <cache_mode> <matched_key> <dl_key> <save_outcome>
#   select-transport.sh toolchain <cache_mode> <cache_hit>  <save_outcome>
#
# Prints exactly one line: use_artifact=true or use_artifact=false
# (and, when GITHUB_OUTPUT is set, appends the same line there).
# Pure function of its arguments: no GitHub state, no network, so the
# full 4-modes x hit/miss x save-ok/failed matrix can be tested locally.
#
# Cache modes (from the workflow_dispatch Cache input):
#   使用缓存  read + write cache, artifact only if cache save failed
#   只读缓存  read-only cache, artifact if there was no exact hit
#   重新编译  rebuild, write cache, artifact if cache save failed
#   不使用缓存  never touch cache, always artifact
set -euo pipefail

KIND="${1:?usage: select-transport.sh dl|toolchain CACHE_MODE ...}"
CACHE_MODE="${2:?cache mode required}"

use_artifact=false
case "$KIND" in
  dl)
    MATCHED_KEY="${3:-}"
    DL_KEY="${4:?dl key required}"
    SAVE_OUTCOME="${5:-skipped}"
    if [ "$CACHE_MODE" = '不使用缓存' ]; then
      use_artifact=true
    elif [ "$CACHE_MODE" = '只读缓存' ] && [ "$MATCHED_KEY" != "$DL_KEY" ]; then
      use_artifact=true
    elif { [ "$CACHE_MODE" = '使用缓存' ] || [ "$CACHE_MODE" = '重新编译' ]; } \
      && [ "$MATCHED_KEY" != "$DL_KEY" ] && [ "$SAVE_OUTCOME" != 'success' ]; then
      use_artifact=true
    fi
    ;;
  toolchain)
    CACHE_HIT="${3:-}"
    SAVE_OUTCOME="${4:-skipped}"
    if [ "$CACHE_MODE" = '不使用缓存' ]; then
      use_artifact=true
    elif [ "$CACHE_MODE" = '只读缓存' ] && [ "$CACHE_HIT" != 'true' ]; then
      use_artifact=true
    elif { [ "$CACHE_MODE" = '使用缓存' ] || [ "$CACHE_MODE" = '重新编译' ]; } \
      && [ "$CACHE_HIT" != 'true' ] && [ "$SAVE_OUTCOME" != 'success' ] \
      && [ "$SAVE_OUTCOME" != 'skipped' ]; then
      use_artifact=true
    fi
    ;;
  *)
    echo "Unknown transport kind: $KIND" >&2
    exit 2
    ;;
esac

echo "use_artifact=$use_artifact"
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "use_artifact=$use_artifact" >> "$GITHUB_OUTPUT"
fi
