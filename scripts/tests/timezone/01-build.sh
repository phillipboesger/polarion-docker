#!/usr/bin/env bash
# Build isolated timezone test image.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# Standalone image (not the full Polarion Dockerfile, no licensed ZIP needed) that
# replicates just the tzdata/JVM layer entrypoint.d/00-configure-timezone.sh and
# entrypoint.d/01-configure-postgres.sh depend on, so this job stays fast and runs
# on every PR from anyone. It COPYs the real scripts from this checkout, so it always
# tests what would actually ship, not a duplicated copy of the logic. Built from a
# dedicated context dir, not the checkout root, so nothing needs cleaning up after.
mkdir -p /tmp/tz-test-ctx
cp entrypoint.d/00-configure-timezone.sh entrypoint.d/01-configure-postgres.sh /tmp/tz-test-ctx/

# Fixed-offset, DST-free zones (Etc/GMT-N) so assertions never depend on the date
# this job happens to run on. Also probes the JVM (jshell), not just glibc's `date`
# — the two resolve timezone via different mechanisms (env var vs. symlink-target
# name vs. byte-content matching) and have silently disagreed with each other in
# every prior version of this feature; a check that only looks at `date` would have
# missed every one of those bugs. Each value is captured twice — once inherited
# normally, once under "env -i" — because Apache/PostgreSQL/Polarion in the real
# image start via "service", which drops TZ from the environment entirely; a fix
# that only works when TZ is inherited directly is not actually fixed.
cat > /tmp/tz-test-ctx/tz-test-runner.sh <<'EOF'
#!/bin/bash
. /opt/tz/00-configure-timezone.sh
echo "TZFILE=$(cat /etc/timezone 2>/dev/null || echo MISSING)"
echo "OFFSET=$(date +%z)"
echo "JVM_ZONE=$(echo 'System.out.println(java.util.TimeZone.getDefault().getID());' | jshell -q - 2>&1 | tail -1)"
echo "ENVI_OFFSET=$(env -i PATH="$PATH" date +%z)"
echo "ENVI_JVM_ZONE=$(env -i PATH="$PATH" bash -c "echo 'System.out.println(java.util.TimeZone.getDefault().getID());' | jshell -q -" 2>&1 | tail -1)"
EOF

cat > /tmp/tz-test-ctx/Dockerfile <<'EOF'
FROM eclipse-temurin:21-jdk
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get -y update && \
  apt-get -y install --no-install-recommends tzdata postgresql && \
  apt-get clean && rm -rf /var/lib/apt/lists/* && \
  cp --remove-destination /usr/share/zoneinfo/Etc/UTC /etc/localtime && \
  rm -f /etc/timezone
COPY 00-configure-timezone.sh /opt/tz/00-configure-timezone.sh
COPY 01-configure-postgres.sh /opt/tz/01-configure-postgres.sh
COPY tz-test-runner.sh /tz-test-runner.sh
RUN sed -i 's/\r//' /opt/tz/*.sh /tz-test-runner.sh && chmod +x /tz-test-runner.sh
EOF

docker build -q -t tz-test:ci /tmp/tz-test-ctx
echo "✅ Timezone test image built"
