#!/usr/bin/env bash
# Writes SHA256SUMS into the folder of the release files, and the text of the release.
# Usage: release-notes.sh FILES NOTES.md
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"
files=${1:?folder of the release files}
notes=${2:?file for the text}

osmium=osmium-tool-$(version_of osmium-tool)
tilemaker=tilemaker-$(version_of tilemaker)
expected=("$osmium-sources.tar" "$tilemaker-sources.tar")
for platform in linux-x64 linux-arm64 darwin-arm64; do
  expected+=("$osmium-$platform.tar.gz" "$tilemaker-$platform.tar.gz")
done
rm -f "$files/SHA256SUMS"
if ! diff <(printf '%s\n' "${expected[@]}" | LC_ALL=C sort) <(cd "$files" && LC_ALL=C ls); then
  echo 'files are missing or unexpected' >&2
  exit 1
fi
(cd "$files" && sha256 -- *.tar *.tar.gz) >"$notes.sums"
mv "$notes.sums" "$files/SHA256SUMS"

{
  echo "Unofficial builds of osmium-tool $(version_of osmium-tool) (with libosmium $(version_of libosmium)) and tilemaker $(version_of tilemaker)."
  echo
  echo 'Linux: x64 and arm64, glibc 2.28 or newer. macOS: Apple silicon, macOS 13 or newer.'
  # shellcheck disable=SC2016
  echo 'The files ending in `-sources.tar` hold the source of all parts and the build scripts.'
  echo
  echo '| File | Bytes | SHA-256 |'
  echo '| --- | ---: | --- |'
  while read -r sum name; do echo "| $name | $(wc -c <"$files/$name" | tr -d ' ') | \`$sum\` |"; done <"$files/SHA256SUMS"
} >"$notes"
