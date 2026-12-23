#!/usr/bin/env bash
# Packs, for each program, the source archives of all its parts together with these build scripts: the complete
# corresponding source of the released programs. Usage: pack-sources.sh SOURCES OUT
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"
src=${1:?folder of the sources}
mkdir -p "${2:?folder for the result}"
out=$(cd "$2" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

for program in osmium tilemaker; do
  case $program in osmium) full=osmium-tool ;; *) full=$program ;; esac
  top=$full-$(version_of "$full")-sources
  mkdir -p "$work/$program/$top/sources"
  parts | while read -r name _ by sum _; do
    if [ "$by" != both ] && [ "$by" != "$program" ]; then continue; fi
    file=$(archive_of "$name")
    sha256_is "$src/$file" "$sum" || { echo "wrong checksum: $file" >&2; exit 1; }
    cp "$src/$file" "$work/$program/$top/sources/"
  done
  for f in README.md LICENSE sources.txt scripts licenses test .github; do cp -R "$ROOT/$f" "$work/$program/$top/"; done
  # the archives inside are compressed already
  pack "$work/$program" "$out/$top.tar"
done
