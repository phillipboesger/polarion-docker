#!/bin/bash
# Install the Mailpit mail-catcher binary for the built-in mail catcher.
#
# Runs inside the image build (ubuntu:24.04, root) with only wget, tar, sed,
# grep, sha256sum and coreutils available (no jq, no curl, no python). The
# archive's sha256 digest comes from the GitHub release JSON and is verified
# against the downloaded file BEFORE anything is extracted.
#
# Env:
#   MAILPIT_VERSION    release tag to fetch (default "latest")
#   INSTALL_DIR        extraction target (default /usr/local/bin)
#   GITHUB_TOKEN_FILE  optional file with a GitHub token (default
#                      /run/secrets/github_token, the BuildKit secret mount).
#                      Sent only to api.github.com via a private WGETRC file
#                      to lift the anonymous rate limit on shared CI runners;
#                      never placed in argv or printed, and never used for the
#                      asset download itself.
set -euo pipefail

MAILPIT_VERSION="${MAILPIT_VERSION:-latest}"
INSTALL_DIR="${INSTALL_DIR:-/usr/local/bin}"
GITHUB_TOKEN_FILE="${GITHUB_TOKEN_FILE:-/run/secrets/github_token}"

# Map the kernel machine name to the architecture GitHub's release assets use.
case "$(uname -m)" in
  x86_64|amd64) mp_arch="amd64" ;;
  aarch64|arm64) mp_arch="arm64" ;;
  *) echo "ERROR: unsupported architecture for Mailpit: $(uname -m)" >&2; exit 1 ;;
esac

if [ "$MAILPIT_VERSION" = "latest" ]; then
  api_url="https://api.github.com/repos/axllent/mailpit/releases/latest"
else
  api_url="https://api.github.com/repos/axllent/mailpit/releases/tags/${MAILPIT_VERSION}"
fi

target_asset="mailpit-linux-${mp_arch}.tar.gz"

# One EXIT trap cleans up both temp files, whatever fails in between.
token_file=""
tmp_archive=""
cleanup() { rm -f "$token_file" "$tmp_archive"; }
trap cleanup EXIT

# The BuildKit secret mount is optional: a missing or empty file simply means
# "no token", which only costs the higher anonymous API rate limit.
if [ -s "$GITHUB_TOKEN_FILE" ]; then
  # Never put the token in argv (it would show up in the process list) or on
  # stdout: wget reads extra "header = ..." lines from the file named by WGETRC.
  # umask 077 keeps the file private; the trap deletes it again.
  token_file="$(umask 077; mktemp)"
  printf 'header = %s\n' "Authorization: Bearer $(cat "$GITHUB_TOKEN_FILE")" > "$token_file"
  export WGETRC="$token_file"
fi

api_json="$(wget --tries=5 --waitretry=5 --timeout=60 -qO- "$api_url")"
unset WGETRC # the asset download below must not get the token

# Normalize the response so every JSON key starts on its own line; the API may
# answer with compact or pretty-printed JSON. awk gsub is used instead of
# sed 's/,"/,\n"/g' because BSD sed (macOS) does not expand \n in the
# replacement, which would silently break the test suite on dev machines.
json="$(printf '%s\n' "$api_json" | awk '{ gsub(/,[[:space:]]*"/, ",\n\""); print }')"

# Find the digest AND the download URL of exactly the target asset in one
# pass: walk every "name", "digest" and "browser_download_url" token in order
# of appearance (compact JSON can put several keys on one line, so checking a
# digest against the name that merely appears later on the same line would
# pick the wrong asset). Digests and URLs of other assets (arm64, windows,
# ...) are ignored because they never carry the target name.
asset_pairs="$(printf '%s\n' "$json" | awk -v target="$target_asset" '
  {
    rest = $0
    while (match(rest, /"(name|digest|browser_download_url)"[[:space:]]*:[[:space:]]*"[^"]*"/)) {
      tok = substr(rest, RSTART, RLENGTH)
      rest = substr(rest, RSTART + RLENGTH)
      if (tok ~ /^"name"/) {
        name = tok
        sub(/^"name"[[:space:]]*:[[:space:]]*"/, "", name)
        sub(/"$/, "", name)
      } else if (tok ~ /^"digest"/ && name == target) {
        value = tok
        sub(/^"digest"[[:space:]]*:[[:space:]]*"sha256:/, "", value)
        sub(/"$/, "", value)
        print "digest=" value
        found_digest = 1
      } else if (tok ~ /^"browser_download_url"/ && name == target) {
        value = tok
        sub(/^"browser_download_url"[[:space:]]*:[[:space:]]*"/, "", value)
        sub(/"$/, "", value)
        print "url=" value
        found_url = 1
      }
      if (found_digest && found_url) exit
    }
  }
')"

digest=""
download_url=""
while IFS= read -r pair; do
  case "$pair" in
    digest=*) digest="${pair#digest=}" ;;
    url=*) download_url="${pair#url=}" ;;
  esac
done <<<"$asset_pairs"

if ! grep -Eq '^[0-9a-fA-F]{64}$' <<<"$digest"; then
  echo "ERROR: the GitHub release response contains no sha256 digest for asset ${target_asset}" >&2
  exit 1
fi

# The download URL comes from the same asset_pairs pass as the digest, so it
# belongs to the target asset, not to an earlier-listed one.
case "$download_url" in
  https://*.tar.gz) ;;
  *)
    echo "ERROR: the GitHub release response contains no https .tar.gz download URL" >&2
    exit 1
    ;;
esac

tmp_archive="$(mktemp "${TMPDIR:-/tmp}/mailpit-XXXXXX.tar.gz")"

echo "Downloading ${target_asset} from ${MAILPIT_VERSION}"
# No WGETRC here on purpose: the GitHub token is only for api.github.com, not
# for the (public) asset download.
wget --progress=dot:giga --tries=5 --waitretry=5 --timeout=60 -O "$tmp_archive" "$download_url"

# Verify the digest BEFORE extracting: on a mismatch the script must exit
# without touching INSTALL_DIR at all.
if ! printf '%s  %s\n' "$digest" "$tmp_archive" | sha256sum --status -c -; then
  echo "ERROR: checksum mismatch for ${download_url} (expected sha256 ${digest})" >&2
  exit 1
fi

mkdir -p "$INSTALL_DIR"
tar -xzf "$tmp_archive" -C "$INSTALL_DIR" mailpit

if ! test -x "$INSTALL_DIR/mailpit"; then
  echo "ERROR: ${INSTALL_DIR}/mailpit is not executable after extraction" >&2
  exit 1
fi

echo "Installed Mailpit ${target_asset} (sha256 ${digest}) into ${INSTALL_DIR}"
