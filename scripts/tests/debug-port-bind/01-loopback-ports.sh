#!/usr/bin/env bash
# Verify database, JDWP and Mailpit ports publish on loopback by default.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# polarionctl.sh start runs against mocked docker and container CLIs (never a real start);
# the published -p arguments of the run command are asserted. The HTTP port is unchanged.
cat > /tmp/debug-port-test.sh <<'SCRIPT'
set -euo pipefail
CTL="$PWD/scripts/polarionctl.sh"
mock="$(mktemp -d)"
for cli in docker container; do
    cat > "$mock/$cli" <<'EOF'
#!/bin/bash
echo "$(basename "$0") $*" >> "$MOCK_LOG"
case "$1 ${2:-}" in
    "run -d") echo mock-container-id ;;
    *) exit 0 ;;
esac
EOF
    chmod +x "$mock/$cli"
done

start() { # start <runtime> [VAR=value ...]: one start, the run command is logged
    local rt="$1"
    shift
    : > "$mock/log"
    env -i PATH="$mock:/usr/bin:/bin" HOME="$mock" MOCK_LOG="$mock/log" POLARION_TZ=UTC \
        POLARION_RUNTIME="$rt" POLARION_CONTAINER_NAME=polarion-port-test \
        POLARION_START_TIMEOUT=1 POLARION_START_POLL_INTERVAL=1 \
        "$@" bash "$CTL" start </dev/null > "$mock/out" 2>&1 || true
    grep -q " run -d " "$mock/log" || { cat "$mock/out"; echo "FAIL: $rt start did not reach the run command"; exit 1; }
}
publishes() { # publishes <host:port spec>: true when the logged run command has -p <spec>
    grep -qE -- "(^| )-p $1( |\$)" "$mock/log"
}
expect() { # expect <label> <spec>
    publishes "$2" || { cat "$mock/log"; echo "FAIL: $1: expected -p $2"; exit 1; }
    [ "$(grep -oE -- "-p [^ ]*:${2##*:}( |\$)" "$mock/log" | wc -l)" -eq 1 ] \
        || { cat "$mock/log"; echo "FAIL: $1: container port ${2##*:} published more than once"; exit 1; }
    echo "OK: $1 -> -p $2"
}
forbid() { # forbid <label> <spec>
    if publishes "$2"; then cat "$mock/log"; echo "FAIL: $1: unexpected -p $2"; exit 1; fi
    echo "OK: $1 does not publish -p $2"
}

echo "-- docker: defaults --"
start docker
expect "docker database" "127.0.0.1:5433:5433"
expect "docker JDWP" "127.0.0.1:5005:5005"
expect "docker Mailpit" "127.0.0.1:8025:8025"
expect "docker HTTP (unchanged, all interfaces)" "80:80"
forbid "docker database" "5433:5433"
forbid "docker JDWP" "5005:5005"
forbid "docker Mailpit" "8025:8025"

echo "-- docker: POLARION_DEBUG_BIND_HOST overrides the three debug ports only --"
start docker POLARION_DEBUG_BIND_HOST=0.0.0.0
expect "docker database, override" "0.0.0.0:5433:5433"
expect "docker JDWP, override" "0.0.0.0:5005:5005"
expect "docker Mailpit, override" "0.0.0.0:8025:8025"
expect "docker HTTP, override" "80:80"

echo "-- docker: POLARION_BIND_HOST is not applied to any of the debug ports --"
start docker POLARION_BIND_HOST=0.0.0.0
expect "docker database, BIND_HOST set" "127.0.0.1:5433:5433"
expect "docker JDWP, BIND_HOST set" "127.0.0.1:5005:5005"
expect "docker HTTP, BIND_HOST set" "80:80"
start docker POLARION_HTTP_PORT=8080
expect "docker HTTP port override" "8080:80"

echo "-- container (Apple): debug ports follow POLARION_DEBUG_BIND_HOST, HTTP follows POLARION_BIND_HOST --"
start container
expect "container database" "127.0.0.1:5433:5433"
expect "container JDWP" "127.0.0.1:5005:5005"
expect "container Mailpit" "127.0.0.1:8025:8025"
expect "container HTTP (POLARION_BIND_HOST default)" "127.0.0.1:80:80"
start container POLARION_DEBUG_BIND_HOST=192.168.0.2 POLARION_BIND_HOST=0.0.0.0
expect "container database, override" "192.168.0.2:5433:5433"
expect "container JDWP, override" "192.168.0.2:5005:5005"
expect "container Mailpit, override" "192.168.0.2:8025:8025"
expect "container HTTP, BIND_HOST override" "0.0.0.0:80:80"

echo "✅ debug and Mailpit ports bind to loopback by default; HTTP binding unchanged"
SCRIPT
bash /tmp/debug-port-test.sh
