#!/usr/bin/env bash
set -Eeuo pipefail

trap 'rc=$?; echo "::error::prepare-source failed at line ${LINENO}: ${BASH_COMMAND} (exit ${rc})" >&2; exit "$rc"' ERR

MODE="${1:?usage: prepare-source.sh capture|apply SOURCE_COMMIT [LOCK_FILE]}"
SOURCE_COMMIT="${2:?OpenWrt source commit required}"
LOCK_FILE="${3:-$RUNNER_TEMP/source-lock.tsv}"
BUILD_REPO_DIR="${BUILD_REPO_DIR:-$GITHUB_WORKSPACE/build-repo}"
OPENWRT_DIR="${OPENWRT_DIR:-/workdir/openwrt}"

stage() { echo "::group::prepare-source: $*"; }
end_stage() { echo "::endgroup::"; }

cd /workdir
stage "clone pinned OpenWrt source"
git clone "$REPO_URL" openwrt
git -C openwrt checkout --detach "$SOURCE_COMMIT"
test "$(git -C openwrt rev-parse HEAD)" = "$SOURCE_COMMIT"
find openwrt/tools openwrt/toolchain -exec touch -h -d @1600000000 {} +
end_stage

stage "apply OpenWrt source patches"
bash "$BUILD_REPO_DIR/scripts/apply-patches.sh" source "$OPENWRT_DIR"
end_stage

cp "$BUILD_REPO_DIR/feeds.conf.default" "$OPENWRT_DIR/feeds.conf.default"

stage "run DIY part 1 and update feeds"
cd "$OPENWRT_DIR"
bash "$BUILD_REPO_DIR/diy-part1.sh"
./scripts/feeds update -a
end_stage

stage "capture or restore exact feed commits"
if [ "$MODE" = capture ]; then
  bash "$BUILD_REPO_DIR/scripts/apply-source-lock.sh" capture "$OPENWRT_DIR" "$LOCK_FILE"
elif [ "$MODE" = apply ]; then
  bash "$BUILD_REPO_DIR/scripts/apply-source-lock.sh" apply "$OPENWRT_DIR" "$LOCK_FILE"
else
  echo "Unknown source-lock mode: $MODE" >&2
  exit 2
fi
while IFS=$'\t' read -r rel sha; do
  [ -n "$rel" ] || continue
  printf 'Pinned %s -> %s\n' "$rel" "$(git -C "$OPENWRT_DIR/$rel" rev-parse HEAD)"
done < "$LOCK_FILE"
end_stage

stage "apply feed and custom package patches"
bash "$BUILD_REPO_DIR/scripts/apply-patches.sh" feeds "$OPENWRT_DIR/feeds"
bash "$BUILD_REPO_DIR/scripts/apply-patches.sh" custom "$OPENWRT_DIR/package/custom"
end_stage

stage "install all feeds"
./scripts/feeds install -a
end_stage

stage "copy repository files"
if [ -d "$BUILD_REPO_DIR/files" ]; then
  mkdir -p "$OPENWRT_DIR/files"
  cp -a "$BUILD_REPO_DIR/files/." "$OPENWRT_DIR/files/"
fi
end_stage

stage "run DIY part 2"
bash -x "$BUILD_REPO_DIR/diy-part2.sh"
end_stage

echo "Source preparation completed: $SOURCE_COMMIT"
