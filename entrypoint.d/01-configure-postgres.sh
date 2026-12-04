#!/bin/bash
# Configure PostgreSQL listening, driven by the configuration profile
# (entrypoint.d/00-load-profile.sh):
#   dev: listen on all addresses (documented external access with the polarion:polarion
#        credentials, plus the 0.0.0.0/0 pg_hba rule below).
#   prod: listen on localhost only. Polarion itself and the Script Monitor connect via
#        localhost:5433 (com.polarion.platform.internalPG), so internal connections keep
#        working; entrypoint.d/02-start-postgres.sh must not (and does not) override this.
PG_CONF="/opt/polarion/data/postgres-data/postgresql.conf"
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
else
    echo "WARNING: $PG_CONF not found! Database might not be initialized correctly."
fi

# Configure pg_hba.conf. dev allows external connections (access to all databases including
# history); prod adds no external rule, and removes one a previous dev start appended, so
# switching dev -> prod also closes an already-open port even across a plain docker start
# (not a recreate). The database's own localhost rule (initdb default) stays, which is what
# Polarion and the Script Monitor connect through.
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
