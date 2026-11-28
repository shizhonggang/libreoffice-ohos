#!/usr/bin/env bash
# verify-release.sh — pre-release checks for libreoffice-ohos assets.
# License: MIT. Read-only: never modifies the payload.
#
# Usage:
#   scripts/verify-release.sh <staging-dir | release-tarball> [options]
#
# Options:
#   --allow-unsigned        do not fail when the worker has no .codesign section (dry runs only)
#   --allow-missing-readelf do not fail when readelf is unavailable (weaker checks)
#   --allow-symlinks        do not fail on symlinks inside the payload (dir input only)
#   --allow-missing-files   do not fail when a SHA256SUMS entry names a missing file
#   --strict                treat warnings as failures
#
# Default (release) behaviour is strict: tarball input requires SHA256SUMS with an
# exact entry for that tarball; readelf must be available; unsafe archive members
# (absolute paths, '..', links, special files) are fatal.
#
# NOTE on signatures: a present .codesign section is a tamper-evidence marker.
# It does NOT prove the file is valid, and it does NOT authenticate the publisher.
set -euo pipefail

PROG="$(basename "$0")"
TARGET=""; ALLOW_UNSIGNED=0; ALLOW_NO_READELF=0; ALLOW_SYMLINKS=0; ALLOW_MISSING_FILES=0; STRICT=0
while [ $# -gt 0 ]; do
  case "$1" in
    --allow-unsigned) ALLOW_UNSIGNED=1; shift ;;
    --allow-missing-readelf) ALLOW_NO_READELF=1; shift ;;
    --allow-symlinks) ALLOW_SYMLINKS=1; shift ;;
    --allow-missing-files) ALLOW_MISSING_FILES=1; shift ;;
    --strict) STRICT=1; shift ;;
    -h|--help) sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) printf '%s: error: unknown option %s\n' "$PROG" "$1" >&2; exit 2 ;;
    *) [ -z "$TARGET" ] || { printf '%s: error: only one target allowed\n' "$PROG" >&2; exit 2; }; TARGET="$1"; shift ;;
  esac
done
[ -n "$TARGET" ] || { printf 'usage: %s <staging-dir|tarball> [options]\n' "$PROG" >&2; exit 2; }
[ -e "$TARGET" ] || { printf '%s: error: not found: %s\n' "$PROG" "$TARGET" >&2; exit 2; }

ERRORS=0; WARNINGS=0
ok(){ printf '  [ok]   %s\n' "$*"; }
bad(){ printf '  [FAIL] %s\n' "$*"; ERRORS=$((ERRORS+1)); }
warn(){ printf '  [warn] %s\n' "$*"; WARNINGS=$((WARNINGS+1)); }

TMP=""; cleanup(){ if [ -n "${TMP:-}" ]; then rm -rf "$TMP"; fi; return 0; }; trap cleanup EXIT

# ---- strict tarball handling ---------------------------------------------
check_archive_members() {
  local arc="$1" names listing
  names="$(tar -tf "$arc" 2>/dev/null)" || { bad "cannot list archive"; return 1; }
  [ -n "$names" ] || { bad "archive is empty"; return 1; }
  if printf '%s\n' "$names" | grep -qE '^/|(^|/)\.\.(/|$)|(^|/)\.\.$'; then
    bad "archive contains absolute or '..' member paths"; return 1
  fi
  listing="$(tar -tvf "$arc" 2>/dev/null || true)"
  # do not trust the type column (toybox shows hardlinks as '-'): use link markers
  if printf '%s\n' "$listing" | grep -qE ' -> | link to '; then
    bad "archive contains link entries (symlink/hardlink)"; return 1
  fi
  if printf '%s\n' "$listing" | awk 'NF>0 { t=substr($1,1,1); if (t!="-" && t!="d") { print "UNSAFE"; exit 0 } }' | grep -q UNSAFE; then
    bad "archive listing reports non-file/non-directory members"; return 1
  fi
  return 0
}

scan_extracted_tree() {
  local dest="$1" hit
  hit="$(find "$dest" \( -type l -o -type p -o -type b -o -type c -o -type s \) 2>/dev/null | head -n 1)"
  [ -z "$hit" ] || { bad "extracted tree contains link/special file: $hit"; return 1; }
  hit="$(find "$dest" -type f -links +1 2>/dev/null | head -n 1)"
  [ -z "$hit" ] || { bad "extracted tree contains hardlinked files: $hit"; return 1; }
  return 0
}

verify_tarball_entry() {
  local file="$1" sums="$2" name expect count actual
  name="$(basename "$file")"
  if [ ! -f "$sums" ]; then bad "tarball input requires SHA256SUMS next to it: $sums"; return 1; fi
  expect="$(awk -v n="$name" '{ f=$2; sub(/^\*/,"",f); if (f == n && $1 ~ /^[0-9a-fA-F]{64}$/) print tolower($1) }' "$sums" | sort -u)"
  count="$(printf '%s' "$expect" | grep -c . || true)"
  if [ "$count" -ne 1 ]; then bad "SHA256SUMS must contain exactly one well-formed entry for $name (found ${count:-0})"; return 1; fi
  actual="$(sha256sum "$file" | awk '{print tolower($1)}')"
  if [ "$actual" != "$expect" ]; then bad "SHA-256 mismatch for $name: expected $expect got $actual"; return 1; fi
  ok "tarball SHA-256 verified against exact SHA256SUMS entry"
  return 0
}

verify_all_sums() {
  local sums="$1" dir line hash file_path actual missing=0 n=0
  dir="$(dirname "$sums")"
  while IFS= read -r line; do
    case "$line" in ''|'#'*) continue ;; esac
    hash="${line%%[[:space:]]*}"; file_path="${line#*[[:space:]]}"
    file_path="${file_path#\*}"; file_path="${file_path# }"
    case "$hash" in *[!0-9a-fA-F]*) bad "malformed SHA256SUMS line: $line"; continue ;; esac
    [ "${#hash}" -eq 64 ] || { bad "malformed SHA256SUMS hash length: $line"; continue; }
    n=$((n+1))
    if [ ! -f "$dir/$file_path" ]; then
      if [ "$ALLOW_MISSING_FILES" -eq 1 ]; then warn "SHA256SUMS entry has no file on disk: $file_path"
      else bad "SHA256SUMS entry has no file on disk: $file_path"; missing=1; fi
      continue
    fi
    actual="$(sha256sum "$dir/$file_path" | awk '{print tolower($1)}')"
    if [ "${actual}" != "$(printf '%s' "$hash" | tr 'A-F' 'a-f')" ]; then bad "SHA-256 mismatch: $file_path"; else ok "checksum: $file_path"; fi
  done < "$sums"
  [ "$n" -gt 0 ] || bad "SHA256SUMS contains no entries"
}

PAYLOAD=""; SUMS=""
case "$TARGET" in
  *.tar.xz|*.txz|*.tar.gz|*.tgz)
    TARGET="$(readlink -f "$TARGET")"
    if check_archive_members "$TARGET"; then :; else
      printf '\nresult: archive rejected (unsafe members)\n'; exit 1
    fi
    verify_tarball_entry "$TARGET" "$(dirname "$TARGET")/SHA256SUMS" || { printf '\nresult: checksum gate failed\n'; exit 1; }
    TMP="$(mktemp -d "${TMPDIR:-/tmp}/lo-ohos-verify.XXXXXX")" || { printf 'mktemp failed\n'; exit 2; }
    _xopts=()
    if tar --help 2>/dev/null | grep -q -- '--no-same-owner'; then
      _xopts=(--no-same-owner --no-same-permissions --no-overwrite-dir)
    fi
    if [ "${#_xopts[@]}" -gt 0 ]; then
      tar -xf "$TARGET" -C "$TMP" "${_xopts[@]}" || { printf 'extract failed\n'; exit 2; }
    else
      tar -xf "$TARGET" -C "$TMP" || { printf 'extract failed\n'; exit 2; }
    fi
    scan_extracted_tree "$TMP" || { printf '\nresult: archive rejected (links/special files after extract)\n'; exit 1; }
    PAYLOAD="$(find "$TMP" -maxdepth 1 -mindepth 1 -type d | head -n 1)"
    [ -n "$PAYLOAD" ] || { printf 'archive has no top-level directory\n'; exit 2; }
    [ "$(find "$TMP" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" -eq 1 ] || { printf 'archive must have exactly one top-level directory\n'; exit 2; }
    SUMS="$(dirname "$TARGET")/SHA256SUMS"
    ;;
  *) PAYLOAD="$(readlink -f "$TARGET")"; if [ -f "$TARGET/SHA256SUMS" ]; then SUMS="$TARGET/SHA256SUMS"; fi ;;
esac
[ -d "$PAYLOAD" ] || { printf '%s: error: payload is not a directory: %s\n' "$PROG" "$PAYLOAD" >&2; exit 2; }

printf 'verifying payload: %s\n' "$PAYLOAD"

# ---- structure ------------------------------------------------------------
[ -d "$PAYLOAD/bin" ] && ok "bin/ exists" || bad "bin/ missing"
WORKER=""
[ -f "$PAYLOAD/bin/libreoffice-kit" ] && WORKER="$PAYLOAD/bin/libreoffice-kit"
if [ -z "$WORKER" ] && [ -f "$PAYLOAD/bin/dsoffice" ]; then WORKER="$PAYLOAD/bin/dsoffice"; fi
if [ -n "$WORKER" ]; then ok "worker: ${WORKER#"$PAYLOAD"/}"; else bad "no worker (bin/libreoffice-kit or bin/dsoffice)"; fi
# 布局兼容（2026-11-28）：交付版是 bin/dsoffice + lo/{program,share,presets,readmes,LICENSE,NOTICE}，
# 旧 kit 引擎包布局是 program/program/。两种都接受，不能再把新布局判成 error。
if [ -d "$PAYLOAD/program" ]; then
  ok "program/ exists"
elif [ -d "$PAYLOAD/lo/program" ]; then
  ok "lo/program/ exists (2026-11-28 layout: bin/dsoffice + lo/{program,share,...})"
else
  bad "neither program/ nor lo/program/ exists"
fi
PROGSUB=""
[ -d "$PAYLOAD/program/program" ] && PROGSUB="$PAYLOAD/program/program"
[ -z "$PROGSUB" ] && [ -d "$PAYLOAD/lo/program/program" ] && PROGSUB="$PAYLOAD/lo/program/program"
if [ -n "$PROGSUB" ]; then
  nso="$(find "$PROGSUB" -maxdepth 1 -name '*.so*' -type f | wc -l | tr -d ' ')"
  ok "program/program exists ($nso .so files)"
else
  warn "program/program not present (kit engine-package layout; static delivery build does not need it)"
fi
for f in README.md LICENSE LICENSE-MIT NOTICE MODIFICATIONS.md THIRD-PARTY-NOTICES.md BUILD-INFO.txt VERSION install.sh; do
  [ -f "$PAYLOAD/$f" ] && ok "$f" || warn "missing $f"
done
if [ -f "$PAYLOAD/THIRD-PARTY-NOTICES.md" ] && grep -qiE 'skeleton|骨架' "$PAYLOAD/THIRD-PARTY-NOTICES.md"; then
  warn "THIRD-PARTY-NOTICES.md still looks like a skeleton"
fi
if [ -f "$PAYLOAD/BUILD-INFO.txt" ] && grep -q '<' "$PAYLOAD/BUILD-INFO.txt"; then
  warn "BUILD-INFO.txt contains '<...>' placeholders"
fi

# ---- VERSION / BUILD-INFO -------------------------------------------------
if [ -f "$PAYLOAD/VERSION" ]; then
  v="$(tr -d ' \r\n' < "$PAYLOAD/VERSION")"
  case "$v" in
    ''|*[!A-Za-z0-9._-]*) bad "invalid VERSION content: '$v'" ;;
    .|..|*..*) bad "invalid VERSION content (dot-dot): '$v'" ;;
    *) ok "VERSION=$v" ;;
  esac
else
  warn "VERSION file missing"
fi

# ---- ELF checks -----------------------------------------------------------
NEEDED=""; LINK_MODE="unknown"
if [ -n "$WORKER" ]; then
  magic="$(od -An -tx1 -N4 "$WORKER" | tr -d ' \n')"
  if [ "$magic" = "7f454c46" ]; then ok "worker is ELF"; else bad "worker is not ELF (magic=$magic)"; fi
  if ! command -v readelf >/dev/null 2>&1; then
    if [ "$ALLOW_NO_READELF" -eq 1 ]; then warn "readelf missing: arch/NEEDED/.codesign checks SKIPPED (allowed by flag)"
    else bad "readelf missing: cannot check arch/NEEDED/.codesign (release gate requires readelf)"; fi
  else
    hdr="$(readelf -h "$WORKER" 2>/dev/null || true)"
    case "$hdr" in *AArch64*) ok "machine: AArch64" ;; *) bad "machine is not AArch64" ;; esac
    interp="$(readelf -l "$WORKER" 2>/dev/null | sed -n 's/.*Requesting program interpreter: \(.*\)\]/\1/p' | head -n1)"
    NEEDED="$(readelf -d "$WORKER" 2>/dev/null | sed -n 's/.*(NEEDED).*\[\(.*\)\].*/\1/p')"
    if [ -n "$interp" ]; then ok "interpreter: $interp"; else ok "no INTERP (static)"; fi
    if [ -n "$NEEDED" ]; then
      LINK_MODE="dynamic"; ok "NEEDED: $(printf '%s ' $NEEDED)"
      for lib in $NEEDED; do
        case "$lib" in libc.so|libm.so|libdl.so|libpthread.so|ld-musl*) continue ;; esac
        if [ -e "$PAYLOAD/program/program/$lib" ]; then ok "resolved in program/program: $lib"; else bad "NEEDED $lib not found in program/program"; fi
      done
      RPATH="$(readelf -d "$WORKER" 2>/dev/null | sed -n 's/.*(R\(UN\)\{0,1\}PATH).*\[\(.*\)\].*/\2/p')"
      [ -z "$RPATH" ] && warn "no RPATH/RUNPATH: caller must set LD_LIBRARY_PATH to program/program" || ok "RUNPATH: $RPATH"
    else
      LINK_MODE="static"; ok "no NEEDED (static)"
    fi
    # .codesign: presence + non-zero size is a tamper-evidence marker only.
    cssz="$(readelf -SW "$WORKER" 2>/dev/null | awk '$2==".codesign"{print $6}' | head -n1)"
    if [ -n "$cssz" ] && [ "$cssz" != "0" ]; then
      ok ".codesign section present (size $cssz; tamper-evidence only — NOT validity, NOT publisher identity)"
    else
      if [ "$ALLOW_UNSIGNED" -eq 1 ]; then warn ".codesign missing/empty (allowed by --allow-unsigned; NOT executable on device)"
      else bad ".codesign missing/empty: the worker cannot execute on HarmonyOS"; fi
    fi
    if [ -f "$PAYLOAD/BUILD-INFO.txt" ]; then
      info_mode="$(sed -n 's/^link_mode[[:space:]]*=[[:space:]]*//p' "$PAYLOAD/BUILD-INFO.txt" | head -n1)"
      case "$info_mode" in
        dynamic*) [ "$LINK_MODE" = dynamic ] && ok "BUILD-INFO link_mode matches (dynamic)" || bad "BUILD-INFO says dynamic but readelf says $LINK_MODE" ;;
        static*)  [ "$LINK_MODE" = static ]  && ok "BUILD-INFO link_mode matches (static)"  || bad "BUILD-INFO says static but readelf says $LINK_MODE" ;;
        *) warn "BUILD-INFO link_mode not filled" ;;
      esac
    fi
  fi

  if [ -f "$PAYLOAD/BUILD-INFO.txt" ]; then
    want="$(sed -n 's/^sha256_worker[[:space:]]*=[[:space:]]*//p' "$PAYLOAD/BUILD-INFO.txt" | head -n1)"
    got="$(sha256sum "$WORKER" | cut -d' ' -f1)"
    if [ -z "$want" ] || printf '%s' "$want" | grep -q '<'; then
      warn "BUILD-INFO sha256_worker not filled (actual $got)"
    elif [ "$want" = "$got" ]; then
      ok "worker sha256 matches BUILD-INFO"
    else
      bad "worker sha256 mismatch: BUILD-INFO=$want actual=$got"
    fi
  fi
fi

# ---- symlinks (payload must be relocatable and safe) ----------------------
if [ -n "$(find "$PAYLOAD" -type l 2>/dev/null | head -n 1)" ]; then
  if [ "$ALLOW_SYMLINKS" -eq 1 ]; then warn "payload contains symlinks (allowed by flag)"; else bad "payload contains symlinks (refuse: unsafe/not relocatable)"; fi
else
  ok "no symlinks in payload"
fi

# ---- checksums ------------------------------------------------------------
if [ -n "$SUMS" ]; then
  ok "SHA256SUMS found: $SUMS"
  verify_all_sums "$SUMS"
else
  case "$TARGET" in
    *.tar.xz|*.txz|*.tar.gz|*.tgz) bad "no SHA256SUMS for tarball input" ;;
    *) warn "no SHA256SUMS next to directory payload (only tarball/dist input has one)" ;;
  esac
fi

printf '\nresult: %d error(s), %d warning(s)\n' "$ERRORS" "$WARNINGS"
if [ "$ERRORS" -gt 0 ]; then exit 1; fi
if [ "$STRICT" -eq 1 ] && [ "$WARNINGS" -gt 0 ]; then exit 1; fi
exit 0
