#!/usr/bin/env bash
set -euo pipefail
: "${DEVICE_CONFIG:?DEVICE_CONFIG is required}"
: "${OPENWRT_DIR:=openwrt}"
COMMON_CONFIG="${COMMON_CONFIG:-config/common.config}"
test -f "$COMMON_CONFIG" || { echo "Missing common config: $COMMON_CONFIG" >&2; exit 1; }
test -f "$DEVICE_CONFIG" || { echo "Missing device config: $DEVICE_CONFIG" >&2; exit 1; }

# common.config may contain shared package/kernel options, but device selection
# belongs exclusively in the per-device config.
if ! awk '
/^(# )?CONFIG_/ {
    key = $0
    sub(/^# /, "", key)
    sub(/=.*/, "", key)
    sub(/ is not set$/, "", key)
    if (key == "CONFIG_TARGET_airoha" || key ~ /^CONFIG_TARGET_airoha_/ || key == "CONFIG_TARGET_SUBTARGET" || key == "CONFIG_TARGET_PROFILE" || key == "CONFIG_TARGET_MULTI_PROFILE" || key == "CONFIG_TARGET_PER_DEVICE_ROOTFS" || key ~ /^CONFIG_TARGET_DEVICE_/ || key ~ /^CONFIG_DEFAULT_TARGET_/) {
        print "Forbidden device selection in common.config: " $0
        invalid = 1
    }
}
END { exit invalid ? 1 : 0 }
' "$COMMON_CONFIG"; then
    echo "common.config must not select platform/subtarget/profile/device" >&2
    exit 1
fi

mkdir -p "$(dirname "$OPENWRT_DIR/.config")"
cat "$COMMON_CONFIG" "$DEVICE_CONFIG" > "$OPENWRT_DIR/.config"
