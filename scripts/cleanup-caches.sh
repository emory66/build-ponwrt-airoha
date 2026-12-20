#!/usr/bin/env bash
# Prune Actions caches by generation, sized from measured Run #25 entries:
#   dl         ~1.55 GB/entry, merged superset -> keep current generation only
#   toolchain  ~1.22 GB/entry, costly to rebuild -> keep current + 1 previous
#   ccache     ~0.65 GB/entry/profile, ~80% hit -> keep newest 2 per profile
# Steady state is then ~6.7 GB. In-run peak before this cleanup runs is
# ~9.6 GB when the toolchain cache hits, and ~10.8 GB in the worst case
# where dl, toolchain and both ccache entries all roll in one run. That
# briefly exceeds GitHub's 10 GB per-repo quota; GitHub then evicts the
# least recently accessed entries, which are normally the old generations
# this script was about to prune. Retention is not cut further to make
# the worst-case peak fit, because eviction would take the rollback
# layer, not the current generation.
#
# The current run's dl/toolchain keys are never deleted, regardless of
# createdAt: a cache-hit entry is not re-saved, so its createdAt stays old
# and a plain newest-N rule can delete the cache this run just used
# (e.g. a fingerprint that deliberately returns to an older value).
#
# Cleanup only runs when both current keys are known and the run is on
# the default branch, and it only considers caches on that ref. A failed
# prepare/toolchain job leaves its key output empty, and pruning then
# could delete the last usable entry; a run on a test branch must never
# prune the default branch's warm caches (its own caches age out via
# GitHub's 7-day eviction).
#
# One-off dl keys from rebuild mode (openwrt-dl-v3-<hash>-<run>-<attempt>)
# are not a generation: they are deleted, keeping the newest stable dl
# entry. If no stable entry exists, the current one-off entry is kept so
# the next run still has a dl cache to restore from.
#
# Env: CURRENT_DL_KEY, CURRENT_TOOLCHAIN_KEY, CURRENT_REF, DEFAULT_REF,
#      GH_TOKEN / GH_REPO as used by gh.
set -euo pipefail

CURRENT_DL_KEY="${CURRENT_DL_KEY:-}"
CURRENT_TOOLCHAIN_KEY="${CURRENT_TOOLCHAIN_KEY:-}"
CURRENT_REF="${CURRENT_REF:-}"
DEFAULT_REF="${DEFAULT_REF:-}"

if [ -z "$CURRENT_DL_KEY" ] || [ -z "$CURRENT_TOOLCHAIN_KEY" ]; then
  echo "Skipping cache cleanup: current dl/toolchain key missing" \
    "(dl='${CURRENT_DL_KEY}', toolchain='${CURRENT_TOOLCHAIN_KEY}')." \
    "A failed prepare/toolchain job must not prune caches."
  exit 0
fi
if [ -z "$DEFAULT_REF" ] || [ -z "$CURRENT_REF" ]; then
  echo "Skipping cache cleanup: current/default ref missing" \
    "(current='${CURRENT_REF}', default='${DEFAULT_REF}')." \
    "Cleanup never falls back to a repository-wide listing."
  exit 0
fi
if [ "$CURRENT_REF" != "$DEFAULT_REF" ]; then
  echo "Skipping cache cleanup: run ref '${CURRENT_REF}' is not the" \
    "default branch '${DEFAULT_REF}'."
  exit 0
fi

list_caches() {
  gh cache list --ref "$DEFAULT_REF" --limit 1000 \
    --json id,key,createdAt,lastAccessedAt,sizeInBytes,ref
}

report() {
  # $1 = label, $2 = caches JSON. The jq variable is not named $label:
  # jq 1.6 on the runner reserves that word and rejects it, which made
  # cleanup exit 3 before deleting anything in Run #26.
  printf '%s\n' "$2" | jq -r --arg report_label "$1" '
    def mb: (. / 1048576 * 10 | round / 10);
    ($report_label + ": " + (length | tostring) + " caches, "
      + ((map(.sizeInBytes // 0) | add // 0) | mb | tostring) + " MiB total"),
    (sort_by(.key)[] |
      "  " + .key
      + "  " + ((.sizeInBytes // 0) | mb | tostring) + " MiB"
      + "  created " + .createdAt
      + "  lastAccessed " + (.lastAccessedAt // "-"))'
}

CACHES=$(list_caches)
report "Before cleanup" "$CACHES"

# IDs to delete, one per line. Rules per prefix, newest first by createdAt:
#   dl:        keep one generation: the current key if present, else the
#              newest stable entry, else the newest one-off entry. The
#              fallbacks are seeds for when this run's save was skipped
#              or failed, so cleanup never leaves no dl cache at all.
#              All entries carrying the kept key survive: the same key
#              can exist under several cache versions, and restore only
#              matches one of them.
#   toolchain: keep all entries with the current key plus all entries
#              of the newest other key; if the current key is absent
#              (save skipped/failed), keep all entries of the two
#              newest keys as seeds instead. Seed keys keep every
#              cache version: restore matches only one version, and it
#              may not be the newest entry carrying that key.
#   ccache:    keep newest 2 per profile group
DELETE_IDS=$(printf '%s\n' "$CACHES" | jq -r \
  --arg dl_key "$CURRENT_DL_KEY" \
  --arg toolchain_key "$CURRENT_TOOLCHAIN_KEY" '
  def newest_first: sort_by(.createdAt, .id) | reverse;
  def is_oneoff_dl: test("^openwrt-dl-v3-[0-9a-f]{24}-[0-9]+-[0-9]+$");

  ([.[] | select(.key | startswith("openwrt-dl-"))] | newest_first) as $dl_all
  | ([$dl_all[] | select(.key | test("^openwrt-dl-v3-[0-9a-f]{24}(-[0-9]+-[0-9]+)?$"))]) as $dl
  | ([$dl[] | select(.key | is_oneoff_dl | not)]) as $dl_stable
  | (if ($dl_stable | length) > 0
     then ([$dl_stable[] | select(.key == $dl_key)] | first // $dl_stable[0] | .key)
     elif ([$dl[] | select(.key == $dl_key)] | length) > 0 then $dl_key
     elif ($dl | length) > 0 then $dl[0].key
     else null
     end) as $dl_keep_key
  | ([$dl_all[] | select(.key != $dl_keep_key) | .id]) as $dl_delete

  | ([.[] | select(.key | startswith("openwrt-toolchain-airoha-"))]
     | newest_first) as $toolchain
  | ([$toolchain[] | select(.key == $toolchain_key)] | length > 0) as $tc_present
  | ([$toolchain[] | select(.key != $toolchain_key
                              and (.key | startswith("openwrt-toolchain-airoha-v5-")))]
     | group_by(.key) | map(newest_first | first) | newest_first
     | .[:(if $tc_present then 1 else 2 end)] | map(.key)) as $tc_seed_keys
  | ([$toolchain[]
      | select(.key != $toolchain_key
               and (.key as $k | $tc_seed_keys | index($k) == null))
      | .id]) as $toolchain_delete

  | ([.[] | select(.key | startswith("openwrt-ccache-"))]
     | group_by(.key | sub("-[0-9]+-[0-9]+$"; ""))
     | map(newest_first | .[2:] | map(.id))
     | add // []) as $ccache_delete

  | ($dl_delete + $toolchain_delete + $ccache_delete)[]')

if [ -z "$DELETE_IDS" ]; then
  echo "Nothing to delete."
  if ! AFTER=$(list_caches); then
    echo "WARNING: could not re-list caches after cleanup." >&2
    exit 1
  fi
  report "After cleanup" "$AFTER"
  exit 0
fi

echo "Deleting:"
printf '%s\n' "$CACHES" | jq -r --argjson ids "[$(printf '%s' "$DELETE_IDS" | paste -sd, -)]" '
  def mb: (. / 1048576 * 10 | round / 10);
  .[] | select(.id as $id | $ids | index($id))
  | "  " + .key + "  " + ((.sizeInBytes // 0) | mb | tostring) + " MiB"'

# Deletion failures are reported, not swallowed: the workflow step has
# continue-on-error so housekeeping cannot fail the build, but a failed
# deletion shows up as a failed step and in this log.
DELETE_FAILED=0
while IFS= read -r id; do
  [ -n "$id" ] || continue
  if ! gh cache delete "$id"; then
    key=$(printf '%s\n' "$CACHES" | jq -r --argjson id "$id" \
      '.[] | select(.id == $id) | .key')
    echo "WARNING: failed to delete cache id=${id} key=${key}" >&2
    DELETE_FAILED=$((DELETE_FAILED + 1))
  fi
done <<< "$DELETE_IDS"

if ! AFTER=$(list_caches); then
  echo "WARNING: could not re-list caches after cleanup." >&2
  DELETE_FAILED=$((DELETE_FAILED + 1))
else
  report "After cleanup" "$AFTER"
fi

if [ "$DELETE_FAILED" -gt 0 ]; then
  echo "WARNING: ${DELETE_FAILED} cache cleanup step(s) failed; see above." >&2
  exit 1
fi
