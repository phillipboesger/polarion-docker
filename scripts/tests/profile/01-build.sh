#!/usr/bin/env bash
# Build isolated profile test image.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# No licensed Polarion ZIP needed: a real PostgreSQL cluster exercises the REAL
# 01-configure-postgres.sh / 02-start-postgres.sh (dev vs prod listening, restart
# idempotency), the REAL polarion_starter.sh proves a typo'd POLARION_PROFILE is
# fatal (no later script runs) while any other failure is fatal only in prod, and the
# REAL 04-configure-properties.sh / 06-configure-java.sh / 08-reset-admin-password.sh /
# 60-mailpit.sh are sourced against fixtures for the dev/prod value assertions.
# polarionctl.sh runs against a mocked docker CLI (never a real start).
mkdir -p /tmp/profile-test-ctx/entrypoint.d /tmp/profile-test-ctx/scripts
cp entrypoint.d/*.sh /tmp/profile-test-ctx/entrypoint.d/
cp polarion_starter.sh /tmp/profile-test-ctx/
cp scripts/polarionctl.sh scripts/polarion-runtime-lib.sh /tmp/profile-test-ctx/scripts/

cat > /tmp/profile-test-ctx/run-tests.sh <<'EOF'
#!/bin/bash
set -u
fail() { echo "FAIL: $*"; exit 1; }
ok() { echo "OK: $*"; }
EP=/opt/polarion/entrypoint.d

echo "-- 00-load-profile.sh: selection and profile-derived defaults --"
profile_state() {
    (
        unset POLARION_PROFILE JDWP_ENABLED MAILPIT_EMBEDDED POLARION_RESET_ADMIN_PASSWORD
        if [ "$#" -gt 0 ]; then export "$@"; fi
        source "$EP/00-load-profile.sh" >/dev/null 2>&1 || { echo ERROR; return 0; }
        echo "profile=${POLARION_PROFILE} jdwp=${JDWP_ENABLED} mailpit=${MAILPIT_EMBEDDED:-unset} reset=${POLARION_RESET_ADMIN_PASSWORD}"
    )
}
check_state() { # check_state <label> <expected> [env assignments...]
    local label="$1" expected="$2" got
    shift 2
    got="$(profile_state "$@")"
    [ "$got" = "$expected" ] || { echo "FAIL: $label: expected '$expected', got '$got'"; exit 1; }
    echo "OK: $label -> $got"
}
check_state "no POLARION_PROFILE" "profile=dev jdwp=true mailpit=unset reset=true"
check_state "empty POLARION_PROFILE" "profile=dev jdwp=true mailpit=unset reset=true" "POLARION_PROFILE="
check_state "explicit dev" "profile=dev jdwp=true mailpit=unset reset=true" "POLARION_PROFILE=dev"
check_state "prod defaults" "profile=prod jdwp=false mailpit=false reset=false" "POLARION_PROFILE=prod"
check_state "explicit values beat prod" "profile=prod jdwp=true mailpit=true reset=true" \
    "POLARION_PROFILE=prod" "JDWP_ENABLED=true" "MAILPIT_EMBEDDED=true" "POLARION_RESET_ADMIN_PASSWORD=true"
check_state "explicit values beat dev" "profile=dev jdwp=true mailpit=unset reset=false" \
    "POLARION_PROFILE=dev" "JDWP_ENABLED=true" "POLARION_RESET_ADMIN_PASSWORD=false"
out="$(POLARION_PROFILE=prodd bash -c 'source "$0"' "$EP/00-load-profile.sh" 2>&1)"; rc=$?
[ "$rc" -ne 0 ] || fail "typo profile must fail"
grep -q "Valid values: dev, prod" <<<"$out" || { echo "FAIL: typo error must name the valid values"; echo "$out"; exit 1; }
out="$(POLARION_PROFILE=prod bash -c 'source "$0"' "$EP/00-load-profile.sh" 2>&1)"
grep -q "Polarion configuration profile: prod" <<<"$out" || fail "startup line with the active profile missing"
ok "typo rejected with valid values named, one startup line printed"

echo "-- polarion_starter.sh: which failures are fatal --"
t="$(mktemp -d)"
cp "$EP/00-load-profile.sh" "$t/"
printf 'return 1\n' > "$t/01-fail.sh"
printf 'echo marker-ok > /tmp/marker-ok\n' > "$t/99-marker.sh"
chmod +x "$t"/*.sh
rm -f /tmp/marker-ok
POLARION_PROFILE=prodd ENTRYPOINT_DIR="$t" bash /polarion_root/polarion_starter.sh > /tmp/starter.log 2>&1
[ "$?" -ne 0 ] || fail "typo profile: starter must exit non-zero"
[ ! -e /tmp/marker-ok ] || fail "no later script may run after a fatal profile error"
grep -q "FATAL: profile selection failed" /tmp/starter.log || fail "fatal message missing"
grep -q "01-fail" /tmp/starter.log && fail "later scripts ran after a fatal profile error"
ok "typo profile: starter exits non-zero before any later script runs"
rm -f /tmp/marker-ok
POLARION_PROFILE=dev ENTRYPOINT_DIR="$t" bash /polarion_root/polarion_starter.sh > /tmp/starter2.log 2>&1 &
spid=$!
for _ in $(seq 1 60); do grep -q "startup sequence complete" /tmp/starter2.log 2>/dev/null && break; sleep 1; done
kill "$spid" 2>/dev/null
wait "$spid" 2>/dev/null
[ -e /tmp/marker-ok ] || fail "valid profile: later scripts must run"
grep -q "WARNING: entrypoint scripts failed: 01-fail.sh" /tmp/starter2.log || fail "other failures must stay non-fatal (WARNING)"
grep -q "Polarion configuration profile: dev" /tmp/starter2.log || fail "dev startup line missing"
ok "valid profile: failure of 01-fail.sh stays non-fatal, chain continues"
rm -f /tmp/marker-ok
POLARION_PROFILE=prod ENTRYPOINT_DIR="$t" timeout 60 bash /polarion_root/polarion_starter.sh > /tmp/starter3.log 2>&1
[ "$?" -eq 1 ] || fail "prod: a failed script must end the container with exit code 1"
[ ! -e /tmp/marker-ok ] || fail "prod: no later script may run after a failure"
grep -q "FATAL: 01-fail.sh failed" /tmp/starter3.log || fail "prod: fatal message missing"
grep -q "Shutdown complete" /tmp/starter3.log || fail "prod: started services must be shut down"
ok "prod profile: failure of 01-fail.sh ends the container"
mv "$t/01-fail.sh" "$t/06-configure-copilot.sh"
POLARION_PROFILE=prod ENTRYPOINT_DIR="$t" timeout 5 bash /polarion_root/polarion_starter.sh > /tmp/starter4.log 2>&1
[ -e /tmp/marker-ok ] || fail "prod: a failed optional step must not stop the chain"
grep -q "WARNING: entrypoint scripts failed: 06-configure-copilot.sh" /tmp/starter4.log || fail "prod: warning for the optional step missing"
ok "prod profile: a failed Copilot setup stays a warning"
POLARION_PROFILE=prodd bash /polarion_root/polarion_starter.sh > /tmp/starter-real.log 2>&1
[ "$?" -ne 0 ] || fail "typo profile: real entrypoint.d must also stop"
grep -q "01-configure-postgres" /tmp/starter-real.log && fail "real chain: later scripts ran after a fatal profile error"
ok "typo profile: the real entrypoint.d chain stops before 01-configure-postgres.sh"

echo "-- 04-configure-properties.sh: dev unchanged, prod hardened --"
mkdir -p /opt/polarion/etc
PROPS=/opt/polarion/etc/polarion.properties
run_chain() { # run_chain [env assignments...]: the real chain (00 then 04); KEEP=1 reuses the file
    (
        set +u # 04 reads bare $ALLOWED_HOSTS, which only exists when the user passed it
        unset POLARION_PROFILE SALT_LICENSE_SERVER POLARION_COPILOT_ENABLED SMTP_HOST SMTP_PORT MAILPIT_EMBEDDED
        if [ "$#" -gt 0 ]; then export "$@"; fi
        set -- # bash's `source` inherits the caller's positional params; 04 reads them for ALLOWED_HOSTS
        [ -n "${KEEP:-}" ] || printf '# End property file\n' > "$PROPS"
        source "$EP/00-load-profile.sh"
        source "$EP/04-configure-properties.sh"
    ) > /tmp/p04.log 2>&1
}
count_prop() { grep -cxF "$1" "$PROPS" 2>/dev/null || true; }
expect_prop() { # expect_prop <label> <param> [expected count, default 1]
    local label="$1" param="$2" want="${3:-1}" got
    got="$(count_prop "$param")"
    [ "$got" = "$want" ] || { echo "FAIL: $label: '$param' appears $got time(s), expected $want"; grep -n "$param" "$PROPS" 2>/dev/null || true; exit 1; }
}
run_chain
expect_prop "dev rest" "com.siemens.polarion.rest.enabled=true"
expect_prop "dev swagger" "com.siemens.polarion.rest.swaggerUi.enabled=true"
expect_prop "dev stack traces" "com.siemens.polarion.ui.showStackTraces=true"
expect_prop "dev servlet" "com.polarion.scripting.servlet.enabled=true"
expect_prop "dev max script" "com.siemens.polarion.scripting.maxScriptExecutionTime=60"
expect_prop "dev max total" "com.siemens.polarion.scripting.maxTotalScriptsExecutionTime=120"
expect_prop "dev preserve" "com.siemens.polarion.scripting.monitoringDb.preserveHours=720"
expect_prop "dev rest cors" "com.siemens.polarion.rest.cors.allowedOrigins=*"
expect_prop "dev tomcat cors origins" "com.siemens.polarion.tomcat.cors.allowedOrigins=*"
expect_prop "dev tomcat cors headers" "com.siemens.polarion.tomcat.cors.allowedHeaders=*"
expect_prop "dev tomcat cors methods" "com.siemens.polarion.tomcat.cors.allowedMethods=*"
expect_prop "dev mcp" "com.siemens.polarion.mcp.enabled=true"
expect_prop "dev scripting" "com.siemens.polarion.scripting.enabled=true"
expect_prop "dev scheduled scripts" "com.siemens.polarion.scripting.scheduledScripts.enabled=true"
expect_prop "dev monitor db" "com.siemens.polarion.scripting.monitoringDb.connectionUri=postgresql://scripting:scripting@localhost:5433/scripting"
expect_prop "dev rest api token" "com.siemens.polarion.rest.security.restApiToken.enabled=true"
run_chain
cp "$PROPS" /tmp/dev-default.props
run_chain "POLARION_PROFILE=dev"
diff /tmp/dev-default.props "$PROPS" || fail "POLARION_PROFILE=dev must behave exactly like unset"
ok "dev profile: all dev defaults written exactly once, identical with and without the variable"
run_chain "POLARION_PROFILE=prod"
expect_prop "prod swagger" "com.siemens.polarion.rest.swaggerUi.enabled=false"
expect_prop "prod stack traces" "com.siemens.polarion.ui.showStackTraces=false"
expect_prop "prod servlet" "com.polarion.scripting.servlet.enabled=false"
expect_prop "prod max script" "com.siemens.polarion.scripting.maxScriptExecutionTime=10"
expect_prop "prod max total" "com.siemens.polarion.scripting.maxTotalScriptsExecutionTime=10"
expect_prop "prod preserve" "com.siemens.polarion.scripting.monitoringDb.preserveHours=168"
expect_prop "prod rest cors" "com.siemens.polarion.rest.cors.allowedOrigins=*" 0
[ "$(grep -c "tomcat.cors" "$PROPS")" = 0 ] || fail "prod: no tomcat.cors.* line may exist"
expect_prop "prod rest still on" "com.siemens.polarion.rest.enabled=true"
expect_prop "prod mcp still on" "com.siemens.polarion.mcp.enabled=true"
expect_prop "prod scripting still on" "com.siemens.polarion.scripting.enabled=true"
[ "$(grep -c announcer.smtp "$PROPS")" = 0 ] || fail "prod without SMTP_HOST must not configure SMTP (catcher is off)"
run_chain "POLARION_PROFILE=prod"
for param in "com.siemens.polarion.rest.swaggerUi.enabled=false" "com.polarion.scripting.servlet.enabled=false" \
    "com.siemens.polarion.scripting.maxScriptExecutionTime=10" "com.siemens.polarion.scripting.monitoringDb.preserveHours=168"; do
    expect_prop "prod repeat" "$param"
done
run_chain "POLARION_PROFILE=prod" "SMTP_HOST=mail.example.com"
expect_prop "prod explicit SMTP_HOST" "announcer.smtp.host=mail.example.com"
run_chain "POLARION_PROFILE=dev"
run_chain "POLARION_PROFILE=prod" "KEEP=1"
expect_prop "dev->prod switch" "com.siemens.polarion.rest.swaggerUi.enabled=false"
expect_prop "dev->prod cors removed" "com.siemens.polarion.rest.cors.allowedOrigins=*" 0
printf 'com.siemens.polarion.rest.cors.allowedOrigins=https://app.example\n' >> "$PROPS"
run_chain "POLARION_PROFILE=prod" "KEEP=1"
expect_prop "prod keeps an operator's own CORS origin" "com.siemens.polarion.rest.cors.allowedOrigins=https://app.example"
ok "prod hardening applied, idempotent on restart, wins after a dev start on the same file, explicit SMTP_HOST still configured"

echo "-- 01-configure-postgres.sh + 02-start-postgres.sh: dev open, prod localhost-only --"
PG_BIN=/usr/lib/postgresql/current/bin
mkdir -p /opt/polarion/data /var/run/postgresql && chown postgres:postgres /var/run/postgresql
sudo -u postgres "$PG_BIN/initdb" -D /tmp/pgdata >/tmp/initdb.log 2>&1 || fail "initdb failed: $(tail -5 /tmp/initdb.log)"
ln -s /tmp/pgdata /opt/polarion/data/postgres-data
pg_run() { ( set +u; unset POLARION_PROFILE; if [ "$#" -gt 0 ]; then export "$@"; fi; set --; source "$EP/01-configure-postgres.sh" ) >/dev/null 2>&1; }
pg_run
grep -qxF "listen_addresses = '*'" /tmp/pgdata/postgresql.conf || fail "dev must listen on all addresses"
grep -q "host all all 0.0.0.0/0 md5" /tmp/pgdata/pg_hba.conf || fail "dev must add the external access rule"
ok "dev: listen '*' plus the 0.0.0.0/0 md5 rule (previous behaviour)"
pg_run "POLARION_PROFILE=prod"
grep -qxF "listen_addresses = 'localhost'" /tmp/pgdata/postgresql.conf || fail "prod must listen on localhost"
grep -qxF "listen_addresses = '*'" /tmp/pgdata/postgresql.conf && fail "prod must not keep the dev wildcard listening line active"
grep -q "host all all 0.0.0.0/0 md5" /tmp/pgdata/pg_hba.conf && fail "prod must not keep the external access rule"
base_total=$(grep -c "listen_addresses" /tmp/pgdata/postgresql.conf); base_lines=$(wc -l < /tmp/pgdata/postgresql.conf)
for i in 2 3 4 5; do
    pg_run "POLARION_PROFILE=prod"
    [ "$(grep -cxF "listen_addresses = 'localhost'" /tmp/pgdata/postgresql.conf)" = 1 ] || fail "prod restart #$i: not exactly 1 active line"
    [ "$(grep -c "listen_addresses" /tmp/pgdata/postgresql.conf)" = "$base_total" ] || fail "prod restart #$i: config growing unbounded"
    [ "$(wc -l < /tmp/pgdata/postgresql.conf)" = "$base_lines" ] || fail "prod restart #$i: file growing"
    [ "$(grep -c "host all all 0.0.0.0/0 md5" /tmp/pgdata/pg_hba.conf)" = 0 ] || fail "prod restart #$i: external rule re-added"
done
pg_run
grep -qxF "listen_addresses = '*'" /tmp/pgdata/postgresql.conf || fail "prod->dev switch must reopen wildcard listening"
ok "prod: localhost-only, no external rule, idempotent across 5 restarts, and the prod->dev switch reverts cleanly"
pg_run "POLARION_PROFILE=prod"
( export POLARION_PROFILE=prod; source "$EP/02-start-postgres.sh" ) >/dev/null 2>&1
for _ in $(seq 1 30); do sudo -u postgres "$PG_BIN/pg_isready" -h 127.0.0.1 -p 5433 >/dev/null 2>&1 && break; sleep 1; done
sudo -u postgres "$PG_BIN/pg_isready" -h 127.0.0.1 -p 5433 || fail "prod: internal TCP via localhost:5433 must still work"
if sudo -u postgres "$PG_BIN/pg_isready" -h "$(hostname -i | cut -d' ' -f1)" -p 5433; then fail "prod: PostgreSQL answers on the container's network address"; fi
grep -qxF "listen_addresses = 'localhost'" /tmp/pgdata/postgresql.conf || fail "02-start-postgres.sh must not override 01's listen_addresses"
sudo -u postgres "$PG_BIN/pg_ctl" -D /tmp/pgdata -m fast stop >/dev/null 2>&1
ok "prod: PostgreSQL reachable via localhost:5433 inside the container, 02 does not override the listening config"

echo "-- 06-configure-java.sh: JDWP default follows the profile --"
write_config() { printf 'export PSVN_JServer_opt="-server \\\n  -agentlib:jdwp=transport=dt_socket,server=y,suspend=n,address=*:5005 \\\n"\n' > /opt/polarion/etc/config.sh; }
jdwp_state() { ( set +u; unset JDWP_ENABLED; if [ "$#" -gt 0 ]; then export "$@"; fi; set --; write_config
    source "$EP/00-load-profile.sh" >/dev/null 2>&1
    source "$EP/06-configure-java.sh" >/dev/null 2>&1
    grep -c "agentlib:jdwp" /opt/polarion/etc/config.sh ); }
[ "$(jdwp_state "POLARION_PROFILE=dev")" = 1 ] || fail "dev must keep JDWP enabled"
[ "$(jdwp_state "POLARION_PROFILE=prod")" = 0 ] || fail "prod must disable JDWP"
[ "$(jdwp_state "POLARION_PROFILE=prod" "JDWP_ENABLED=true")" = 1 ] || fail "explicit JDWP_ENABLED=true must beat prod"
ok "JDWP: on in dev, off in prod, explicit true wins over prod"

echo "-- 08-reset-admin-password.sh: skipped in prod, watcher in dev --"
reset_jobs() { ( set +u; unset POLARION_PROFILE; if [ "$#" -gt 0 ]; then export "$@"; fi; set --; source "$EP/00-load-profile.sh" >/dev/null 2>&1; source "$EP/08-reset-admin-password.sh" >/dev/null 2>&1; jobs -p | wc -l ); }
[ "$(reset_jobs "POLARION_PROFILE=prod")" = 0 ] || fail "prod must skip the admin password reset entirely"
[ "$(reset_jobs "POLARION_PROFILE=dev")" = 1 ] || fail "dev must run the admin password reset watcher"
[ "$(reset_jobs "POLARION_PROFILE=prod" "POLARION_RESET_ADMIN_PASSWORD=true")" = 1 ] || fail "explicit reset=true must beat prod"
[ "$(reset_jobs "POLARION_PROFILE=dev" "POLARION_RESET_ADMIN_PASSWORD=false")" = 0 ] || fail "explicit reset=false must beat dev"
ok "admin password reset: watcher in dev, skipped in prod, explicit value wins"

echo "-- polarionctl.sh start: --profile and forwarding with a mocked docker CLI --"
mock="$(mktemp -d)"
# Own delimiter: this heredoc sits inside the run-tests.sh one, which ends at EOF.
cat > "$mock/docker" <<'MOCK'
#!/bin/bash
echo "docker $*" >> "$MOCK_LOG"
case "$1 ${2:-}" in
    "volume inspect") grep -qxF "$3" "$MOCK_VOLUMES" ;;
    "volume create") echo "$3" >> "$MOCK_VOLUMES" ;;
    "run -d") echo mock-container-id ;;
    *) exit 1 ;;
esac
MOCK
chmod +x "$mock/docker"
ctl() { # ctl [env assignments...] -- [extra polarionctl.sh args...]
    local env_args=() cli_args=() seen=false arg
    for arg in "$@"; do
        if [ "$arg" = "--" ]; then seen=true
        elif [ "$seen" = true ]; then cli_args+=("$arg")
        else env_args+=("$arg")
        fi
    done
    : > "$mock/log"; : > "$mock/volumes"
    env PATH="$mock:/usr/bin:/bin" MOCK_LOG="$mock/log" MOCK_VOLUMES="$mock/volumes" POLARION_TZ=UTC \
        POLARION_RUNTIME=docker POLARION_IMAGE=polarion:local POLARION_START_TIMEOUT=1 POLARION_START_POLL_INTERVAL=1 \
        "${env_args[@]}" bash /repo/scripts/polarionctl.sh start ${cli_args[@]+"${cli_args[@]}"} > "$mock/out" 2>&1 || true
}
assert_forwarded() { grep -qF -- "$1" "$mock/log" || { cat "$mock/log"; echo "FAIL: '$1' not passed to docker"; exit 1; }; }
assert_not_forwarded() { grep -qF -- "$1" "$mock/log" && { cat "$mock/log"; echo "FAIL: '$1' must not be passed to docker"; exit 1; } || true; }
ctl
assert_not_forwarded "POLARION_PROFILE="
assert_not_forwarded "JDWP_ENABLED"
assert_not_forwarded "POLARION_RESET_ADMIN_PASSWORD"
ok "unset profile/JDWP/reset forwarded nothing (image default dev applies)"
ctl POLARION_PROFILE=prod --
assert_forwarded "-e POLARION_PROFILE=prod"
ctl POLARION_PROFILE=prod -- --profile dev
assert_forwarded "-e POLARION_PROFILE=dev"
assert_not_forwarded "POLARION_PROFILE=prod"
ctl -- --profile prod
assert_forwarded "-e POLARION_PROFILE=prod"
ctl POLARION_RESET_ADMIN_PASSWORD=false --
assert_forwarded "-e POLARION_RESET_ADMIN_PASSWORD=false"
ctl POLARION_JDWP_ENABLED=true --
assert_forwarded "-e JDWP_ENABLED=true"
ctl
assert_not_forwarded "JDWP_ENABLED"
ok "--profile beats the env var, flags and env forwarded only when set"
ctl POLARION_PROFILE=bogus --
grep -q "Valid values: dev, prod" "$mock/out" || { cat "$mock/out"; fail "bogus POLARION_PROFILE must be rejected with the valid values"; }
grep -q "run -d" "$mock/log" && fail "bogus POLARION_PROFILE must stop before docker run"
ctl -- --profile bogus
grep -q "Valid values: dev, prod" "$mock/out" || { cat "$mock/out"; fail "bogus --profile must be rejected with the valid values"; }
grep -q "run -d" "$mock/log" && fail "bogus --profile must stop before docker run"
bash /repo/scripts/polarionctl.sh help | grep -q -- "--profile dev|prod" || fail "help text must document --profile"
ok "bad profiles rejected before any docker call, --profile documented in help"

echo "ALL PROFILE TESTS PASSED"
EOF

cat > /tmp/profile-test-ctx/Dockerfile <<'EOF'
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get -y update && \
  apt-get -y install --no-install-recommends postgresql sudo && \
  apt-get clean && rm -rf /var/lib/apt/lists/* && \
  ln -sfn "$(find /usr/lib/postgresql -mindepth 1 -maxdepth 1 -type d | sort -V | tail -n1)" /usr/lib/postgresql/current && \
  mkdir -p /opt/polarion/entrypoint.d /opt/polarion/etc /polarion_root
COPY entrypoint.d/*.sh /opt/polarion/entrypoint.d/
COPY polarion_starter.sh /polarion_root/polarion_starter.sh
COPY scripts/ /repo/scripts/
COPY run-tests.sh /run-tests.sh
RUN sed -i 's/\r//' /opt/polarion/entrypoint.d/*.sh /polarion_root/polarion_starter.sh /repo/scripts/* /run-tests.sh && \
  chmod +x /polarion_root/polarion_starter.sh /run-tests.sh
WORKDIR /polarion_root
EOF

docker build -q -t profile-test:ci /tmp/profile-test-ctx
echo "✅ Profile test image built"
