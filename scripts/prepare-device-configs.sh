#!/usr/bin/env bash
set -euo pipefail
: "${DEVICE_PROFILES:?comma-separated DEVICE_PROFILES required}"
: "${BUILD_REPO_DIR:?BUILD_REPO_DIR required}"
: "${OPENWRT_DIR:=/workdir/openwrt}"
: "${SOURCE_COMMIT:?SOURCE_COMMIT required}"
: "${CACHE_MODE:?CACHE_MODE required}"
mkdir -p "$RUNNER_TEMP/prepared/configs" "$RUNNER_TEMP/prepared/manifests"
IFS=',' read -r -a PROFILES <<< "$DEVICE_PROFILES"
FIRST_FINGERPRINT=""
for PROFILE in "${PROFILES[@]}"; do
  ROW=$(python3 - "$BUILD_REPO_DIR/config/devices.json" "$PROFILE" <<'PY'
import json,sys
with open(sys.argv[1]) as f:
    devices=json.load(f)["devices"]
device=next((x for x in devices if x["profile"] == sys.argv[2] and x.get("enabled", True)), None)
if device is None:
    raise SystemExit("Unknown or disabled profile: "+sys.argv[2])
print(device["subtarget"]+"\t"+device["config"])
PY
  )
  IFS=$'\t' read -r SUBTARGET CONFIG_PATH <<< "$ROW"
  export DEVICE_PROFILE="$PROFILE" SUBTARGET
  export DEVICE_CONFIG="$BUILD_REPO_DIR/$CONFIG_PATH"
  export COMMON_CONFIG="$BUILD_REPO_DIR/config/common.config"
  export OPENWRT_DIR
  bash "$BUILD_REPO_DIR/scripts/prepare-config.sh"
  cd "$OPENWRT_DIR"
  sed -i '/^CONFIG_BUILD_LOG=/d; /^# CONFIG_BUILD_LOG is not set$/d' .config
  echo CONFIG_BUILD_LOG=y >> .config
  sed -i '/^CONFIG_DEVEL=/d; /^# CONFIG_DEVEL is not set$/d; /^CONFIG_CCACHE=/d; /^# CONFIG_CCACHE is not set$/d' .config
  if [ "$CACHE_MODE" = '不使用缓存' ]; then
    printf '# CONFIG_CCACHE is not set\n' >> .config
  else
    printf 'CONFIG_DEVEL=y\nCONFIG_CCACHE=y\n' >> .config
  fi
  make defconfig
  grep -Fqx "CONFIG_TARGET_SUBTARGET=\"$SUBTARGET\"" .config
  grep -Fqx "CONFIG_TARGET_DEVICE_airoha_${SUBTARGET}_DEVICE_${PROFILE}=y" .config
  cp .config "$RUNNER_TEMP/prepared/configs/$PROFILE.config"
  export MANIFEST_DIR="$RUNNER_TEMP/prepared/manifests/$PROFILE"
  mkdir -p "$MANIFEST_DIR"
  bash "$BUILD_REPO_DIR/scripts/toolchain-fingerprint.sh"
  FP=$(sed -n 's/^fingerprint=//p' "$MANIFEST_DIR/manifest.txt")
  [ "${#FP}" -eq 64 ] || { echo "Invalid fingerprint for $PROFILE" >&2; exit 1; }
  if [ -z "$FIRST_FINGERPRINT" ]; then
    FIRST_FINGERPRINT="$FP"
  elif [ "$FP" != "$FIRST_FINGERPRINT" ]; then
    echo "Toolchain fingerprint mismatch; refusing to share toolchain cache." >&2
    diff -u "$RUNNER_TEMP/prepared/manifests/${PROFILES[0]}/toolchain-inputs.txt" "$MANIFEST_DIR/toolchain-inputs.txt" || true
    exit 1
  fi
  make download -j"$(nproc)"
done
cp "$RUNNER_TEMP/source-lock.tsv" "$RUNNER_TEMP/prepared/source-lock.tsv"
echo "fingerprint=$FIRST_FINGERPRINT" >> "$GITHUB_OUTPUT"
echo "feeds_lock_sha=$(sha256sum "$RUNNER_TEMP/source-lock.tsv" | cut -d' ' -f1)" >> "$GITHUB_OUTPUT"
DL_HASH=$(find "$OPENWRT_DIR/dl" -type f -print0 | sort -z | xargs -0 -r sha256sum | sha256sum | cut -c1-24)
if [ "$CACHE_MODE" = '重新编译' ] || [ "$CACHE_MODE" = '不使用缓存' ]; then
  DL_KEY="openwrt-dl-v3-$DL_HASH-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
else
  DL_KEY="openwrt-dl-v3-$DL_HASH"
fi
echo "dl_key=$DL_KEY" >> "$GITHUB_OUTPUT"
