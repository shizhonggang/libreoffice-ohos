#!/bin/bash
# step2 full build: --resume on v6 configure receipt, make build @64, then stage-native (packages/linux-arm64-ohos)
set -x
source /etc/profile.d/modules.sh 2>/dev/null || true
module load gcc/12.3.0 python/3.11.7-gcc-12.3.0
export PATH=${OHOS_TOOLS_PREFIX:-$HOME}/opt/ohos-shims:${OHOS_TOOLS_PREFIX:-$HOME}/opt/bin:${OHOS_TOOLS_PREFIX:-$HOME}/opt/gperf/bin:${OHOS_TOOLS_PREFIX:-$HOME}/.local/bin:${OHOS_TOOLS_PREFIX:-$HOME}/opt/node-v24.11.1-linux-x64/bin:$PATH
TC=$LIBREOFFICE_OHOS_ROOT/toolchain
export CC=$TC/zig-cc CXX=$TC/zig-cxx
export CC_FOR_BUILD=gcc CXX_FOR_BUILD=g++
export LIBREOFFICE_KIT_OHOS_HOST=aarch64-linux-musl
export ZIG_GLOBAL_CACHE_DIR=$TC/zig-cache
cd $LIBREOFFICE_OHOS_ROOT/dsh-libreoffice-kit
node scripts/build-native.mjs --platform linux-arm64-ohos --cross --resume \
  --source .build/core-v1 --build .build/native-ohos-v6-zig \
  --tarballs $LIBREOFFICE_OHOS_ROOT/tarballs --jobs 64
echo "BUILD_EXIT=$?"
B=$LIBREOFFICE_OHOS_ROOT/dsh-libreoffice-kit/.build/native-ohos-v6-zig
ls -la $B/libreoffice-kit 2>/dev/null; file $B/libreoffice-kit 2>/dev/null
ls -la $LIBREOFFICE_OHOS_ROOT/dsh-libreoffice-kit/packages/linux-arm64-ohos/ 2>/dev/null
