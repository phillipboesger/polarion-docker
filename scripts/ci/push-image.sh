#!/usr/bin/env bash
# Pushes image refs to GHCR and retries a failed push.
# GHCR can reject a push with "unknown blob" when matrix legs push images that share layers
# into the same repository at the same time. A later try normally succeeds.
# usage: push-image.sh <image ref>...   (PUSH_ATTEMPTS=5 tries per ref, PUSH_RETRY_DELAY=15 seconds)
set -euo pipefail

if [ "$#" -eq 0 ]; then
  echo "usage: push-image.sh <image ref>..." >&2
  exit 2
fi

attempts="${PUSH_ATTEMPTS:-5}"
delay="${PUSH_RETRY_DELAY:-15}"

for ref in "$@"; do
  attempt=1
  until docker push --quiet "$ref"; do
    if [ "$attempt" -ge "$attempts" ]; then
      echo "::error::push of $ref failed after $attempt attempts"
      exit 1
    fi
    pause=$((delay * attempt))
    echo "::warning::push of $ref failed (attempt $attempt/$attempts), retrying in ${pause}s"
    sleep "$pause"
    attempt=$((attempt + 1))
  done
done
