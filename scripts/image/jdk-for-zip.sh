#!/bin/bash
# Prints the JDK major version that fits a Polarion installer ZIP, from polarion-versions.conf.
# A name without a known version gets the JDK of the newest version (first line of the file).
#
#   jdk-for-zip.sh <zip name>           print the JDK major version
#   jdk-for-zip.sh --check <zip name>   fail if the installed JDK is a different one
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
conf="${POLARION_VERSIONS_CONF:-$here/polarion-versions.conf}"
check=false
if [ "${1:-}" = "--check" ]; then check=true; shift; fi
zip="$(basename "${1:-}")"

version="$(sed -nE 's/^[^0-9]*([0-9]{4}).*$/\1/p' <<<"$zip")"
jdk="$(awk -v v="$version" '
  /^[[:space:]]*(#|$)/ { next }
  newest == "" { newest = $2 }
  $1 == v { found = $2 }
  END { print (found != "" ? found : newest) }' "$conf")"

if [ "$check" = false ]; then
  echo "$jdk"
  exit 0
fi

installed="$(sed -nE 's/^JAVA_VERSION="([0-9]+).*$/\1/p' "${JAVA_HOME:-/usr/lib/jvm/current}/release")"
if [ "$installed" != "$jdk" ]; then
  echo "ERROR: Polarion ${version} needs JDK ${jdk}, but this image has JDK ${installed}." >&2
  echo "Base image: use the tag ${jdk}. Own build: add --build-arg POLARION_ZIP=${zip} (picks the JDK) or --build-arg JDK_MAJOR_VERSION=${jdk}." >&2
  exit 1
fi
