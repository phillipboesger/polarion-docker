#!/usr/bin/env bash
# The base image installs Polarion from the mounted ZIP, and a second container keeps the data.
# Needs a real installer in data/, so only build-and-push.yml runs it.
#
#   03-first-start.sh [image]
set -euo pipefail
image="${1:-polarion-base:test}"
name=polarion-base-test

cleanup() {
  docker rm -f "$name" >/dev/null 2>&1 || true
  docker volume rm -f polarion-base-svn polarion-base-extensions >/dev/null 2>&1 || true
}
trap cleanup EXIT
cleanup

start() {
  docker run -d --name "$name" --platform linux/amd64 -p 127.0.0.1:8080:80 \
    -v "$PWD/data:/installer:ro" -v polarion-base-svn:/data/svn -v polarion-base-extensions:/data/extensions \
    "$image" >/dev/null
  wait_for_polarion
}
wait_for_polarion() {
  for _ in $(seq 1 150); do
    if [ "$(docker inspect -f '{{.State.Running}}' "$name")" != true ]; then break; fi
    if docker exec "$name" grep -q 'Polarion started:  \[ TIME' /var/log/polarion/polarion.log 2>/dev/null; then
      curl -fsS -o /dev/null --retry 10 --retry-delay 6 --retry-all-errors http://127.0.0.1:8080/polarion/
      return 0
    fi
    sleep 8
  done
  echo "FAIL: Polarion did not start"
  docker logs --tail 80 "$name"
  docker exec "$name" tail -n 80 /var/log/polarion/polarion.log || true
  exit 1
}
svn_admin() {
  docker exec "$name" svn "$@" --non-interactive --no-auth-cache --username admin --password admin
}

start
svn_admin mkdir -m "test marker" http://localhost/repo-local/first-start-test
echo "OK: the first start installs Polarion, a user can commit"

docker rm -f "$name" >/dev/null
start
grep -qx 'first-start-test/' <<<"$(svn_admin ls http://localhost/repo-local/)" || { echo "FAIL: the commit is gone in the second container"; exit 1; }
echo "OK: a new container with the same volumes keeps the repository"

docker restart -t 120 "$name" >/dev/null
# The log still has the line of the first start, so ask the server itself.
curl -fsS -o /dev/null --retry 60 --retry-delay 8 --retry-all-errors http://127.0.0.1:8080/polarion/ ||
  { docker logs --tail 80 "$name"; echo "FAIL: Polarion is not reachable after a restart"; exit 1; }
# /polarion/ can answer before the SVN side is ready (503 on 2026-12-22), so give svn two more minutes.
for try in $(seq 1 15); do
  grep -qx 'first-start-test/' <<<"$(svn_admin ls http://localhost/repo-local/ 2>/dev/null || true)" && break
  [ "$try" = 15 ] && { svn_admin ls http://localhost/repo-local/ || true; echo "FAIL: the repository is not reachable after a restart"; exit 1; }
  sleep 8
done
installs="$(docker logs "$name" 2>&1 | grep -c 'First start: installing')"
[ "$installs" = 1 ] || { echo "FAIL: Polarion was installed $installs times in one container"; exit 1; }
echo "OK: a restart does not install again"
