#!/usr/bin/env bash
# Cheap downstream check for a prepared device config: no fingerprint
# recomputation, no host-environment probing.
#
# Usage: verify-prepared-config.sh <profile> <expected_fingerprint>
# Inputs (all produced by prepare, carried in the prepared-inputs
# artifact, never recomputed here):
#   prepared/configs/<profile>.config            the prepared .config
#   prepared/configs/<profile>.config.sha256     its sha256, written by prepare
#   prepared/manifests/<profile>/manifest.txt    contains fingerprint=<sha256>
# Exits non-zero if the config was modified in transit or the recorded
# fingerprint does not match the expected one.
set -euo pipefail
PROFILE="${1:?profile required}"
EXPECTED_FINGERPRINT="${2:?expected fingerprint required}"
PREPARED_DIR="${PREPARED_DIR:-prepared}"

CONFIG="$PREPARED_DIR/configs/$PROFILE.config"
HASH_FILE="$PREPARED_DIR/configs/$PROFILE.config.sha256"
MANIFEST="$PREPARED_DIR/manifests/$PROFILE/manifest.txt"
test -f "$CONFIG" || { echo "Missing prepared config: $CONFIG" >&2; exit 1; }
test -f "$HASH_FILE" || { echo "Missing prepared config hash: $HASH_FILE" >&2; exit 1; }
test -f "$MANIFEST" || { echo "Missing prepared manifest: $MANIFEST" >&2; exit 1; }

EXPECTED_HASH=$(cat "$HASH_FILE")
ACTUAL_HASH=$(sha256sum "$CONFIG" | cut -d' ' -f1)
[ "$ACTUAL_HASH" = "$EXPECTED_HASH" ] || {
  echo "Prepared config hash mismatch for $PROFILE: expected $EXPECTED_HASH, got $ACTUAL_HASH" >&2
  exit 1
}
RECORDED_FINGERPRINT=$(sed -n 's/^fingerprint=//p' "$MANIFEST")
[ "$RECORDED_FINGERPRINT" = "$EXPECTED_FINGERPRINT" ] || {
  echo "Prepared fingerprint mismatch for $PROFILE: expected $EXPECTED_FINGERPRINT, got $RECORDED_FINGERPRINT" >&2
  exit 1
}
echo "Prepared config verified for $PROFILE (fingerprint $RECORDED_FINGERPRINT)"
