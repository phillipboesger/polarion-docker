#!/bin/bash
# Configuration profile selection. Sourced first of the profile-aware entrypoint scripts
# (before 01-configure-postgres.sh, 04-configure-properties.sh, 06-configure-java.sh,
# 08-reset-admin-password.sh and 60-mailpit.sh, which consume its output variables).
#
# Two profiles:
#   dev (default) - exactly the behaviour this image had before profiles existed.
#   prod          - hardened defaults for an instance that is reachable beyond localhost:
#                   JDWP off, no Swagger UI or stack traces, ad hoc scripting servlet off,
#                   short scripting execution limits, 7 days of Script Monitor history, no
#                   wildcard CORS, PostgreSQL listening on localhost only, Mailpit off, and
#                   (2612+) the generated admin password kept instead of reset to "admin".
#
# Selection: docker run -e POLARION_PROFILE=prod, a bare POLARION_PROFILE pass-through in
# Compose, or `polarionctl.sh start --profile prod`. Unset or empty means dev. Any other
# value is a typo and stops the container with a clear error instead of starting with a
# half-applied configuration: polarion_starter.sh treats a failure of THIS script (and only
# of this one) as fatal and exits before any later entrypoint script runs.
#
# An explicitly passed setting always beats the profile: JDWP_ENABLED, MAILPIT_EMBEDDED and
# POLARION_RESET_ADMIN_PASSWORD are only defaulted here when unset or empty (empty counts as
# not passed, e.g. Compose's bare `- JDWP_ENABLED` pass-through with the variable unset on
# the host).
#
# This script is sourced by polarion_starter.sh, so it must `return` (never `exit`) to
# signal failure.

POLARION_PROFILE="${POLARION_PROFILE:-dev}"

case "$POLARION_PROFILE" in
    dev|prod) ;;
    *)
        echo "FATAL: POLARION_PROFILE='$POLARION_PROFILE' is not a valid configuration profile." >&2
        echo "       Valid values: dev, prod (unset or empty means dev)." >&2
        return 1
        ;;
esac

# The one startup line naming the active profile.
echo "Polarion configuration profile: ${POLARION_PROFILE}"

# Profile-derived defaults, applied only when the user did not pass the setting explicitly.
if [ -z "${JDWP_ENABLED:-}" ]; then
    if [ "$POLARION_PROFILE" = "prod" ]; then
        JDWP_ENABLED=false
        echo "JDWP debugging disabled by the prod profile (set JDWP_ENABLED=true to override)."
    else
        # Same effective default the image used before profiles existed (dev must behave
        # exactly like the un-profiled branch).
        JDWP_ENABLED=true
    fi
fi

if [ -z "${MAILPIT_EMBEDDED:-}" ] && [ "$POLARION_PROFILE" = "prod" ]; then
    MAILPIT_EMBEDDED=false
    echo "Built-in Mailpit catcher disabled by the prod profile (MAILPIT_EMBEDDED=false)."
fi

# 2612+ admin password reset to the documented default "admin" (entrypoint.d/08-reset-admin-
# password.sh): dev yes, prod keeps the generated secret. How to read the generated password
# is documented in the README's "Configuration profiles" section.
if [ -z "${POLARION_RESET_ADMIN_PASSWORD:-}" ]; then
    if [ "$POLARION_PROFILE" = "prod" ]; then
        POLARION_RESET_ADMIN_PASSWORD=false
    else
        POLARION_RESET_ADMIN_PASSWORD=true
    fi
fi

return 0
