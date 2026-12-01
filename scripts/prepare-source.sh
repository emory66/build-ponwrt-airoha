#!/usr/bin/env bash
set -euo pipefail
MODE="${1:?usage: prepare-source.sh capture|apply SOURCE_COMMIT [LOCK_FILE]}"
SOURCE_COMMIT="${2:?OpenWrt source commit required}"
LOCK_FILE="${3:-$RUNNER_TEMP/source-lock.tsv}"
BUILD_REPO_DIR="${BUILD_REPO_DIR:-$GITHUB_WORKSPACE/build-repo}"
OPENWRT_DIR="${OPENWRT_DIR:-/workdir/openwrt}"
cd /workdir
git clone "$REPO_URL" openwrt
git -C openwrt checkout --detach "$SOURCE_COMMIT"
test "$(git -C openwrt rev-parse HEAD)" = "$SOURCE_COMMIT"
find openwrt/tools openwrt/toolchain -exec touch -h -d @1600000000 {} +
bash "$BUILD_REPO_DIR/scripts/apply-patches.sh" source "$OPENWRT_DIR"
cp "$BUILD_REPO_DIR/feeds.conf.default" "$OPENWRT_DIR/feeds.conf.default"
cd "$OPENWRT_DIR"
bash "$BUILD_REPO_DIR/diy-part1.sh"
./scripts/feeds update -a
if [ "$MODE" = capture ]; then
  bash "$BUILD_REPO_DIR/scripts/apply-source-lock.sh" capture "$OPENWRT_DIR" "$LOCK_FILE"
elif [ "$MODE" = apply ]; then
  bash "$BUILD_REPO_DIR/scripts/apply-source-lock.sh" apply "$OPENWRT_DIR" "$LOCK_FILE"
else
  echo "Unknown source-lock mode: $MODE" >&2
  exit 2
fi
bash "$BUILD_REPO_DIR/scripts/apply-patches.sh" feeds "$OPENWRT_DIR/feeds"
./scripts/feeds install -a
if [ -d "$BUILD_REPO_DIR/files" ]; then
  mkdir -p "$OPENWRT_DIR/files"
  cp -a "$BUILD_REPO_DIR/files/." "$OPENWRT_DIR/files/"
fi
bash "$BUILD_REPO_DIR/diy-part2.sh"
