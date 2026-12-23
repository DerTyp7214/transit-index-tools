#!/bin/sh
# Checks release archives on a clean system: only sh, tar, gzip and the usual small programs are needed (macOS: also
# otool and codesign). Usage: check.sh FOLDER-WITH-ARCHIVES
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
archives=$(cd "${1:?folder of the archives}" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() { echo "FAILED: $*" >&2; exit 1; }
ok() { echo "ok: $*"; }
version_of() { awk -v n="$1" '$1 == n { print $2 }' "$root/sources.txt"; }

case $(uname -s)-$(uname -m) in
  Linux-x86_64) platform=linux-x64 ;;
  Linux-aarch64) platform=linux-arm64 ;;
  Darwin-arm64) platform=darwin-arm64 ;;
  Darwin-x86_64) platform=darwin-x64 ;;
  *) fail "unknown system $(uname -sm)" ;;
esac

# Only the libraries every system has
libraries() {
  case $platform in
    linux-*)
      ldd "$1" >"$work/libraries" 2>&1 || fail "$1: ldd: $(cat "$work/libraries")"
      if grep 'not found' "$work/libraries"; then fail "$1 lacks a library"; fi
      extra=$(awk '{ print $1 }' "$work/libraries" | sed 's,.*/,,' |
        grep -vE '^(linux-vdso|libc|libm|libpthread|libdl|librt|ld-linux-x86-64|ld-linux-aarch64)\.so(\.[0-9]+)?$' || true)
      ;;
    darwin-*)
      otool -L "$1" | tail -n +2 >"$work/libraries"
      extra=$(awk '{ print $1 }' "$work/libraries" | grep -vE '^/usr/lib/(libSystem\.B|libc\+\+\.1)\.dylib$' || true)
      codesign --verify --strict "$1" || fail "$1 is not signed"
      otool -l "$1" | grep -A3 LC_BUILD_VERSION | grep -q 'minos 13\.0' || fail "$1: not built for macOS 13.0"
      ;;
  esac
  [ -z "$extra" ] || fail "$1 needs more than the system's libraries: $extra"
  ok "$(basename "$1") needs only: $(awk '{ print $1 }' "$work/libraries" | tr '\n' ' ')"
}

# unpack NAME PROGRAM: also moves nothing but the folder, so a program that depends on where it was built fails
unpack() {
  file=$archives/$1-$(version_of "$1")-$platform.tar.gz
  [ -f "$file" ] || fail "$file is not there"
  mkdir "$work/$2-bin"
  tar -xzf "$file" -C "$work/$2-bin"
  [ -x "$work/$2-bin/$2" ] || fail "$file holds no program $2"
  [ -s "$work/$2-bin/SOURCES.txt" ] || fail "$file holds no SOURCES.txt"
  # shellcheck disable=SC2012
  [ "$(ls "$work/$2-bin/LICENSES" | wc -l)" -ge 9 ] || fail "$file lacks licences"
  libraries "$work/$2-bin/$2"
}

unpack osmium-tool osmium
unpack tilemaker tilemaker
osmium=$work/osmium-bin/osmium
tilemaker=$work/tilemaker-bin/tilemaker
cd "$work"

"$osmium" --version >version.txt || fail 'osmium does not start'
grep -q "^osmium version $(version_of osmium-tool)\$" version.txt || fail "osmium says $(head -1 version.txt)"
grep -q "^libosmium version $(version_of libosmium)\$" version.txt || fail 'another libosmium'
grep -q 'PBF compression types:.* zlib.* lz4' version.txt || fail 'osmium lacks a compression'
ok "$(head -1 version.txt)"
"$tilemaker" --help >help.txt || fail 'tilemaker does not start'
grep -q "^tilemaker v$(version_of tilemaker)\$" help.txt || fail "tilemaker says $(head -1 help.txt)"
ok "$(head -1 help.txt)"

# count FILE KIND
count() { "$osmium" fileinfo -e -g "data.count.$2" "$1"; }
expect() { [ "$2" = "$3" ] || fail "$1: $2 instead of $3"; ok "$1: $2"; }

"$osmium" cat -o all.osm.pbf "$root/test/small.osm"
expect 'nodes read' "$(count all.osm.pbf nodes)" 7
for end in osm.bz2 osm.gz; do
  "$osmium" cat -o "again.$end" all.osm.pbf
  expect "nodes read again from .$end" "$(count "again.$end" nodes)" 7
done
"$osmium" cat -o lz4.osm.pbf -f pbf,pbf_compression=lz4 all.osm.pbf
expect 'nodes read again from PBF with lz4' "$(count lz4.osm.pbf nodes)" 7

cat >area.geojson <<'END'
{"type":"Feature","properties":{},"geometry":{"type":"Polygon","coordinates":[[[0,0],[0.004,0],[0.004,0.004],[0,0.004],[0,0]]]}}
END
"$osmium" extract --polygon area.geojson --strategy complete_ways --overwrite --output cut.osm.pbf all.osm.pbf
expect 'nodes in the cut' "$(count cut.osm.pbf nodes)" 6
expect 'ways in the cut' "$(count cut.osm.pbf ways)" 2
"$osmium" tags-filter --overwrite --output filtered.osm.pbf cut.osm.pbf n/natural=tree w/railway,building
expect 'nodes after the filter' "$(count filtered.osm.pbf nodes)" 5
"$osmium" merge --overwrite --output merged.osm.pbf all.osm.pbf cut.osm.pbf
expect 'nodes after merging with the cut' "$(count merged.osm.pbf nodes)" 7
"$osmium" time-filter --overwrite --output now.osm.pbf merged.osm.pbf
expect 'nodes after the time filter' "$(count now.osm.pbf nodes)" 7
"$osmium" export --overwrite -f geojsonseq --geometry-types=point,linestring -a type,id --output out.seq filtered.osm.pbf
# the building counts too: a closed way is exported as a line and as an area
expect 'features exported' "$(grep -c '"type":"Feature"' out.seq)" 3
grep -q 'Näher' out.seq || fail 'the export lost a name'

"$tilemaker" --input all.osm.pbf --output out.pmtiles --config "$root/test/config.json" \
  --process "$root/test/process.lua" --bbox 0,0,0.02,0.02 --no-compress-nodes >tilemaker.txt 2>&1 ||
  fail "tilemaker: $(tail -5 tilemaker.txt)"
expect 'start of the PMTiles file' "$(head -c 7 out.pmtiles)" PMTiles
# header of PMTiles version 3: byte 7 the version, 72 the number of tiles, 99 the kind of tile, 100 and 101 the zooms
byte() { od -An -tu1 -j "$1" -N 1 out.pmtiles | tr -d ' \n'; }
expect 'PMTiles version' "$(byte 7)" 3
expect 'kind of tile (1 = vector)' "$(byte 99)" 1
expect 'lowest zoom' "$(byte 100)" 12
expect 'highest zoom' "$(byte 101)" 14
[ "$(byte 72)" -ge 3 ] || fail 'the PMTiles file has too few tiles'
ok "$(byte 72) tiles"
echo "all checks passed on $platform"
