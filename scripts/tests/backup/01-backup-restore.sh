#!/usr/bin/env bash
# polarionctl.sh backup, restore, upgrade and reindex.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
#
# Backup and restore run for real, on volumes of their own and with a small image that only has
# svnadmin and tar. upgrade and reindex would touch a container, so they get a mocked docker CLI.
set -euo pipefail
export POLARION_RUNTIME=docker POLARION_TZ=UTC POLARION_CONTAINER_NAME=ctl-backup-test
export POLARION_IMAGE=ctl-backup:test
export POLARION_DATA_VOLUME=ctl-backup-svn POLARION_EXTENSIONS_VOLUME=ctl-backup-extensions
work="$(mktemp -d)"
cleanup() {
  docker volume rm -f "$POLARION_DATA_VOLUME" "$POLARION_EXTENSIONS_VOLUME" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT
fail() { echo "FAIL: $*"; exit 1; }
ctl() { bash scripts/polarionctl.sh "$@"; }
on_volumes() {
  docker run --rm --platform linux/amd64 -v "$POLARION_DATA_VOLUME:/svn" -v "$POLARION_EXTENSIONS_VOLUME:/extensions" \
    "$POLARION_IMAGE" bash -ec "$1"
}
must_fail() { # must_fail <expected message> <polarionctl.sh args...>
  local expected="$1"
  shift
  if ctl "$@" > "$work/out" 2>&1; then fail "'$*' must fail"; fi
  grep -qF -- "$expected" "$work/out" || { cat "$work/out"; fail "'$*' must say: $expected"; }
}

docker build -q --platform linux/amd64 -t "$POLARION_IMAGE" - >/dev/null <<'EOF'
FROM ubuntu:24.04
RUN apt-get update && apt-get install -y --no-install-recommends subversion
EOF

must_fail "there is no repository" backup "$work/empty.tar.gz"
[ -z "$(ls "$work" | grep empty)" ] || fail "a failed backup must not leave a file"
echo "OK: a failed backup leaves no file"

on_volumes '
  svnadmin create /svn/repo && svn mkdir -q -m one file:///svn/repo/one
  echo secret > /svn/passwd && echo marker > /svn/.polarion-docker-version
  echo plugin > /extensions/plugin.jar
  chown -R 1234:33 /svn /extensions && chmod -R g+w /svn'
ctl backup "$work/backup.tar.gz"
[ -n "$(find "$work/backup.tar.gz" -perm 600)" ] || fail "the backup must only be readable by its owner"
must_fail "already exists" backup "$work/backup.tar.gz"

on_volumes 'svn mkdir -q -m two file:///svn/repo/two; echo changed > /svn/passwd; echo x > /extensions/new.jar'
must_fail "not empty" restore "$work/backup.tar.gz"
on_volumes 'svn ls file:///svn/repo | grep -qx two/' || fail "a refused restore must not change anything"
echo broken > "$work/broken.tar.gz"
must_fail "The restore failed" restore "$work/broken.tar.gz" --replace
on_volumes 'svn ls file:///svn/repo | grep -qx two/' || fail "a broken archive must not change anything"
must_fail "Unknown option" restore "$work/backup.tar.gz" --force
echo "OK: restore refuses filled volumes, broken archives and unknown options without touching the data"

check='
  [ "$(svn ls file:///svn/repo)" = one/ ]
  [ "$(cat /svn/passwd /svn/.polarion-docker-version)" = "$(printf "secret\nmarker")" ]
  [ "$(ls /extensions)" = plugin.jar ]
  [ "$(stat -c %u:%g /extensions/plugin.jar)" = 1234:33 ]
  [ -z "$(find /svn/repo ! -perm -g+w -print -quit)" ]
  svnadmin verify -q /svn/repo'
ctl restore "$work/backup.tar.gz" --replace
on_volumes "$check" || fail "restore over existing data"
docker volume rm "$POLARION_DATA_VOLUME" "$POLARION_EXTENSIONS_VOLUME" >/dev/null
ctl restore "$work/backup.tar.gz"
on_volumes "$check" || fail "restore into new volumes"
echo "OK: backup and restore keep repository, passwords, extensions, owners and group write access"

docker create --name "$POLARION_CONTAINER_NAME" --platform linux/amd64 "$POLARION_IMAGE" >/dev/null
trap 'docker rm -f "$POLARION_CONTAINER_NAME" >/dev/null 2>&1; cleanup' EXIT
must_fail "still exists" restore "$work/backup.tar.gz" --replace
echo "OK: restore refuses while the container exists"

mkdir "$work/bin"
cat > "$work/bin/docker" <<'EOF'
#!/bin/bash
echo "docker $*" >> "$MOCK_LOG"
case "$1 $2" in
  "image inspect") [ "$3" != polarion:missing ] ;;
  "run --rm") [ "${MOCK_BACKUP:-ok}" = ok ] && echo archive ;;
esac
EOF
chmod +x "$work/bin/docker"
mocked() {
  : > "$work/log"
  env PATH="$work/bin:$PATH" MOCK_LOG="$work/log" POLARION_START_TIMEOUT=1 POLARION_START_POLL_INTERVAL=1 \
    bash "$work/repo/scripts/polarionctl.sh" "$@" > "$work/out" 2>&1 || true
}
# A copy, so that the default backup folder is not created in the checkout.
mkdir -p "$work/repo/scripts"
cp scripts/polarionctl.sh scripts/polarion-runtime-lib.sh "$work/repo/scripts/"
line() { grep -n -m1 -- "$1" "$work/log" | cut -d: -f1; }

mocked upgrade polarion:new
backup_line="$(line 'run --rm')" stop_line="$(line '^docker stop')" start_line="$(line 'run -d .* polarion:new$')"
[ -n "$backup_line" ] && [ "$stop_line" -lt "$backup_line" ] && [ "$backup_line" -lt "$start_line" ] ||
  { cat "$work/log" "$work/out"; fail "upgrade must stop, back up and start the new image, in that order"; }
[ "$(ls "$work/repo/backups" | wc -l)" -eq 1 ] || fail "upgrade must write a backup"
mocked upgrade polarion:missing
grep -q "docker stop\|docker run" "$work/log" && fail "upgrade to a missing image must not touch anything"
MOCK_BACKUP=broken mocked upgrade polarion:new
grep -q "run -d" "$work/log" && fail "upgrade must not start the new image when the backup failed"
grep -q "docker rm" "$work/log" && fail "upgrade must keep the old container when the backup failed"
grep -q "Nothing was upgraded" "$work/out" || fail "upgrade must say that nothing was upgraded"
echo "OK: upgrade stops, backs up and starts; without the image or a backup it does not start the new version"

mocked reindex
grep -q "exec -i $POLARION_CONTAINER_NAME sh -c service polarion reindex" "$work/log" || fail "reindex must run in the container"
echo "OK: reindex runs in the container"
