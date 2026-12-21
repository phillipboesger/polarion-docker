#!/usr/bin/env bash
# Verify host:port rewrite, pass-through and safety cases.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

docker run -d --name baseurl-test -p 8099:80 baseurl-test:ci
for _ in $(seq 1 30); do curl -sf -o /dev/null http://localhost:8099/polarion/x.json && break; sleep 1; done
fail() { echo "FAIL: $*"; docker logs baseurl-test 2>&1 | tail -20; exit 1; }
ok() { echo "OK: $*"; }
get() { curl -s -H "Host: $1" "http://localhost:8099/polarion/$2"; }

[ "$(get localhost:8080 x.json)" = '{"links":{"self":"http://localhost:8080/polarion/rest/v1/x","other":"http://localhost:9/keep"}}' ] \
  || fail "JSON not rewritten to localhost:8080"
ok "JSON rewritten to the request host:port, other URLs untouched"
curl -s --compressed -H "Host: localhost:8080" http://localhost:8099/polarion/x.json | grep -q 'http://localhost:8080/polarion/rest/v1/x' \
  || fail "JSON must be rewritten with the DEFLATE location from polarion.conf active"
ok "rewrite survives the polarion.conf DEFLATE location"
get 127.0.0.1:8081 x.html | grep -q 'http://127.0.0.1:8081/polarion/a' || fail "HTML not rewritten"
ok "HTML rewritten"
get localhost x.json | grep -q '"self":"http://localhost/polarion' || fail "Host localhost must stay unchanged"
ok "plain localhost unchanged"
get localhost:8080 x.js | grep -q 'http://localhost/polarion/a' || fail "JavaScript must not be rewritten"
ok "static JavaScript untouched"
! get 'evil.com/x' x.json | grep -q 'evil.com' || fail "unsafe Host must not be injected"
ok "unsafe Host value ignored"
total="$(get localhost:8080 big.json | wc -l | tr -d ' ')"
rewritten="$(get localhost:8080 big.json | grep -c 'http://localhost:8080/polarion/a')"
[ "$total" = 30000 ] && [ "$rewritten" = 30000 ] || fail "large body: $rewritten of $total lines rewritten"
ok "large body rewritten across chunk boundaries"
[ "$(get localhost:8080 z.json.gz | gunzip -c)" = '{"u":"http://localhost/polarion/a"}' ] \
  || fail "content-encoded answer must pass through untouched"
ok "gzip-encoded answer passes through"
[ "$(get localhost:8080 tail.json)" = '{"u":"http://localhost:8080/polarion/a","t":"http://loc' ] \
  || fail "partial needle at end of body must be flushed"
ok "partial needle at EOF flushed"
[ "$(get localhost:8080 q.json)" = '["a","http://localhost:8080","http://localhost:3000","http://localhost.example"]' ] \
  || fail "quoted bare \"http://localhost\" not rewritten, or near-miss values changed"
ok "quoted bare \"http://localhost\" rewritten, near-miss values untouched"
[ "$(get localhost q.json)" = '["a","http://localhost","http://localhost:3000","http://localhost.example"]' ] \
  || fail "Host localhost must leave the quoted bare value unchanged"
ok "plain localhost leaves the quoted bare value unchanged"
qout="$(get localhost:8080 qbig.json)"
qtotal="$(printf '%s\n' "$qout" | wc -l | tr -d ' ')"
qrewritten="$(printf '%s\n' "$qout" | grep -c '"u":"http://localhost:8080","n":1')"
qleft="$(printf '%s\n' "$qout" | grep -cF '"http://localhost"' || true)"
[ "$qtotal" = 30000 ] && [ "$qrewritten" = 30000 ] && [ "$qleft" = 0 ] \
  || fail "large body with quoted bare value: $qrewritten of $qtotal lines rewritten, $qleft left over"
docker exec baseurl-test sed 's/"http:\/\/localhost"/"http:\/\/localhost:8080"/g' /var/www/mock/qbig.json > /tmp/qexpected.json
printf '%s\n' "$qout" > /tmp/qgot.json
cmp /tmp/qgot.json /tmp/qexpected.json || fail "large body with quoted bare value not byte-exact"
ok "large body with quoted bare value rewritten across chunk boundaries, byte-exact, none left over"
[ "$(get localhost:8080 qtail.json)" = 'x="http://localhost:8080"' ] \
  || fail "body ending in a complete quoted bare value not rewritten"
ok "body ending in a complete quoted bare value rewritten"
[ "$(get localhost:8080 qpart.json)" = '{"t":"http://loc' ] \
  || fail "partial quoted needle at end of body must be flushed unchanged"
ok "body ending in a partial quoted needle flushed unchanged"
for bad in 'a"b' 'a<b' 'a b'; do
  ! get "$bad" x.json | grep -q 'http://a' || fail "unsafe Host '$bad' must not be injected"
done
ok "quote, angle bracket and space Hosts ignored"
docker stop baseurl-test >/dev/null
echo "ALL BASE URL TESTS PASSED"
