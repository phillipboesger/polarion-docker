#!/usr/bin/env bash
# Verify polarion_detect_host_timezone's fallback chain.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# scripts/polarion-runtime-lib.sh runs on the HOST (not in the container being
# started), so it can't rely on a bind mount — it reads the host's timezone
# directly instead, and this is the only detection path scripts/polarionctl.sh
# actually uses (it forwards the result as -e TZ=..., never bind-mounts
# /etc/host-localtime). Exercised in a disposable container per scenario so each
# can freely manipulate /etc/localtime, /etc/timezone, and stub out "timedatectl"
# without touching this job's own runner.
assert_detected_tz() {
    local label="$1" expected="$2" actual="$3"
    if [ "$actual" != "$expected" ]; then
        echo "FAIL: $label: expected POLARION_TZ='$expected', got '$actual'"
        exit 1
    fi
    echo "OK: $label -> POLARION_TZ='$expected'"
}
run_detect() {
    docker run --rm -v "$(pwd)/scripts/polarion-runtime-lib.sh:/opt/lib/polarion-runtime-lib.sh:ro" \
      ubuntu:24.04 bash -c "$1"
}

echo "🔍 /etc/localtime is a symlink into zoneinfo/ -> detected from its target"
result=$(run_detect '
  apt-get -y update >/dev/null 2>&1 && DEBIAN_FRONTEND=noninteractive apt-get -y install --no-install-recommends tzdata >/dev/null 2>&1
  ln -snf /usr/share/zoneinfo/Europe/Berlin /etc/localtime
  source /opt/lib/polarion-runtime-lib.sh
  echo "$POLARION_TZ"
')
assert_detected_tz "symlink" "Europe/Berlin" "$result"

echo "🔍 /etc/localtime is not a symlink, but timedatectl reports a zone -> detected from timedatectl"
result=$(run_detect '
  rm -f /etc/localtime
  printf "#!/bin/bash\necho Asia/Tokyo\n" > /usr/local/bin/timedatectl
  chmod +x /usr/local/bin/timedatectl
  source /opt/lib/polarion-runtime-lib.sh
  echo "$POLARION_TZ"
')
assert_detected_tz "timedatectl fallback" "Asia/Tokyo" "$result"

echo "🔍 Neither a symlink nor timedatectl, but /etc/timezone has content -> detected from that file"
result=$(run_detect '
  rm -f /etc/localtime
  echo "America/Sao_Paulo" > /etc/timezone
  source /opt/lib/polarion-runtime-lib.sh
  echo "$POLARION_TZ"
')
assert_detected_tz "/etc/timezone fallback" "America/Sao_Paulo" "$result"

echo "🔍 None of the three available -> empty (caller falls back to the image default, NOTE printed)"
result=$(run_detect '
  rm -f /etc/localtime /etc/timezone
  source /opt/lib/polarion-runtime-lib.sh
  echo "[$POLARION_TZ]"
' 2>&1)
echo "$result" | grep -q "NOTE: could not detect this host's timezone" && { echo "FAIL: the NOTE must only print inside polarionctl.sh's start) case, not from the library itself"; exit 1; }
assert_detected_tz "nothing detectable" "[]" "$(echo "$result" | tail -1)"

echo "🔍 POLARION_TZ already set -> detection skipped, explicit value wins"
result=$(run_detect '
  apt-get -y update >/dev/null 2>&1 && DEBIAN_FRONTEND=noninteractive apt-get -y install --no-install-recommends tzdata >/dev/null 2>&1
  ln -snf /usr/share/zoneinfo/Europe/Berlin /etc/localtime
  export POLARION_TZ=Custom/Zone
  source /opt/lib/polarion-runtime-lib.sh
  echo "$POLARION_TZ"
')
assert_detected_tz "explicit POLARION_TZ wins" "Custom/Zone" "$result"
