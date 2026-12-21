#!/usr/bin/env bash
# Verify volume selection, the SVN version marker and SVN credential handling.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# polarionctl.sh runs against a mocked docker CLI (never a real start); 04-bootstrap-svn.sh
# and 05-configure-apache.sh are sourced against scratch dirs and fake Polarion Apache
# configs (file auth = 2410/2506, DB auth = 2512+).
cat > /tmp/volume-test.sh <<'SCRIPT'
set -euo pipefail
LIB="$PWD/scripts/polarion-runtime-lib.sh"
CTL="$PWD/scripts/polarionctl.sh"

echo "-- volume names: shared default, explicit override wins --"
volumes_for() {
    env -i PATH=/usr/bin:/bin HOME=/tmp POLARION_TZ=UTC POLARION_IMAGE="$1" ${2:+POLARION_DATA_VOLUME="$2"} ${3:+POLARION_EXTENSIONS_VOLUME="$3"} \
        bash -c "source '$LIB'; echo \"\$POLARION_DATA_VOLUME \$POLARION_EXTENSIONS_VOLUME\""
}
expect_volumes() {
    local got
    got="$(volumes_for "$1" "${3:-}" "${4:-}")"
    [ "$got" = "$2" ] || { echo "FAIL: image '$1': expected '$2', got '$got'"; exit 1; }
    echo "OK: $1 ${3:+(explicit $3 ${4:-}) }-> $got"
}
expect_volumes "ghcr.io/phillipboesger/polarion-docker:v2506" "polarion_repo polarion_extensions"
expect_volumes "ghcr.io/phillipboesger/polarion-docker:v2606" "polarion_repo polarion_extensions"
expect_volumes "polarion:local" "polarion_repo polarion_extensions"
expect_volumes "ghcr.io/phillipboesger/polarion-docker:v2606" "polarion_repo_v2506 polarion_extensions_v2506" "polarion_repo_v2506" "polarion_extensions_v2506"
expect_volumes "polarion:v2606" "my_repo polarion_extensions" "my_repo"

echo "-- polarionctl start passes the selected volumes (mocked docker CLI) --"
mock="$(mktemp -d)"
cat > "$mock/docker" <<'EOF'
#!/bin/bash
echo "docker $*" >> "$MOCK_LOG"
case "$1 ${2:-}" in
    "volume inspect") grep -qxF "$3" "$MOCK_VOLUMES" ;;
    "volume create") echo "$3" >> "$MOCK_VOLUMES" ;;
    "run -d") echo mock-container-id ;;
    *) exit 1 ;;
esac
EOF
chmod +x "$mock/docker"
start() {
    : > "$mock/log"; : > "$mock/volumes"
    env PATH="$mock:/usr/bin:/bin" MOCK_LOG="$mock/log" MOCK_VOLUMES="$mock/volumes" POLARION_TZ=UTC \
        POLARION_RUNTIME=docker POLARION_IMAGE=ghcr.io/phillipboesger/polarion-docker:v2506 \
        POLARION_START_TIMEOUT=1 POLARION_START_POLL_INTERVAL=1 "$@" \
        bash "$CTL" start > "$mock/out" 2>&1 || true
}
start
grep -q -- "-v polarion_repo:/opt/polarion/data/svn" "$mock/log" && grep -q -- "-v polarion_extensions:/opt/polarion/polarion/extensions" "$mock/log" \
    || { cat "$mock/log"; echo "FAIL: default volumes not passed"; exit 1; }
echo "OK: default start -> polarion_repo / polarion_extensions"
start POLARION_DATA_VOLUME=repo_a POLARION_EXTENSIONS_VOLUME=ext_a
grep -q -- "-v repo_a:/opt/polarion/data/svn" "$mock/log" && grep -q -- "-v ext_a:/opt/polarion/polarion/extensions" "$mock/log" \
    || { cat "$mock/log"; echo "FAIL: explicit volumes ignored"; exit 1; }
start POLARION_DATA_VOLUME=repo_b
grep -q -- "-v repo_b:/opt/polarion/data/svn" "$mock/log" || { cat "$mock/log"; echo "FAIL: second explicit volume ignored"; exit 1; }
echo "OK: explicit POLARION_DATA_VOLUME / POLARION_EXTENSIONS_VOLUME win and can differ per start"
start
if grep -q -- "SCRIPTING_ALLOWED_HOSTS" "$mock/log"; then cat "$mock/log"; echo "FAIL: unset SCRIPTING_ALLOWED_HOSTS forwarded"; exit 1; fi
start SCRIPTING_ALLOWED_HOSTS=http://example.test
grep -q -- "-e SCRIPTING_ALLOWED_HOSTS=http://example.test" "$mock/log" || { cat "$mock/log"; echo "FAIL: SCRIPTING_ALLOWED_HOSTS not forwarded"; exit 1; }
echo "OK: SCRIPTING_ALLOWED_HOSTS forwarded only when set"

echo "-- entrypoint records the Polarion version and warns on a foreign volume --"
command -v htpasswd >/dev/null || { apt-get -qq update >/dev/null && DEBIAN_FRONTEND=noninteractive apt-get -qq install -y apache2-utils >/dev/null 2>&1; }
id polarion >/dev/null 2>&1 || useradd -M polarion
boot() {
    # boot <svn dir> <platform plugin version>: one container start's 04-bootstrap-svn.sh
    local plugins
    plugins="$(mktemp -d)"
    mkdir -p "$plugins/com.polarion.platform_$2"
    SVN_DATA_DIR="$1" SVN_BOOTSTRAP_DIR=/nonexistent POLARION_PLUGINS_DIR="$plugins" \
        bash -c 'source "$0"' "$PWD/entrypoint.d/04-bootstrap-svn.sh" > "$1.out" 2>&1
}
svn_dir="$(mktemp -d)/svn"
boot "$svn_dir" 3.25.6
[ "$(cat "$svn_dir/.polarion-docker-version")" = "2506" ] || { echo "FAIL: marker not 2506"; exit 1; }
if grep -q "last used by" "$svn_dir.out"; then cat "$svn_dir.out"; echo "FAIL: note on a fresh volume"; exit 1; fi
echo "OK: fresh volume -> marker 2506, no note"
boot "$svn_dir" 3.25.6
if grep -q "last used by" "$svn_dir.out"; then cat "$svn_dir.out"; echo "FAIL: note on the same version"; exit 1; fi
echo "OK: same version again -> no note"
boot "$svn_dir" 3.26.6
grep -q "NOTE: this SVN volume was last used by Polarion 2506, this container runs Polarion 2606" "$svn_dir.out" || { cat "$svn_dir.out"; echo "FAIL: no note for 2506 -> 2606"; exit 1; }
[ "$(cat "$svn_dir/.polarion-docker-version")" = "2606" ] || { echo "FAIL: marker not updated to 2606"; exit 1; }
echo "OK: other version -> note, marker updated"
boot "$svn_dir" 3.24.10
grep -q "last used by Polarion 2606, this container runs Polarion 2410" "$svn_dir.out" || { cat "$svn_dir.out"; echo "FAIL: 2-digit month (10) parsed wrong"; exit 1; }
boot "$svn_dir" 3.25.08
[ "$(cat "$svn_dir/.polarion-docker-version")" = "2508" ] || { echo "FAIL: leading-zero month treated as octal"; exit 1; }
echo "OK: months 10 and 08 parsed"
plugins_empty="$(mktemp -d)"
other_dir="$(mktemp -d)/svn"
SVN_DATA_DIR="$other_dir" SVN_BOOTSTRAP_DIR=/nonexistent POLARION_PLUGINS_DIR="$plugins_empty" \
    bash -c 'source "$0"' "$PWD/entrypoint.d/04-bootstrap-svn.sh" > "$other_dir.out" 2>&1
[ ! -e "$other_dir/.polarion-docker-version" ] || { echo "FAIL: marker written without a detectable version"; exit 1; }
echo "OK: no platform plugin -> no marker, no failure"

echo "-- SVN credentials: Polarion-owned passwd on file-auth versions --"
conf_dir="$(mktemp -d)"
# Shaped like the images' polarionSVN.conf: file auth (2410/2506) vs DB auth (2512+).
printf '%s\n' '<Location /repo>' 'DAV svn' 'AuthUserFile "/srv/polarion/svn/passwd"' \
    '	AuthBasicProvider file ldap' '</Location>' '<Location /installrepo>' 'AuthUserFile x' '</Location>' > "$conf_dir/file.conf"
printf '%s\n' '<Location /repo>' 'DAV svn' '    AuthBasicProvider dbd' '    AuthDBDUserPWQuery "SELECT 1"' '</Location>' \
    '<Location /installrepo>' 'AuthUserFile "/srv/polarion/svn/passwd"' '</Location>' > "$conf_dir/dbd.conf"
cred_boot() { # cred_boot <svn dir> <apache conf>
    SVN_DATA_DIR="$1" SVN_BOOTSTRAP_DIR=/nonexistent POLARION_PLUGINS_DIR=/nonexistent POLARION_APACHE_SVN_CONF="$2" \
        bash -c 'source "$0"' "$PWD/entrypoint.d/04-bootstrap-svn.sh" >/dev/null 2>&1
}
for variant in file dbd missing; do
    d="$(mktemp -d)/svn"; mkdir -p "$d"; printf 'polarion:$apr1$systemsecret\n' > "$d/passwd"
    cred_boot "$d" "$conf_dir/$variant.conf"
    [ "$(cat "$d/passwd")" = 'polarion:$apr1$systemsecret' ] || { cat "$d/passwd"; echo "FAIL: passwd edited ($variant)"; exit 1; }
done
echo "OK: 04 never edits Polarion's passwd (file auth, DB auth, no Polarion config)"

command -v apache2ctl >/dev/null || DEBIAN_FRONTEND=noninteractive apt-get -qq install -y apache2 >/dev/null 2>&1
repo_local_auth() { # repo_local_auth <conf variant>: /repo-local auth lines 05 generates
    # Only the generated config is checked; 05 also (re)starts Apache, which may fail on a rerun.
    service apache2 stop >/dev/null 2>&1 || true
    POLARION_APACHE_SVN_CONF="$conf_dir/$1.conf" bash -c 'source "$0"' "$PWD/entrypoint.d/05-configure-apache.sh" >/dev/null 2>&1 || true
    grep -E '^(AuthBasicProvider|AuthUserFile|AuthDBDUserPWQuery)' /etc/apache2/conf-available/polarionSVN-local.conf | tr '\n' '|'
}
expect_auth() {
    local got
    got="$(repo_local_auth "$1")"
    [ "$got" = "$2" ] || { cat /etc/apache2/conf-available/polarionSVN-local.conf; echo "FAIL: $1: expected '$2', got '$got'"; exit 1; }
    echo "OK: $1-auth /repo -> /repo-local: $got"
}
expect_auth file 'AuthBasicProvider file|AuthUserFile "/srv/polarion/svn/passwd_credentials"|'
expect_auth dbd 'AuthBasicProvider dbd|AuthDBDUserPWQuery "SELECT password FROM polarion_internal.userauthn WHERE username = %s"|'
expect_auth missing 'AuthBasicProvider file|AuthUserFile "/srv/polarion/svn/passwd"|'
apache2ctl -t >/dev/null 2>&1 || { apache2ctl -t; echo "FAIL: generated Apache config invalid"; exit 1; }
echo "OK: generated Apache config is valid"

echo "✅ volume selection and SVN credential handling behave as expected"
SCRIPT
docker run --rm -v "$(pwd)/scripts:/repo/scripts:ro" -v "$(pwd)/entrypoint.d:/repo/entrypoint.d:ro" \
  -v /tmp/volume-test.sh:/volume-test.sh:ro -w /repo ubuntu:24.04 bash /volume-test.sh
