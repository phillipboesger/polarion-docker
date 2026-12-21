#!/usr/bin/env bash
# Verify SIGTERM stops services in order and the startup message reflects failures.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# Log file lives inside the container's own filesystem, retrieved via "docker cp"
# after stop instead of a host bind-mount: a bind-mounted log hit permission-denied
# writes from inside the container on hosted runners even after chmod 666 on the host
# side, which a plain in-container file + "docker cp" sidesteps entirely.
docker rm -f shutdown-test >/dev/null 2>&1 || true
docker run -d --name shutdown-test shutdown-test:ci ./polarion_starter.sh >/dev/null
sleep 3

start_ts=$(date +%s)
docker stop -t 30 shutdown-test >/dev/null
end_ts=$(date +%s)
elapsed=$((end_ts - start_ts))

out="$(docker logs shutdown-test 2>&1)"
docker cp shutdown-test:/tmp/shutdown-log /tmp/shutdown-log 2>/dev/null || : > /tmp/shutdown-log
docker rm shutdown-test >/dev/null

echo "--- container output ---"
echo "$out"
echo "--- shutdown-log ---"
cat /tmp/shutdown-log

if [ "$elapsed" -ge 25 ]; then
  echo "FAIL: docker stop took ${elapsed}s (30s timeout) — the SIGTERM trap did not fire promptly, the container was likely SIGKILLed after the grace period instead of shutting down cleanly"
  exit 1
fi
echo "OK: docker stop returned in ${elapsed}s, well inside the 30s grace period — no SIGKILL fallback needed"

grep -q "STUB service polarion stop" /tmp/shutdown-log || { echo "FAIL: 'service polarion stop' was not called"; exit 1; }
grep -q "STUB service apache2 stop" /tmp/shutdown-log || { echo "FAIL: 'service apache2 stop' was not called"; exit 1; }
grep -q "STUB pg_ctl.*-m fast stop" /tmp/shutdown-log || { echo "FAIL: 'pg_ctl -m fast stop' was not called"; exit 1; }

# Presence alone doesn't prove ORDER — assert the actual sequence in the log.
actual_order="$(grep -E 'STUB (service|pg_ctl)' /tmp/shutdown-log | sed -E 's/^STUB (service polarion|service apache2|pg_ctl) .*/\1/')"
expected_order="$(printf 'service polarion\nservice apache2\npg_ctl')"
if [ "$actual_order" != "$expected_order" ]; then
  echo "FAIL: services were not stopped in the expected order (polarion, then apache2, then postgres). Got:"
  echo "$actual_order"
  exit 1
fi
echo "OK: polarion, apache2 and postgres were stopped in that exact order on SIGTERM"

echo "$out" | grep -q "!!! FAILED (1): /opt/polarion/entrypoint.d/01-fail.sh" || { echo "FAIL: the simulated entrypoint failure was not reported"; exit 1; }
echo "$out" | grep -q "step(s) failed" || { echo "FAIL: the final startup message doesn't reflect the failed step"; exit 1; }
echo "OK: a failed entrypoint.d script is reported in the startup log instead of being silently ignored"
