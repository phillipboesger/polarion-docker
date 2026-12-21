#!/bin/bash
# Installs Polarion from the Siemens installer ZIP. Runs in the build of the full image, and in a
# container of the base image at its first start (entrypoint.d/00-install-polarion.sh).
#
#   install-polarion.sh <directory with the ZIP> [zip name]
#
# Without a name the directory must hold exactly one polarion*.zip.
#
# Env:
#   JDK_MAJOR_VERSION  set if the JDK was chosen by hand; skips the check that it fits the ZIP
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
dir="${1:?directory with the installer ZIP}"
name="${2:-}"

if [ -n "$name" ]; then
  zip="$dir/$name"
else
  shopt -s nullglob
  zips=("$dir"/[Pp]olarion*.zip)
  shopt -u nullglob
  if [ "${#zips[@]}" -gt 1 ]; then
    echo "ERROR: Multiple polarion*.zip archives in $dir. Choose one with POLARION_ZIP=<file>:" >&2
    printf '  - %s\n' "${zips[@]##*/}" >&2
    exit 1
  fi
  zip="${zips[0]:-$dir/polarion*.zip}"
fi
if [ ! -f "$zip" ]; then
  echo "ERROR: No Polarion installer ZIP found at $zip (e.g. PolarionALM_2612_linux.zip)." >&2
  exit 1
fi
if [ -z "${JDK_MAJOR_VERSION:-}" ]; then
  bash "$here/jdk-for-zip.sh" --check "$zip"
fi

echo "Installing Polarion from $zip"
work="$(mktemp -d /var/tmp/polarion-install.XXXXXX)"
trap 'rm -rf "$work"' EXIT
unzip -q "$zip" -d "$work"
cd "$work/Polarion"
if ! expect -f "$here/install.expect"; then
  echo "install.expect returned non-zero, continuing to verification" >&2
fi
test -d /opt/polarion/polarion/plugins
test -d /opt/polarion/data/svn/repo

# Pristine copy of the repository, for SVN volumes that are still empty (entrypoint.d/04-bootstrap-svn.sh).
mkdir -p /opt/polarion/bootstrap/svn
cp -a /opt/polarion/data/svn/. /opt/polarion/bootstrap/svn/
