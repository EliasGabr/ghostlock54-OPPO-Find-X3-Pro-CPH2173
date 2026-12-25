#!/data/data/com.termux/files/usr/bin/bash
# Cross-compile kernelsu.ko out-of-tree against a prepared OPPO kernel tree.
#
# Target kernel: CPH2173 / 5.4.254-qgki-g6a44713e0429. The prepared kernel
# tree is build/target-kernel in this repo; the bundled kernel/ is the older
# Reno7 source tree and must not be used for the CPH2173 module.
#
# Requirements: clang/lld/llvm toolchain (Termux: pkg install clang lld llvm;
# on x86_64 hosts put the NDK llvm/bin on PATH or set CC etc. explicitly).
#
# Usage:
#   KERNEL_DIR=build/target-kernel sh build.sh
#   KSU54_KSU_VERSION=<ver> KERNEL_DIR=<tree> sh build.sh
set -e
SRC=$(cd "$(dirname "$0")" && pwd)
SRC_DIR=$(cd "$(dirname "$0")" && pwd)
TREE=${KERNEL_DIR:-$SRC_DIR/../build/target-kernel}
if [ ! -d "$TREE" ]; then
  echo "[!] kernel tree not found: $TREE (set KERNEL_DIR)" >&2
  exit 1
fi

# On x86_64 hosts default to the aarch64 cross toolchain prefix. Termux runs
# natively on arm64 and leaves these unset. If an Android NDK is available,
# prefer its LLVM toolchain (the CPH2173 module was validated with NDK clang).
if [ "$(uname -m)" = "x86_64" ]; then
  : "${CROSS_COMPILE:=aarch64-linux-gnu-}"
  : "${CLANG_TRIPLE:=aarch64-linux-gnu}"
  for ndk in "${ANDROID_NDK_HOME:-}" "${ANDROID_NDK_ROOT:-}" /opt/android-ndk; do
    if [ -n "$ndk" ] && [ -x "$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/clang" ]; then
      PATH="$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin:$PATH"
      export PATH
      break
    fi
  done
fi
export CROSS_COMPILE CLANG_TRIPLE

# 版本优先级: 环境变量 > CI 传入 > kernelsu/KSU_VERSION 文件 > 兜底 32767
KSU_VERSION_FILE="$SRC/KSU_VERSION"
KSU54_KSU_VERSION="${KSU54_KSU_VERSION:-${KSU_VERSION:-$(cat "$KSU_VERSION_FILE" 2>/dev/null || echo 32767)}}"

# CPH2173 uses the global __stack_chk_guard; do not override the compiler's
# stack-protector guard mode with the Reno7 per-task sp_el0 offset.
make -C "$TREE" M="$SRC/src/kernel" src="$SRC/src/kernel" \
  ARCH=arm64 CC=clang LD=ld.lld AR=llvm-ar NM=llvm-nm \
  OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump STRIP=llvm-strip \
  CROSS_COMPILE="${CROSS_COMPILE:-}" CLANG_TRIPLE="${CLANG_TRIPLE:-}" \
  KSU54_KSU_VERSION="$KSU54_KSU_VERSION" \
  CONFIG_KSU=m \
  modules
echo "built: $SRC/src/kernel/kernelsu.ko"
