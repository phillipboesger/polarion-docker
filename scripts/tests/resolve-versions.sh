#!/usr/bin/env bash
# Tests scripts/ci/resolve-versions.sh against a fixture, then checks the real polarion-versions.conf.
set -euo pipefail
cd "$(dirname "$0")/../.."
fixture="$(mktemp)"; trap 'rm -f "$fixture"' EXIT
printf '# comment\n\n2612 21 supported\n2506 17 supported\n2404 17 archived\n' > "$fixture"
run() { POLARION_VERSIONS_CONF="$fixture" bash scripts/ci/resolve-versions.sh "$@" 2>/dev/null; }
expect() { local want="$1"; shift; local got; got="$(run "$@")" || got="exit $?"; [ "$got" = "$want" ] || { echo "FAIL: '$*' expected $want, got $got"; exit 1; }; echo "OK: '$*'"; }

n='{"version":"2612","jdk":"21","latest":true}'; o='{"version":"2506","jdk":"17","latest":false}'
expect "{\"include\":[$n,$o]}" all
expect "{\"include\":[$n,$o]}"
expect "{\"include\":[$n]}" latest
expect "{\"include\":[$o,$n]}" 'v2506, 2612,2506'
expect '{"include":[{"version":"2404","jdk":"17","latest":false}]}' 2404
expect '{"include":[{"version":"2706","jdk":"21","latest":false}]}' 2706
# The result ends up in a workflow matrix and in image tags: anything but four digits is refused.
# shellcheck disable=SC2016
for bad in main '2612;id' '$(id)' '26' '2612,' '"2612"'; do expect 'exit 1' "$bad"; done
printf '2612 21 supported\n2606 21 supported\n2506 17 supported\n2410 17 supported\n2404 15 archived\n' > "$fixture"
expect "{\"include\":[$n,$o]}" base-images
echo '2612 21' > "$fixture"; expect 'exit 1' all
real="$(bash scripts/ci/resolve-versions.sh base-images)"
[[ "$real" == *'"version"'* ]] || { echo "FAIL: base-images gives no entry for polarion-versions.conf"; exit 1; }
echo "OK: polarion-versions.conf gives base-images entries"

bash scripts/ci/resolve-versions.sh all | python3 -c 'import json,sys; m=json.load(sys.stdin)["include"]; assert m and m[0]["latest"]; v=[e["version"] for e in m]; assert v==sorted(v,reverse=True), v'
echo "OK: polarion-versions.conf is valid and newest first"
