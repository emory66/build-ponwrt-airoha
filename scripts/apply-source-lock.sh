#!/usr/bin/env bash
set -euo pipefail
MODE="${1:?usage: apply-source-lock.sh capture|apply OPENWRT_DIR [LOCK_FILE]}"
OPENWRT_DIR="${2:?OpenWrt directory required}"
LOCK_FILE="${3:-$RUNNER_TEMP/source-lock.tsv}"
mkdir -p "$(dirname "$LOCK_FILE")"
case "$MODE" in
  capture)
    : > "$LOCK_FILE"
    for repo in "$OPENWRT_DIR"/feeds/* "$OPENWRT_DIR"/package/custom/*; do
      [ -d "$repo/.git" ] || continue
      rel="${repo#"$OPENWRT_DIR"/}"
      sha=$(git -C "$repo" rev-parse HEAD)
      printf '%s\t%s\n' "$rel" "$sha" >> "$LOCK_FILE"
    done
    LC_ALL=C sort -o "$LOCK_FILE" "$LOCK_FILE"
    test -s "$LOCK_FILE"
    ;;
  apply)
    test -s "$LOCK_FILE"
    while IFS="$(printf '\t')" read -r rel sha; do
      [ -n "$rel" ] && [ -n "$sha" ] || continue
      case "$rel" in feeds/*|package/custom/*) ;; *) echo "Invalid lock path: $rel" >&2; exit 1;; esac
      repo="$OPENWRT_DIR/$rel"
      [ -d "$repo/.git" ] || { echo "Missing Git checkout: $rel" >&2; exit 1; }
      git -C "$repo" fetch --quiet --depth=1 origin "$sha"
      git -C "$repo" checkout --quiet --detach "$sha"
      test "$(git -C "$repo" rev-parse HEAD)" = "$sha"
    done < "$LOCK_FILE"
    ;;
  *) echo "Unknown mode: $MODE" >&2; exit 2;;
esac
