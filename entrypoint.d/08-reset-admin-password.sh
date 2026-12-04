#!/bin/bash
# Polarion 2612+ generates a random admin password into its Secrets Manager at install time
# (polarion.admin.user.password.key) instead of the documented default "admin", which breaks
# /repo-local and every "admin/admin" convention of this image. While the stored hash still
# belongs to that generated secret (nobody changed the password), set it to "admin" again.
# A password changed in Polarion no longer matches the secret and is never touched.
# The admin row is created by Polarion's first start (after all entrypoint.d scripts ran), so a
# background watcher waits for it. Skipped on versions without secrets-cli (2606 and older keep
# "admin" themselves).
#
# Profile control (entrypoint.d/00-load-profile.sh): the reset runs in the dev profile
# (default) and is skipped in prod, where the generated admin secret is kept. An explicitly
# passed POLARION_RESET_ADMIN_PASSWORD=true|false wins over either profile.
if [[ "${POLARION_RESET_ADMIN_PASSWORD:-true}" != "true" ]]; then
    echo "Admin password reset skipped (POLARION_RESET_ADMIN_PASSWORD is not 'true'; prod profile keeps the generated admin secret)."
    return 0
fi
SECRETS_CLI_DIR="${SECRETS_CLI_DIR:-/opt/polarion/polarion/secrets-cli}"
POLARION_PG="${POLARION_PG:-polarion:polarion@localhost:5433}"

reset_admin_password() {
	[ -f "$SECRETS_CLI_DIR/secrets-cli.jar" ] || return 0
	local pg_user="${POLARION_PG%%:*}" rest="${POLARION_PG#*:}"
	local pg_pass="${rest%%@*}" hostport="${rest#*@}"
	local psql_cmd=(psql -At -h "${hostport%%:*}" -p "${hostport##*:}" -U "$pg_user" -d polarion_system)
	local query="select password from polarion_internal.userauthn where username='admin'"
	local stored secret salt
	stored="$(PGPASSWORD="$pg_pass" "${psql_cmd[@]}" -c "$query" 2>/dev/null)" || return 2
	[ -n "$stored" ] || return 2 # row not created yet
	[ "$stored" = "$(openssl passwd -apr1 -salt "$(cut -d'$' -f3 <<<"$stored")" admin)" ] && return 0
	secret="$(cd "$SECRETS_CLI_DIR" && java -jar secrets-cli.jar get --key polarion.admin.user.password.key --non-interactive 2>/dev/null | tail -n 1)"
	[ -n "$secret" ] || return 2 # secrets-cli not ready yet, retry
	salt="$(cut -d'$' -f3 <<<"$stored")"
	[ "$stored" = "$(printf '%s' "$secret" | openssl passwd -apr1 -salt "$salt" -stdin)" ] || return 0
	if PGPASSWORD="$pg_pass" "${psql_cmd[@]}" \
		-c "update polarion_internal.userauthn set password='$(openssl passwd -apr1 admin)' where username='admin'" >/dev/null; then
		echo "Reset the generated admin password to the documented default (admin)."
	else
		return 2 # transient DB error, retry
	fi
}

# Poll for up to 15 minutes; the watcher ends once the row exists (whether or not it needed a reset).
(
	for _ in $(seq 1 450); do
		reset_admin_password
		[ $? -ne 2 ] && exit 0
		sleep 2
	done
) &
