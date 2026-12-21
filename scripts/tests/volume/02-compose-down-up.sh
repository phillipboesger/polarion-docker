#!/usr/bin/env bash
# Verify Compose data survives down and up.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# CI-only (starts real containers; never run this step locally). Uses only the
# public alpine:3 image, never the licensed Polarion image: an override file
# swaps the service image and entrypoint, so this exercises the real volume
# declarations of docker-compose.yml against a trivial container. The probe
# file must live on after `down` + `up` (named volumes are kept), and only
# `down -v` may delete it.
cat > /tmp/volume-survival-override.yml <<'EOF'
services:
  polarion:
    image: alpine:3
    platform: linux/amd64
    entrypoint: ["sleep", "300"]
    ports: !reset []
    healthcheck: {disable: true}
EOF
compose() { docker compose -f docker-compose.yml -f /tmp/volume-survival-override.yml "$@"; }

compose up -d
compose exec -T polarion sh -c 'mkdir -p /opt/polarion/data/svn && echo probe > /opt/polarion/data/svn/probe'
compose down
compose up -d
if ! compose exec -T polarion test -f /opt/polarion/data/svn/probe; then
  compose logs
  echo "FAIL: the SVN data volume did not survive 'docker compose down' + 'up'"
  compose down -v
  exit 1
fi
echo "OK: the probe file survived down + up (named volumes are kept)"
compose down -v
for vol in polarion_repo polarion_extensions; do
  if docker volume inspect "$vol" >/dev/null 2>&1; then
    echo "FAIL: 'down -v' left the volume '$vol' behind"
    exit 1
  fi
done
echo "OK: 'down -v' removed both volumes"
echo "✅ Compose data volumes survive a recreate and are removed only by down -v"
