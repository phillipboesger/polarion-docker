#!/bin/bash
# Install the latest Eclipse Temurin JDK GA release for JDK_MAJOR_VERSION.
#
# Runs inside the image build (ubuntu:24.04, root) with only wget, tar, sed,
# grep, sha256sum and coreutils available (no jq, no curl, no python). The
# archive's SHA-256 checksum comes from the Adoptium API response and is
# verified against the downloaded file BEFORE anything is extracted, so a
# tampered or corrupted download can never end up in the image.
#
# Env:
#   JDK_MAJOR_VERSION  required, e.g. 21
#   JVM_ROOT           extraction target (default /usr/lib/jvm)
set -euo pipefail

: "${JDK_MAJOR_VERSION:?=JDK_MAJOR_VERSION is required (e.g. 21)}"
JVM_ROOT="${JVM_ROOT:-/usr/lib/jvm}"

# Map the kernel machine name to the architecture Adoptium's API expects.
case "$(uname -m)" in
  x86_64|amd64) jdk_arch="x64" ;;
  aarch64|arm64) jdk_arch="aarch64" ;;
  *) echo "ERROR: unsupported architecture for the Temurin JDK: $(uname -m)" >&2; exit 1 ;;
esac

api_url="https://api.adoptium.net/v3/assets/latest/${JDK_MAJOR_VERSION}/hotspot?architecture=${jdk_arch}&image_type=jdk&os=linux&vendor=eclipse"

api_json="$(wget --tries=5 --waitretry=5 --timeout=60 -qO- "$api_url")"

# Normalize the response so every JSON key starts on its own line; works for
# the pretty-printed API output and for compact JSON alike. awk gsub is used
# instead of sed 's/,"/,\n"/g' because BSD sed (macOS) does not expand \n in
# the replacement, which would silently break the test suite on dev machines.
json="$(printf '%s\n' "$api_json" | awk '{ gsub(/,[[:space:]]*"/, ",\n\""); print }')"

# Print the value of the first quoted "key" on stdin. The pattern requires the
# closing quote right after the key name, so neighbouring fields like
# "checksum_link", "metadata_link" and "signature_link" cannot match by
# mistake (their key names contain extra characters before the quote).
json_value() {
  awk -v key="$1" '
    match($0, "\"" key "\"[[:space:]]*:[[:space:]]*\"[^\"]*\"") {
      value = substr($0, RSTART, RLENGTH)
      sub("^\"" key "\"[[:space:]]*:[[:space:]]*\"", "", value)
      sub("\"$", "", value)
      print value
      exit
    }
  ' <<<"$json"
}

checksum="$(json_value checksum)"
if ! grep -Eq '^[0-9a-f]{64}$' <<<"$checksum"; then
  echo "ERROR: the Adoptium API response for JDK ${JDK_MAJOR_VERSION} contains no valid SHA-256 checksum" >&2
  exit 1
fi

link="$(json_value link)"
case "$link" in
  https://*.tar.gz) ;;
  *)
    echo "ERROR: the Adoptium API response for JDK ${JDK_MAJOR_VERSION} contains no https .tar.gz download link" >&2
    exit 1
    ;;
esac

tmp_archive="$(mktemp "${TMPDIR:-/tmp}/temurin-jdk-XXXXXX.tar.gz")"
trap 'rm -f "$tmp_archive"' EXIT

echo "Downloading ${link##*/}"
wget --progress=dot:giga --tries=5 --waitretry=5 --timeout=60 -O "$tmp_archive" "$link"

# Verify the checksum BEFORE extracting: on a mismatch the script must exit
# without touching JVM_ROOT at all.
if ! printf '%s  %s\n' "$checksum" "$tmp_archive" | sha256sum --status -c -; then
  echo "ERROR: checksum mismatch for ${link} (expected SHA-256 ${checksum})" >&2
  exit 1
fi

mkdir -p "$JVM_ROOT"
tar -zxf "$tmp_archive" -C "$JVM_ROOT"

echo "Installed ${link##*/} (SHA-256 ${checksum}) into ${JVM_ROOT}"
