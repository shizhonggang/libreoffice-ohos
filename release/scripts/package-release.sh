#!/usr/bin/env bash
# package-release.sh — assemble the libreoffice-ohos release assets.
# License: MIT. Does NOT build or sign anything, and never modifies the worker bytes.
#
# Two modes:
#   A) --payload DIR   build a CLEAN release staging from a payload root (recommended):
#                      copies ONLY bin/dsoffice + lo/{program,share,presets,readmes,LICENSE,NOTICE}
#                      + release docs; excludes *unsigned*, *mech-*, profile*, out/, *.bak*
#   B) --staging DIR   hand-made staging (legacy; must already be clean)
#
# Usage:
#   scripts/package-release.sh --payload <payload-root> --version <ver> --out <dist-dir> [options]
#
# Options:
#   --payload DIR     payload root that has bin/dsoffice and lo/ (assembled into a clean staging)
#   --staging DIR     pre-made staging root (legacy mode; requires program/ or lo/program/)
#   --version VER     e.g. 26.8.0.3-r1
#   --out DIR         output directory for assets            (default: ./dist)
#   --source-dir DIR  repo root containing patches/, RELEASE docs... (default: script's parent)
#   --allow-unsigned  skip signature/.codesign enforcement (dry runs only, NOT for releases)
#   --allow-missing-readelf  skip readelf-based checks (dry runs only)
#   --no-source       skip the -source.tar.gz asset
#   --no-compress     emit plain .tar instead of .tar.xz (drill/verification only)
#   --max-tar-bytes N uncompressed tar size ceiling (default 310000000); overflow = polluted staging
#
# Produces:
#   <dist>/libreoffice-ohos-cli-<ver>-aarch64-ohos.tar.xz   (or .tar with --no-compress)
#   <dist>/libreoffice-ohos-<ver>-source.tar.gz
#   <dist>/SHA256SUMS
set -euo pipefail

PROG="$(basename "$0")"
STAGING=""; PAYLOAD=""; VERSION=""; OUT="./dist"; SOURCE_DIR=""
ALLOW_UNSIGNED=0; ALLOW_NO_READELF=0; DO_SOURCE=1; NO_COMPRESS=0; MAX_TAR_BYTES=310000000
info(){ printf '%s\n' "$*"; }
warn(){ printf '%s: warning: %s\n' "$PROG" "$*" >&2; }
die(){ printf '%s: error: %s\n' "$PROG" "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --staging) STAGING="$2"; shift 2 ;;
    --payload) PAYLOAD="$2"; shift 2 ;;
    --version) VERSION="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    --source-dir) SOURCE_DIR="$2"; shift 2 ;;
    --allow-unsigned) ALLOW_UNSIGNED=1; shift ;;
    --allow-missing-readelf) ALLOW_NO_READELF=1; shift ;;
    --no-source) DO_SOURCE=0; shift ;;
    --no-compress) NO_COMPRESS=1; shift ;;
    --max-tar-bytes) MAX_TAR_BYTES="$2"; shift 2 ;;
    -h|--help) sed -n '2,34p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
done
[ -n "$STAGING" ] || [ -n "$PAYLOAD" ] || die "one of --payload or --staging is required"
[ -n "$VERSION" ] || die "--version is required"
case "$VERSION" in
  ''|*[!A-Za-z0-9._-]*) die "--version must match [A-Za-z0-9._-]+: $VERSION" ;;
  .|..|*..*) die "--version must be a plain name without '..': $VERSION" ;;
esac
[ "${#VERSION}" -le 64 ] || die "--version is too long"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
[ -n "$SOURCE_DIR" ] || SOURCE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SOURCE_DIR/.." && pwd)"
mkdir -p "$OUT" || die "cannot create --out directory: $OUT"
OUT="$(cd "$OUT" && pwd)"
case "$OUT" in /*) : ;; *) die "cannot resolve --out to an absolute path" ;; esac

TOP="libreoffice-ohos-$VERSION"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/lo-ohos-pack.XXXXXX")"
cleanup_work(){ rm -rf "$WORK"; return 0; }
trap cleanup_work EXIT

# ---- (A) clean release staging from payload -------------------------------
# device-stage/ is BOTH a run directory AND a packaging source, so test runs pollute it
# (unsigned copy, *mech-* binaries, profile-*/, out/). Never tar it directly: assemble a
# whitelist-only staging instead. This is the structural fix for "我们这儿好好的，用户装完跑不起来".
if [ -n "$PAYLOAD" ]; then
  [ -d "$PAYLOAD" ] || die "payload directory not found: $PAYLOAD"
  [ -f "$PAYLOAD/bin/dsoffice" ] || die "payload has no bin/dsoffice: $PAYLOAD"
  ASM="$WORK/staging"
  mkdir -p "$ASM/bin" "$ASM/lo"
  cp -p "$PAYLOAD/bin/dsoffice" "$ASM/bin/dsoffice"
  for i in program share presets readmes LICENSE NOTICE; do
    [ -e "$PAYLOAD/lo/$i" ] || die "payload is missing lo/$i: $PAYLOAD"
    cp -a "$PAYLOAD/lo/$i" "$ASM/lo/$i"
  done
  for d in README.md QUICKSTART.md ENVIRONMENT.md RELEASE.md MODIFICATIONS.md \
           THIRD-PARTY-NOTICES.md LICENSE LICENSE-MIT NOTICE install.sh; do
    if [ -f "$SOURCE_DIR/$d" ]; then cp -p "$SOURCE_DIR/$d" "$ASM/$d"
    else warn "release doc not found in $SOURCE_DIR: $d (absent from tarball)"; fi
  done
  bad="$(find "$ASM" \( -name '*unsigned*' -o -name '*mech-*' -o -name 'profile*' \
        -o -name '*.bak*' -o -name '*.bak' -o -path '*/out/*' \) -print -quit 2>/dev/null)"
  [ -z "$bad" ] || die "assembled staging contains a forbidden artifact: $bad"
  STAGING="$ASM"
  info "clean staging assembled from payload: $PAYLOAD"
fi
[ -d "$STAGING" ] || die "staging directory not found: $STAGING"

# ---- payload sanity -------------------------------------------------------
WORKER=""
[ -f "$STAGING/bin/libreoffice-kit" ] && WORKER="$STAGING/bin/libreoffice-kit"
[ -z "$WORKER" ] && [ -f "$STAGING/bin/dsoffice" ] && WORKER="$STAGING/bin/dsoffice"
[ -n "$WORKER" ] || die "staging has neither bin/libreoffice-kit nor bin/dsoffice"
PROGRAM_DIR=""
[ -d "$STAGING/program" ] && PROGRAM_DIR="$STAGING/program"
[ -z "$PROGRAM_DIR" ] && [ -d "$STAGING/lo/program" ] && PROGRAM_DIR="$STAGING/lo/program"
[ -n "$PROGRAM_DIR" ] || die "staging has neither program/ nor lo/program/"

magic="$(od -An -tx1 -N4 "$WORKER" | tr -d ' \n')"
[ "$magic" = "7f454c46" ] || die "worker is not an ELF file"

if ! command -v readelf >/dev/null 2>&1; then
  if [ "$ALLOW_NO_READELF" -eq 1 ]; then
    warn "readelf not available: arch/NEEDED/.codesign checks SKIPPED (explicit flag)"
  else
    die "readelf is required for a release build (or pass --allow-missing-readelf for a dry run)"
  fi
else
  arch="$(readelf -h "$WORKER" | sed -n 's/.*Machine:[[:space:]]*//p')"
  case "$arch" in AArch64*) : ;; *) die "worker machine is '$arch', expected AArch64" ;; esac
  cssz="$(readelf -SW "$WORKER" 2>/dev/null | awk '$2==".codesign"{print $6; exit}' )"
  if [ -z "$cssz" ] || [ "$cssz" = "0" ]; then
    if [ "$ALLOW_UNSIGNED" -eq 1 ]; then
      warn "packaging a worker with missing/empty .codesign (tamper-evidence only; it will not execute on device)"
    else
      die "worker has no non-empty .codesign section; sign it before packaging (or pass --allow-unsigned for a dry run)"
    fi
  fi
fi

# ---- signature assertion (Merkle-level, stronger than "section exists") ---
if [ "$ALLOW_UNSIGNED" -eq 0 ]; then
  SIGNER="$REPO_ROOT/step3-prep/self-sign.py"
  [ -f "$SIGNER" ] || die "self-sign.py not found: $SIGNER (cannot verify worker signature)"
  PYTHON="$(command -v python3 || true)"
  [ -n "$PYTHON" ] || die "python3 is required for signature verification (self-sign.py --verify); install it or pass --allow-unsigned for a dry run"
  if ! "$PYTHON" "$SIGNER" --verify "$WORKER" >"$WORK/sign-verify.log" 2>&1; then
    sed -n '1,40p' "$WORK/sign-verify.log" >&2
    die "worker signature verification FAILED (self-sign.py --verify); refusing to package"
  fi
  grep -q 'RESULT: VALID' "$WORK/sign-verify.log" || die "self-sign.py --verify did not report VALID"
  info "worker signature: VALID (self-sign.py --verify, $(grep -c '^PASS' "$WORK/sign-verify.log" || true) checks)"
fi

# symlinks in the payload are refused: the tarball must be simple and relocatable
if [ -n "$(find "$STAGING" -type l 2>/dev/null | head -n 1)" ]; then
  die "staging contains symlinks; a release payload must not need them"
fi

if [ -d "$PROGRAM_DIR/program" ]; then
  nso="$(find "$PROGRAM_DIR/program" -maxdepth 1 -name '*.so*' -type f | wc -l | tr -d ' ')"
  info "program/program: $nso shared object(s)"
fi

# ---- docs / VERSION -------------------------------------------------------
for f in README.md LICENSE LICENSE-MIT NOTICE MODIFICATIONS.md THIRD-PARTY-NOTICES.md BUILD-INFO.txt VERSION; do
  [ -f "$STAGING/$f" ] || warn "staging is missing $f (it will be absent from the tarball)"
done
if [ -f "$STAGING/VERSION" ]; then
  v="$(tr -d ' \r\n' < "$STAGING/VERSION")"
  [ "$v" = "$VERSION" ] || die "VERSION file says '$v' but --version says '$VERSION'"
fi
if [ -f "$STAGING/BUILD-INFO.txt" ] && grep -q '<' "$STAGING/BUILD-INFO.txt"; then
  warn "BUILD-INFO.txt still contains '<...>' placeholders"
fi

# ---- verify before packing ------------------------------------------------
if [ -x "$SOURCE_DIR/scripts/verify-release.sh" ]; then
  info "running verify-release.sh $STAGING"
  VERIFY_ARGS=("$STAGING")
  [ "$ALLOW_UNSIGNED" -eq 1 ] && VERIFY_ARGS+=(--allow-unsigned)
  [ "$ALLOW_NO_READELF" -eq 1 ] && VERIFY_ARGS+=(--allow-missing-readelf)
  "$SOURCE_DIR/scripts/verify-release.sh" "${VERIFY_ARGS[@]}" || die "verify-release.sh failed; not packing"
fi

# ---- pack ----------------------------------------------------------------
mkdir -p "$WORK/$TOP"
cp -a "$STAGING/." "$WORK/$TOP/"
PLAIN="$OUT/libreoffice-ohos-cli-$VERSION-aarch64-ohos.tar"
info "packing $PLAIN"
# 必须排除 *unsigned*：payload 里常留着 bin/dsoffice.unsigned（216 MB 的未签名副本，
# 签名流程只用签名件、它永不执行）。不排除会让 tar 从约 296.5 MB 涨到约 512.7 MB。
# 这是发布体积判据的一部分，不要"清理"掉这行 exclude（见 RELEASE.md §2 体积口径）。
if find "$STAGING" -name '*unsigned*' -print -quit 2>/dev/null | grep -q .; then
  warn "staging contains *unsigned* files; they will be EXCLUDED from the tarball"
fi
( cd "$WORK" && tar --sort=name --owner=0 --group=0 --numeric-owner \
    --mtime='2026-01-01 00:00:00Z' --exclude='*unsigned*' -cf "$PLAIN" "$TOP" )
TSZ="$(stat -c%s "$PLAIN")"
info "uncompressed tarball: $TSZ bytes (limit $MAX_TAR_BYTES)"
# 体积断言：超过上限通常意味着 staging 又被测试残留污染（unsigned/mech 副本/profile/out）。
# 期望：交付版载荷 + 文档 ≈ 296.5 MB。不要把上限随意调大——先查 staging 里混进了什么。
if [ "$TSZ" -gt "$MAX_TAR_BYTES" ]; then
  die "tarball is $TSZ bytes (> $MAX_TAR_BYTES): staging looks polluted (unsigned copy / mech binary / test profiles?). Refusing to package."
fi
if [ "$TSZ" -lt 280000000 ]; then
  warn "tarball is only $TSZ bytes; expected about 296.5 MB - payload may be incomplete"
fi
if [ "$NO_COMPRESS" -eq 1 ]; then
  TARBALL="$PLAIN"
  info "kept plain tar (--no-compress): $TARBALL"
else
  info "compressing with xz -9e ..."
  xz -9e -T0 "$PLAIN"
  TARBALL="$PLAIN.xz"
fi

SRC_TGZ=""
if [ "$DO_SOURCE" -eq 1 ]; then
  SRC_TOP="$TOP-source"
  mkdir -p "$WORK/$SRC_TOP"
  for item in patches build-recipe; do
    [ -e "$REPO_ROOT/$item" ] && cp -a "$REPO_ROOT/$item" "$WORK/$SRC_TOP/"
  done
  for item in MODIFICATIONS.md NOTICE LICENSE LICENSE-MIT; do
    [ -e "$SOURCE_DIR/$item" ] && cp -a "$SOURCE_DIR/$item" "$WORK/$SRC_TOP/"
  done
  [ -f "$STAGING/BUILD-INFO.txt" ] && cp "$STAGING/BUILD-INFO.txt" "$WORK/$SRC_TOP/"
  SRC_TGZ="$OUT/$TOP-source.tar.gz"
  info "packing $SRC_TGZ"
  ( cd "$WORK" && tar --sort=name --owner=0 --group=0 --numeric-owner -czf "$SRC_TGZ" "$SRC_TOP" )
fi

# ---- checksums ------------------------------------------------------------
(
  cd "$OUT" || die "cannot enter $OUT"
  set -- "$(basename "$TARBALL")"
  [ -n "$SRC_TGZ" ] && set -- "$@" "$(basename "$SRC_TGZ")"
  sha256sum -b "$@" | LC_ALL=C sort -k2 > SHA256SUMS
) || die "failed to write SHA256SUMS"
info ""
info "assets written to $OUT:"
ls -l "$OUT"
info ""
cat "$OUT/SHA256SUMS"
info ""
info "Next: extract on a device, install, run a real conversion (see RELEASE.md checklist)."
