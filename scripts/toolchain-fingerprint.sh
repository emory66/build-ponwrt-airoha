#!/usr/bin/env bash
set -euo pipefail
: "${DEVICE_PROFILE:?DEVICE_PROFILE is required}"
: "${SUBTARGET:?SUBTARGET is required}"
: "${SOURCE_COMMIT:?SOURCE_COMMIT is required}"
: "${BUILD_REPO_DIR:=build-repo}"
: "${OPENWRT_DIR:=/workdir/openwrt}"
cd "$OPENWRT_DIR"
OUT="${MANIFEST_DIR:-$RUNNER_TEMP/toolchain-manifest}"
mkdir -p "$OUT"
# The cache contains host and cross-toolchain outputs. BTF selectors are included
# because they can change the host-side pahole/tool dependencies in that cache;
# unrelated target-kernel build settings are excluded.
# Subtarget/profile selectors are excluded so compatible Airoha subtargets can
# share the toolchain, while actual compiler and ABI settings remain fingerprinted.
awk '
/^(# )?CONFIG_/ {
    line = $0
    key = $0
    sub(/^# /, "", key)
    sub(/=.*/, "", key)
    sub(/ is not set$/, "", key)
    if (key ~ /^CONFIG_(ARCH|TARGET_BOARD|TARGET_ARCH($|_)|TARGET_ARCH_PACKAGES|TARGET_OPTIMIZATION|TARGET_CPU_TYPE|TARGET_CPU($|_)|TARGET_SUFFIX|TARGET_FLOAT|TARGET_FPU|TARGET_ABI|TARGET_ISA|TARGET_ENDIAN|KERNEL_DEBUG_INFO($|_)|CPU_TYPE|EXTRA_OPTIMIZATION|SOFT_FLOAT|GCC_|BINUTILS_|LIBC($|_)|MUSL($|_)|GLIBC($|_)|TOOLCHAIN|EXTERNAL_TOOLCHAIN|USE_LLVM_HOST|BPF_TOOLCHAIN_)/ || key ~ /^CONFIG_USE_(MUSL|GLIBC|UCLIBC)$/) print line
}
' .config | LC_ALL=C sort -u > "$OUT/toolchain-config.txt"
git ls-tree -r HEAD -- tools toolchain include rules.mk target/linux/airoha > "$OUT/toolchain-source-tree.txt"
# Kernel config fragments are excluded from the diff: they do not change the
# host/cross toolchain, and toolchain-relevant symbols they set already flow
# into .config and are captured by toolchain-config.txt above.
git diff --binary HEAD -- tools toolchain include rules.mk target/linux/airoha ':(exclude)target/linux/airoha/*/config-*' > "$OUT/toolchain-source-diff.patch"
SOURCE_TREE_HASH=$(sha256sum "$OUT/toolchain-source-tree.txt" | cut -d' ' -f1)
SOURCE_DIFF_HASH=$(sha256sum "$OUT/toolchain-source-diff.patch" | cut -d' ' -f1)
BUILD_REPO_PATH="$BUILD_REPO_DIR"
case "$BUILD_REPO_PATH" in
  /*) ;;
  *) BUILD_REPO_PATH="$GITHUB_WORKSPACE/$BUILD_REPO_PATH" ;;
esac
# Same exclusion for repository patches: a patch touching only kernel config
# fragments (e.g. enabling ARM64 AES) must not bust the toolchain cache.
PATCH_FILES=()
while IFS= read -r -d '' patch_file; do
  touched=$(sed -n 's|^diff --git a/.* b/||p' "$patch_file")
  if [ -n "$touched" ] && ! printf '%s\n' "$touched" | grep -qvE '^target/linux/airoha/[^/]+/config-[^/]+$'; then
    continue
  fi
  PATCH_FILES+=("$patch_file")
done < <(find "$BUILD_REPO_PATH/patches/openwrt" -type f -name '*.patch' -print0 2>/dev/null | sort -z)
if [ "${#PATCH_FILES[@]}" -gt 0 ]; then
  PATCH_HASH=$(printf '%s\0' "${PATCH_FILES[@]}" | xargs -0 sha256sum | sha256sum | cut -d' ' -f1)
else
  PATCH_HASH=$(printf '' | sha256sum | cut -d' ' -f1)
fi
{
  . /etc/os-release
  echo "HOST_OS=$ID:$VERSION_ID"
  echo "HOST_ARCH=$(uname -m)"
  echo "HOST_GCC=$(gcc -dumpmachine):$(gcc -dumpfullversion -dumpversion)"
  echo "HOST_GXX=$(g++ -dumpmachine):$(g++ -dumpfullversion -dumpversion)"
  echo "HOST_BINUTILS=$(ld --version | head -n1)"
  echo "HOST_MAKE=$(make --version | head -n1)"
  echo "HOST_CMAKE=$(cmake --version | head -n1)"
  echo "HOST_NINJA=$(ninja --version)"
  echo "HOST_AUTOCONF=$(autoconf --version | head -n1)"
  echo "HOST_AUTOMAKE=$(automake --version | head -n1)"
  echo "HOST_AUTOPOINT=$(autopoint --version | head -n1)"
  echo "HOST_BISON=$(bison --version | head -n1)"
  echo "HOST_FLEX=$(flex --version | head -n1)"
  echo "HOST_PATCH=$(patch --version | head -n1)"
  echo "HOST_PKGCONF=$(pkgconf --version)"
  echo "HOST_PYTHON=$(python3 --version 2>&1)"
  echo "HOST_PERL=$(perl -e 'print $^V')"
  if command -v pahole >/dev/null 2>&1; then
    echo "HOST_PAHOLE=$(pahole --version | head -n1)"
  else
    echo "HOST_PAHOLE=not-installed"
  fi
} > "$OUT/host-environment.txt"
{
  echo "TOOLCHAIN_SOURCE_TREE_SHA256=$SOURCE_TREE_HASH"
  echo "TOOLCHAIN_SOURCE_DIFF_SHA256=$SOURCE_DIFF_HASH"
  echo "REPOSITORY_PATCHES_SHA256=$PATCH_HASH"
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
if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "fingerprint=$FINGERPRINT" >> "$GITHUB_OUTPUT"; fi
echo "Toolchain fingerprint: $FINGERPRINT"
echo "OpenWrt source commit: $SOURCE_COMMIT"
