#!/usr/bin/env bash
# Prepare shared assertions.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# Shared by the two TZ verification steps below (sourced, not duplicated) so the assertion logic
# only needs fixing/extending in one place. Checks TZFILE, OFFSET and JVM_ZONE, each
# both direct and under "env -i" — asserting only OFFSET previously let a broken
# reverse-lookup fix (JVM falling back to bare "GMT" while glibc showed the correct
# host time) pass every scenario silently; this suite is only worth having if it
# actually re-fails that exact class of bug.
cat > /tmp/assert-tz-scenario.sh <<'EOF'
assert_tz_scenario() {
    local label="$1" expected_tzfile="$2" expected_offset="$3" expected_jvm="$4" output="$5"
    local field expected actual
    for field in TZFILE OFFSET JVM_ZONE ENVI_OFFSET ENVI_JVM_ZONE; do
        case "$field" in
            TZFILE) expected="$expected_tzfile" ;;
            OFFSET|ENVI_OFFSET) expected="$expected_offset" ;;
            JVM_ZONE|ENVI_JVM_ZONE) expected="$expected_jvm" ;;
        esac
        actual="$(printf '%s\n' "$output" | grep "^${field}=" | cut -d= -f2-)"
        if [ "$actual" != "$expected" ]; then
            echo "FAIL: $label: $field expected '$expected', got '$actual'"
            printf '%s\n' "$output"
            exit 1
        fi
    done
    echo "OK: $label: TZFILE=$expected_tzfile OFFSET=$expected_offset JVM=$expected_jvm — glibc and the JVM agree, both direct and under env -i"
}
EOF
echo "✅ Shared assertion helper written"
