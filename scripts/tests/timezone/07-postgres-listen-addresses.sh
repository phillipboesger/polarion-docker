#!/usr/bin/env bash
# Verify listen_addresses config stays in sync, without growing unbounded.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# Same script as the timezone step above (01-configure-postgres.sh configures both
# listen_addresses and timezone/log_timezone in one pass), same tz-test:ci image,
# same real initdb-created postgresql.conf — just asserting the OTHER guard in that
# file. Regression test for #83: the original code unconditionally commented out the
# previous listen_addresses line and appended a fresh one on every container start,
# so postgresql.conf grew by two lines per restart forever.
cat > /tmp/pg-listen-test.sh <<'EOF'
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

# NOTE: a live-line-count assertion alone is not enough here — the ORIGINAL bug
# comments out the previously-appended active line before appending a new one, so
# exactly 1 active line is true on every single run even though the file grows by
# one commented-out line every time. The real regression signal is the TOTAL count
# (live + commented-out) and the file's line count staying flat from the second run
# onward, once the guard has had one run to settle.
. /opt/tz/01-configure-postgres.sh >/dev/null 2>&1 || true
live_count=$(grep -cxF "listen_addresses = '*'" "$PG_CONF" || true)
if [ "$live_count" != "1" ]; then
    echo "FAIL: after the first start, expected exactly 1 active listen_addresses line, got $live_count"
    grep -E "^listen_addresses|^#listen_addresses" "$PG_CONF" || true
    exit 1
fi
base_total=$(grep -c "listen_addresses" "$PG_CONF" || true)
base_lines=$(wc -l < "$PG_CONF")

for i in 2 3 4 5; do
    . /opt/tz/01-configure-postgres.sh >/dev/null 2>&1 || true
    live_count=$(grep -cxF "listen_addresses = '*'" "$PG_CONF" || true)
    total_count=$(grep -c "listen_addresses" "$PG_CONF" || true)
    total_lines=$(wc -l < "$PG_CONF")
    if [ "$live_count" != "1" ] || [ "$total_count" != "$base_total" ] || [ "$total_lines" != "$base_lines" ]; then
        echo "FAIL: after start #$i, expected 1 active line and $base_total total listen_addresses line(s) in a $base_lines-line file, got $live_count active / $total_count total in a $total_lines-line file (config growing unbounded on restart)"
        grep -nE "listen_addresses" "$PG_CONF" || true
        exit 1
    fi
done
echo "OK: listen_addresses stays at exactly 1 active line across 5 restarts, and the total listen_addresses line count ($base_total) and file size ($base_lines lines) never grow after the first start"
EOF

docker run --rm -v /tmp/pg-listen-test.sh:/pg-listen-test.sh:ro tz-test:ci bash /pg-listen-test.sh
