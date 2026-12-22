#!/usr/bin/env bash
# Turns a version request into the build matrix of .github/workflows/build-and-push.yml.
# usage: resolve-versions.sh [all|latest|base-images|<NNNN>[,<NNNN>...]]   ("v2512" works as well)
# base-images: the newest supported version of each JDK, for the base image installation test.
# Prints one line of JSON: {"include":[{"version":"2612","jdk":"21","latest":true}, ...]}
set -euo pipefail

CONF="${POLARION_VERSIONS_CONF:-$(cd "$(dirname "$0")/../.." && pwd)/polarion-versions.conf}"
request="${1:-all}"

rows="$(grep -Ev '^[[:space:]]*(#|$)' "$CONF")"
while read -r version jdk status rest; do
  if ! [[ "$version" =~ ^[0-9]{4}$ && "$jdk" =~ ^[0-9]+$ && "$status" =~ ^(supported|archived)$ && -z "$rest" ]]; then
    echo "ERROR: invalid line in ${CONF##*/}: $version $jdk $status $rest" >&2
    exit 1
  fi
done <<<"$rows"
read -r newest newest_jdk _ <<<"$rows"

case "$request" in
  all) wanted="$(awk '$3 == "supported" {print $1}' <<<"$rows")" ;;
  latest) wanted="$newest" ;;
  base-images) wanted="$(awk '$3 == "supported" && !seen[$2]++ {print $1}' <<<"$rows")" ;; # first row per JDK = newest
  *,) wanted="" ;; # a trailing comma is a typo, not an empty version
  *) wanted="$(tr -d ' ' <<<"$request" | tr ',' '\n' | sed 's/^v//' | awk '!seen[$0]++')" ;;
esac

entries=()
while read -r version; do
  if ! [[ "$version" =~ ^[0-9]{4}$ ]]; then
    echo "ERROR: '$version' is not a Polarion version. Use 'all', 'latest' or a list like 2606,2512." >&2
    exit 1
  fi
  jdk="$(awk -v v="$version" '$1 == v {print $2}' <<<"$rows")"
  if [ -z "$jdk" ]; then
    jdk="$newest_jdk"
    echo "::warning::Polarion $version is not in ${CONF##*/}, building it with JDK $jdk. Add a line for it." >&2
  fi
  entries+=("{\"version\":\"$version\",\"jdk\":\"$jdk\",\"latest\":$([ "$version" = "$newest" ] && echo true || echo false)}")
done <<<"$wanted"

(IFS=,; printf '{"include":[%s]}\n' "${entries[*]}")
