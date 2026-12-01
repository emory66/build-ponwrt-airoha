#!/usr/bin/env bash
set -euo pipefail
: "${DEVICE_PROFILE:?DEVICE_PROFILE is required}"
: "${SUBTARGET:?SUBTARGET is required}"
: "${SOURCE_COMMIT:?SOURCE_COMMIT is required}"
: "${BUILD_REPO_DIR:=build-repo}"
: "${OPENWRT_DIR:=/workdir/openwrt}"
cd "$OPENWRT_DIR"
OUT="$RUNNER_TEMP/toolchain-manifest"
mkdir -p "$OUT"
awk '
/^(# )?CONFIG_/ {
    line = $0
    key = $0
    sub(/^# /, "", key)
    sub(/=.*/, "", key)
    sub(/ is not set$/, "", key)
    if (
        key ~ /^CONFIG_(ARCH|TARGET_ARCH_PACKAGES|CPU_TYPE|TARGET_OPTIMIZATION|EXTRA_OPTIMIZATION|SOFT_FLOAT|GCC_|BINUTILS_|LIBC|MUSL($|_)|GLIBC($|_)|TOOLCHAIN|EXTERNAL_TOOLCHAIN|USE_LLVM_HOST|BPF_TOOLCHAIN_)/
        || key ~ /^CONFIG_USE_(MUSL|GLIBC|UCLIBC)$/
    ) print line
}
' .config | LC_ALL=C sort -u > "$OUT/toolchain-config.txt"
git ls-tree -r HEAD -- tools toolchain include rules.mk target/linux/airoha > "$OUT/toolchain-source-tree.txt"
git diff --binary HEAD -- tools toolchain include rules.mk target/linux/airoha > "$OUT/toolchain-source-diff.patch"
SOURCE_TREE_HASH=$(sha256sum "$OUT/toolchain-source-tree.txt" | cut -d' ' -f1)
SOURCE_DIFF_HASH=$(sha256sum "$OUT/toolchain-source-diff.patch" | cut -d' ' -f1)
PATCH_HASH=$(find "$GITHUB_WORKSPACE/$BUILD_REPO_DIR/patches" -type f -print0 2>/dev/null | sort -z | xargs -0 -r sha256sum | sha256sum | cut -d' ' -f1)
DIY_HASH=$(sha256sum "$GITHUB_WORKSPACE/$BUILD_REPO_DIR/diy-part1.sh" "$GITHUB_WORKSPACE/$BUILD_REPO_DIR/diy-part2.sh" | sha256sum | cut -d' ' -f1)
{
  . /etc/os-release
  echo "HOST_OS=$ID:$VERSION_ID"
  echo "HOST_ARCH=$(uname -m)"
  echo "HOST_GCC=$(gcc -dumpmachine):$(gcc -dumpfullversion -dumpversion)"
  echo "HOST_GXX=$(g++ -dumpmachine):$(g++ -dumpfullversion -dumpversion)"
  echo "HOST_BINUTILS=$(ld --version | head -n1)"
  echo "HOST_MAKE=$(make --version | head -n1)"
  echo "HOST_CMAKE=$(cmake --version | head -n1)"
  echo "HOST_PYTHON=$(python3 --version 2>&1)"
  echo "HOST_PERL=$(perl -e 'print $^V')"
} > "$OUT/host-environment.txt"
{
  echo "TOOLCHAIN_SOURCE_TREE_SHA256=$SOURCE_TREE_HASH"
  echo "TOOLCHAIN_SOURCE_DIFF_SHA256=$SOURCE_DIFF_HASH"
  echo "REPOSITORY_PATCHES_SHA256=$PATCH_HASH"
  echo "DIY_SCRIPTS_SHA256=$DIY_HASH"
  cat "$OUT/toolchain-config.txt"
  cat "$OUT/host-environment.txt"
} > "$OUT/toolchain-inputs.txt"
FINGERPRINT=$(sha256sum "$OUT/toolchain-inputs.txt" | cut -d' ' -f1)
{
  echo "profile=$DEVICE_PROFILE"
  echo "subtarget=$SUBTARGET"
  echo "source_commit=$SOURCE_COMMIT"
  echo "fingerprint=$FINGERPRINT"
} > "$OUT/manifest.txt"
echo "fingerprint=$FINGERPRINT" >> "$GITHUB_OUTPUT"
echo "Toolchain fingerprint: $FINGERPRINT"
echo "OpenWrt source commit: $SOURCE_COMMIT"
