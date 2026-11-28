#!/usr/bin/env bash
# libreoffice-ohos installer / uninstaller
# License: MIT (see LICENSE-MIT). Does NOT compile anything and needs no root.
#
# Security model (read before changing):
#   * Version strings, prefix and bin-dir paths are validated against a strict
#     ASCII whitelist before they are used in paths or embedded in the wrapper.
#   * Release tarballs are extracted only after listing every member: absolute
#     paths, '..' components, symlinks, hardlinks and special files are refused.
#   * A tarball install requires SHA256SUMS and an exact entry for that tarball;
#     skipping is only possible with the explicit --no-verify switch.
#   * Uninstall only removes a direct child of the resolved prefix that is a real
#     directory (not a symlink) and carries our .install-info marker.
#   * .codesign proves tamper-evidence only; it does NOT authenticate the
#     publisher.
#
# Usage:
#   ./install.sh [options]                 install the payload next to this script
#   ./install.sh --from <dir|tar.xz>       install from an extracted dir or a release tarball
#   ./install.sh --uninstall [--purge]     remove the installed version
#   ./install.sh --help
#
# Options:
#   --prefix DIR      install root       (default: $HOME/.local/opt/libreoffice-ohos)
#   --bin-dir DIR     wrapper directory  (default: $HOME/.local/bin)
#   --from PATH       payload directory or .tar.xz to install
#   --version VER     override version (default: payload/VERSION or tarball name)
#   --no-verify       skip SHA-256 verification of the tarball (DANGEROUS)
#   --require-signature  fail if the worker has no .codesign section
#   --force           replace an existing same-version install
#   --dry-run         print actions, change nothing
#   --quiet           less output
#   --purge           with --uninstall: also remove profile/cache state directories
#
set -euo pipefail

PROG="$(basename "$0")"
WRAPPER_MARK="# libreoffice-ohos-wrapper v2"
PREFIX="${HOME}/.local/opt/libreoffice-ohos"
BIN_DIR="${HOME}/.local/bin"
FROM=""
VERSION=""
DO_VERIFY=1
REQUIRE_SIGNATURE=0
FORCE=0
DRY_RUN=0
QUIET=0
UNINSTALL=0
PURGE=0
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/libreoffice-ohos"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/libreoffice-ohos"

info()  { [ "$QUIET" -eq 1 ] || printf '%s\n' "$*"; }
warn()  { printf '%s: warning: %s\n' "$PROG" "$*" >&2; }
die()   { printf '%s: error: %s\n' "$PROG" "$*" >&2; exit 1; }
run()   { if [ "$DRY_RUN" -eq 1 ]; then printf '[dry-run] %s\n' "$*"; else "$@"; fi; }
usage() { sed -n '2,38p' "$0" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix) PREFIX="${2:-}"; shift 2 ;;
    --bin-dir) BIN_DIR="${2:-}"; shift 2 ;;
    --from) FROM="${2:-}"; shift 2 ;;
    --version) VERSION="${2:-}"; shift 2 ;;
    --no-verify) DO_VERIFY=0; shift ;;
    --require-signature) REQUIRE_SIGNATURE=1; shift ;;
    --force) FORCE=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --quiet) QUIET=1; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    --purge) PURGE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
done

# normalize user-supplied roots (validated later, before any use)
while [ "${#PREFIX}" -gt 1 ] && [ "${PREFIX%/}" != "$PREFIX" ]; do PREFIX="${PREFIX%/}"; done
while [ "${#BIN_DIR}" -gt 1 ] && [ "${BIN_DIR%/}" != "$BIN_DIR" ]; do BIN_DIR="${BIN_DIR%/}"; done

# ---------------------------------------------------------------------------
# validators
# ---------------------------------------------------------------------------
# Version: single path component, strict ASCII whitelist, no dot-dot.
validate_version() {
  local v="$1"
  [ -n "$v" ] || die "empty version"
  [ "${#v}" -le 64 ] || die "version too long: $v"
  case "$v" in
    *[!A-Za-z0-9._-]*) die "invalid version '$v': only A-Za-z0-9._- are allowed" ;;
  esac
  case "$v" in
    .|..|*..*) die "invalid version '$v': must be a plain name, no '..'" ;;
  esac
}

# Absolute path with a strict whitelist so it is safe to embed in the wrapper.
validate_abs_path() {
  local what="$1" p="$2"
  case "$p" in
    /*) : ;;
    *) die "$what must be an absolute path: $p" ;;
  esac
  case "$p" in
    *[!A-Za-z0-9._/-]*) die "$what contains unsupported characters (allowed: A-Za-z0-9._/-): $p" ;;
  esac
  case "/$p/" in
    */../*) die "$what must not contain '..': $p" ;;
  esac
  case "$p" in
    /) die "$what must not be /" ;;
  esac
}

check_prefix_safe() {
  validate_abs_path "--prefix" "$PREFIX"
  validate_abs_path "--bin-dir" "$BIN_DIR"
  if [ -L "$PREFIX" ]; then
    die "--prefix is a symlink; refusing to use it: $PREFIX"
  fi
  if [ -e "$PREFIX" ] && [ ! -d "$PREFIX" ]; then
    die "--prefix exists and is not a directory: $PREFIX"
  fi
  if [ -e "$BIN_DIR" ] && [ ! -d "$BIN_DIR" ]; then
    die "--bin-dir exists and is not a directory: $BIN_DIR"
  fi
}

# ---------------------------------------------------------------------------
# environment checks
# ---------------------------------------------------------------------------
check_arch() {
  local m; m="$(uname -m 2>/dev/null || echo unknown)"
  case "$m" in
    aarch64|arm64) info "[ok] architecture: $m" ;;
    *) die "this package is aarch64-only; uname -m says '$m'" ;;
  esac
}

check_context() {
  local ctx=""
  [ -r /proc/self/attr/current ] && ctx="$(tr -d '\000' < /proc/self/attr/current)"
  if [ -z "$ctx" ]; then
    warn "cannot read /proc/self/attr/current; assuming a user terminal"
    return 0
  fi
  case "$ctx" in
    *hishell_hap*) info "[ok] terminal context: $ctx" ;;
    u:r:sh:*|*:sh:s0) die "terminal context is '$ctx' (hdc shell): ELF execution is denied there regardless of signing. Re-run from the system terminal (hishell, expected u:r:hishell_hap:s0)." ;;
    *) warn "unexpected terminal context '$ctx'; expected u:r:hishell_hap:s0. Execution may fail with EACCES(126)." ;;
  esac
}

check_fonts() {
  if [ ! -d /system/fonts ]; then
    warn "/system/fonts not found; pass --font-file for every font the documents need"
    return 0
  fi
  local n; n="$(find /system/fonts -maxdepth 1 -type f \( -name '*.ttf' -o -name '*.ttc' -o -name '*.otf' \) 2>/dev/null | wc -l | tr -d ' ')"
  [ "${n:-0}" -gt 0 ] || { warn "/system/fonts has no font files"; return 0; }
  info "[ok] system fonts: $n files under /system/fonts"
  if find /system/fonts -maxdepth 1 -type f 2>/dev/null | grep -qiE 'NotoSansCJK|HarmonyOS_Sans_SC|FZHei'; then
    info "[ok] CJK-capable fonts present (document-declared families like SimSun/Arial may still be missing)"
  else
    warn "no obvious CJK font under /system/fonts; Chinese documents may render poorly"
  fi
}

# ---------------------------------------------------------------------------
# tarball handling (strict)
# ---------------------------------------------------------------------------
# Refuse archives with absolute paths, '..', links, hardlinks or special files.
# We do NOT trust the tar -tvf type column (toybox prints hardlinks as '-');
# link detection uses the listing's link-target markers plus the extracted-tree
# stat() scan in safe_extract(), which is authoritative.
check_archive_members() {
  local arc="$1" names listing
  command -v tar >/dev/null 2>&1 || die "tar is not available"
  names="$(tar -tf "$arc" 2>/dev/null)" || die "cannot list archive: $arc"
  [ -n "$names" ] || die "archive is empty or unreadable: $arc"
  if printf '%s\n' "$names" | grep -qE '^/|(^|/)\.\.(/|$)|(^|/)\.\.$'; then
    die "archive contains absolute or '..' paths; refusing to extract"
  fi
  listing="$(tar -tvf "$arc" 2>/dev/null || true)"
  # link entries: GNU prints "name -> target" (symlink) or "name link to target" (hardlink)
  if printf '%s\n' "$listing" | grep -qE ' -> | link to '; then
    die "archive contains link entries (symlink/hardlink); refusing to extract"
  fi
  # best-effort type column (do not rely on it alone; see safe_extract post-scan)
  if printf '%s\n' "$listing" | awk 'NF>0 { t=substr($1,1,1); if (t!="-" && t!="d") { print "UNSAFE"; exit 0 } }' | grep -q UNSAFE; then
    die "archive listing reports non-file/non-directory members; refusing to extract"
  fi
}

tar_extract() {  # $1 archive, $2 dest (portable: toybox tar lacks GNU ownership flags)
  local arc="$1" dest="$2" opts=()
  if tar --help 2>/dev/null | grep -q -- '--no-same-owner'; then
    opts=(--no-same-owner --no-same-permissions --no-overwrite-dir)
  fi
  if [ "${#opts[@]}" -gt 0 ]; then
    tar -xf "$arc" -C "$dest" "${opts[@]}"
  else
    tar -xf "$arc" -C "$dest"
  fi
}

# Authoritative post-extraction scan: stat() decides, not the tar listing.
#   * symlinks / fifos / devices / sockets are refused
#   * hardlinks are refused (st_nlink > 1 on any regular file in a fresh tree)
scan_extracted_tree() {
  local dest="$1" hit
  hit="$(find "$dest" \( -type l -o -type p -o -type b -o -type c -o -type s \) 2>/dev/null | head -n 1)"
  [ -z "$hit" ] || die "extracted tree contains a link/special file; refusing to continue: $hit"
  hit="$(find "$dest" -type f -links +1 2>/dev/null | head -n 1)"
  [ -z "$hit" ] || die "extracted tree contains hardlinked files (st_nlink>1); refusing to continue: $hit"
}

safe_extract() {
  local arc="$1" dest="$2"
  case "$arc" in
    *.tar.xz|*.txz|*.tar.gz|*.tgz) : ;;
    *) die "unsupported archive type: $arc" ;;
  esac
  tar_extract "$arc" "$dest" || die "failed to extract $arc"
  scan_extracted_tree "$dest"
}

# Verify $1 against an exact, unique, well-formed entry in $2.
verify_sha256_entry() {
  local file="$1" sums="$2" name expect actual count
  name="$(basename "$file")"
  [ -f "$sums" ] || die "SHA256SUMS not found: $sums"
  expect="$(awk -v n="$name" '
      {
        f=$2; sub(/^\*/,"",f)
        if (f == n && $1 ~ /^[0-9a-fA-F]{64}$/) print tolower($1)
      }' "$sums" | sort -u)"
  count="$(printf '%s' "$expect" | grep -c . || true)"
  [ "$count" -eq 1 ] || die "SHA256SUMS must contain exactly one well-formed entry for $name (found ${count:-0})"
  actual="$(sha256sum "$file" | awk '{print tolower($1)}')"
  [ "$actual" = "$expect" ] || die "SHA-256 mismatch for $name: expected $expect, got $actual"
  info "[ok] SHA-256 verified for $name"
}

# ---------------------------------------------------------------------------
# payload resolution
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORKDIR=""
cleanup() { if [ -n "${WORKDIR:-}" ]; then rm -rf "$WORKDIR"; fi; return 0; }
trap cleanup EXIT

resolve_payload() {
  local src="$FROM"
  [ -n "$src" ] || src="$SCRIPT_DIR"
  [ -e "$src" ] || die "payload path does not exist: $src"
  case "$src" in
    *.tar.xz|*.txz|*.tar.gz|*.tgz)
      src="$(readlink -f "$src" 2>/dev/null || printf '%s' "$src")"
      if [ "$DO_VERIFY" -eq 1 ]; then
        verify_sha256_entry "$src" "$(dirname "$src")/SHA256SUMS"
      else
        warn "SHA-256 verification DISABLED by --no-verify; this tarball is NOT authenticated"
      fi
      check_archive_members "$src"
      WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/lo-ohos-install.XXXXXX")" || die "mktemp failed"
      info "extracting $(basename "$src")"
      safe_extract "$src" "$WORKDIR"
      PAYLOAD="$(find "$WORKDIR" -maxdepth 1 -mindepth 1 -type d | head -n 1)"
      [ -n "${PAYLOAD:-}" ] || die "archive has no top-level directory"
      # exactly one top-level entry
      local ntop; ntop="$(find "$WORKDIR" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')"
      [ "$ntop" -eq 1 ] || die "archive must contain exactly one top-level directory (found $ntop)"
      ;;
    *) PAYLOAD="$src" ;;
  esac
  [ -d "$PAYLOAD" ] || die "payload is not a directory: $PAYLOAD"
  PAYLOAD="$(readlink -f "$PAYLOAD" 2>/dev/null || printf '%s' "$PAYLOAD")"
  if [ -n "$(find "$PAYLOAD" -type l 2>/dev/null | head -n 1)" ]; then
    die "payload contains symlinks; refusing to install (a release tarball must not need them)"
  fi
}

pick_worker() {
  if [ -f "$PAYLOAD/bin/libreoffice-kit" ]; then WORKER_REL="bin/libreoffice-kit"
  elif [ -f "$PAYLOAD/bin/dsoffice" ]; then WORKER_REL="bin/dsoffice"
  else die "payload has neither bin/libreoffice-kit nor bin/dsoffice"; fi
}

payload_checks() {
  pick_worker
  # Two payload layouts are supported:
  #   (a) kit engine-package: program/ + program/program/*.so  (dynamic worker)
  #   (b) static delivery:    bin/dsoffice + lo/program/       (no .so, static worker)
  if [ -d "$PAYLOAD/program/program" ]; then
    RES_REL="program/program"
  elif [ -d "$PAYLOAD/lo/program" ]; then
    RES_REL="lo/program"
  elif [ -d "$PAYLOAD/program" ]; then
    RES_REL="program"
  else
    die "payload has no program resources (expected program/, program/program/ or lo/program/)"
  fi
  local res="$PAYLOAD/$RES_REL"
  local nso; nso="$(find "$res" -maxdepth 1 -name '*.so*' -type f 2>/dev/null | wc -l | tr -d ' ')"
  info "[ok] $RES_REL: $nso shared object(s)"
  if [ -d "$PAYLOAD/program/program" ]; then
    [ "${nso:-0}" -gt 0 ] || warn "program/program has no .so files; a dynamic worker NEEDs libfontconfig-lo"
  fi

  local magic; magic="$(od -An -tx1 -N4 "$PAYLOAD/$WORKER_REL" 2>/dev/null | tr -d ' \n')"
  [ "$magic" = "7f454c46" ] || die "$WORKER_REL is not an ELF file (magic=$magic)"
  local size; size="$(wc -c < "$PAYLOAD/$WORKER_REL" | tr -d ' ')"
  info "[ok] $WORKER_REL: ELF, $size bytes"
  [ "$size" -gt 1048576 ] || warn "$WORKER_REL is smaller than 1 MiB; is this a real engine?"

  if command -v readelf >/dev/null 2>&1; then
    local needs; needs="$(readelf -d "$PAYLOAD/$WORKER_REL" 2>/dev/null | sed -n 's/.*(NEEDED).*\[\(.*\)\].*/\1/p')"
    [ -n "$needs" ] && info "     NEEDED: $(printf '%s ' $needs)"
    local missing=""
    for lib in $needs; do
      case "$lib" in libc.so|libm.so|libdl.so|libpthread.so|ld-musl*) continue ;; esac
      if [ ! -e "$PAYLOAD/$RES_REL/$lib" ]; then missing="$missing $lib"; fi
    done
    [ -z "$missing" ] || warn "NEEDED libraries not found in $RES_REL:$missing (set LD_LIBRARY_PATH or fix the package)"
  else
    warn "readelf not available; cannot inspect NEEDED/.codesign (this is only a warning here)"
  fi

  # .codesign: presence is a tamper-evidence marker, NOT proof of validity or publisher identity.
  local has_cs=0
  if command -v readelf >/dev/null 2>&1; then
    if readelf -SW "$PAYLOAD/$WORKER_REL" 2>/dev/null | awk '{ if ($2==".codesign") f=1 } END { exit(f?0:1) }'; then has_cs=1; fi
  fi
  if [ "$has_cs" -eq 1 ]; then
    info "[ok] .codesign section present (tamper-evidence only; NOT validity, NOT publisher identity)"
  elif [ "$REQUIRE_SIGNATURE" -eq 1 ]; then
    die "$WORKER_REL has no .codesign section; the kernel will refuse to execute it"
  else
    warn "$WORKER_REL has no .codesign section (or readelf is missing); the kernel will refuse to execute it (EACCES/126)"
  fi

  local doc
  for doc in README.md LICENSE NOTICE MODIFICATIONS.md; do
    [ -f "$PAYLOAD/$doc" ] || warn "payload is missing $doc"
  done

  if [ -z "$VERSION" ] && [ -f "$PAYLOAD/VERSION" ]; then VERSION="$(tr -d ' \r\n' < "$PAYLOAD/VERSION")"; fi
  if [ -z "$VERSION" ]; then VERSION="$(basename "$PAYLOAD" | sed -n 's/^libreoffice-ohos-//p')"; fi
  [ -n "$VERSION" ] || die "cannot determine version; pass --version"
  validate_version "$VERSION"
  info "[ok] version: $VERSION"
}

write_wrapper() {
  local path="$1" root="$2" worker="$3" program_rel="$4"
  # root is whitelist-validated; worker is one of two fixed literals.
  if [ "$DRY_RUN" -eq 1 ]; then info "[dry-run] would write wrapper $path"; return 0; fi
  local tmpf="$path.tmp.$$"
  cat > "$tmpf" <<WRAP
#!/bin/sh
$WRAPPER_MARK
# Generated by install.sh. Sets the loader path the worker needs (it has no RPATH)
# and supplies --program-directory when the caller omitted it.
ROOT="$root"
WORKER="$worker"
PROGRAM="$root/$program_rel"
export LD_LIBRARY_PATH="\$PROGRAM\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
has_pd=0
for a in "\$@"; do
  [ "\$a" = "--program-directory" ] && has_pd=1
done
if [ "\$has_pd" -eq 0 ]; then
  exec "\$ROOT/\$WORKER" --program-directory "\$PROGRAM" "\$@"
else
  exec "\$ROOT/\$WORKER" "\$@"
fi
WRAP
  chmod 755 "$tmpf"
  mv -f "$tmpf" "$path"
}

# ---------------------------------------------------------------------------
# install
# ---------------------------------------------------------------------------
# Read-only preflight: resolve every conflict BEFORE the first write.
preflight_conflicts() {
  # (S1) foreign launcher: reject before touching PREFIX (no half-installed state)
  if [ -e "$BIN_DIR/dsoffice" ] || [ -L "$BIN_DIR/dsoffice" ]; then
    if [ -f "$BIN_DIR/dsoffice" ] && head -n 2 "$BIN_DIR/dsoffice" 2>/dev/null | grep -qF "$WRAPPER_MARK"; then
      :
    elif [ "$FORCE" -eq 1 ]; then
      :
    else
      die "$BIN_DIR/dsoffice exists and is not our wrapper; move it away or use --force (nothing was installed)"
    fi
  fi
  # (S2) 'current' must be a symlink; a real directory produces a silent broken install
  if [ -e "$PREFIX/current" ] && [ ! -L "$PREFIX/current" ]; then
    die "$PREFIX/current exists and is not a symlink; refusing to install into a broken prefix (nothing was installed)"
  fi
}

do_install() {
  check_prefix_safe
  preflight_conflicts
  check_arch
  check_context
  check_fonts
  resolve_payload
  payload_checks

  local target="$PREFIX/$VERSION"
  validate_version "$VERSION"
  [ "$(dirname "$target")" = "$PREFIX" ] || die "internal error: target is not a direct child of prefix"
  if [ -L "$target" ]; then die "target exists and is a symlink; refusing to replace: $target"; fi
  if [ -e "$target" ] && [ "$FORCE" -ne 1 ]; then
    die "$target already exists; re-run with --force to replace it"
  fi

  if [ "$DRY_RUN" -eq 0 ]; then
    mkdir -p "$PREFIX" || die "cannot create $PREFIX"
    if [ -L "$PREFIX" ]; then die "$PREFIX became a symlink; refusing"; fi
    printf 'libreoffice-ohos-installer v2\n' > "$PREFIX/.install-root"
    local tmp; tmp="$(mktemp -d "$PREFIX/.install.XXXXXX")" || die "mktemp failed under $PREFIX"
    if ! cp -a "$PAYLOAD/." "$tmp/"; then rm -rf "$tmp"; die "copy failed"; fi
    chmod +x "$tmp/$WORKER_REL" 2>/dev/null || true

    local old=""
    if [ -e "$target" ]; then
      # target is a real dir (checked above); move it aside, then swap in.
      [ -f "$target/.install-info" ] || [ "$FORCE" -eq 1 ] || { rm -rf "$tmp"; die "$target was not installed by this script (no .install-info)"; }
      old="$PREFIX/.old.$(date +%s).$$"
      mv "$target" "$old" || { rm -rf "$tmp"; die "cannot move existing $target aside"; }
    fi
    if ! mv "$tmp" "$target"; then
      [ -n "$old" ] && mv "$old" "$target" 2>/dev/null || true
      rm -rf "$tmp"
      die "failed to install into $target"
    fi
    # NOTE: the old version is NOT deleted yet (D7). It is removed only after the
    # wrapper has been written and verified, so a late failure cannot leave the
    # machine without a working version.

    local sh; sh="$(sha256sum "$target/$WORKER_REL" 2>/dev/null | cut -d' ' -f1)"
    {
      printf 'version=%s\n' "$VERSION"
      printf 'installed_at=%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || echo unknown)"
      printf 'prefix=%s\n' "$PREFIX"
      printf 'worker=%s\n' "$WORKER_REL"
      printf 'sha256_worker=%s\n' "$sh"
    } > "$target/.install-info"

    mkdir -p "$BIN_DIR" || die "cannot create $BIN_DIR"
    rm -f "$BIN_DIR/dsoffice" 2>/dev/null || true   # failure here is handled by the rollback below
    prev_current="$(readlink "$PREFIX/current" 2>/dev/null || true)"
    # wrapper pins the concrete version path, so it never dangles while 'current' moves
    if ! write_wrapper "$BIN_DIR/dsoffice" "$PREFIX/$VERSION" "$WORKER_REL" "$RES_REL"; then
      rm -f "$BIN_DIR/dsoffice" 2>/dev/null || true
      rm -rf "$target"
      if [ -n "$old" ] && [ -d "$old" ]; then mv "$old" "$target"; fi
      die "failed to write launcher; previous version restored"
    fi
    if ! { [ -x "$BIN_DIR/dsoffice" ] && head -n 2 "$BIN_DIR/dsoffice" 2>/dev/null | grep -qF "$WRAPPER_MARK" \
           && [ -x "$target/$WORKER_REL" ]; }; then
      rm -f "$BIN_DIR/dsoffice" 2>/dev/null || true
      rm -rf "$target"
      if [ -n "$old" ] && [ -d "$old" ]; then mv "$old" "$target"; fi
      die "launcher verification failed; previous version restored"
    fi

    ln -sfn "$VERSION" "$PREFIX/.current.new.$$"
    if ! mv -f "$PREFIX/.current.new.$$" "$PREFIX/current"; then
      if [ -n "$prev_current" ]; then ln -sfn "$prev_current" "$PREFIX/current"; else rm -f "$PREFIX/current"; fi
      rm -f "$BIN_DIR/dsoffice" 2>/dev/null || true
      rm -rf "$target"
      if [ -n "$old" ] && [ -d "$old" ]; then mv "$old" "$target"; fi
      die "failed to switch 'current'; previous version restored"
    fi
    # all steps succeeded -> now it is safe to drop the previous copy
    [ -n "$old" ] && rm -rf "$old"
  else
    info "[dry-run] would install $PAYLOAD -> $target"
    info "[dry-run] would write wrapper $BIN_DIR/dsoffice (worker $WORKER_REL, program $RES_REL)"
  fi

  info ""
  info "installed: $PREFIX/current (version $VERSION, worker $WORKER_REL)"
  case ":${PATH}:" in
    *":${BIN_DIR}:"*) : ;;
    *) warn "$BIN_DIR is not in PATH; add: export PATH=\"$BIN_DIR:\$PATH\"" ;;
  esac
  info ""
  info "Self-test (system terminal hishell only; there is NO --version flag):"
  info "  cat /proc/self/attr/current            # expect u:r:hishell_hap:s0"
  info "  readelf -SW $PREFIX/current/$WORKER_REL | grep -i codesign   # must be present"
  info "  dsoffice --operation convert --input-path /abs/in.docx --output-path /abs/out.pdf \\"
  info "           --profile-directory /abs/new-profile --format pdf \\"
  info "           --max-output-bytes 134217728 --max-image-resolution 144"
  info "  (note: all paths must be absolute; a real DOCX to PDF conversion is verified on device as of 2026-11-28)"
  info ""
  info "Uninstall: $0 --uninstall [--purge]"
}

# ---------------------------------------------------------------------------
# uninstall (hardened)
# ---------------------------------------------------------------------------
do_uninstall() {
  check_prefix_safe
  # validate a caller-supplied version BEFORE any filesystem action, even if the prefix is absent
  [ -z "$VERSION" ] || validate_version "$VERSION"
  [ -d "$PREFIX" ] || { info "nothing to remove: $PREFIX does not exist"; return 0; }

  local resolved
  resolved="$(readlink -f "$PREFIX" 2>/dev/null || true)"
  [ -n "$resolved" ] && [ -d "$resolved" ] || die "cannot resolve prefix: $PREFIX"
  case "$resolved" in
    "$HOME"/*) : ;;
    *) die "refusing to uninstall outside \$HOME: $resolved" ;;
  esac
  case "$(basename "$resolved")" in
    libreoffice-ohos|libreoffice-ohos-tmp) : ;;
    *) [ -f "$resolved/.install-root" ] || die "refusing to uninstall '$resolved' (unexpected prefix name and no .install-root marker)" ;;
  esac

  local target=""
  if [ -n "$VERSION" ]; then
    validate_version "$VERSION"
    target="$resolved/$VERSION"
    [ -e "$target" ] || die "version not installed: $target"
  elif [ -L "$resolved/current" ]; then
    target="$(readlink -f "$resolved/current" 2>/dev/null || true)"
  fi

  if [ -n "$target" ]; then
    # must be a direct, real child of the resolved prefix
    [ "$(dirname "$target")" = "$resolved" ] || die "refusing to remove '$target': not a direct child of $resolved"
    [ -L "$target" ] && die "refusing to remove symlink '$target'"
    [ -d "$target" ] || die "not a directory: $target"
    if [ ! -f "$target/.install-info" ] && [ "$FORCE" -ne 1 ]; then
      die "$target was not installed by this script (no .install-info); use --force to remove anyway"
    fi
    info "removing $target"
    run rm -rf -- "$target"
  fi

  if [ -e "$BIN_DIR/dsoffice" ] || [ -L "$BIN_DIR/dsoffice" ]; then
    if [ -L "$BIN_DIR/dsoffice" ]; then
      local lp; lp="$(readlink "$BIN_DIR/dsoffice" 2>/dev/null || true)"
      case "$lp" in
        "$resolved"/*) info "removing symlink $BIN_DIR/dsoffice"; run rm -f -- "$BIN_DIR/dsoffice" ;;
        *) warn "$BIN_DIR/dsoffice points elsewhere ($lp); left untouched" ;;
      esac
    elif [ -f "$BIN_DIR/dsoffice" ] && head -n 2 "$BIN_DIR/dsoffice" 2>/dev/null | grep -qF "$WRAPPER_MARK"; then
      info "removing wrapper $BIN_DIR/dsoffice"; run rm -f -- "$BIN_DIR/dsoffice"
    else
      warn "$BIN_DIR/dsoffice is not our wrapper; left untouched"
    fi
  fi

  if [ -L "$resolved/current" ]; then
    local cp; cp="$(readlink -f "$resolved/current" 2>/dev/null || true)"
    if [ -z "$cp" ] || [ ! -d "$cp" ]; then run rm -f -- "$resolved/current"; fi
  fi
  if [ -f "$resolved/.install-root" ]; then run rm -f -- "$resolved/.install-root"; fi
  if [ -d "$resolved" ] && [ -z "$(find "$resolved" -mindepth 1 -maxdepth 1 ! -name current 2>/dev/null | head -n 1)" ]; then
    info "removing empty $resolved"; run rmdir "$resolved" 2>/dev/null || true
  fi

  if [ "$PURGE" -eq 1 ]; then
    info "purging state/cache: $STATE_DIR $CACHE_DIR"
    run rm -rf -- "$STATE_DIR" "$CACHE_DIR"
  else
    info "kept state/cache (use --purge to remove): $STATE_DIR $CACHE_DIR"
  fi
  info "uninstall complete"
}

if [ "$UNINSTALL" -eq 1 ]; then do_uninstall; else do_install; fi
