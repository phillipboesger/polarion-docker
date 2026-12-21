#!/usr/bin/env bash
# Regression test for the checked-in Compose files: the Polarion data (SVN repository
# and extensions) must live in named volumes, so `docker compose down` (without -v)
# and container recreates keep it. Verifies `docker compose config` output for the
# mounts and the resolved volume names, with the defaults and with
# POLARION_DATA_VOLUME / POLARION_EXTENSIONS_VOLUME overrides.
set -euo pipefail

cd "$(cd "$(dirname "$0")/../.." && pwd)"

# Checks one `docker compose config --format json` document (read from stdin) against
# EXPECT_REPO / EXPECT_EXT. Exits non-zero with a FAIL message on the first problem.
check_json="$(mktemp)"
trap 'rm -f "$check_json"' EXIT
cat > "$check_json" <<'PY'
import json
import os
import sys

def fail(msg):
    print("FAIL: " + msg, file=sys.stderr)
    sys.exit(1)

expected_repo = os.environ["EXPECT_REPO"]
expected_ext = os.environ["EXPECT_EXT"]

try:
    cfg = json.load(sys.stdin)
except json.JSONDecodeError as e:
    fail("'docker compose config' did not return valid JSON: %s" % e)

svc = cfg.get("services", {}).get("polarion")
if svc is None:
    fail("compose config has no service 'polarion'")

# (a) the service mounts a named volume at each data path
mounts = {}
for m in svc.get("volumes", []):
    if m.get("type") == "volume" or ("type" not in m and not str(m.get("source", "")).startswith("/")):
        mounts[m.get("target")] = m.get("source")
for target, key in (("/opt/polarion/data/svn", "polarion_repo"),
                    ("/opt/polarion/polarion/extensions", "polarion_extensions")):
    source = mounts.get(target)
    if source is None:
        fail("%s has no named volume mount; the data would not survive 'docker compose down'" % target)
    if source != key:
        fail("%s mounts volume '%s', expected '%s'" % (target, source, key))
    print("OK: %s is backed by the named volume '%s'" % (target, source))

# (b/c) the top-level volumes section resolves to the expected names
vols = cfg.get("volumes") or {}
for key, expected in (("polarion_repo", expected_repo),
                      ("polarion_extensions", expected_ext)):
    v = vols.get(key)
    if v is None:
        fail("top-level volumes section does not declare '%s'" % key)
    # Older Compose versions omit "name" when it equals the declared key.
    name = v.get("name", key)
    if name != expected:
        fail("volume '%s' resolves to '%s', expected '%s'" % (key, name, expected))
    print("OK: volume '%s' resolves to '%s'" % (key, name))
PY

for file in docker-compose.yml docker-compose.dev.yml; do
  [ -f "$file" ] || { echo "FAIL: $file is missing" >&2; exit 1; }
  echo "-- $file: default volume names --"
  default_json="$(docker compose -f "$file" config --format json)" \
    || { echo "FAIL: 'docker compose -f $file config' failed" >&2; exit 1; }
  printf '%s\n' "$default_json" \
    | EXPECT_REPO=polarion_repo EXPECT_EXT=polarion_extensions python3 "$check_json"

  echo "-- $file: POLARION_DATA_VOLUME / POLARION_EXTENSIONS_VOLUME overrides --"
  override_json="$(POLARION_DATA_VOLUME=repo_x POLARION_EXTENSIONS_VOLUME=ext_x \
    docker compose -f "$file" config --format json)" \
    || { echo "FAIL: 'docker compose -f $file config' with overrides failed" >&2; exit 1; }
  printf '%s\n' "$override_json" \
    | EXPECT_REPO=repo_x EXPECT_EXT=ext_x python3 "$check_json"
done

echo "OK: both Compose files keep the Polarion data in named volumes"
