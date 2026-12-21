#!/usr/bin/env bash
# The base image is public and must not contain anything of Polarion: Siemens does not allow
# passing it on. Looks at every layer, so a file that a later layer deletes is found as well.
#
#   01-no-polarion.sh [image]
set -euo pipefail
image="${1:-polarion-base:test}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

docker save "$image" | tar -x -C "$work"
: > "$work/files"
layers=0
while IFS= read -r blob; do
  # Layers are tar archives (plain or gzip), everything else in the export is JSON.
  if tar -tf "$blob" >> "$work/files" 2>/dev/null; then layers=$((layers + 1)); fi
done < <(find "$work" -type f ! -name '*.json' ! -name files ! -name oci-layout)
[ "$layers" -gt 5 ] || { echo "FAIL: only $layers layers found in the export of $image"; exit 1; }

# Our own files, by exact place.
own='^(opt/polarion/|opt/polarion/entrypoint\.d/([0-9]{2}-[a-z-]+\.sh)?|polarion_root/|polarion_root/polarion_starter\.sh|polarion_root/image/([a-z-]+\.(sh|expect|conf))?|etc/apache2/conf-available/zz-polarion-baseurl\.conf)$'
# Everything Siemens ships has polarion in its name or path, or is a ZIP, plug-in or license.
found="$(grep -iE 'polarion|siemens|\.lic$|(^|/)installer/.|(^|/)svn/repo|com\.teamlive' "$work/files" | grep -vE "$own" | sort -u || true)"
zips="$(grep -iE '\.(zip|war|ear)$' "$work/files" | grep -v '^usr/lib/jvm/' | sort -u || true)"
jars="$(grep -iE '\.jar$' "$work/files" | grep -vE '^usr/(share/java|lib/jvm|share/maven-repo|lib/java)/' | sort -u || true)"
if [ -n "$found$zips$jars" ]; then
  echo "FAIL: unexpected files in $image:"
  printf '%s\n' "$found" "$zips" "$jars" | sed '/^$/d' | head -50
  exit 1
fi
echo "OK: $layers layers, $(wc -l < "$work/files" | tr -d ' ') entries, nothing from Polarion"
