#!/bin/bash
# Check both directions so an upgrade and rollback use the same code identity.
set -euo pipefail
if [[ $# -ne 2 ]]; then
  echo 'Usage: scripts/check-upgrade-identity.sh previous.app next.app' >&2
  exit 2
fi

previous=$1
next=$2
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

requirement() {
  local app=$1 output=$2
  codesign --display -r "$output.raw" "$app" 2>/dev/null || return
  sed -E 's/^(# )?designated =>[[:space:]]*//' "$output.raw" > "$output" || return
  test -s "$output"
}

if ! requirement "$previous" "$scratch/previous.req" || ! requirement "$next" "$scratch/next.req"; then
  echo 'Could not read the designated requirements for both applications.' >&2
  exit 2
fi
if ! codesign --verify --strict --all-architectures -R "$scratch/previous.req" "$next" ||
   ! codesign --verify --strict --all-architectures -R "$scratch/next.req" "$previous"; then
  echo 'The apps have different signing identities. macOS may require new privacy approvals.' >&2
  exit 1
fi
echo 'The apps satisfy each other’s designated code requirements.'
