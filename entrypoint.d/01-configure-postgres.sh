#!/bin/bash
# Configure PostgreSQL listening, driven by the configuration profile
# (entrypoint.d/00-load-profile.sh):
#   dev: listen on all addresses (documented external access with the polarion:polarion
#        credentials, plus the 0.0.0.0/0 pg_hba rule below).
#   prod: listen on localhost only. Polarion itself and the Script Monitor connect via
#        localhost:5433 (com.polarion.platform.internalPG), so internal connections keep
#        working; entrypoint.d/02-start-postgres.sh must not (and does not) override this.
PG_CONF="/opt/polarion/data/postgres-data/postgresql.conf"

# Optional shared_buffers override from POSTGRES_SHARED_BUFFERS (e.g. 512MB): Polarion's
# installer writes shared_buffers at image build, sized from that machine's RAM (2398 MB on
# a 16 GB VM) and regardless of the container memory limit, which can crowd a small container
# into an OOM kill. An invalid value leaves shared_buffers as it is, but the rest of this
# script still runs; the step then fails (polarion_starter.sh reports it in docker logs).
POSTGRES_SHARED_BUFFERS_VALUE=""
POSTGRES_SHARED_BUFFERS_INVALID=""
if [[ -n "${POSTGRES_SHARED_BUFFERS:-}" ]]; then
    # 128kB is PostgreSQL's minimum (the server refuses to start below it); a leading zero
    # would be read as octal. Values too large for the container are not checked.
    if [[ "$POSTGRES_SHARED_BUFFERS" =~ ^([1-9][0-9]*)(kB|MB|GB)$ ]] &&
        { [[ "${BASH_REMATCH[2]}" != kB ]] || ((BASH_REMATCH[1] >= 128)); }; then
        POSTGRES_SHARED_BUFFERS_VALUE="$POSTGRES_SHARED_BUFFERS"
    else
        echo "ERROR: invalid POSTGRES_SHARED_BUFFERS='$POSTGRES_SHARED_BUFFERS'. Expected a number (no leading zero, at least 128kB) plus kB, MB or GB, e.g. 512MB, 1GB or 65536kB. shared_buffers left as it is; fix the value and restart." >&2
        POSTGRES_SHARED_BUFFERS_INVALID=1
    fi
fi

if [[ "${POLARION_PROFILE:-dev}" == "prod" ]]; then
    pg_listen_value="'localhost'"
    echo "Configuring PostgreSQL to listen on localhost only (prod profile)..."
else
    pg_listen_value="'*'"
    echo "Configuring PostgreSQL to listen on all addresses (dev profile)..."
fi
if [ -f "$PG_CONF" ]; then
    # Guarded so a restart with the same profile doesn't grow the file forever: without this
    # check, every start would comment out the line appended by the previous start and append
    # a fresh one on top of it. Switching profiles rewrites the line exactly once (the old
    # value gets commented out, the new one appended, then the guard holds it stable).
    if ! grep -qxF "listen_addresses = ${pg_listen_value}" "$PG_CONF"; then
        # First, comment out any existing listen_addresses to avoid conflicts
        sed -i "s/^listen_addresses/#listen_addresses/g" "$PG_CONF"
        # Append the correct configuration
        echo "listen_addresses = ${pg_listen_value}" >> "$PG_CONF"
    fi

    # initdb bakes timezone/log_timezone into the config at whatever zone was active during
    # "docker build" (always Etc/UTC), so they're re-applied here from the zone
    # entrypoint.d/00-configure-timezone.sh just resolved — otherwise Postgres timestamps
    # would stay UTC while the rest of the container follows the detected/overridden zone.
    # Anchored on "=" so this doesn't also match timezone_abbreviations; skipped entirely
    # when already correct so a restart with the same zone doesn't grow the file forever.
    pg_timezone="$(cat /etc/timezone 2>/dev/null || echo Etc/UTC)"
    if ! grep -qxF "timezone = '${pg_timezone}'" "$PG_CONF"; then
        sed -i "s/^timezone[[:space:]]*=/#&/; s/^log_timezone[[:space:]]*=/#&/" "$PG_CONF"
        {
            echo "timezone = '${pg_timezone}'"
            echo "log_timezone = '${pg_timezone}'"
        } >> "$PG_CONF"
    fi

    # shared_buffers override (see the validation at the top of this script), applied in a
    # marked line that is rebuilt on every start, the same way JAVA_OPTS lands in
    # config.sh (entrypoint.d/06-configure-java.sh): PostgreSQL uses the last occurrence of
    # a setting, so the marked line wins over Polarion's baked-in one, and removing the
    # marked lines first means an override that is unset (or empty) again is gone on the
    # next start. Lines without the marker — settings the user made themselves in this
    # file — are never touched.
    SB_MARKER='# polarion-docker:shared-buffers'
    if [[ -z "$POSTGRES_SHARED_BUFFERS_INVALID" ]]; then
        sed -i "/ $SB_MARKER\$/d" "$PG_CONF"
    fi
    if [[ -n "$POSTGRES_SHARED_BUFFERS_VALUE" ]]; then
        # A hand-edited file may lack the final newline: never glue the override onto it.
        if [[ -n "$(tail -c1 "$PG_CONF")" ]]; then echo >> "$PG_CONF"; fi
        echo "shared_buffers = ${POSTGRES_SHARED_BUFFERS_VALUE}  ${SB_MARKER}" >> "$PG_CONF"
        echo "Set PostgreSQL shared_buffers = ${POSTGRES_SHARED_BUFFERS_VALUE} (POSTGRES_SHARED_BUFFERS)."
    fi
else
    echo "WARNING: $PG_CONF not found! Database might not be initialized correctly."
fi

# Configure pg_hba.conf. dev allows external connections (access to all databases including
# history); prod adds no external rule and removes one already present in the data
# directory. The database's own localhost rule (initdb default) stays, which is what Polarion
# and the Script Monitor connect through.
PG_HBA="/opt/polarion/data/postgres-data/pg_hba.conf"
if [ -f "$PG_HBA" ]; then
    if [[ "${POLARION_PROFILE:-dev}" == "prod" ]]; then
        sed -i '/^host all all 0\.0\.0\.0\/0 md5$/d' "$PG_HBA"
        echo "prod profile: PostgreSQL accepts connections from localhost only."
    else
        echo "Configuring pg_hba.conf for external access..."
        if ! grep -q "host all all 0.0.0.0/0 md5" "$PG_HBA"; then
            echo "host all all 0.0.0.0/0 md5" >> "$PG_HBA"
        fi
    fi
else
    echo "WARNING: $PG_HBA not found!"
fi

unset SB_MARKER POSTGRES_SHARED_BUFFERS_VALUE
if [[ -n "$POSTGRES_SHARED_BUFFERS_INVALID" ]]; then
    unset POSTGRES_SHARED_BUFFERS_INVALID
    return 1
fi
unset POSTGRES_SHARED_BUFFERS_INVALID
