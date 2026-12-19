#!/usr/bin/env bash
# Delete cache generations that post-run cleanup would delete anyway,
# before saving a new entry, so the in-run peak stays lower instead of
# letting LRU eviction choose what to drop. Based on Run #25 entry
# sizes this puts the peak around 9.5 GB, but that is a sample-based
# estimate, not capacity protection: only the current branch is pruned,
# no repository-wide usage is checked, and a failed prune still saves. The seed
# generation cleanup would keep is never touched here, so a failed save
# still leaves a usable cache. This is fail-open housekeeping: any error
# logs a warning and exits 0, and the save proceeds as before.
#
# Usage: prune-cache-surplus.sh dl|toolchain
#
# ccache is deliberately not pruned here: its saves pass a capacity
# check instead, and pruning before that check could delete a
# generation that the check then refuses to replace.
# Env: CURRENT_DL_KEY (dl), CURRENT_TOOLCHAIN_KEY (toolchain),
#      GITHUB_REF, GH_TOKEN / GH_REPO as used by gh.
set -uo pipefail

warn() { printf '::warning title=Cache surplus prune::%s\n' "$*" >&2; }

KIND="${1:-}"
REF="${GITHUB_REF:-}"

case "$KIND" in
  dl|toolchain) ;;
  *)
    warn "Unknown surplus kind: ${KIND}; skipping."
    exit 0
    ;;
esac
if [[ "$REF" != refs/heads/* ]]; then
  warn "Run ref '${REF}' is not a branch; skipping surplus prune."
  exit 0
fi

if ! CACHES=$(gh cache list --ref "$REF" --limit 1000 \
  --json id,key,createdAt,lastAccessedAt,sizeInBytes,ref); then
  warn "Could not list caches for ${REF}; saving without surplus prune."
  exit 0
fi

# IDs to delete. Keep, per kind:
#   dl:        current key plus the newest stable v3 seed key, or the
#              newest restorable v3 one-off entry when no stable entry
#              exists, so pruning never deletes the last dl cache
#   toolchain: current key plus the newest other v5 seed key; when the
#              current key is absent (new entry not saved yet), the two
#              newest v5 seed keys, so a failed save does not shrink
#              two rollback generations to one. Seed keys keep every
#              cache version.
# All entries carrying a kept key survive (cache-version duplicates).
if ! DELETE_IDS=$(printf '%s\n' "$CACHES" | jq -r \
  --arg kind "$KIND" \
  --arg dl_key "${CURRENT_DL_KEY:-}" \
  --arg toolchain_key "${CURRENT_TOOLCHAIN_KEY:-}" '
  def newest_first: sort_by(.createdAt, .id) | reverse;

  if $kind == "dl" then
    ([.[] | select(.key | startswith("openwrt-dl-"))] | newest_first) as $all
    | ([$all[] | select(.key | test("^openwrt-dl-v3-[0-9a-f]{24}$"))]) as $stable
    | ([$all[] | select(.key | test("^openwrt-dl-v3-[0-9a-f]{24}(-[0-9]+-[0-9]+)?$"))]) as $restorable
    | ([$dl_key, ($stable[0].key // $restorable[0].key // empty)] | unique) as $keep_keys
    | [$all[] | select(.key as $k | $keep_keys | index($k) == null) | .id]
  elif $kind == "toolchain" then
    ([.[] | select(.key | startswith("openwrt-toolchain-airoha-"))]
     | newest_first) as $all
    | ([$all[] | select(.key == $toolchain_key)] | length > 0) as $tc_present
    | ([$all[] | select(.key != $toolchain_key
                         and (.key | startswith("openwrt-toolchain-airoha-v5-")))]
       | group_by(.key) | map(newest_first | first) | newest_first
       | .[:(if $tc_present then 1 else 2 end)] | map(.key)) as $seed_keys
    | ([$toolchain_key] + $seed_keys | unique) as $keep_keys
    | [$all[] | select(.key as $k | $keep_keys | index($k) == null) | .id]
  else
    []
  end | .[]'); then
  warn "Could not compute surplus for ${KIND}; saving without surplus prune."
  exit 0
fi

if [ -z "$DELETE_IDS" ]; then
  echo "No surplus ${KIND} caches to prune on ${REF}."
  exit 0
fi

while IFS= read -r id; do
  [ -n "$id" ] || continue
  key=$(printf '%s\n' "$CACHES" | jq -r --argjson id "$id" \
    '.[] | select(.id == $id) | .key')
  echo "Pruning surplus cache #${id} ${key} (${REF}) before save"
  if ! gh cache delete "$id"; then
    warn "Could not delete surplus cache #${id} (${key}); continuing."
  fi
done <<< "$DELETE_IDS"
exit 0
