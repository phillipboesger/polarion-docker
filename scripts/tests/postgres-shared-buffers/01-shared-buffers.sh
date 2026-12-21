#!/usr/bin/env bash
# Verify POSTGRES_SHARED_BUFFERS reaches postgresql.conf safely.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# No licensed Polarion ZIP and no Docker build needed: the REAL
# entrypoint.d/01-configure-postgres.sh is sourced against a fixture
# postgresql.conf (same shape as an initdb-created one, with the shared_buffers
# line Polarion bakes in at ~15% of the Docker VM's RAM), like the jvm-flag-tests
# job does with 06-configure-java.sh. The script under test writes to the hardcoded
# path /opt/polarion/data/postgres-data/, which the container below provides.
cat > /tmp/pg-sb-test.sh <<'SCRIPT'
#!/bin/bash
# Usage: pg-sb-test.sh <path-to-entrypoint.d/01-configure-postgres.sh>
SCRIPT=$(realpath "$1")
PG_CONF=/opt/polarion/data/postgres-data/postgresql.conf
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
fail() { echo "FAIL: $*"; [ -f "$WORK/out.log" ] && tail -8 "$WORK/out.log"; exit 1; }
ok() { echo "OK: $*"; }
MARKER='polarion-docker:shared-buffers'
PWN="$WORK/pwned"

cat > "$WORK/base.conf" <<'EOF'
# PostgreSQL configuration fixture (stands in for initdb + Polarion's own edits)
listen_addresses = 'localhost'
shared_buffers = 2398MB  # Polarion's own ~15%-of-VM value
timezone = 'Etc/UTC'
EOF

# Sources the script like polarion_starter.sh does. Argument: the variable's value,
# or "unset" for a start without the variable at all.
run() {
    if [ "$1" = "unset" ]; then
        ( env -i PATH="$PATH" bash -c 'source "$0"' "$SCRIPT" ) > "$WORK/out.log" 2>&1
    else
        ( env -i PATH="$PATH" POSTGRES_SHARED_BUFFERS="$1" bash -c 'source "$0"' "$SCRIPT" ) > "$WORK/out.log" 2>&1
    fi
    RUN_RC=$?
}

# One pass to settle environment-dependent rewrites (e.g. the timezone lines) before
# any assertion compares whole files; every later reset starts from this settled state.
cp "$WORK/base.conf" "$PG_CONF"
run unset
[ "$RUN_RC" = 0 ] || fail "settle run (unset) failed with rc $RUN_RC"
cp "$PG_CONF" "$WORK/settled.conf"
sed "/ $MARKER\$/d" "$WORK/settled.conf" > "$WORK/without-marker.conf"

reset() { cp "$WORK/settled.conf" "$PG_CONF"; }
snapshot() { cp "$PG_CONF" "$WORK/prev.conf"; }
marked_count() { grep -c "# $MARKER\$" "$PG_CONF" || true; }
expect() { cmp -s "$1" "$PG_CONF" || { diff "$1" "$PG_CONF"; fail "$2"; }; }

# unset on a fresh file: nothing written
reset; run unset
[ "$RUN_RC" = 0 ] || fail "unset start failed with rc $RUN_RC"
[ "$(marked_count)" = 0 ] || fail "unset start wrote a marked line"
expect "$WORK/settled.conf" "unset start changed the configuration"
ok "unset start leaves the configuration untouched"

# valid value: exactly one marked line, after Polarion's own (unmarked) one
reset; run 512MB
[ "$RUN_RC" = 0 ] || fail "512MB run failed with rc $RUN_RC"
[ "$(marked_count)" = 1 ] || fail "expected exactly 1 marked shared_buffers line"
grep -qxF "shared_buffers = 2398MB  # Polarion's own ~15%-of-VM value" "$PG_CONF" || fail "Polarion's own shared_buffers line was touched"
grep -qxF "shared_buffers = 512MB  # $MARKER" "$PG_CONF" || fail "no marked shared_buffers = 512MB line written"
grep 'shared_buffers' "$PG_CONF" | tail -1 | grep -q "# $MARKER\$" || fail "the override is not the last (winning) shared_buffers line"
snapshot
ok "512MB written as one marked line that wins over Polarion's baked-in value"

# restart with the same value: no growth
run 512MB
[ "$RUN_RC" = 0 ] || fail "restart run failed with rc $RUN_RC"
expect "$WORK/prev.conf" "restart with the same value grew or rewrote the file"
ok "restart with the same value changes nothing"

# changed value: old marked line gone, new one present
run 256MB
[ "$RUN_RC" = 0 ] || fail "256MB run failed with rc $RUN_RC"
[ "$(marked_count)" = 1 ] || fail "changed value left more than one marked line"
grep -qxF "shared_buffers = 256MB  # $MARKER" "$PG_CONF" || fail "changed value not written"
grep -qxF "shared_buffers = 512MB  # $MARKER" "$PG_CONF" && fail "old value not removed"
snapshot
ok "a changed value replaces the old marked line"

# unset again: the override written by an earlier start is removed, nothing else changes
run unset
[ "$RUN_RC" = 0 ] || fail "unset-after-set run failed with rc $RUN_RC"
[ "$(marked_count)" = 0 ] || fail "override not removed after unset"
expect "$WORK/without-marker.conf" "unset after set changed more than removing the marked line"
ok "unset removes the override written by an earlier start"

# a shared_buffers line the user made themselves carries no marker and is never touched
reset
echo "shared_buffers = 192MB  # my own manual tweak" >> "$PG_CONF"
snapshot
run unset
[ "$RUN_RC" = 0 ] || fail "user-line run failed with rc $RUN_RC"
expect "$WORK/prev.conf" "unset start touched the user's own shared_buffers line"
run 512MB
[ "$RUN_RC" = 0 ] || fail "user-line + 512MB run failed with rc $RUN_RC"
sed "/ $MARKER\$/d" "$WORK/prev.conf" > "$WORK/expect-user.conf"
echo "shared_buffers = 512MB  # $MARKER" >> "$WORK/expect-user.conf"
expect "$WORK/expect-user.conf" "the user's own line was rewritten when the override was set"
snapshot
run unset
[ "$RUN_RC" = 0 ] || fail "user-line unset run failed with rc $RUN_RC"
sed "/ $MARKER\$/d" "$WORK/prev.conf" > "$WORK/expect-user2.conf"
expect "$WORK/expect-user2.conf" "unset after set touched more than the marked line"
grep -qxF "shared_buffers = 192MB  # my own manual tweak" "$PG_CONF" || fail "user's own line lost"
ok "the user's own shared_buffers line survives set and unset"

# empty value behaves like unset
reset; snapshot; run ""
[ "$RUN_RC" = 0 ] || fail "empty value failed with rc $RUN_RC"
expect "$WORK/prev.conf" "empty value changed the configuration"
[ "$(marked_count)" = 0 ] || fail "empty value wrote a marked line"
ok "empty value behaves like unset"

# a file without a final newline: the user's last line stays intact through set and unset
reset; printf 'work_mem = 8MB' >> "$PG_CONF"
run 128kB
[ "$RUN_RC" = 0 ] || fail "128kB (the minimum) was rejected, rc $RUN_RC"
grep -qxF "work_mem = 8MB" "$PG_CONF" || fail "override glued onto the user's last line"
grep -qxF "shared_buffers = 128kB  # $MARKER" "$PG_CONF" || fail "no marked line after a missing newline"
run unset
grep -qxF "work_mem = 8MB" "$PG_CONF" || fail "user's last line lost on unset"
ok "a missing final newline does not damage the user's last line"

# invalid values: clear error, the step fails, nothing is written or executed
BAD=('512 MB' '512mb' '512' '512TB' '-512MB' '512MiB' '1e3MB' 'abc' '512MB extra'
    '0MB' '08MB' '0512MB' '1kB' '127kB'
    "512MB; touch $PWN" '512MB $(touch '"$PWN"')' '512MB `touch '"$PWN"'`' "$(printf '512MB\n256MB')")
for bad in "${BAD[@]}"; do
    reset; snapshot; run "$bad"
    [ "$RUN_RC" = 1 ] || fail "invalid value '$bad' did not fail the step (rc $RUN_RC)"
    grep -q "ERROR: invalid POSTGRES_SHARED_BUFFERS" "$WORK/out.log" || fail "no ERROR message for: $bad"
    expect "$WORK/prev.conf" "invalid value '$bad' changed the configuration"
    [ ! -e "$PWN" ] || fail "injected command executed via: $bad"
done
ok "${#BAD[@]} invalid values rejected with a clear error, nothing written or executed"

# an invalid value after a valid start fails loudly and leaves the previous override
reset; run 512MB; snapshot
run '512 MB'
[ "$RUN_RC" = 1 ] || fail "invalid value after a valid one did not fail the step"
grep -q "ERROR: invalid POSTGRES_SHARED_BUFFERS" "$WORK/out.log" || fail "no ERROR message"
expect "$WORK/prev.conf" "an invalid value rewrote the configuration"
ok "an invalid value after a valid start fails loudly and leaves the previous override"

# an invalid value must not skip the rest of the script (listen_addresses, pg_hba)
cp "$WORK/base.conf" "$PG_CONF"; run 'abc'
[ "$RUN_RC" = 1 ] || fail "invalid value on a fresh file did not fail the step"
grep -qxF "listen_addresses = '*'" "$PG_CONF" || fail "invalid value skipped the listen_addresses setup"
ok "an invalid value still configures the rest"

# nothing leaked into the sourcing shell
LEFT=$(env -i PATH="$PATH" bash -c \
    'source "$0" >/dev/null 2>&1; compgen -v POSTGRES_SHARED_BUFFERS_VALUE; compgen -v SB_MARKER; compgen -v POSTGRES_SHARED_BUFFERS_INVALID' "$SCRIPT")
[ -z "$LEFT" ] || fail "leaked into the sourcing shell: $LEFT"
ok "nothing leaked into the sourcing shell"

echo "ALL PASSED"
SCRIPT
docker run --rm -v "$(pwd)/entrypoint.d:/repo/entrypoint.d:ro" -v /tmp/pg-sb-test.sh:/pg-sb-test.sh:ro \
  ubuntu:24.04 bash -c 'mkdir -p /opt/polarion/data/postgres-data && bash /pg-sb-test.sh /repo/entrypoint.d/01-configure-postgres.sh'
