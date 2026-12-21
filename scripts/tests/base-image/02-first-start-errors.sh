#!/usr/bin/env bash
# A container of the base image that cannot install Polarion must stop with a clear message.
# Needs no installer: every case fails before one would be unpacked.
#
#   02-first-start-errors.sh [image]   (an image with JDK 21)
set -euo pipefail
image="${1:-polarion-base:test}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
chmod 755 "$work"

expect_error() {
  local name="$1" message="$2" out rc=0
  shift 2
  out="$(timeout 60 docker run --rm --platform linux/amd64 "$@" "$image" 2>&1)" || rc=$?
  if [ "$rc" != 1 ] || ! grep -qF -- "$message" <<<"$out" || ! grep -q 'FATAL: there is no Polarion to start' <<<"$out"; then
    echo "FAIL: $name (exit code $rc, expected 1 and '$message')"; echo "$out"; exit 1
  fi
  echo "OK: $name"
}

mkdir "$work/none" "$work/two" "$work/old"
touch "$work/two/PolarionALM_2612.zip" "$work/two/PolarionALM_2606.zip" "$work/old/PolarionALM_2506.2611_linux.zip"

expect_error "no installer folder" 'this image does not contain Polarion'
expect_error "empty installer folder" 'No Polarion installer ZIP found' -v "$work/none:/installer:ro"
expect_error "two installers" 'Choose one with POLARION_ZIP=' -v "$work/two:/installer:ro"
expect_error "installer for another JDK" 'Polarion 2506 needs JDK 17, but this image has JDK 21' -v "$work/old:/installer:ro"
expect_error "volume in the place of the full image" 'mount this volume at /data/svn instead' \
  -v "$work/old:/installer:ro" -v /opt/polarion/data/svn
