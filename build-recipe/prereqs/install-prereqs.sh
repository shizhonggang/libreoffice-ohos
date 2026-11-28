#!/bin/bash
# Prerequisites for the libreoffice-ohos step2 static build (run on sylogin login node, network needed).
# Installs into $HOME/opt and $HOME/.local — NO root, NO container.
set -eu
ZIG_VERSION=0.15.2
GPREF_VERSION=3.1
MESON_VERSION=1.12.1
NINJA_VERSION=1.12.1
mkdir -p $HOME/opt/bin $HOME/opt/gperf $HOME/opt
# 1) zig (bundled clang 20.1.2 + libc++20 + musl) — all-target compiler, no external sysroot needed
mkdir -p $HOME/libreoffice-ohos/toolchain/zig && cd $HOME/libreoffice-ohos/toolchain/zig
[ -x zig-$ZIG_VERSION/zig ] || { curl -sSL -o zig.tar.xz "https://ziglang.org/download/$ZIG_VERSION/zig-x86_64-linux-$ZIG_VERSION.tar.xz"; tar xf zig.tar.xz; }
# 2) gperf (LO configure hard-requires it)
cd $HOME/libreoffice-ohos/toolchain
[ -x $HOME/opt/gperf/bin/gperf ] || { curl -sSL -o gperf-$GPREF_VERSION.tar.gz "https://mirrors.tuna.tsinghua.edu.cn/gnu/gperf/gperf-$GPREF_VERSION.tar.gz"; tar xf gperf-$GPREF_VERSION.tar.gz; ( cd gperf-$GPREF_VERSION && ./configure --prefix=$HOME/opt/gperf >/dev/null && make -j16 >/dev/null && make install >/dev/null ); }
# 3) meson (bundled harfbuzz/other externals) — use the cluster python 3.11 module
( source /etc/profile.d/modules.sh 2>/dev/null; module load python/3.11.7-gcc-12.3.0 2>/dev/null; python3 -m ensurepip --upgrade >/dev/null 2>&1 || true; python3 -m pip install --quiet --user "meson==$MESON_VERSION" -i https://mirrors.tuna.tsinghua.edu.cn/pypi/web/simple )
# 4) ninja (bootstrap; requires python3)
[ -x $HOME/opt/bin/ninja ] || { cd $HOME/libreoffice-ohos/toolchain; curl -sSL -o ninja-src.tar.gz "https://github.com/ninja-build/ninja/archive/refs/tags/v$NINJA_VERSION.tar.gz"; tar xf ninja-src.tar.gz; ( cd ninja-$NINJA_VERSION && source /etc/profile.d/modules.sh 2>/dev/null; module load python/3.11.7-gcc-12.3.0 2>/dev/null; python3 configure.py --bootstrap >/dev/null && cp ninja $HOME/opt/bin/ninja ); }
# 5) ohos-shims/strip -> NDK llvm-strip (host binutils cannot parse aarch64 ELF)
mkdir -p $HOME/opt/ohos-shims
cat > $HOME/opt/ohos-shims/strip <<'X'
#!/bin/bash
exec "${LIBREOFFICE_OHOS_ROOT:-$HOME/libreoffice-ohos}/toolchain/ndk/native/llvm/bin/llvm-strip" "$@"
X
chmod +x $HOME/opt/ohos-shims/strip
# 6) NDK v7.0 (only used for llvm-strip; zig does the compiling). Already extracted by step1 at toolchain/ndk.
echo "OK: zig $ZIG_VERSION, gperf $GPREF_VERSION, meson $MESON_VERSION, ninja $NINJA_VERSION, strip shim, ndk llvm-strip"
