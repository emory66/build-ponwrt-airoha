#!/usr/bin/env bash
# Single source of truth for cache-vs-artifact transport decisions.
#
# Usage:
#   select-transport.sh dl        <cache_mode> <matched_key> <dl_key> <verified_saved_hit>
#   select-transport.sh toolchain <cache_mode> <cache_hit>  <verified_saved_hit>
#
# verified_saved_hit is the cache-hit output of a lookup-only restore run
# after saving: a save step reporting success does not by itself prove the
# entry is still reachable (it may have been evicted immediately), and the
# build jobs restore by exact key, so transport falls back to artifact
# unless the saved entry is verified present.
#
# Prints exactly one line: use_artifact=true or use_artifact=false
# (and, when GITHUB_OUTPUT is set, appends the same line there).
# Pure function of its arguments: no GitHub state, no network, so the
# full 4-modes x hit/miss x verified/unverified matrix can be tested locally.
#
# Cache modes (from the workflow_dispatch Cache input):
#   使用缓存  read + write cache, artifact unless an exact cache is verified
#   只读缓存  read-only cache, artifact if there was no exact hit
#   重新编译  rebuild and write cache; toolchain always artifact, because
#             a same-key cache hit may be the old entry that deletion
#             failed to remove, not the toolchain built in this run
#   不使用缓存  never touch cache, always artifact
set -euo pipefail

KIND="${1:?usage: select-transport.sh dl|toolchain CACHE_MODE ...}"
CACHE_MODE="${2:?cache mode required}"

use_artifact=false
case "$KIND" in
  dl)
    MATCHED_KEY="${3:-}"
    DL_KEY="${4:?dl key required}"
    VERIFIED_HIT="${5:-false}"
    if [ "$CACHE_MODE" = '不使用缓存' ]; then
      use_artifact=true
    elif [ "$CACHE_MODE" = '只读缓存' ] && [ "$MATCHED_KEY" != "$DL_KEY" ]; then
      use_artifact=true
    elif { [ "$CACHE_MODE" = '使用缓存' ] || [ "$CACHE_MODE" = '重新编译' ]; } \
      && [ "$MATCHED_KEY" != "$DL_KEY" ] && [ "$VERIFIED_HIT" != 'true' ]; then
      use_artifact=true
    fi
    ;;
  toolchain)
    CACHE_HIT="${3:-}"
    VERIFIED_HIT="${4:-false}"
    if [ "$CACHE_MODE" = '不使用缓存' ] || [ "$CACHE_MODE" = '重新编译' ]; then
      use_artifact=true
    elif [ "$CACHE_MODE" = '只读缓存' ] && [ "$CACHE_HIT" != 'true' ]; then
      use_artifact=true
    elif [ "$CACHE_MODE" = '使用缓存' ] \
      && [ "$CACHE_HIT" != 'true' ] && [ "$VERIFIED_HIT" != 'true' ]; then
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
