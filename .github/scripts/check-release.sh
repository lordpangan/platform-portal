#!/usr/bin/env bash
# Checks a release before it is deployed.
#
#   check-release.sh <current> <candidate>
#     Passes when <candidate> is newer than <current> and its image is in ghcr.io.
#     Versions are X.Y.Z, without the "v". Needs GHCR_TOKEN (a registry token).
set -euo pipefail

IMAGE="lordpangan/platform-portal"

# True when $2 is newer than $1.
is_newer() {
  [[ "$2" > "$1" ]]
}

image_exists() {
  curl -sS -o /dev/null \
    -H "Authorization: Bearer ${GHCR_TOKEN}" \
    -H "Accept: application/vnd.oci.image.index.v1+json" \
    "https://ghcr.io/v2/${IMAGE}/manifests/$1"
}

# The push can take a moment to show up, so try three times.
wait_for_image() {
  local try
  for try in 1 2 3; do
    if image_exists "$1"; then
      return 0
    fi
    echo "Image $1 not found (try ${try}/3)"
    sleep 5
  done
}

current="${1:?usage: $0 <current> <candidate>}"
candidate="${2:?usage: $0 <current> <candidate>}"

if ! is_newer "$current" "$candidate"; then
  echo "$candidate is not newer than $current" >&2
  exit 1
fi

wait_for_image "$candidate"
echo "OK: $candidate can be deployed"
