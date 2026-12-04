#!/bin/bash
# Create the PostgreSQL role and database the Polarion Script Monitor needs
# (Administration > Scripting; entrypoint.d/04-configure-properties.sh points
# com.siemens.polarion.scripting.monitoringDb.connectionUri at database 'scripting').
# Runs after 02-start-postgres.sh brought the cluster up and is safe on every restart:
# both objects are created only when missing, so nothing is recreated or overwritten.

psql_as_postgres() {
    # Same socket/port 02-start-postgres.sh started the cluster on; the variables may
    # still be set in this sourced shell, so only provide defaults that match it.
    sudo -u postgres "${PG_BIN:-/usr/lib/postgresql/current/bin}/psql" \
        -h "${PG_SOCKET_DIR:-/var/run/postgresql}" -p "${PG_PORT:-5433}" \
        -v ON_ERROR_STOP=1 -tAc "$1" postgres
}

if ! scripting_role_exists="$(psql_as_postgres "SELECT 1 FROM pg_roles WHERE rolname = 'scripting'")"; then
    echo "WARNING: PostgreSQL is not reachable; skipping Script Monitor role/database setup." >&2
    return 1
fi

if [[ -z "$scripting_role_exists" ]]; then
    if ! psql_as_postgres "CREATE ROLE scripting LOGIN PASSWORD 'scripting' NOSUPERUSER" >/dev/null; then
        echo "WARNING: could not create PostgreSQL role 'scripting'; the Script Monitor will not work." >&2
        return 1
    fi
    scripting_created="role 'scripting'"
fi

if ! scripting_db_exists="$(psql_as_postgres "SELECT 1 FROM pg_database WHERE datname = 'scripting'")"; then
    echo "WARNING: PostgreSQL is not reachable; skipping Script Monitor role/database setup." >&2
    return 1
fi

if [[ -z "$scripting_db_exists" ]]; then
    # CREATE DATABASE cannot run inside a transaction, so it gets its own psql call.
    if ! psql_as_postgres "CREATE DATABASE scripting OWNER scripting" >/dev/null; then
        echo "WARNING: could not create PostgreSQL database 'scripting'; the Script Monitor will not work." >&2
        return 1
    fi
    scripting_created="${scripting_created:+$scripting_created and }database 'scripting'"
fi

echo "Script Monitor database ready (${scripting_created:-role 'scripting' and database 'scripting' already present})."
