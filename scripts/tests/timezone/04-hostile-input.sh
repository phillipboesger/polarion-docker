#!/usr/bin/env bash
# Verify malformed/hostile TZ input cannot crash or leak through.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

. /tmp/assert-tz-scenario.sh

echo "🔍 Unknown TZ name -> warns, falls back to detected zone, doesn't leak into children"
out=$(docker run --rm -v /usr/share/zoneinfo/Etc/GMT-5:/etc/host-localtime:ro -e TZ=Bogus/Zone tz-test:ci /tz-test-runner.sh 2>&1)
echo "$out" | grep -q "WARNING: TZ='Bogus/Zone' is not a valid timezone" || { echo "FAIL: expected warning not printed"; echo "$out"; exit 1; }
assert_tz_scenario "unknown TZ" "Etc/GMT-5" "+0500" "Etc/GMT-5" "$out"

echo "🔍 TZ pointing at non-zone zoneinfo metadata (zone.tab) -> rejected, not silently accepted"
out=$(docker run --rm -e TZ=zone.tab tz-test:ci /tz-test-runner.sh)
assert_tz_scenario "non-zone TZ" "Etc/UTC" "+0000" "UTC" "$out"

echo "🔍 Path-traversal-shaped TZ -> rejected"
out=$(docker run --rm -e "TZ=../../etc/hostname" tz-test:ci /tz-test-runner.sh)
assert_tz_scenario "path traversal TZ" "Etc/UTC" "+0000" "UTC" "$out"

echo "🔍 Host timezone data with no byte-identical match anywhere in this image's tzdata -> uniform Etc/UTC fallback, not a glibc/JVM split"
head -c 200 /dev/urandom > /tmp/random-localtime
out=$(docker run --rm -v /tmp/random-localtime:/etc/host-localtime:ro tz-test:ci /tz-test-runner.sh 2>&1)
echo "$out" | grep -q "WARNING: the host's timezone data has no byte-identical match" || { echo "FAIL: expected warning not printed"; echo "$out"; exit 1; }
assert_tz_scenario "unmatched host tzdata" "Etc/UTC" "+0000" "UTC" "$out"

echo "🔍 Bind-mounted straight onto /etc/localtime (wrong target) -> warns instead of silently claiming success"
out=$(docker run --rm -v /usr/share/zoneinfo/Etc/GMT-5:/etc/localtime:ro tz-test:ci /tz-test-runner.sh 2>&1)
echo "$out" | grep -q "WARNING: /etc/localtime is not writable" || { echo "FAIL: expected warning not printed"; echo "$out"; exit 1; }
# /etc/timezone stays unwritten (apply_zone must not report success), while
# /etc/localtime itself keeps showing what the host actually mounted there.
assert_tz_scenario "wrong mount target" "MISSING" "+0500" "Etc/GMT-5" "$out"
