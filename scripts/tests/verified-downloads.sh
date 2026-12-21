#!/bin/bash
# Verify the checksum handling of the build downloads (scripts/image/
# install-jdk.sh and install-mailpit.sh) without network access and without
# docker: a mock wget on a private PATH serves fixture API responses and a
# fixture archive, and a mock uname reports x86_64 on every host.
#
# Covered for both scripts:
#   (a) correct checksum -> installed, exit 0
#   (b) wrong checksum   -> non-zero, "checksum mismatch", nothing extracted
#   (c) no checksum      -> non-zero with a clear message
# plus Mailpit-only:
#   (d) the amd64 digest is chosen although arm64 and windows assets are
#       listed before it, in compact JSON
#   (e) a token file is used but the token never appears in stdout/stderr or
#       in the mock's recorded argv
#
# Runs on macOS too: a sha256sum shim based on `shasum -a 256` is put on the
# private PATH when the host has no coreutils sha256sum, and the scripts avoid
# GNU-only sed features (see the awk-based JSON parsing there).
set -u

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
jdk_script="$repo_root/scripts/image/install-jdk.sh"
mailpit_script="$repo_root/scripts/image/install-mailpit.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "OK: $*"; }

[ -f "$jdk_script" ] || fail "missing $jdk_script"
[ -f "$mailpit_script" ] || fail "missing $mailpit_script"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# --- Mocks on a private PATH ---------------------------------------------------
bin="$work/bin"
mkdir -p "$bin"

# Mock uname: report x86_64 on every host (macOS arm64 included) so the tests
# exercise the amd64 code path deterministically.
cat > "$bin/uname" <<'EOF'
#!/bin/bash
echo x86_64
EOF

# Mock wget: records every invocation in $WGET_ARGV_LOG and serves the
# fixtures the test wrote to $MOCK_ADOPTIUM_JSON / $MOCK_GITHUB_JSON /
# $MOCK_ARCHIVE. Handles "-qO-", "-O FILE" and "-O -".
cat > "$bin/wget" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "$WGET_ARGV_LOG"
# If the caller pointed WGETRC at a private file, prove the token reached
# wget through that file (and record only a marker, never the token itself).
# Like the real wget, refuse a WGETRC that is not a regular file (/dev/null in a build).
if [ -n "${WGETRC:-}" ] && [ ! -f "$WGETRC" ]; then echo "wget: bad WGETRC $WGETRC" >&2; exit 1; fi
if [ -n "${WGETRC:-}" ]; then
  if grep -q '^header = Authorization: Bearer ' "$WGETRC"; then
    echo "wgetrc-header" >> "$WGET_ARGV_LOG"
  fi
fi
url=""
out=""
while [ $# -gt 0 ]; do
  case "$1" in
    -qO-)
      out=stdout
      shift
      ;;
    -O)
      if [ "${2:-}" = "-" ]; then out=stdout; else out="$2"; fi
      shift 2
      ;;
    --progress=*|--tries=*|--waitretry=*|--timeout=*)
      shift
      ;;
    *)
      url="$1"
      shift
      ;;
  esac
done
case "$url" in
  https://api.adoptium.net/*) cat "$MOCK_ADOPTIUM_JSON" ;;
  https://api.github.com/*) cat "$MOCK_GITHUB_JSON" ;;
  *)
    [ -n "$out" ] || { echo "mock wget: no output target given" >&2; exit 1; }
    [ "$out" != stdout ] || { echo "mock wget: archive download must use -O FILE" >&2; exit 1; }
    cp "$MOCK_ARCHIVE" "$out"
    ;;
esac
EOF

# sha256sum shim for hosts without coreutils (macOS): supports exactly what
# the install scripts use, "sha256sum --status -c -" with "checksum  file"
# lines on stdin. Only created when the real sha256sum is missing.
if ! command -v sha256sum >/dev/null 2>&1; then
  cat > "$bin/sha256sum" <<'EOF'
#!/bin/bash
status_only=0
check=0
while [ $# -gt 0 ]; do
  case "$1" in
    --status) status_only=1 ;;
    -c) check=1 ;;
  esac
  shift
done
[ "$check" = 1 ] || { echo "sha256sum shim: only -c is supported" >&2; exit 2; }
rc=0
while IFS= read -r line; do
  [ -n "$line" ] || continue
  expected="${line%% *}"
  file="${line#*  }"
  actual="$(shasum -a 256 "$file" | awk '{print $1}')"
  if [ "$expected" != "$actual" ]; then
    rc=1
    [ "$status_only" = 1 ] || echo "$file: FAILED"
  elif [ "$status_only" = 0 ]; then
    echo "$file: OK"
  fi
done
exit "$rc"
EOF
fi

chmod +x "$bin/uname" "$bin/wget"
[ -f "$bin/sha256sum" ] && chmod +x "$bin/sha256sum"

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

# --- Fixtures --------------------------------------------------------------------
# A small real tar.gz standing in for the JDK archive.
mkdir -p "$work/jdk-src/jdk-21.0.5+6"
echo "OPENJDK BUILD FAKE" > "$work/jdk-src/jdk-21.0.5+6/RELEASE"
tar -czf "$work/jdk.tar.gz" -C "$work/jdk-src" "jdk-21.0.5+6"
jdk_sum="$(sha256_of "$work/jdk.tar.gz")"

# A small real tar.gz standing in for the Mailpit archive (member "mailpit",
# executable so the scripts' final "test -x" passes).
mkdir -p "$work/mp-src"
printf '#!/bin/sh\necho mailpit-fake\n' > "$work/mp-src/mailpit"
chmod 755 "$work/mp-src/mailpit"
tar -czf "$work/mailpit.tar.gz" -C "$work/mp-src" mailpit
mp_sum="$(sha256_of "$work/mailpit.tar.gz")"

jdk_link="https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.5%2B6/OpenJDK21U-jdk_x64_linux_hotspot_21.0.5_6.tar.gz"
mp_url="https://github.com/axllent/mailpit/releases/download/v1.27.0/mailpit-linux-amd64.tar.gz"

# Adoptium API response, pretty-printed like the real API, with decoy
# "*_link" keys that must not be mistaken for the checksum/link itself.
cat > "$work/adoptium.json" <<EOF
[
  {
    "binary": {
      "package": {
        "name": "OpenJDK21U-jdk_x64_linux_hotspot_21.0.5_6.tar.gz",
        "checksum": "${jdk_sum}",
        "link": "${jdk_link}",
        "checksum_link": "https://api.adoptium.net/v3/checksum/${jdk_sum}",
        "metadata_link": "https://api.adoptium.net/v3/metadata/jdk-21.0.5%2B6",
        "signature_link": "https://api.adoptium.net/v3/sig/${jdk_sum}"
      },
      "version": {
        "major": 21
      }
    }
  }
]
EOF

# GitHub releases response, pretty-printed, one matching asset.
cat > "$work/github.json" <<EOF
{
  "tag_name": "v1.27.0",
  "name": "v1.27.0",
  "assets": [
    {
      "name": "mailpit-linux-amd64.tar.gz",
      "browser_download_url": "${mp_url}",
      "digest": "sha256:${mp_sum}"
    }
  ]
}
EOF

# Compact JSON, arm64 and windows assets listed BEFORE the amd64 one, each
# with its own digest; only the amd64 digest may be used.
arm64_sum="$(printf '%064d' 1 | tr '0' a)"
win_sum="$(printf '%064d' 2 | tr '0' b)"
cat > "$work/github-compact.json" <<EOF
{"tag_name":"v1.27.0","name":"v1.27.0","assets":[{"name":"mailpit-linux-arm64.tar.gz","browser_download_url":"https://github.com/axllent/mailpit/releases/download/v1.27.0/mailpit-linux-arm64.tar.gz","digest":"sha256:${arm64_sum}"},{"name":"mailpit-windows-amd64.zip","browser_download_url":"https://github.com/axllent/mailpit/releases/download/v1.27.0/mailpit-windows-amd64.zip","digest":"sha256:${win_sum}"},{"name":"mailpit-linux-amd64.tar.gz","browser_download_url":"${mp_url}","digest":"sha256:${mp_sum}"}]}
EOF

# --- Runner ---------------------------------------------------------------------
# run_case <script> <VAR=...>: runs the script with the mocks on PATH and the
# given environment, capturing combined output in $RUN_OUT and the exit code
# in $RUN_RC.
run_case() {
  local script="$1"
  shift
  RUN_OUT="$(
    env PATH="$bin:$PATH" \
      WGET_ARGV_LOG="$work/argv.log" \
      MOCK_ADOPTIUM_JSON="$work/adoptium.json" \
      MOCK_GITHUB_JSON="$work/github.json" \
      MOCK_ARCHIVE="$work/jdk.tar.gz" \
      "$@" bash "$script" 2>&1
  )"
  RUN_RC=$?
}

# --- (a)+(b)+(c) for the JDK script ----------------------------------------------
echo "== install-jdk.sh =="
run_case "$jdk_script" JDK_MAJOR_VERSION=21 JVM_ROOT="$work/jvm-ok"
[ "$RUN_RC" = 0 ] || fail "jdk good checksum: expected exit 0, got $RUN_RC: $RUN_OUT"
[ -f "$work/jvm-ok/jdk-21.0.5+6/RELEASE" ] || fail "jdk good checksum: archive not extracted into JVM_ROOT"
grep -q "Installed" <<<"$RUN_OUT" || fail "jdk good checksum: no 'Installed' line: $RUN_OUT"
ok "jdk: correct checksum installs the archive"

sed "s/${jdk_sum}/${arm64_sum}/" "$work/adoptium.json" > "$work/adoptium-bad.json"
run_case "$jdk_script" JDK_MAJOR_VERSION=21 JVM_ROOT="$work/jvm-bad" MOCK_ADOPTIUM_JSON="$work/adoptium-bad.json" MOCK_ARCHIVE="$work/jdk.tar.gz"
[ "$RUN_RC" != 0 ] || fail "jdk wrong checksum: expected non-zero exit"
grep -q "checksum mismatch" <<<"$RUN_OUT" || fail "jdk wrong checksum: no 'checksum mismatch' printed: $RUN_OUT"
[ ! -e "$work/jvm-bad" ] || fail "jdk wrong checksum: something was extracted into JVM_ROOT"
ok "jdk: wrong checksum fails before extracting"

sed '/"checksum":/d' "$work/adoptium.json" > "$work/adoptium-nocsum.json"
run_case "$jdk_script" JDK_MAJOR_VERSION=21 JVM_ROOT="$work/jvm-nocsum" MOCK_ADOPTIUM_JSON="$work/adoptium-nocsum.json"
[ "$RUN_RC" != 0 ] || fail "jdk missing checksum: expected non-zero exit"
grep -qi "checksum" <<<"$RUN_OUT" || fail "jdk missing checksum: no clear message: $RUN_OUT"
[ ! -e "$work/jvm-nocsum" ] || fail "jdk missing checksum: something was extracted into JVM_ROOT"
ok "jdk: missing checksum fails with a clear message"

# --- (a)-(e) for the Mailpit script ------------------------------------------------
echo "== install-mailpit.sh =="
run_case "$mailpit_script" MAILPIT_VERSION=latest INSTALL_DIR="$work/mp-ok" MOCK_GITHUB_JSON="$work/github.json" MOCK_ARCHIVE="$work/mailpit.tar.gz"
[ "$RUN_RC" = 0 ] || fail "mailpit good digest: expected exit 0, got $RUN_RC: $RUN_OUT"
[ -x "$work/mp-ok/mailpit" ] || fail "mailpit good digest: binary not extracted/executable"
grep -q "Installed Mailpit" <<<"$RUN_OUT" || fail "mailpit good digest: no 'Installed' line: $RUN_OUT"
ok "mailpit: correct digest installs the binary"

sed "s/${mp_sum}/${win_sum}/" "$work/github.json" > "$work/github-bad.json"
run_case "$mailpit_script" MAILPIT_VERSION=latest INSTALL_DIR="$work/mp-bad" MOCK_GITHUB_JSON="$work/github-bad.json" MOCK_ARCHIVE="$work/mailpit.tar.gz"
[ "$RUN_RC" != 0 ] || fail "mailpit wrong digest: expected non-zero exit"
grep -q "checksum mismatch" <<<"$RUN_OUT" || fail "mailpit wrong digest: no 'checksum mismatch' printed: $RUN_OUT"
[ ! -e "$work/mp-bad" ] || fail "mailpit wrong digest: something was extracted into INSTALL_DIR"
ok "mailpit: wrong digest fails before extracting"

sed '/"digest":/d' "$work/github.json" > "$work/github-nodigest.json"
run_case "$mailpit_script" MAILPIT_VERSION=latest INSTALL_DIR="$work/mp-nodigest" MOCK_GITHUB_JSON="$work/github-nodigest.json" MOCK_ARCHIVE="$work/mailpit.tar.gz"
[ "$RUN_RC" != 0 ] || fail "mailpit missing digest: expected non-zero exit"
grep -qi "digest" <<<"$RUN_OUT" || fail "mailpit missing digest: no clear message: $RUN_OUT"
[ ! -e "$work/mp-nodigest" ] || fail "mailpit missing digest: something was extracted into INSTALL_DIR"
ok "mailpit: missing digest fails with a clear message"

: > "$work/argv.log"
run_case "$mailpit_script" MAILPIT_VERSION=latest INSTALL_DIR="$work/mp-compact" MOCK_GITHUB_JSON="$work/github-compact.json" MOCK_ARCHIVE="$work/mailpit.tar.gz"
[ "$RUN_RC" = 0 ] || fail "mailpit compact JSON: expected exit 0, got $RUN_RC: $RUN_OUT"
[ -x "$work/mp-compact/mailpit" ] || fail "mailpit compact JSON: binary not extracted"
grep -q "$mp_url" "$work/argv.log" || fail "mailpit compact JSON: amd64 asset URL was not downloaded: $(cat "$work/argv.log")"
grep -q "mailpit-windows-amd64.zip" "$work/argv.log" && fail "mailpit compact JSON: windows asset was downloaded" || true
[ "$(grep -c "wgetrc-header" "$work/argv.log")" = 0 ] || fail "mailpit compact JSON: unexpected WGETRC header usage"
ok "mailpit: amd64 digest chosen from compact JSON despite earlier arm64/windows assets"

token="ghp_LOCALTESTTOKEN-do-not-leak"
printf '%s\n' "$token" > "$work/token"
: > "$work/argv.log"
run_case "$mailpit_script" MAILPIT_VERSION=latest INSTALL_DIR="$work/mp-token" GITHUB_TOKEN_FILE="$work/token" MOCK_GITHUB_JSON="$work/github.json" MOCK_ARCHIVE="$work/mailpit.tar.gz"
[ "$RUN_RC" = 0 ] || fail "mailpit token: expected exit 0, got $RUN_RC: $RUN_OUT"
[ "$(grep -c "wgetrc-header" "$work/argv.log")" = 1 ] || fail "mailpit token: token file was not passed to wget via WGETRC: $(cat "$work/argv.log")"
grep -q "$token" <<<"$RUN_OUT" && fail "mailpit token: token leaked into stdout/stderr" || true
grep -q "$token" "$work/argv.log" && fail "mailpit token: token leaked into the recorded argv" || true
ok "mailpit: token used via WGETRC, never printed and never in argv"

echo "ALL VERIFIED-DOWNLOADS TESTS PASSED"
