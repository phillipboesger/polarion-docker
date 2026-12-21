#!/usr/bin/env bash
# Verify SMTP mail configuration in image.
# Called by .github/workflows/build-and-push.yml on the freshly built image polarion:test.
set -e

echo "🔍 SMTP_HOST set -> entrypoint must route mail to that external server"
docker run --rm --entrypoint bash \
  -e SMTP_HOST=smtp.example.com -e SMTP_PORT=2525 \
  polarion:test -c '
    set -e
    . /opt/polarion/entrypoint.d/04-configure-properties.sh
    F=/opt/polarion/etc/polarion.properties
    grep -q "^announcer.smtp.host=smtp.example.com$" "$F"
    grep -q "^announcer.smtp.port=2525$" "$F"
    grep -q "^announcer.smtp.auth=false$" "$F"
    grep -q "^com.polarion.platform.persistence.notifications.disabled=false$" "$F"
    echo "✅ External SMTP host honoured (overrides the built-in catcher)"
  '
echo "🔍 default (no env) -> built-in catcher on: wire SMTP to 127.0.0.1:25"
docker run --rm --entrypoint bash \
  polarion:test -c '
    set -e
    . /opt/polarion/entrypoint.d/04-configure-properties.sh
    F=/opt/polarion/etc/polarion.properties
    grep -q "^announcer.smtp.host=127.0.0.1$" "$F"
    grep -q "^announcer.smtp.port=25$" "$F"
    grep -q "^announcer.smtp.auth=false$" "$F"
    grep -q "^com.polarion.platform.persistence.notifications.disabled=false$" "$F"
    command -v mailpit >/dev/null
    echo "✅ Built-in Mailpit wiring written by default and mailpit binary present"
  '
echo "🔍 MAILPIT_EMBEDDED=false (no SMTP_HOST) -> leave stock SMTP config untouched"
docker run --rm --entrypoint bash \
  -e MAILPIT_EMBEDDED=false \
  polarion:test -c '
    set -e
    F=/opt/polarion/etc/polarion.properties
    pat="^(announcer\.smtp\.|com\.polarion\.platform\.persistence\.notifications\.disabled=)"
    before=$(grep -E "$pat" "$F" | sort || true)
    . /opt/polarion/entrypoint.d/04-configure-properties.sh >/dev/null
    after=$(grep -E "$pat" "$F" | sort || true)
    if [ "$before" != "$after" ]; then
      echo "❌ SMTP config changed even though the catcher is disabled and no SMTP_HOST is set"
      echo "--- before ---"; echo "$before"
      echo "--- after ---"; echo "$after"
      exit 1
    fi
    echo "✅ SMTP config correctly left untouched when the catcher is disabled"
  '
