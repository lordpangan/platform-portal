#!/usr/bin/env bash
# Release decision logic for CI. Pure bash, so it can be tested on a laptop.
#
#   next-version.sh last-tag
#     Reads tag names on stdin. Prints the highest strict vX.Y.Z (or nothing).
#
#   next-version.sh next <last-tag> <labels>
#     Reads changed file paths on stdin. <last-tag> may be empty.
#     <labels> are PR label names, separated by newlines or spaces.
#     Prints the next version (no "v"), or prints nothing to skip the release.
#
# Works with macOS bash 3.2 and GNU bash.
set -euo pipefail

# Only strict vX.Y.Z counts. A pre-release tag like v1.0.0-rc1 is ignored.
last_tag() {
  { grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' || true; } \
    | sed 's/^v//' \
    | sort -t. -k1,1n -k2,2n -k3,3n \
    | tail -n 1 \
    | sed 's/^\(.\)/v\1/'
}

# A file that cannot change the image does not need a release.
is_denied() {
  case "$1" in
    *.md | docs/* | .github/* | devbox.json | devbox.lock) return 0 ;;
    *) return 1 ;;
  esac
}

next() {
  local last="${1:-}" labels="${2:-}" has_major=0 has_minor=0 label file release=0

  # No tag yet: the first release is always 0.1.0.
  if [ -z "$last" ]; then
    echo "0.1.0"
    return 0
  fi

  while IFS= read -r file; do
    [ -z "$file" ] && continue
    if ! is_denied "$file"; then
      release=1
    fi
  done
  if [ "$release" -eq 0 ]; then
    return 0
  fi

  for label in $(printf '%s\n' "$labels" | tr '\n' ' '); do
    case "$label" in
      major) has_major=1 ;;
      minor) has_minor=1 ;;
    esac
  done

  local ver="${last#v}" major minor patch
  major="${ver%%.*}"
  ver="${ver#*.}"
  minor="${ver%%.*}"
  patch="${ver#*.}"

  if [ "$has_major" -eq 1 ]; then
    echo "$((major + 1)).0.0"
  elif [ "$has_minor" -eq 1 ]; then
    echo "${major}.$((minor + 1)).0"
  else
    echo "${major}.${minor}.$((patch + 1))"
  fi
}

case "${1:-}" in
  last-tag) last_tag ;;
  next) next "${2:-}" "${3:-}" ;;
  *)
    echo "usage: $0 last-tag | next <last-tag> <labels>" >&2
    exit 2
    ;;
esac
