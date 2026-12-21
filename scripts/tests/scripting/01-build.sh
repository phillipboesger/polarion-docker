#!/usr/bin/env bash
# Build isolated scripting test image.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# No licensed Polarion ZIP needed: a real PostgreSQL cluster (like the image's,
# listening on port 5433 with a /usr/lib/postgresql/current symlink) exercises the
# REAL 03-configure-script-monitor-db.sh — run twice, to prove the setup is
# idempotent across container restarts — and the REAL 04-configure-properties.sh
# against a minimal polarion.properties fixture.
mkdir -p /tmp/scripting-test-ctx/entrypoint.d
cp entrypoint.d/03-configure-script-monitor-db.sh entrypoint.d/04-configure-properties.sh /tmp/scripting-test-ctx/entrypoint.d/

cat > /tmp/scripting-test-ctx/run-tests.sh <<'EOF'
#!/bin/bash
set -e
fail() { echo "FAIL: $*"; exit 1; }
ok() { echo "OK: $*"; }
PG_BIN=/usr/lib/postgresql/current/bin
PGDATA=/tmp/pgdata
PGPORT=5433
PGSOCK=/var/run/postgresql
mkdir -p "$PGSOCK" && chown postgres:postgres "$PGSOCK"
sudo -u postgres "$PG_BIN/initdb" -D "$PGDATA" --auth-local=trust --auth-host=md5 >/tmp/initdb.log 2>&1 || fail "initdb failed: $(tail -5 /tmp/initdb.log)"
# Mirror entrypoint.d/01-configure-postgres.sh: external TCP access with passwords,
# so the Script Monitor's monitoringDb.connectionUri would work as-is.
echo "host all all 0.0.0.0/0 md5" >> "$PGDATA/pg_hba.conf"
sudo -u postgres "$PG_BIN/pg_ctl" -D "$PGDATA" -l /tmp/pg.log -o "-p $PGPORT -k $PGSOCK -c listen_addresses='*'" start
for _ in $(seq 1 30); do sudo -u postgres "$PG_BIN/pg_isready" -h "$PGSOCK" -p $PGPORT >/dev/null 2>&1 && break; sleep 1; done
sudo -u postgres "$PG_BIN/pg_isready" -h "$PGSOCK" -p $PGPORT || fail "PostgreSQL not ready on port $PGPORT"

# --- 03: Script Monitor role/database, safe on every restart -------------------------------
. /opt/polarion/entrypoint.d/03-configure-script-monitor-db.sh || fail "03-configure-script-monitor-db.sh failed on first run"
. /opt/polarion/entrypoint.d/03-configure-script-monitor-db.sh || fail "03-configure-script-monitor-db.sh failed on second run"

sudo -u postgres "$PG_BIN/psql" -h "$PGSOCK" -p $PGPORT -d postgres -tAc \
  "SELECT pg_get_userbyid(datdba) FROM pg_database WHERE datname='scripting'" | grep -qx scripting \
  || fail "database 'scripting' missing or not owned by role 'scripting'"
sudo -u postgres "$PG_BIN/psql" -h "$PGSOCK" -p $PGPORT -d postgres -tAc \
  "SELECT rolsuper FROM pg_roles WHERE rolname='scripting'" | grep -qx f \
  || fail "role 'scripting' missing or unexpectedly superuser"
ok "role and database 'scripting' exist, owned by 'scripting', not superuser (created once, second run a no-op)"

# The Script Monitor connects over TCP with the role password, exactly like
# Polarion's monitoringDb.connectionUri does inside the image.
PGPASSWORD=scripting "$PG_BIN/psql" -h 127.0.0.1 -p $PGPORT -U scripting -d scripting \
  -c "CREATE TABLE script_monitor_ci (id int)" >/dev/null || fail "TCP login as 'scripting' (password) or CREATE TABLE failed"
PGPASSWORD=scripting "$PG_BIN/psql" -h 127.0.0.1 -p $PGPORT -U scripting -d scripting \
  -c "DROP TABLE script_monitor_ci" >/dev/null || fail "DROP TABLE as 'scripting' failed"
if PGPASSWORD=wrong "$PG_BIN/psql" -h 127.0.0.1 -p $PGPORT -U scripting -d scripting -c "SELECT 1" >/dev/null 2>&1; then
  fail "TCP login with a wrong password succeeded, so the password check proves nothing"
fi
ok "role 'scripting' logs in over TCP only with its password and can create/drop tables"

# --- 04: scripting polarion.properties defaults --------------------------------------------
PROPS=/opt/polarion/etc/polarion.properties
printf 'com.siemens.polarion.license.salt.enabled=false\n# End property file\n' > "$PROPS"
run04() { ( unset SALT_LICENSE_SERVER POLARION_COPILOT_ENABLED; MAILPIT_EMBEDDED=false; export MAILPIT_EMBEDDED; . /opt/polarion/entrypoint.d/04-configure-properties.sh ); }
SCRIPTING_PARAMS=(
  "com.siemens.polarion.scripting.enabled=true"
  "com.siemens.polarion.scripting.scheduledScripts.enabled=true"
  "com.siemens.polarion.scripting.monitoringDb.connectionUri=postgresql://scripting:scripting@localhost:5433/scripting"
  "com.siemens.polarion.scripting.monitoringDb.preserveHours=720"
  "com.siemens.polarion.scripting.maxScriptExecutionTime=60"
  "com.siemens.polarion.scripting.maxTotalScriptsExecutionTime=120"
  "com.polarion.scripting.servlet.enabled=true"
)
for i in 1 2; do
  run04 >/dev/null
  for param in "${SCRIPTING_PARAMS[@]}"; do
    count="$(grep -cxF "$param" "$PROPS")"
    [ "$count" = 1 ] || fail "start #$i: '$param' appears $count time(s), expected exactly 1"
  done
  grep -q 'allowedSecurityServiceMethods' "$PROPS" && fail "com.polarion.scripting.allowedSecurityServiceMethods must stay blocked"
done
ok "04 writes every scripting property exactly once on first and repeat start, allowedSecurityServiceMethods stays absent"
echo "ALL SCRIPTING TESTS PASSED"
EOF

cat > /tmp/scripting-test-ctx/Dockerfile <<'EOF'
FROM ubuntu:24.04
RUN apt-get -y update && \
  apt-get -y install --no-install-recommends postgresql sudo && \
  apt-get clean && rm -rf /var/lib/apt/lists/*
# Same symlink layout the real image creates (Dockerfile): PG_BIN=/usr/lib/postgresql/current/bin
RUN ln -sfn "$(find /usr/lib/postgresql -mindepth 1 -maxdepth 1 -type d | sort -V | tail -n1)" /usr/lib/postgresql/current && \
  mkdir -p /opt/polarion/entrypoint.d /opt/polarion/etc
COPY entrypoint.d/03-configure-script-monitor-db.sh entrypoint.d/04-configure-properties.sh /opt/polarion/entrypoint.d/
COPY run-tests.sh /run-tests.sh
RUN sed -i 's/\r//' /opt/polarion/entrypoint.d/*.sh /run-tests.sh && chmod +x /run-tests.sh
EOF

docker build -q -t scripting-test:ci /tmp/scripting-test-ctx
echo "✅ Scripting test image built"
