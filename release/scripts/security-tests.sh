#!/usr/bin/env bash
# security-tests.sh — isolation/negative tests for install.sh, verify-release.sh,
# package-release.sh. License: MIT.
#
# Safety: runs only inside a throwaway HOME under $HOME/tmp; creates sentinel files;
# never installs a release, never touches real user data, never needs root.
#
# Usage: scripts/security-tests.sh
# Exit: 0 = all pass, 1 = at least one failure (details printed).
set -uo pipefail
R="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d "${HOME}/tmp/lo-ohos-sectest.XXXXXX")" || { echo "mktemp failed"; exit 2; }
H="$T/home"; mkdir -p "$H/Documents" "$H/tmp"; export TMPDIR="$H/tmp"
echo "SENTINEL" > "$H/Documents/SENTINEL"
PASS=0; FAIL=0
ok(){ PASS=$((PASS+1)); printf '  PASS  %s\n' "$1"; }
no(){ FAIL=$((FAIL+1)); printf '  FAIL  %s\n' "$1"; }
cleanup(){ return 0; }
trap cleanup EXIT

# fixture worker: a real aarch64 ELF. Prefer one that already carries .codesign.
FX=""
if command -v readelf >/dev/null 2>&1; then
  for c in sha256sum env xz; do
    p="$(command -v "$c" 2>/dev/null || true)"
    [ -n "$p" ] || continue
    if readelf -SW "$p" 2>/dev/null | awk '{if($2==".codesign")f=1} END{exit(f?0:1)}'; then FX="$p"; break; fi
  done
fi
SIGNED=0; [ -n "$FX" ] && SIGNED=1
if [ -z "$FX" ]; then FX="$(command -v true || command -v sh)"; fi
echo "fixture: $FX (signed-section present: $SIGNED)"
SIGN_ARGS=(); [ "$SIGNED" -eq 0 ] && SIGN_ARGS=(--allow-unsigned)

mkstg(){ local d="$1"; mkdir -p "$d/bin" "$d/program/program"
  cp "$FX" "$d/bin/libreoffice-kit"; chmod +x "$d/bin/libreoffice-kit"
  printf 'x\n' > "$d/program/program/r.rdb"
  cp "$R/README.md" "$R/LICENSE" "$R/NOTICE" "$R/MODIFICATIONS.md" "$d/"
  printf '1.0.0-r1\n' > "$d/VERSION"; }
mktar(){ local stg="$1" out="$2" name; name="$(basename "$stg")"; ( cd "$(dirname "$stg")" && tar -czf "$out" "$name" ); }

echo '--- A: uninstall must reject ../ version traversal (sentinel protected) ---'
mkdir -p "$H/libreoffice-ohos/1.0.0-r1"; touch "$H/libreoffice-ohos/1.0.0-r1/.install-info"
HOME="$H" "$R/install.sh" --uninstall --prefix "$H/libreoffice-ohos" --version "../../Documents" >/dev/null 2>"$T/a.err"; rc=$?
[ $rc -ne 0 ] && [ "$(cat "$H/Documents/SENTINEL")" = SENTINEL ] && ok "traversal rejected: $(tail -1 "$T/a.err")" || no "traversal rc=$rc"
HOME="$H" "$R/install.sh" --uninstall --prefix "$H/libreoffice-ohos" --version "1.0.0-r1" >/dev/null 2>"$T/a2.err"
[ $? -eq 0 ] && ok "legitimate uninstall path works" || no "legit uninstall: $(tail -1 "$T/a2.err")"

echo '--- B: prefix/bin-dir shell-metachar injection must be rejected ---'
for p in "$H/lo;touch $T/pwn1" "$H/lo\$(touch $T/pwn2)" "$H/lo\`touch $T/pwn3\`"; do
  HOME="$H" "$R/install.sh" --uninstall --prefix "$p" >/dev/null 2>&1 && no "accepted prefix: $p" || ok "rejected prefix ${p##*/}"
done
[ ! -e "$T/pwn1" ] && [ ! -e "$T/pwn2" ] && [ ! -e "$T/pwn3" ] && ok "no injection artifact" || no "injection artifact"

echo '--- C: unsafe archives must be rejected before extraction ---'
python3 - "$T" <<'PY'
import tarfile, io, sys
T=sys.argv[1]
def add(tf,n,d=b"x"):
    ti=tarfile.TarInfo(n); ti.size=len(d); tf.addfile(ti, io.BytesIO(d))
with tarfile.open(f"{T}/dv.tar.gz","w:gz") as tf: add(tf,"p/../../escaped.txt")
with tarfile.open(f"{T}/sl.tar.gz","w:gz") as tf:
    add(tf,"p/ok"); ti=tarfile.TarInfo("p/evil"); ti.type=tarfile.SYMTYPE; ti.linkname="/etc/passwd"; tf.addfile(ti)
with tarfile.open(f"{T}/ab.tar.gz","w:gz") as tf:
    ti=tarfile.TarInfo("/abs.txt"); ti.size=1; tf.addfile(ti, io.BytesIO(b"x"))
PY
for f in dv sl ab; do
  mkdir -p "$T/$f"; cp "$T/$f.tar.gz" "$T/$f/"; ( cd "$T/$f" && sha256sum -b "$f.tar.gz" > SHA256SUMS )
  HOME="$H" "$R/install.sh" --from "$T/$f/$f.tar.gz" --prefix "$H/libreoffice-ohos" --bin-dir "$H/bin" >/dev/null 2>"$T/$f.err"; rc=$?
  [ $rc -ne 0 ] && ok "$f rejected" || no "$f accepted"
done
{ [ ! -e "$T/escaped.txt" ] && [ ! -e "$H/escaped.txt" ]; } && ok "nothing escaped the extract dir" || no "traversal escape"

echo '--- D: checksum gates + good install ---'
mkstg "$T/stg"; mkdir -p "$T/e"; mktar "$T/stg" "$T/e/good.tar.gz"
HOME="$H" "$R/install.sh" --from "$T/e/good.tar.gz" --prefix "$H/lo" --bin-dir "$H/bin" >/dev/null 2>&1 && no "accepted without SHA256SUMS" || ok "missing SHA256SUMS rejected"
( cd "$T/e" && printf '%064d  *good.tar.gz\n' 0 > SHA256SUMS )
HOME="$H" "$R/install.sh" --from "$T/e/good.tar.gz" --prefix "$H/lo" --bin-dir "$H/bin" >/dev/null 2>"$T/d2.err"; rc=$?
[ $rc -ne 0 ] && grep -q mismatch "$T/d2.err" && ok "wrong hash rejected" || no "wrong hash rc=$rc"
( cd "$T/e" && sha256sum -b good.tar.gz > SHA256SUMS )
HOME="$H" "$R/install.sh" --from "$T/e/good.tar.gz" --prefix "$H/lo" --bin-dir "$H/bin" >/dev/null 2>"$T/d3.err"
[ $? -eq 0 ] && [ -x "$H/bin/dsoffice" ] && ok "verified tarball installs" || no "good install: $(tail -1 "$T/d3.err")"
grep -q 'WORKER="bin/libreoffice-kit"' "$H/bin/dsoffice" && ok "wrapper uses the detected worker relative path" || no "wrapper worker path mismatch"

echo '--- E: --force must not follow a symlinked version target ---'
mkdir -p "$H/keep"; echo KEEP > "$H/keep/FILE"; ln -sfn "$H/keep" "$H/lo/9.9.9-r1"
HOME="$H" "$R/install.sh" --from "$T/e/good.tar.gz" --prefix "$H/lo" --version 9.9.9-r1 --bin-dir "$H/bin" --force >/dev/null 2>"$T/e.err"; rc=$?
[ $rc -ne 0 ] && [ "$(cat "$H/keep/FILE")" = KEEP ] && ok "symlink target refused" || no "symlink replacement rc=$rc"

echo '--- F: install --version traversal rejected ---'
HOME="$H" "$R/install.sh" --from "$T/e/good.tar.gz" --prefix "$H/lo" --version "../../Documents" >/dev/null 2>&1 && no "install traversal accepted" || ok "install traversal rejected"

echo '--- G: hardened uninstall, sentinel intact ---'
HOME="$H" "$R/install.sh" --uninstall --prefix "$H/lo" --bin-dir "$H/bin" >/dev/null 2>"$T/g.err"; rc=$?
{ [ $rc -eq 0 ] && [ ! -e "$H/bin/dsoffice" ] && [ "$(cat "$H/Documents/SENTINEL")" = SENTINEL ]; } && ok "uninstall clean" || no "uninstall rc=$rc: $(tail -1 "$T/g.err")"

echo '--- H: verify-release must fail without readelf unless explicitly allowed ---'
mkdir -p "$T/minbin"
for c in bash env awk sed grep find wc tr od head tail sha256sum readlink dirname basename mktemp rm tar cat sort cut mkdir date ls; do
  p="$(command -v "$c" 2>/dev/null)" && ln -sf "$p" "$T/minbin/$c"
done
PATH="$T/minbin" "$R/scripts/verify-release.sh" "$T/stg" "${SIGN_ARGS[@]}" >"$T/h1.out" 2>&1; rc=$?
[ $rc -ne 0 ] && grep -q 'readelf missing' "$T/h1.out" && ok "readelf missing = FAIL" || no "rc=$rc"
PATH="$T/minbin" "$R/scripts/verify-release.sh" "$T/stg" "${SIGN_ARGS[@]}" --allow-missing-readelf >/dev/null 2>&1
[ $? -eq 0 ] && ok "explicit degradation works" || no "--allow-missing-readelf rc=$?"

echo '--- I: tarball checksum/archive gates in verify-release ---'
python3 - "$T" <<'PY'
import tarfile, io, sys
T=sys.argv[1]
with tarfile.open(f"{T}/bad.tar.gz","w:gz") as tf:
    ti=tarfile.TarInfo("p/../../x"); ti.size=1; tf.addfile(ti, io.BytesIO(b"x"))
PY
mkdir -p "$T/i1"; cp "$T/bad.tar.gz" "$T/i1/"; ( cd "$T/i1" && sha256sum -b bad.tar.gz > SHA256SUMS )
"$R/scripts/verify-release.sh" "$T/i1/bad.tar.gz" "${SIGN_ARGS[@]}" >/dev/null 2>&1 && no "malicious tar accepted" || ok "malicious tar rejected"
mkdir -p "$T/i2"; cp "$T/e/good.tar.gz" "$T/i2/"
"$R/scripts/verify-release.sh" "$T/i2/good.tar.gz" "${SIGN_ARGS[@]}" >/dev/null 2>&1 && no "tar without sums accepted" || ok "tar without sums rejected"
mkdir -p "$T/i3"; cp "$T/e/good.tar.gz" "$T/i3/"; printf '%064d  *other.tar.xz\n' 0 > "$T/i3/SHA256SUMS"
"$R/scripts/verify-release.sh" "$T/i3/good.tar.gz" "${SIGN_ARGS[@]}" >/dev/null 2>&1 && no "sums without tarball entry accepted" || ok "sums lacking tarball entry rejected"

echo '--- J: package-release with relative --out from another cwd ---'
mkdir -p "$T/work" "$T/hbin"
for c in bash env awk sed grep find wc tr od head tail sha256sum readlink dirname basename mktemp rm tar xz cat sort cut mkdir date ls mv cp chmod stat python3; do
  p="$(command -v "$c" 2>/dev/null)" && ln -sf "$p" "$T/hbin/$c"
done
p="$(command -v readelf 2>/dev/null || true)"; [ -n "$p" ] && ln -sf "$p" "$T/hbin/readelf"
# fixture J 用的是合成 staging（签名段来自系统二进制，不是我们的签名件），且受限 PATH 里没有 python3；
# 本项只测 relative --out + SHA256SUMS 生成，故显式 --allow-unsigned 跳过 self-sign.py --verify。
( cd "$T/work" && PATH="$T/hbin" "$R/scripts/package-release.sh" --staging "$T/stg" --version 1.0.0-r1 --out rel-dist --source-dir "$R" --allow-unsigned "${SIGN_ARGS[@]}" >"$T/j.out" 2>&1 )
rc=$?
{ [ $rc -eq 0 ] && [ -f "$T/work/rel-dist/libreoffice-ohos-cli-1.0.0-r1-aarch64-ohos.tar.xz" ] && ( cd "$T/work/rel-dist" && sha256sum -c SHA256SUMS >/dev/null 2>&1 ); } \
  && ok "relative --out packed + checksums verify" || no "package rc=$rc: $(tail -3 "$T/j.out")"

echo '--- K: hardlink archive must be rejected (type column not trusted) ---'
python3 - "$T" <<'PY'
import tarfile, io, sys
T=sys.argv[1]
with tarfile.open(f"{T}/hard.tar.gz","w:gz") as tf:
    ti=tarfile.TarInfo("p/ok.txt"); ti.size=2; tf.addfile(ti, io.BytesIO(b"ok"))
    ln=tarfile.TarInfo("p/link.txt"); ln.type=tarfile.LNKTYPE; ln.linkname="p/ok.txt"; tf.addfile(ln)
PY
mkdir -p "$T/k"; cp "$T/hard.tar.gz" "$T/k/"; ( cd "$T/k" && sha256sum -b hard.tar.gz > SHA256SUMS )
HOME="$H" "$R/install.sh" --from "$T/k/hard.tar.gz" --prefix "$H/lo" --bin-dir "$H/bin" >/dev/null 2>"$T/k.err"; rc=$?
[ $rc -ne 0 ] && ok "hardlink archive rejected: $(tail -1 "$T/k.err")" || no "hardlink archive accepted"

echo '--- L: device-file archive must be rejected ---'
python3 - "$T" <<'PY'
import tarfile, io, sys
T=sys.argv[1]
with tarfile.open(f"{T}/dev.tar.gz","w:gz") as tf:
    ti=tarfile.TarInfo("p/ok.txt"); ti.size=2; tf.addfile(ti, io.BytesIO(b"ok"))
    dv=tarfile.TarInfo("p/console"); dv.type=tarfile.CHRTYPE; dv.devmajor=5; dv.devminor=1; tf.addfile(dv)
PY
mkdir -p "$T/l"; cp "$T/dev.tar.gz" "$T/l/"; ( cd "$T/l" && sha256sum -b dev.tar.gz > SHA256SUMS )
HOME="$H" "$R/install.sh" --from "$T/l/dev.tar.gz" --prefix "$H/lo" --bin-dir "$H/bin" >/dev/null 2>"$T/l.err"; rc=$?
[ $rc -ne 0 ] && ok "device-file archive rejected: $(tail -1 "$T/l.err")" || no "device-file archive accepted"

echo '--- M: --version with shell metachar must be rejected ---'
HOME="$H" "$R/install.sh" --from "$T/e/good.tar.gz" --prefix "$H/lo" --version "1.0.0;id" >/dev/null 2>&1 && no "version ';' accepted" || ok "version ';' rejected"

echo '--- N: duplicate/conflicting SHA256SUMS entries must be rejected ---'
mkdir -p "$T/n"; cp "$T/e/good.tar.gz" "$T/n/"
( cd "$T/n" && h=$(sha256sum good.tar.gz | cut -d' ' -f1); { printf '%s  *good.tar.gz\n' "$h"; printf '%064d  *good.tar.gz\n' 0; } > SHA256SUMS )
HOME="$H" "$R/install.sh" --from "$T/n/good.tar.gz" --prefix "$H/lo" --bin-dir "$H/bin" >/dev/null 2>"$T/n.err"; rc=$?
[ $rc -ne 0 ] && ok "duplicate sums rejected: $(tail -1 "$T/n.err")" || no "duplicate sums accepted"

echo '--- O: wrong-arch (x86_64) worker must FAIL verification ---'
mkdir -p "$T/arch/bin" "$T/arch/program/program"
cp "$FX" "$T/arch/bin/libreoffice-kit"
python3 - "$T/arch/bin/libreoffice-kit" <<'PY'
import sys
p=sys.argv[1]; b=bytearray(open(p,'rb').read()); b[18]=0x3e; b[19]=0x00; open(p,'wb').write(b)
PY
chmod +x "$T/arch/bin/libreoffice-kit"; printf 'x\n' > "$T/arch/program/program/r.rdb"
cp "$R/README.md" "$R/LICENSE" "$R/NOTICE" "$R/MODIFICATIONS.md" "$T/arch/"; echo '1.0.0-r1' > "$T/arch/VERSION"
"$R/scripts/verify-release.sh" "$T/arch" "${SIGN_ARGS[@]}" --allow-missing-readelf >"$T/o.out" 2>&1; rc=$?
[ $rc -ne 0 ] && grep -q 'not AArch64' "$T/o.out" && ok "x86_64 worker fails arch check" || no "wrong arch rc=$rc"

echo '--- P: unsigned worker fails by default, passes only with --allow-unsigned ---'
mkdir -p "$T/uns/bin" "$T/uns/program/program"
cp "$FX" "$T/uns/bin/libreoffice-kit"
python3 - "$T/uns/bin/libreoffice-kit" <<'PY'
import sys
p=sys.argv[1]; b=open(p,'rb').read().replace(b".codesign", b".codesigx", 1); open(p,'wb').write(b)
PY
chmod +x "$T/uns/bin/libreoffice-kit"; printf 'x\n' > "$T/uns/program/program/r.rdb"
cp "$R/README.md" "$R/LICENSE" "$R/NOTICE" "$R/MODIFICATIONS.md" "$T/uns/"; echo '1.0.0-r1' > "$T/uns/VERSION"
"$R/scripts/verify-release.sh" "$T/uns" >/dev/null 2>&1 && no "unsigned accepted by default" || ok "unsigned fails by default"
"$R/scripts/verify-release.sh" "$T/uns" --allow-unsigned >/dev/null 2>&1 && ok "unsigned allowed with explicit flag" || no "--allow-unsigned did not pass"

echo '--- Q: foreign launcher must be rejected before any write ---'
mkdir -p "$H/qbin"; echo FOREIGN > "$H/qbin/dsoffice"
HOME="$H" "$R/install.sh" --from "$T/e/good.tar.gz" --prefix "$H/qlo" --bin-dir "$H/qbin" >/dev/null 2>"$T/q1.err"; rc=$?
[ $rc -ne 0 ] && [ ! -e "$H/qlo" ] && ok "foreign launcher rejected, no prefix created" || no "foreign launcher rc=$rc prefix=$([ -e "$H/qlo" ] && echo created)"
HOME="$H" "$R/install.sh" --from "$T/e/good.tar.gz" --prefix "$H/qlo" --bin-dir "$H/qbin" --force >/dev/null 2>"$T/q2.err"
[ $? -eq 0 ] && grep -qF 'libreoffice-ohos-wrapper' "$H/qbin/dsoffice" && ok "--force replaces foreign launcher" || no "--force replace failed"

echo '--- R: real directory at <prefix>/current must be rejected (S2) ---'
mkdir -p "$H/rlo/current"
HOME="$H" "$R/install.sh" --from "$T/e/good.tar.gz" --prefix "$H/rlo" --bin-dir "$H/rbin" >/dev/null 2>"$T/r.err"; rc=$?
[ $rc -ne 0 ] && grep -q 'not a symlink' "$T/r.err" && ok "real current/ rejected explicitly" || no "real current/ rc=$rc"
rm -rf "$H/rlo"

echo '--- S: late launcher failure must roll back and keep the old version (D7) ---'
HOME="$H" "$R/install.sh" --from "$T/e/good.tar.gz" --prefix "$H/lo" --bin-dir "$H/sbin" >/dev/null 2>"$T/s1.err"
[ $? -eq 0 ] && ok "baseline install for rollback test" || no "baseline install: $(tail -1 "$T/s1.err")"
# simulate a launcher-write failure: make <bin>/dsoffice a directory so the final
# launcher verification fails after the new version has been moved into place
rm -f "$H/sbin/dsoffice"; mkdir -p "$H/sbin/dsoffice"
HOME="$H" "$R/install.sh" --from "$T/e/good.tar.gz" --prefix "$H/lo" --bin-dir "$H/sbin" --force >/dev/null 2>"$T/s2.err"; rc=$?
rm -rf "$H/sbin/dsoffice"
[ $rc -ne 0 ] && [ -x "$H/lo/1.0.0-r1/bin/libreoffice-kit" ] && grep -q 'restored' "$T/s2.err" && ok "late failure rolled back, old version intact" || no "rollback rc=$rc: $(tail -1 "$T/s2.err")"

echo '--- U: uninstall must not delete a foreign launcher symlink target ---'
echo KEEP > "$H/bin-sentinel"
rm -f "$H/sbin/dsoffice"; ln -sfn "$H/bin-sentinel" "$H/sbin/dsoffice"
HOME="$H" "$R/install.sh" --uninstall --prefix "$H/lo" --bin-dir "$H/sbin" >/dev/null 2>"$T/u.err"; rc=$?
[ $rc -eq 0 ] && [ -f "$H/bin-sentinel" ] && grep -q 'left untouched' "$T/u.err" && ok "foreign symlink left untouched, sentinel intact" || no "foreign symlink handling rc=$rc"

echo
echo "RESULT: $PASS passed, $FAIL failed  (workspace: $T)"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
