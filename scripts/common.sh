# shellcheck shell=bash
# Shared by the other scripts (sourced, bash).
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

# name version used-by sha256 url, one part per line
parts() { grep -vE '^[[:space:]]*(#|$)' "$ROOT/sources.txt"; }

version_of() { parts | awk -v n="$1" '$1 == n { print $2; found = 1 } END { exit !found }'; }

# File name of a part's archive in the folder of the sources
archive_of() {
  parts | awk -v n="$1" '$1 == n {
    ext = $5; sub(/.*\.tar\./, "", ext); print $1 "-" $2 ".tar." ext; found = 1
  } END { exit !found }'
}

# macOS has shasum, Linux has sha256sum
sha256() { if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }
sha256_is() { [ "$(sha256 "$1" | cut -d' ' -f1)" = "$2" ]; }

# pack FOLDER FILE: a .tar.gz (or .tar) whose bytes depend on the content only, not on time, user or file order
pack() {
  local dir=$1 out=$2 list
  export COPYFILE_DISABLE=1 TZ=UTC
  list=$(mktemp)
  (cd "$dir" && find . -type f | sed 's,^\./,,' | LC_ALL=C sort) >"$list"
  (cd "$dir" && find . -type f -exec touch -t 200001010000 {} +)
  local owner=(--uid 0 --gid 0 --uname '' --gname '')
  if tar --version | grep -q 'GNU tar'; then owner=(--owner=0 --group=0 --numeric-owner); fi
  case $out in
    *.gz) tar --format=ustar "${owner[@]}" -C "$dir" -cf - -T "$list" | gzip -9n >"$out" ;;
    *) tar --format=ustar "${owner[@]}" -C "$dir" -cf "$out" -T "$list" ;;
  esac
  rm -f "$list"
}
