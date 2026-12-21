#!/usr/bin/env bash
# Build isolated shutdown test image.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# No licensed Polarion ZIP needed: `service` and `pg_ctl` are stubbed as fake
# executables that log their own invocation to a file, so this exercises the REAL
# polarion_starter.sh (COPYed from this checkout) against a fake environment instead
# of duplicating its logic. Regression coverage for #80 (SIGTERM/INT now stop
# Polarion/Apache/PostgreSQL in order instead of the container being SIGKILLed once
# Docker's stop grace period runs out) and #87 (a failed entrypoint.d script is
# reported in the final startup message instead of being silently swallowed).
mkdir -p /tmp/shutdown-test-ctx/entrypoint.d
cp polarion_starter.sh /tmp/shutdown-test-ctx/

cat > /tmp/shutdown-test-ctx/entrypoint.d/01-fail.sh <<'EOF'
#!/bin/bash
echo "simulating a failed entrypoint step"
return 1
EOF

cat > /tmp/shutdown-test-ctx/service <<'EOF'
#!/bin/bash
echo "STUB service $*" >> /tmp/shutdown-log
exit 0
EOF

cat > /tmp/shutdown-test-ctx/pg_ctl <<'EOF'
#!/bin/bash
echo "STUB pg_ctl $*" >> /tmp/shutdown-log
exit 0
EOF

cat > /tmp/shutdown-test-ctx/Dockerfile <<'EOF'
FROM ubuntu:24.04
# Only "sudo" plus a bare "postgres" system account are needed here — the real
# PostgreSQL package isn't, since pg_ctl itself is stubbed out below.
RUN apt-get -y update && \
  apt-get -y install --no-install-recommends sudo && \
  apt-get clean && rm -rf /var/lib/apt/lists/* && \
  useradd --system --no-create-home postgres
RUN mkdir -p /opt/polarion/entrypoint.d /opt/polarion/data/postgres-data /usr/lib/postgresql/current/bin
COPY entrypoint.d/01-fail.sh /opt/polarion/entrypoint.d/01-fail.sh
COPY polarion_starter.sh /polarion_root/polarion_starter.sh
COPY service /usr/local/bin/service
COPY pg_ctl /usr/lib/postgresql/current/bin/pg_ctl
RUN chmod +x /opt/polarion/entrypoint.d/01-fail.sh /polarion_root/polarion_starter.sh \
  /usr/local/bin/service /usr/lib/postgresql/current/bin/pg_ctl
# Pre-created world-writable, at build time: whichever stub writes to it FIRST at
# runtime (root via the "service" stub, or the "postgres" user via "sudo -u postgres"
# in the pg_ctl stub) must not end up implicitly owning it at a mode the other can't
# append to.
RUN touch /tmp/shutdown-log && chmod 666 /tmp/shutdown-log
WORKDIR /polarion_root
EOF

docker build -q -t shutdown-test:ci /tmp/shutdown-test-ctx
echo "✅ Shutdown test image built"
