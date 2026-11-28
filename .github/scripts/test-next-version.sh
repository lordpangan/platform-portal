#!/usr/bin/env bash
# Tests for next-version.sh. Run: bash .github/scripts/test-next-version.sh
set -euo pipefail

script="$(dirname "$0")/next-version.sh"
fail=0

# check <name> <expected> <last-tag> <labels> <files, newline separated>
check() {
  local name="$1" expected="$2" got
  got="$(printf '%s\n' "$5" | bash "$script" next "$3" "$4")"
  if [ "$got" = "$expected" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name: expected '$expected', got '$got'"
    fail=1
  fi
}

code="packages/backend/src/index.ts"

check "no tag"                    "0.1.0" ""      ""            "$code"
check "no tag, major label"       "0.1.0" ""      "major"       "$code"
check "patch"                     "0.1.1" "v0.1.0" ""           "$code"
check "minor"                     "0.2.0" "v0.1.0" "minor"      "$code"
check "major"                     "1.0.0" "v0.1.3" "major"      "$code"
check "major and minor"           "1.0.0" "v0.1.0" "major
minor"                                                           "$code"
check "other labels ignored"      "0.1.1" "v0.1.0" "bug docs"   "$code"
check "only deny list: skip"      ""      "v0.1.0" ""           "README.md
docs/x.md
packages/app/README.md
.github/workflows/ci.yml
devbox.lock"
check "deny list ignores label"   ""      "v0.1.0" "major"      "README.md"
check "md plus code"              "0.1.1" "v0.1.0" ""           "README.md
$code"
check "no changed files: skip"    ""      "v0.1.0" ""           ""

# Tag picking: v0.1.10 is higher than v0.1.9, pre-releases are ignored.
got="$(printf 'v0.1.9\nv0.1.10\nv0.1.2\nv1.0.0-rc1\nlatest\n' | bash "$script" last-tag)"
if [ "$got" = "v0.1.10" ]; then echo "ok   last tag sorts by semver"; else echo "FAIL last tag: got '$got'"; fail=1; fi
got="$(printf 'v1.0.0-rc1\nfoo\n' | bash "$script" last-tag)"
if [ -z "$got" ]; then echo "ok   no strict tag"; else echo "FAIL no strict tag: got '$got'"; fail=1; fi
got="$(printf '' | bash "$script" last-tag)"
if [ -z "$got" ]; then echo "ok   no tags at all"; else echo "FAIL no tags: got '$got'"; fail=1; fi

exit "$fail"
