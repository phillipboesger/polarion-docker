#!/bin/bash
# Base image only: installs Polarion from the mounted Siemens ZIP at the first start of a
# container. The full image already contains Polarion, so nothing happens there.
#
# The installer needs an empty SVN directory: it stores the passwords it generates in the database
# only while it creates the repository. Persistent data is therefore mounted outside of
# /opt/polarion and linked into place once the installer is done.
INSTALLER_DIR="${INSTALLER_DIR:-/installer}"
PERSISTENT_DIR="${PERSISTENT_DIR:-/data}"
POLARION_HOME_DIR="${POLARION_HOME_DIR:-/opt/polarion}"
IMAGE_SCRIPTS_DIR="${IMAGE_SCRIPTS_DIR:-/polarion_root/image}"

install_polarion_at_first_start() {
	local state="$IMAGE_SCRIPTS_DIR/.first-start" path source target

	[ "$(cat "$state" 2>/dev/null)" = "done" ] && return 0
	if [ -e "$state" ]; then
		echo "ERROR: the Polarion installation in this container was interrupted. Remove the container and start a new one, your data in $PERSISTENT_DIR is untouched." >&2
		return 1
	fi
	[ -d "$POLARION_HOME_DIR/polarion/plugins" ] && return 0

	for path in data/svn polarion/extensions; do
		if mountpoint -q "$POLARION_HOME_DIR/$path"; then
			echo "ERROR: with the base image, mount this volume at $PERSISTENT_DIR/${path##*/} instead of $POLARION_HOME_DIR/$path." >&2
			return 1
		fi
	done
	if [ ! -d "$INSTALLER_DIR" ]; then
		echo "ERROR: this image does not contain Polarion. Mount the folder with your Siemens installer ZIP: -v \"\$PWD/data:$INSTALLER_DIR:ro\"" >&2
		return 1
	fi

	echo "First start: installing Polarion, this takes a few minutes..."
	echo started > "$state"
	bash "$IMAGE_SCRIPTS_DIR/install-polarion.sh" "$INSTALLER_DIR" "${POLARION_ZIP:-}" || {
		# Nothing was installed yet (no or wrong ZIP): the next start may try again.
		[ -d "$POLARION_HOME_DIR/polarion" ] || rm -f "$state"
		return 1
	}

	if [ -f "$INSTALLER_DIR/polarion.lic" ]; then
		cp "$INSTALLER_DIR/polarion.lic" "$POLARION_HOME_DIR/polarion/license/polarion.lic"
	fi

	# The later steps configure and start both services themselves.
	service apache2 stop || true
	sudo -u postgres /usr/lib/postgresql/current/bin/pg_ctl -D "$POLARION_HOME_DIR/data/postgres-data" -m fast stop || true

	for path in data/svn polarion/extensions; do
		source="$POLARION_HOME_DIR/$path"
		target="$PERSISTENT_DIR/${path##*/}"
		mkdir -p "$target" || return 1
		# An empty SVN volume is filled from the pristine copy by 04-bootstrap-svn.sh.
		if [ "$path" = polarion/extensions ]; then cp -an "$source/." "$target/"; fi
		rm -r "$source" && ln -s "$target" "$source" || return 1
	done
	echo "done" > "$state"
	echo "Polarion is installed."
}

install_polarion_at_first_start
