# libreoffice-ohos step2 — reproducible static-build recipe

Reproduces the artifact that was produced by job **66326633** (2026-11-27 19:25) on sylogin:
`packages/linux-arm64-ohos/bin/libreoffice-kit` = 216,027,488 B, statically linked AArch64 ELF,
sha256 `dd43955cb78edf67befa32319409ca0e2b00491ed009f0489277ce575ab552ed`.

**Status: this bundle has NOT been replayed from a clean tree.** All patches below were verified to
apply with `git apply --check` / `patch --dry-run` against a clean worktree at the pinned core revision,
but no full clean-tree build was executed (would cost ~2 h). The gap is listed at the end.

## Layout
- `patches/0016,0038,0046-*.patch` — upstream-style source patches (from `patches-delivered/`), applied to Core.
- `patches/0001-ohos-step2-core-local-edits.patch` — our remaining Core edits (GCC gate, lpsolve script, fontconfig mk).
- `patches/0002-ohos-step2-kit-recipe.patch` — changes to the dsh-libreoffice-kit recipe itself.
- `wrappers/zig-cc`, `wrappers/zig-cxx` — compiler wrappers (filter GNU-isms zig rejects; `-target aarch64-linux-musl`).
- `wrappers/strip` — stage-time shim: host binutils cannot parse AArch64 ELF → NDK `llvm-strip`.
- `configure/10-configure.sh`, `configure/20-build.sh` — the exact configure/make invocations (parameterised).
- `prereqs/install-prereqs.sh` — zig 0.15.2 / gperf 3.1 / meson 1.12.1 / ninja 1.12.1 / strip shim.
- `packages-skeleton/` — `packages/linux-arm64-ohos/{package.json,prebuilds.json}` that must exist before staging.

## Replay steps (on sylogin)
```bash
export LIBREOFFICE_OHOS_ROOT=$HOME/libreoffice-ohos
export OHOS_TOOLS_PREFIX=$HOME
bash prereqs/install-prereqs.sh
# 0) fetch/prefetch: 149 external tarballs (see step2-status.md), NDK v7.0, node >= 22
# 1) core checkout at pinned revision
git -C $LIBREOFFICE_OHOS_ROOT/dsh-libreoffice-kit/.build/core-v1 rev-parse HEAD   # bce0998af...
# 2) kit recipe patch (needs a pristine kit checkout at the recipe revision)
patch -p1 -d $LIBREOFFICE_OHOS_ROOT/dsh-libreoffice-kit -i patches/0002-ohos-step2-kit-recipe.patch
# 3) packaging skeleton
cp -r packages-skeleton $LIBREOFFICE_OHOS_ROOT/dsh-libreoffice-kit/packages/linux-arm64-ohos
# 4) wrappers (either copy into toolchain/ or point CC/CXX at them)
install -D wrappers/zig-cc  $LIBREOFFICE_OHOS_ROOT/toolchain/zig-cc
install -D wrappers/zig-cxx $LIBREOFFICE_OHOS_ROOT/toolchain/zig-cxx
install -D wrappers/strip  $OHOS_TOOLS_PREFIX/opt/ohos-shims/strip
# 5) build-native applies the recipe patch series itself; then apply our patches and build:
node scripts/build-native.mjs ... --configure-only   # see configure/10-configure.sh
# recipe patch series is applied by build-native.mjs; our 4 patches must be applied by hand
# (or add them to engine/native/patches/ before build-native runs, in this order: 0016,0038,0046,0001)
bash configure/20-build.sh
```
**Important ordering**: `0016/0038/0046/0001` must be applied **after** the recipe patch series
(`engine/native/patches/*.patch`, 63 files) and **before** `make build`, because the recipe's
`build-native.mjs` re-checks those patches with `git apply --check --reverse`.

## What made the binary truly static (verified)
`-static` is never passed to the linker. The only dynamic input was `libfontconfig-lo.so`, because
`external/fontconfig/ExternalProject_fontconfig.mk` used `--disable-static` on LINUX. 0001 switches it to
`--enable-static --disable-shared`; zig's aarch64-linux-musl then links statically by default → `NEEDED=0`,
`PT_INTERP` absent. (A target-level `-static` on `desktop/Executable_soffice_bin.mk` was considered and is
*not* needed; keep it as a fallback only.)

## Toolchain fingerprint
- zig 0.15.2 (bundled clang 20.1.2, libc++ 20.1.2, musl), `-target aarch64-linux-musl`, static link.
- configure `--host=aarch64-linux-musl`; build platform = spack `gcc/12.3.0` + `python/3.11.7`.
- Core 26.8.0.3 @ `bce0998afefdbc355585ca324285661a2170ba77`.

## Known gaps (must be closed before claiming full reproducibility)
1. **No clean-tree rebuild performed** — patches verified to apply only. A full replay would take ~2 h (64-core node).
2. `0001` also needs an equivalent for the **host toolset** build dir, and `0046` must include its
   `gcc3_linux_x86-64/cpp2uno.cxx` hunk (it does) — otherwise `make cross-toolset` fails with
   "no declaration matches".
3. `prebuilds.json` hashes in `packages-skeleton/` are the *unbuilt* template; the real hashes come from staging.
4. Bin prep/aux tool versions are pinned in `prereqs/install-prereqs.sh` but downloaded from public mirrors;
   shas are not recorded here (see `step2-status.md` for what was actually used).
5. The **dynamic fallback** variant (`artifacts/libreoffice-kit.dynamic-stripped`) needs the device musl
   loader; it was never run on the device.
