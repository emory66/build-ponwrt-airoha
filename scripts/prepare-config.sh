#!/usr/bin/env bash
set -euo pipefail
: "${DEVICE_CONFIG:?DEVICE_CONFIG is required}"
: "${OPENWRT_DIR:=openwrt}"
COMMON_CONFIG="${COMMON_CONFIG:-config/common.config}"
test -f "$COMMON_CONFIG" && test -f "$DEVICE_CONFIG"
if grep -Eq '^(CONFIG_TARGET_|# CONFIG_TARGET_|CONFIG_DEFAULT_TARGET_)' "$COMMON_CONFIG"; then
  echo "common.config must not select target/subtarget/profile" >&2; exit 1
fi
cat "$COMMON_CONFIG" "$DEVICE_CONFIG" > "$OPENWRT_DIR/.config"
