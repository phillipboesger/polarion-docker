#!/usr/bin/env bash
# Tests that scripts/ci/push-image.sh retries a failed push and stops after the last try.
set -euo pipefail
cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
mkdir "$work/bin"
# The stub counts its calls and fails while $WORK/fails holds a number above zero.
cat > "$work/bin/docker" <<'EOF'
#!/usr/bin/env bash
n="$(cat "$WORK/fails" 2>/dev/null || echo 0)"
echo "$*" >> "$WORK/calls"
if [ "$n" -gt 0 ]; then
  printf '%s' $((n - 1)) > "$WORK/fails"
  exit 1
fi
EOF
chmod +x "$work/bin/docker"
export WORK="$work" PATH="$work/bin:$PATH" PUSH_RETRY_DELAY=0

# run <failures before success> <PUSH_ATTEMPTS> <args...>; sets out and rc
run() {
  local fails="$1" attempts="$2"
  shift 2
  rm -f "$work/calls"
  printf '%s' "$fails" > "$work/fails"
  if out="$(PUSH_ATTEMPTS="$attempts" bash scripts/ci/push-image.sh "$@" 2>&1)"; then rc=0; else rc=$?; fi
}
count() { cat "$work/calls" 2>/dev/null | wc -l | tr -d ' '; }

check() {
  local label="$1"
  shift
  if "$@"; then echo "OK: $label"; else echo "FAIL: $label (exit $rc, $(count) calls, output: $out)"; exit 1; fi
}

run 0 5 img:1
check "succeeds on the first try" test "$rc" -eq 0 -a "$(count)" -eq 1

run 2 5 img:1
check "retries two failures, then succeeds" test "$rc" -eq 0 -a "$(count)" -eq 3

run 9 3 img:1
check "stops after PUSH_ATTEMPTS failures" test "$rc" -eq 1 -a "$(count)" -eq 3
check "reports the failure as an error" grep -q '::error::' <<<"$out"

run 0 5 img:1 img:2
check "pushes two refs in order" test "$rc" -eq 0 -a "$(sed -n 1p "$work/calls")" = "push --quiet img:1" -a "$(sed -n 2p "$work/calls")" = "push --quiet img:2"

run 0 5
check "no arguments prints usage and exits 2" test "$rc" -eq 2 -a -n "$(grep usage <<<"$out")"
