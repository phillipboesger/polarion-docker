#!/usr/bin/env bash
# Verify PostgreSQL timezone config stays in sync, including on revert.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# Written to a file and mounted in rather than passed via "docker run ... bash -c"
# so the script's own single/double quoting (postgresql.conf's "timezone = 'X'"
# syntax) never has to fight the outer shell's quoting.
cat > /tmp/pg-tz-test.sh <<'EOF'
#!/bin/bash
set -e
if ! su postgres -c "/usr/lib/postgresql/*/bin/initdb -D /tmp/pgdata" >/tmp/initdb.log 2>&1; then
    echo "FAIL: initdb failed:"
    cat /tmp/initdb.log
    exit 1
fi
mkdir -p /opt/polarion/data
ln -s /tmp/pgdata /opt/polarion/data/postgres-data
PG_CONF=/tmp/pgdata/postgresql.conf

apply_pg_tz() {
    echo "$1" > /etc/timezone
    . /opt/tz/01-configure-postgres.sh >/dev/null 2>&1 || true
}

# A -> B -> B -> C -> B -> B: the repeat and the revert-to-a-prior-zone are both
# deliberate. An earlier version of this fix used an unanchored substring match to
# decide whether a rewrite was needed, which also matched its own commented-out
# line — so reverting to zone B after C silently kept Postgres on C.
for z in Etc/UTC Etc/GMT-5 Etc/GMT-5 Etc/GMT-8 Etc/GMT-5 Etc/GMT-5; do
    apply_pg_tz "$z"
    active="$(grep -E "^timezone = '${z}'" "$PG_CONF" || true)"
    if [ -z "$active" ]; then
        echo "FAIL: after setting $z, postgresql.conf timezone is not active:"
        grep -E "^timezone|^#timezone" "$PG_CONF"
        exit 1
    fi
    tz_count=$(grep -cE "^timezone = " "$PG_CONF")
    logtz_count=$(grep -cE "^log_timezone = " "$PG_CONF")
    if [ "$tz_count" != "1" ] || [ "$logtz_count" != "1" ]; then
        echo "FAIL: after setting $z, expected exactly 1 active timezone/log_timezone line, got $tz_count/$logtz_count (config growing unbounded on restart)"
        exit 1
    fi
done
echo "OK: PostgreSQL timezone/log_timezone track every change, including reverting to a prior zone, without growing unbounded"

# initdb ships this commented out, so the earlier version of this check (asserting
# it's still commented) could never fail regardless of correctness. Uncomment it
# first, then apply a zone the loop above didn't just leave active (Etc/GMT-3,
# never used yet) so the idempotency guard can't skip the rewrite and hide a
# regression — to prove the timezone sed pattern, anchored on "=" since round 4,
# leaves an unrelated, already-active setting alone instead of also matching and
# re-commenting it.
sed -i "s/^#timezone_abbreviations/timezone_abbreviations/" "$PG_CONF"
apply_pg_tz "Etc/GMT-3"
if ! grep -q "^timezone_abbreviations" "$PG_CONF"; then
    echo "FAIL: timezone_abbreviations was commented out — the timezone sed pattern is matching more than intended"
    exit 1
fi
echo "OK: timezone_abbreviations left untouched by the timezone sed pattern"
EOF

docker run --rm -v /tmp/pg-tz-test.sh:/pg-tz-test.sh:ro tz-test:ci bash /pg-tz-test.sh
