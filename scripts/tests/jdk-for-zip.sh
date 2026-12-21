#!/usr/bin/env bash
# Tests that scripts/image/jdk-for-zip.sh picks and checks the JDK for an installer ZIP.
set -euo pipefail
cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
export POLARION_VERSIONS_CONF="$work/versions.conf" JAVA_HOME="$work"
printf '# comment 2606 99\n2612 21 supported\n2506 17 supported\n' > "$POLARION_VERSIONS_CONF"
echo 'JAVA_VERSION="21.0.5"' > "$work/release"

expect() {
  local got
  got="$(bash scripts/image/jdk-for-zip.sh "$1")"
  [ "$got" = "$2" ] || { echo "FAIL: '$1' expected JDK $2, got '$got'"; exit 1; }
  echo "OK: '$1' -> JDK $2"
}
expect PolarionALM_2612.zip 21
expect PolarionALM_2506.zip 17
expect PolarionALM_2506.2611_linux.zip 17
expect /data/PolarionALM_2506_linux.zip 17
expect PolarionALM_2706.zip 21
expect polarion-linux.zip 21
expect '' 21

bash scripts/image/jdk-for-zip.sh --check /data/PolarionALM_2612.zip
if out="$(bash scripts/image/jdk-for-zip.sh --check /data/PolarionALM_2506.zip 2>&1)"; then
  echo "FAIL: JDK 21 accepted for 2506"; exit 1
fi
grep -q 'Polarion 2506 needs JDK 17, but this build installed JDK 21' <<<"$out" || { echo "FAIL: $out"; exit 1; }
echo "OK: a wrong JDK stops the build"
