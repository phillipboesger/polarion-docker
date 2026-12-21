#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

REQUESTED_POLARION_RUNTIME="${POLARION_RUNTIME-}"
POLARION_RUNTIME="${POLARION_RUNTIME:-}"
REQUESTED_POLARION_CONTAINER_NAME="${POLARION_CONTAINER_NAME-}"
POLARION_CONTAINER_NAME="${POLARION_CONTAINER_NAME:-polarion}"
POLARION_EXTENSION_NAME="${POLARION_EXTENSION_NAME:-custom}"
POLARION_IMAGE="${POLARION_IMAGE:-polarion:local}"
POLARION_HTTP_PORT="${POLARION_HTTP_PORT:-80}"
POLARION_DB_PORT="${POLARION_DB_PORT:-5433}"
POLARION_JDWP_PORT="${POLARION_JDWP_PORT:-5005}"
POLARION_MAILPIT_PORT="${POLARION_MAILPIT_PORT:-8025}"
POLARION_BIND_HOST="${POLARION_BIND_HOST:-127.0.0.1}"
# Host address for the database, JDWP debugger and Mailpit ports. Loopback by default because
# those services are unauthenticated or use documented dev credentials. Set 0.0.0.0 (or a LAN
# address) only on a trusted network. POLARION_BIND_HOST stays HTTP-only.
POLARION_DEBUG_BIND_HOST="${POLARION_DEBUG_BIND_HOST:-127.0.0.1}"
POLARION_JAVA_OPTS="${POLARION_JAVA_OPTS:--Xmx3g -Xms3g}"
# JDWP debugging. NOT defaulted: forwarded to the container only when explicitly set here,
# so the image's configuration profile (entrypoint.d/00-load-profile.sh) decides the
# default (dev: on, prod: off).
POLARION_JDWP_ENABLED="${POLARION_JDWP_ENABLED:-}"
# Container clock timezone. Auto-detected from this host below unless set explicitly here
# (or via plain TZ) to force a different zone.
POLARION_TZ="${POLARION_TZ:-${TZ:-}}"
POLARION_PLATFORM="${POLARION_PLATFORM:-linux/amd64}"
POLARION_CONTAINER_CPUS="${POLARION_CONTAINER_CPUS:-8}"
POLARION_CONTAINER_MEMORY="${POLARION_CONTAINER_MEMORY:-4g}"
POLARION_BUILDER_CPUS="${POLARION_BUILDER_CPUS:-8}"
POLARION_BUILDER_MEMORY="${POLARION_BUILDER_MEMORY:-8g}"
POLARION_DATA_VOLUME="${POLARION_DATA_VOLUME:-polarion_repo}"
POLARION_EXTENSIONS_VOLUME="${POLARION_EXTENSIONS_VOLUME:-polarion_extensions}"
POLARION_DATA_DIR="${POLARION_DATA_DIR:-${REPO_ROOT}/data}"
POLARION_FILES_DIR="${POLARION_FILES_DIR:-${REPO_ROOT}/files}"
POLARION_DOCKERFILE="${POLARION_DOCKERFILE:-${REPO_ROOT}/Dockerfile}"
POLARION_START_TIMEOUT="${POLARION_START_TIMEOUT:-900}"
POLARION_START_POLL_INTERVAL="${POLARION_START_POLL_INTERVAL:-5}"

polarion_usage_error() {
	echo "Error: $*" >&2
	exit 1
}

polarion_require_command() {
	command -v "$1" >/dev/null 2>&1 || polarion_usage_error "Required command not found: $1"
}

polarion_command_available() {
	command -v "$1" >/dev/null 2>&1
}

polarion_host_is_apple_silicon() {
	[[ "$(uname -s)" == "Darwin" && "$(uname -m)" == "arm64" ]]
}

polarion_detect_host_timezone() {
	# Reads this host's own timezone directly, no container/bind-mount needed since this
	# script already runs on the host. Tries, in order: /etc/localtime's symlink target
	# (macOS and most Linux distros point it at a "zoneinfo/<Zone>" path), "timedatectl"
	# (systemd hosts where /etc/localtime may be a regular file instead of a symlink), then
	# /etc/timezone's content (Debian/Ubuntu convention). Prints nothing if all three fail,
	# so callers fall back to the image's built-in default — and should say so, since a
	# silent UTC fallback here is easy to miss.
	local target=""

	if [ -L /etc/localtime ]; then
		target="$(readlink /etc/localtime 2>/dev/null || true)"
		[ -z "$target" ] || { printf '%s\n' "${target#*zoneinfo/}"; return 0; }
	fi

	if polarion_command_available timedatectl; then
		target="$(timedatectl show -p Timezone --value 2>/dev/null || true)"
		[ -z "$target" ] || { printf '%s\n' "$target"; return 0; }
	fi

	if [ -f /etc/timezone ]; then
		target="$(head -n1 /etc/timezone 2>/dev/null || true)"
		[ -z "$target" ] || { printf '%s\n' "$target"; return 0; }
	fi

	return 0
}

polarion_runtime_has_named_container() {
	local runtime="$1"

	case "${runtime}" in
		container)
			polarion_command_available container || return 1
			container inspect "${POLARION_CONTAINER_NAME}" >/dev/null 2>&1
			;;
		docker)
			polarion_command_available docker || return 1
			docker inspect "${POLARION_CONTAINER_NAME}" >/dev/null 2>&1
			;;
		*)
			return 1
			;;
	esac
}

polarion_probe_host() {
	case "${POLARION_BIND_HOST}" in
		""|0.0.0.0|::)
			printf '127.0.0.1\n'
			;;
		*)
			printf '%s\n' "${POLARION_BIND_HOST}"
			;;
	esac
}

polarion_base_url() {
	printf 'http://%s:%s/polarion/' "$(polarion_probe_host)" "${POLARION_HTTP_PORT}"
}

polarion_read_http_status_line() {
	local host="$1"
	local port="$2"
	local path="$3"
	local status_line=""

	exec 3<>"/dev/tcp/${host}/${port}" || return 1
	printf 'GET %s HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n' "${path}" >&3
	IFS=$'\r' read -r status_line <&3 || true
	exec 3<&-
	exec 3>&-

	[ -n "${status_line}" ] || return 1
	printf '%s\n' "${status_line}"
}

polarion_http_status_accessible() {
	local status_line="$1"
	local status_code=""

	[ -n "${status_line}" ] || return 1
	status_code="${status_line#HTTP/* }"
	status_code="${status_code%% *}"

	case "${status_code}" in
		2??|3??|401|403)
			return 0
			;;
		*)
			return 1
			;;
	esac
}

polarion_wait_for_http_access() {
	local host
	local url
	local deadline
	local last_status=""

	host="$(polarion_probe_host)"
	url="$(polarion_base_url)"
	deadline=$((SECONDS + POLARION_START_TIMEOUT))

	echo "Waiting for Polarion HTTP endpoint at ${url} ..."

	while (( SECONDS < deadline )); do
		last_status="$(polarion_read_http_status_line "${host}" "${POLARION_HTTP_PORT}" "/polarion/" 2>/dev/null || true)"
		if polarion_http_status_accessible "${last_status}"; then
			echo "Polarion is reachable at ${url} (${last_status})"
			return 0
		fi
		sleep "${POLARION_START_POLL_INTERVAL}"
	done

	if [ -n "${last_status}" ]; then
		echo "Polarion did not become reachable within ${POLARION_START_TIMEOUT}s. Last HTTP response: ${last_status}" >&2
	else
		echo "Polarion did not become reachable within ${POLARION_START_TIMEOUT}s. No HTTP response received from ${url}" >&2
	fi
	echo "Inspect logs with: POLARION_RUNTIME=${POLARION_RUNTIME} bash scripts/polarionctl.sh logs" >&2
	return 1
}

polarion_select_runtime() {
	if [ -n "${REQUESTED_POLARION_RUNTIME}" ]; then
		case "${REQUESTED_POLARION_RUNTIME}" in
			docker|container)
				POLARION_RUNTIME="${REQUESTED_POLARION_RUNTIME}"
				return 0
				;;
			*)
				polarion_usage_error "Unsupported POLARION_RUNTIME '${REQUESTED_POLARION_RUNTIME}'. Use 'docker' or 'container'."
				;;
		esac
	fi

	if polarion_runtime_has_named_container container; then
		POLARION_RUNTIME="container"
		return 0
	fi

	if polarion_runtime_has_named_container docker; then
		POLARION_RUNTIME="docker"
		return 0
	fi

	if polarion_command_available docker; then
		POLARION_RUNTIME="docker"
	elif polarion_command_available container; then
		POLARION_RUNTIME="container"
	else
		POLARION_RUNTIME="docker"
	fi
}

polarion_require_selected_runtime_command() {
	if polarion_is_apple_container_runtime; then
		polarion_require_command container
	else
		polarion_require_command docker
	fi
}

polarion_is_apple_container_runtime() {
	[[ "${POLARION_RUNTIME}" == "container" ]]
}

polarion_platform_needs_rosetta() {
	[[ "${POLARION_PLATFORM}" == *"amd64"* ]]
}

polarion_runtime_exec() {
	local container_name="$1"
	local command_string="$2"

	polarion_require_selected_runtime_command

	if polarion_is_apple_container_runtime; then
		container exec --interactive "${container_name}" sh -c "${command_string}"
	else
		docker exec -i "${container_name}" sh -c "${command_string}"
	fi
}

polarion_runtime_copy_file() {
	local container_name="$1"
	local source_path="$2"
	local target_path="$3"

	polarion_require_selected_runtime_command

	if polarion_is_apple_container_runtime; then
		container exec --interactive "${container_name}" sh -c "cat > \"${target_path}\"" < "${source_path}"
	else
		docker cp "${source_path}" "${container_name}:${target_path}"
	fi
}

polarion_sync_repo_license() {
	local source_path=""
	local avasis_source_path=""
	local first_line=""
	local non_xml_license_path=""

	if [ -d "${POLARION_DATA_DIR}" ]; then
		while IFS= read -r candidate; do
			avasis_source_path="${candidate}"
			break
		done < <(
			find "${POLARION_DATA_DIR}" -maxdepth 1 -type f \
				\( -iname 'avasis.licence' -o -iname 'avasis.license' -o -iname '*avasis*.lic*' \) \
				| sort
		)
	fi

	if [ -n "${avasis_source_path}" ]; then
		echo "Syncing avasis license ${avasis_source_path##*/} into Polarion..."
		polarion_runtime_copy_file "${POLARION_CONTAINER_NAME}" "${avasis_source_path}" "/opt/polarion/polarion/license/avasis.licence"
		polarion_runtime_exec "${POLARION_CONTAINER_NAME}" \
			'chown polarion:www-data /opt/polarion/polarion/license/avasis.licence && chmod 0644 /opt/polarion/polarion/license/avasis.licence'
	else
		echo "No avasis license file found in ${POLARION_DATA_DIR}; keeping current /opt/polarion/polarion/license/avasis.licence."
	fi

	if [ ! -d "${POLARION_FILES_DIR}" ]; then
		return 0
	fi

	while IFS= read -r candidate; do
		first_line="$(LC_ALL=C sed -n '1{s/^\xEF\xBB\xBF//;p;q;}' "${candidate}" 2>/dev/null || true)"
		first_line="${first_line#"${first_line%%[![:space:]]*}"}"

		case "${first_line}" in
			'<?xml '*|'<polarionLicenseFile>'*)
				source_path="${candidate}"
				break
				;;
			*)
				if [ -z "${non_xml_license_path}" ]; then
					non_xml_license_path="${candidate}"
				fi
				;;
		esac
	done < <(
		find "${POLARION_FILES_DIR}" -maxdepth 1 -type f \
			\( -iname '*avasis*.lic*' -o -iname '*.lic' -o -iname '*.licence' -o -iname '*.license' \) \
			| sort
	)

	if [ -z "${source_path}" ]; then
		if [ -n "${non_xml_license_path}" ]; then
			echo "Detected non-XML license artifact ${non_xml_license_path##*/}; leaving image/default polarion.lic in place."
			echo "Use this artifact as an activation key or extension license, not as /opt/polarion/polarion/license/polarion.lic."
			return 0
		fi

		echo "No repo license file found in ${POLARION_FILES_DIR}; keeping image default license."
		return 0
	fi

	echo "Syncing repo XML license ${source_path##*/} into Polarion..."
	polarion_runtime_copy_file "${POLARION_CONTAINER_NAME}" "${source_path}" "/opt/polarion/polarion/license/polarion.lic"
	polarion_runtime_exec "${POLARION_CONTAINER_NAME}" \
		'chown polarion:www-data /opt/polarion/polarion/license/polarion.lic && chmod 0644 /opt/polarion/polarion/license/polarion.lic'
}

polarion_ensure_volume() {
	local volume_name="$1"

	polarion_require_selected_runtime_command

	if polarion_is_apple_container_runtime; then
		if ! container volume inspect "${volume_name}" >/dev/null 2>&1; then
			container volume create "${volume_name}" >/dev/null
		fi
	else
		if ! docker volume inspect "${volume_name}" >/dev/null 2>&1; then
			docker volume create "${volume_name}" >/dev/null
		fi
	fi
}

polarion_stop_container() {
	polarion_require_selected_runtime_command

	# Try a real graceful stop first (polarion_starter.sh's shutdown trap needs time to
	# stop Polarion/Apache/PostgreSQL in order) before the force-delete fallback, which
	# only matters for a container that's already stopped/gone or wedged. This can take up
	# to 2 minutes for a container that's actually running, so say so up front instead of
	# leaving the caller staring at a silent hang.
	echo "Stopping any existing ${POLARION_CONTAINER_NAME} container (up to 120s for a clean shutdown)..."
	if polarion_is_apple_container_runtime; then
		container stop --time 120 "${POLARION_CONTAINER_NAME}" >/dev/null 2>&1 || true
	else
		docker stop -t 120 "${POLARION_CONTAINER_NAME}" >/dev/null 2>&1 || true
	fi
}

polarion_remove_container() {
	polarion_stop_container
	if polarion_is_apple_container_runtime; then
		container delete --force "${POLARION_CONTAINER_NAME}" >/dev/null 2>&1 || true
	else
		docker rm -f "${POLARION_CONTAINER_NAME}" >/dev/null 2>&1 || true
	fi
}

# Runs a script in a throwaway container that sees both volumes as /svn and /extensions.
# stdin and stdout are passed through. The image only provides the tools (svnadmin, tar).
polarion_run_on_volumes() {
	local mode="$1" script="$2"
	local args=(
		run --rm -i --platform "${POLARION_PLATFORM}" --entrypoint bash
		-v "${POLARION_DATA_VOLUME}:/svn${mode}"
		-v "${POLARION_EXTENSIONS_VOLUME}:/extensions${mode}"
	)

	if polarion_is_apple_container_runtime; then
		if polarion_platform_needs_rosetta; then args+=(--rosetta); fi
		container "${args[@]}" "${POLARION_IMAGE}" -c "${script}"
	else
		docker "${args[@]}" "${POLARION_IMAGE}" -c "${script}"
	fi
}

polarion_require_local_image() {
	polarion_require_selected_runtime_command
	if polarion_is_apple_container_runtime; then
		polarion_ensure_container_system
		container image inspect "${POLARION_IMAGE}" >/dev/null 2>&1 && return 0
	else
		docker image inspect "${POLARION_IMAGE}" >/dev/null 2>&1 && return 0
	fi
	polarion_usage_error "Image ${POLARION_IMAGE} not found locally. Build or pull it, or choose one with POLARION_IMAGE (see list-images)."
}

polarion_backup() {
	local file="${1:-${REPO_ROOT}/backups/${POLARION_DATA_VOLUME}-$(date +%Y%m%d-%H%M%S).tar.gz}"

	polarion_require_local_image
	[ ! -e "${file}" ] || polarion_usage_error "${file} already exists."
	mkdir -p "$(dirname "${file}")"
	echo "Backing up ${POLARION_DATA_VOLUME} and ${POLARION_EXTENSIONS_VOLUME} to ${file}"
	# svnadmin hotcopy gives a consistent repository while Polarion keeps committing.
	# The archive holds the users' password hashes, hence the umask.
	# shellcheck disable=SC2016  # expands in the container
	if ! (umask 077; polarion_run_on_volumes ":ro" '
		set -eo pipefail
		[ -d /svn/repo ] || { echo "Error: there is no repository in the volume." >&2; exit 1; }
		mkdir -p /tmp/backup/svn
		find /svn -mindepth 1 -maxdepth 1 ! -name repo -exec cp -a -t /tmp/backup/svn {} +
		svnadmin hotcopy -q /svn/repo /tmp/backup/svn/repo
		tar -cz -C /tmp/backup svn -C / extensions
	' > "${file}.part"); then
		rm -f "${file}.part"
		polarion_usage_error "The backup failed."
	fi
	mv "${file}.part" "${file}" || polarion_usage_error "The backup could not be saved as ${file}."
	echo "Backup finished: ${file}"
}

polarion_restore() {
	local file="$1" replace="$2"

	[ -f "${file}" ] || polarion_usage_error "Backup ${file} not found."
	polarion_require_local_image
	if polarion_runtime_has_named_container "${POLARION_RUNTIME}"; then
		polarion_usage_error "The container ${POLARION_CONTAINER_NAME} still exists. Run stop first."
	fi
	if ! polarion_is_apple_container_runtime && [ -n "$(docker ps -q --filter "volume=${POLARION_DATA_VOLUME}")" ]; then
		polarion_usage_error "A running container uses the volume ${POLARION_DATA_VOLUME}. Stop it first."
	fi
	polarion_ensure_volume "${POLARION_DATA_VOLUME}"
	polarion_ensure_volume "${POLARION_EXTENSIONS_VOLUME}"
	# The archive is unpacked and checked before anything in the volumes is touched. hotcopy drops
	# the group write permission that Apache needs, so it is set again here.
	# shellcheck disable=SC2016  # expands in the container
	polarion_run_on_volumes "" "replace='${replace}'"'
		set -eo pipefail
		if [ -z "$replace" ] && [ -n "$(find /svn /extensions -mindepth 1 -print -quit)" ]; then
			echo "Error: the volumes are not empty. Add --replace to delete their content." >&2
			exit 1
		fi
		mkdir /tmp/backup
		tar -xz --numeric-owner -C /tmp/backup
		svnlook youngest /tmp/backup/svn/repo >/dev/null
		[ -d /tmp/backup/extensions ]
		chmod -R ug+rwX /tmp/backup/svn/repo
		find /tmp/backup/svn/repo -type d -exec chmod g+s {} +
		find /svn /extensions -mindepth 1 -delete
		echo "Copying the backup into the volumes. If this is interrupted, run restore again with --replace."
		cp -a /tmp/backup/svn/. /svn/
		cp -a /tmp/backup/extensions/. /extensions/
	' < "${file}" || polarion_usage_error "The restore failed."
	echo "Restored ${file} into ${POLARION_DATA_VOLUME} and ${POLARION_EXTENSIONS_VOLUME}. The next start rebuilds the index."
}

polarion_ensure_container_system() {
	if polarion_is_apple_container_runtime; then
		polarion_require_command container
		container system status >/dev/null 2>&1 || container system start
	fi
}

polarion_ensure_builder() {
	if ! polarion_is_apple_container_runtime; then
		return 0
	fi

	polarion_ensure_container_system
	if polarion_platform_needs_rosetta; then
		container system property set build.rosetta true >/dev/null
	fi

	if ! container builder status >/dev/null 2>&1; then
		container builder start --cpus "${POLARION_BUILDER_CPUS}" --memory "${POLARION_BUILDER_MEMORY}"
	fi
}

polarion_stop_builder() {
	if ! polarion_is_apple_container_runtime; then
		return 0
	fi

	polarion_require_command container
	container builder stop >/dev/null 2>&1 || true
}

polarion_list_zips() {
	# Print the basenames of Polarion installer archives in POLARION_DATA_DIR, sorted.
	# Used by the build-image action and the VS Code ZIP picker input.
	[ -d "${POLARION_DATA_DIR}" ] || return 0
	find "${POLARION_DATA_DIR}" -maxdepth 1 -type f -iname 'polarion*.zip' -exec basename {} \; 2>/dev/null | sort
}

polarion_derive_image_tag_from_zip() {
	# Derive a version-specific image tag from a ZIP filename
	# (PolarionALM_2512.zip and Siemens' PolarionALM_2512.2611_linux.zip -> polarion:2512).
	# Falls back to polarion:local when the name contains no version.
	local version
	version="$(basename "$1" | sed -nE 's/^[^0-9]*([0-9]{4})([^0-9].*)?$/\1/p')"
	if [ -n "${version}" ]; then
		printf 'polarion:%s\n' "${version}"
	else
		printf 'polarion:local\n'
	fi
}

polarion_list_images() {
	# Print locally available Polarion image references (repo:tag) for the active
	# runtime, sorted and de-duplicated. Used by the start action and the VS Code
	# image picker input. Matches any image whose reference contains "polarion"
	# (the locally built polarion:<version> tags as well as ghcr.io/...polarion-*).
	if polarion_is_apple_container_runtime; then
		polarion_command_available container || return 0
		container images list 2>/dev/null \
			| awk 'NR>1 && $1 != "" { print $1":"$2 }'
	else
		polarion_command_available docker || return 0
		docker images --format '{{.Repository}}:{{.Tag}}' 2>/dev/null
	fi | grep -iE 'polarion' | grep -v '<none>' | sort -u || true
}

polarion_find_running_polarion_container() {
	local runtime="$1"
	local found_name=""

	case "${runtime}" in
		docker)
			polarion_command_available docker || return 1
			found_name="$(docker ps --format "{{.Image}}\t{{.Names}}" 2>/dev/null \
				| awk -F'\t' 'tolower($1) ~ /polarion/ { print $2; exit }' || true)"
			;;
		container)
			polarion_command_available container || return 1
			found_name="$(container list 2>/dev/null \
				| awk 'NR>1 && tolower($2) ~ /polarion/ { print $1; exit }' || true)"
			;;
	esac

	[ -n "${found_name}" ] || return 1
	printf '%s\n' "${found_name}"
}

polarion_autodetect_container_name() {
	# Only run when POLARION_CONTAINER_NAME was not explicitly set by the caller.
	# Picks the first running container whose image name contains "polarion".
	# Set POLARION_CONTAINER_NAME before sourcing this lib to pin a specific container.
	[ -z "${REQUESTED_POLARION_CONTAINER_NAME}" ] || return 0

	local found_name=""
	found_name="$(polarion_find_running_polarion_container "${POLARION_RUNTIME}" || true)"
	if [ -n "${found_name}" ]; then
		POLARION_CONTAINER_NAME="${found_name}"
	fi
}

if [ -z "${POLARION_TZ}" ]; then
	POLARION_TZ="$(polarion_detect_host_timezone)"
fi

polarion_select_runtime
polarion_autodetect_container_name
