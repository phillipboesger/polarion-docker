#!/usr/bin/env bash
# Verify extra JVM flags from JAVA_OPTS reach config.sh safely.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# No licensed Polarion ZIP needed: the REAL 06-configure-java.sh is sourced against a
# fixture config.sh (no Docker build).
cat > /tmp/jvm-flag-test.sh <<'SCRIPT'
#!/bin/bash
# Usage: jvm-flag-test.sh <06-configure-java.sh> <config.sh>
# The script under test must write to the config path given as the second argument.
SCRIPT=$(realpath "$1")
CFG=$2
WORK=$(mktemp -d)
PWN=$WORK/pwned
trap 'rm -rf "$WORK"' EXIT
fail() { echo "FAIL: $*"; [ -f "$WORK/out.log" ] && tail -5 "$WORK/out.log"; exit 1; }
ok() { echo "OK: $*"; }

# Same shape as the shipped file: the last flag of the block carries the closing quote.
cat > "$WORK/fixture.sh" <<'EOF'
#!/bin/bash
export PSVN_JServer_opt="-server \
  -Xms2g \
  -Xmx2g \
  -XX:+UseG1GC \
  -XX:+UseBiasedLocking \
  -Dpolarion.test=old \
  -Djava.awt.headless=true"
export PSVN_OTHER=1
EOF
sed -e 's/-XX:+UseBiasedLocking//' "$WORK/fixture.sh" > "$WORK/base.sh"
sed -e 's/-Xmx2g/-Xmx4g/' "$WORK/base.sh" > "$WORK/xmx4.sh"

reset() { cp "$WORK/fixture.sh" "$CFG"; }

# Sources the script like polarion_starter.sh does, from a directory that offers glob bait.
run() {
    ( cd "$WORK" && env -i PATH="$PATH" JDWP_ENABLED="${JDWP:-false}" JAVA_OPTS="$1" \
        bash -c 'source "$0"' "$SCRIPT" ) > "$WORK/out.log" 2>&1 || fail "sourcing the script failed"
    if grep -q hunter2 "$WORK/out.log"; then fail "secret value leaked into the log output"; fi
}
effective() { bash -c '. "$1" && printf "%s" "$PSVN_JServer_opt"' _ "$CFG"; }
check() { cmp -s "$1" "$CFG" || { diff "$1" "$CFG"; fail "$2"; }; ok "$2"; }

reset; run ""; check "$WORK/base.sh" "no extra flags: config.sh as before"
reset; run "-Xms2g -Xmx4g"; check "$WORK/xmx4.sh" "Xms/Xmx handling unchanged"

FLAGS="-XX:+HeapDumpOnOutOfMemoryError -XX:MaxGCPauseMillis=200 -Xss1m -Xlog:gc:file=/tmp/gc.log -Dpolarion.secret=hunter2"
reset; run "-Xms2g -Xmx2g $FLAGS"
bash -n "$CFG" || fail "config.sh has a syntax error"
[[ "$(effective)" == *"-Djava.awt.headless=true $FLAGS" ]] || fail "flags not appended in order"
cmp -s "$WORK/base.sh" <(head -n -1 "$CFG") || fail "shipped lines were rewritten"
ok "accepted flags appended after the shipped ones, secret not logged"

# Overriding the flag that carries the closing quote, and a flag in the middle of the block.
reset; run "-Djava.awt.headless=false -XX:-UseG1GC -Dpolarion.test=new"
bash -n "$CFG" || fail "override broke config.sh"
[[ "$(effective)" == *"-Djava.awt.headless=true -Djava.awt.headless=false -XX:-UseG1GC -Dpolarion.test=new" ]] || fail "override is not last"
ok "overrides come last, so the JVM uses them"

cp "$CFG" "$WORK/first.sh"
run "-Djava.awt.headless=false -XX:-UseG1GC -Dpolarion.test=new"
check "$WORK/first.sh" "restart with the same flags changes nothing"
run ""; check "$WORK/base.sh" "removed flags disappear on the next start"

reset; run "$FLAGS"; echo "export MANUAL_EDIT=1" >> "$CFG"
run "-Xss2m"
grep -qx 'export MANUAL_EDIT=1' "$CFG" || fail "manual edit lost"
[ "$(grep -c 'polarion-docker:extra-jvm-flags' "$CFG")" -eq 1 ] || fail "more than one extra-flag line"
[[ "$(effective)" == *"-Djava.awt.headless=true -Xss2m" ]] || fail "old flags still effective"
run ""
{ cat "$WORK/base.sh"; echo "export MANUAL_EDIT=1"; } > "$WORK/manual.sh"
check "$WORK/manual.sh" "manual edits survive, with and without extra flags"

BAD=(
    '-XX:+A$(touch '"$PWN"')' '-XX:+A`touch '"$PWN"'`' '-XX:+A"x";touch' "-XX:+A'x'" '-XX:+A\touch'
    '-XX:+A;touch' '-XX:+A&touch' '-XX:+A|touch' '-XX:+A>x' '-XX:+A<x' '-XX:+A*' '-XX:+A?'
    '-XX:+A[x]' '-XX:+A{x,y}' '-XX:+A~x' '-XX:+Use*' '-agentlib:jdwp=transport=dt_socket,server=y'
    '-javaagent:/x.jar' '-Xmn1g' '-server' '-D' '-Dsecret=hunter2"x' 'hunter2'
    '-XX:Flags=/tmp/f' '-XX:VMOptionsFile=/tmp/f' '-XX:OnError=/tmp/x' '-XX:OnOutOfMemoryError=/tmp/x'
    '-XX:OnError:=/tmp/x' '-XX:OnOutOfMemoryError+=/tmp/x' '-XX:VMOptionsFile:=/tmp/f'
)
touch -- "$WORK/-XX:+UseSerialGC"
for bad in "${BAD[@]}"; do
    reset; run "$bad"
    [ ! -e "$PWN" ] || fail "injected command executed via: $bad"
    grep -q "WARNING: skipping JAVA_OPTS entry number" "$WORK/out.log" || fail "no WARNING for: $bad"
    cmp -s "$WORK/base.sh" "$CFG" || fail "config changed by rejected token: $bad"
done
ok "${#BAD[@]} injection and refused tokens rejected, nothing executed"

reset; run '-Dpw="aaa hunter2"'
cmp -s "$WORK/base.sh" "$CFG" || fail "quoted value with a space reached config.sh"
reset; run $'-XX:+HeapDumpOnOutOfMemoryError\n-Dpw=hunter2\r\n'
[[ "$(effective)" == *"-XX:+HeapDumpOnOutOfMemoryError -Dpw=hunter2" ]] || fail "newline did not separate flags"
ok "newlines separate flags, secrets stay out of the log"

reset; JDWP=true; run "-Xss1m"; run "-Xss1m"
[ "$(grep -c 'agentlib:jdwp' "$CFG")" -eq 1 ] || fail "JDWP line missing or duplicated"
JDWP=false; run "-Xss1m"
grep -q 'agentlib:jdwp' "$CFG" && fail "JDWP line not removed"
[[ "$(effective)" == *" -Xss1m" ]] || fail "extra flag lost when JDWP was toggled"
ok "JDWP handling unaffected"

printf '%s' "$(cat "$WORK/base.sh")" > "$CFG"
run "-Xss1m"; bash -n "$CFG" || fail "missing final newline broke config.sh"
[ "$(effective | grep -c Xss1m)" -ge 1 ] && grep -qx 'export PSVN_OTHER=1' "$CFG" || fail "last line damaged"
ok "config.sh without final newline stays valid"

echo 'export PSVN_OTHER=1' > "$CFG"; cp "$CFG" "$WORK/other.sh"
run "-Xss1m"
grep -q 'WARNING: PSVN_JServer_opt not found' "$WORK/out.log" || fail "no WARNING without PSVN_JServer_opt"
check "$WORK/other.sh" "unknown config.sh layout left alone"

reset
LEFT=$(env -i PATH="$PATH" JDWP_ENABLED=false JAVA_OPTS="-Xss1m" bash -c \
    'before=$IFS; source "$0" >/dev/null; compgen -v JVM_; declare -F append_jvm_flags; [ "$IFS" = "$before" ] || echo IFS' "$SCRIPT")
[ -z "$LEFT" ] || fail "leaked into the sourcing shell: $LEFT"
ok "nothing leaked into the sourcing shell"

# 2410 ships the biased-locking flags on lines that also carry the closing quote.
printf '%s\n' 'export PSVN_JServer_opt="-server \' '  -Xmx2g -XX:+UseBiasedLocking \' '  -XX:BiasedLockingStartupDelay=0"' 'export PSVN_OTHER=1' > "$CFG"
run ""; bash -n "$CFG" || fail "removing the biased-locking flags broke config.sh"
[[ "$(effective)" == *-Xmx2g* && "$(effective)" != *BiasedLocking* ]] || fail "biased-locking flags not removed cleanly"
grep -qx 'export PSVN_OTHER=1' "$CFG" || fail "line after the biased-locking flags damaged"
ok "biased-locking flags removed without touching the rest of their lines"

echo "ALL PASSED"
SCRIPT
docker run --rm -v "$(pwd)/entrypoint.d:/repo/entrypoint.d:ro" -v /tmp/jvm-flag-test.sh:/jvm-flag-test.sh:ro \
  ubuntu:24.04 bash -c 'mkdir -p /opt/polarion/etc && bash /jvm-flag-test.sh /repo/entrypoint.d/06-configure-java.sh /opt/polarion/etc/config.sh'
