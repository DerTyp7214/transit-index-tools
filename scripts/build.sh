#!/usr/bin/env bash
# Builds osmium and tilemaker for the system it runs on and packs them.
# Usage: build.sh SOURCES OUT    (SOURCES as filled by fetch-sources.sh; needs no network)
#
# Everything but the C library (Linux) or libSystem and libc++ (macOS) is linked statically.
# Linux: run it in the manylinux_2_28 container (scripts/build-linux.sh does), which sets the oldest glibc.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"
src=$(cd "${1:?folder of the sources}" && pwd)
mkdir -p "${2:?folder for the result}"
out=$(cd "$2" && pwd)
work=${WORK_DIR:-$(mktemp -d)}
prefix=$work/prefix
mkdir -p "$prefix/include" "$prefix/lib"

case $(uname -s)-$(uname -m) in
  Linux-x86_64) platform=linux-x64 ;;
  Linux-aarch64) platform=linux-arm64 ;;
  Darwin-arm64) platform=darwin-arm64 ;;
  Darwin-x86_64) platform=darwin-x64 ;;
  *) echo "unknown system: $(uname -sm)" >&2; exit 1 ;;
esac

# No paths of the build machine in the programs
export CFLAGS="-O2 -fPIC -ffile-prefix-map=$work=."
export CXXFLAGS=$CFLAGS
ldflags=
libatomic=()
ignore=()
if [ "${platform%%-*}" = darwin ]; then
  jobs=$(sysctl -n hw.ncpu)
  export MACOSX_DEPLOYMENT_TARGET=13.0
  export CC=clang CXX=clang++
  toolset=clang
  # nothing of Homebrew's may get in
  ignore=('-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local')
else
  jobs=$(nproc)
  export CC=gcc CXX=g++
  toolset=gcc
  ldflags='-static-libstdc++ -static-libgcc -Wl,-z,relro,-z,now'
  # tilemaker's own check would link libatomic.so, which not every system has: say it is settled, give the static one
  libatomic=(-DHAVE_CXX11_ATOMIC=ON "-DCMAKE_CXX_STANDARD_LIBRARIES=$(gcc -print-file-name=libatomic.a)")
fi

# Builds the programs whose own source is in SOURCES: both, or the one a released sources.tar is for
builds() {
  case $1 in
    osmium) [ -f "$src/$(archive_of osmium-tool)" ] ;;
    *) [ -f "$src/$(archive_of "$1")" ] ;;
  esac
}
builds osmium || builds tilemaker || { echo "no sources of the programs in $src" >&2; exit 1; }

unpack() {
  local file sum
  file=$src/$(archive_of "$1")
  sum=$(parts | awk -v n="$1" '$1 == n { print $4 }')
  sha256_is "$file" "$sum" || { echo "wrong checksum: $file" >&2; exit 1; }
  mkdir -p "$work/$1"
  tar -xf "$file" -C "$work/$1" --strip-components=1
}

# cmake_build PART FOLDER-WITH-CMAKELISTS [options]
# The library folder needs its type: without one, CMake makes it a path in the current folder.
# Git is switched off: both programs would otherwise put the state of a repository around them into their version.
cmake_build() {
  local name=$1 dir=$2
  shift 2
  cmake -S "$dir" -B "$work/build-$name" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_PREFIX_PATH="$prefix" \
    -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DCMAKE_INSTALL_LIBDIR:STRING=lib \
    -DCMAKE_FIND_USE_PACKAGE_REGISTRY=OFF \
    -DCMAKE_DISABLE_FIND_PACKAGE_Git=ON \
    -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DBUILD_SHARED_LIBS=OFF \
    ${ignore[@]+"${ignore[@]}"} \
    "$@"
  cmake --build "$work/build-$name" --parallel "$jobs"
}

while read -r name _ by _; do
  if [ "$by" = both ] || builds "$by"; then unpack "$name"; fi
done < <(parts)

# licence PART FILE...: copies a part's licence files as LICENSES/<part>[-<file>].txt
licence() {
  local name=$1 f
  shift
  for f in "$@"; do
    if [ $# = 1 ]; then cp "$work/$name/$f" "$dir/LICENSES/$name.txt"; else cp "$work/$name/$f" "$dir/LICENSES/$name-$(basename "$f" .txt).txt"; fi
  done
}

# finish PROGRAM NAME-IN-SOURCES.TXT BUILT-FILE
finish() {
  local program=$1 full=$2 built=$3
  if [ "${platform%%-*}" = darwin ]; then
    strip -x "$built" -o "$dir/$program"
    codesign --force --sign - "$dir/$program"
  else
    strip "$built" -o "$dir/$program"
    cp "$ROOT/licenses/gpl-3.0.txt" "$ROOT/licenses/gcc-runtime.txt" "$ROOT/licenses/gcc-exception-3.1.txt" "$dir/LICENSES/"
  fi
  chmod 755 "$dir/$program"
  {
    echo "$program for $platform, an unofficial build from https://github.com/DerTyp7214/transit-index-tools"
    echo "The source of all parts and the build scripts are in the same release: $full-$(version_of "$full")-sources.tar"
    echo
    parts | while read -r name version by _ url; do
      if [ "$by" = both ] || [ "$by" = "$program" ]; then echo "$name $version  $url"; fi
    done
  } >"$dir/SOURCES.txt"
  find "$dir" -type f ! -name "$program" -exec chmod 644 {} +
  pack "$dir" "$out/$full-$(version_of "$full")-$platform.tar.gz"
}

echo '== boost'
(
  cd "$work/boost"
  ./bootstrap.sh --with-toolset="$toolset" --with-libraries=filesystem,program_options --prefix="$prefix"
  ./b2 -d0 -j"$jobs" toolset="$toolset" variant=release link=static threading=multi runtime-link=shared \
    cxxflags="$CXXFLAGS -std=c++17" install
)

if builds osmium; then
  echo '== libraries of osmium'
  (
    cd "$work/zlib"
    ./configure --static --prefix="$prefix"
    make -j"$jobs" install
  )
  (
    cd "$work/bzip2"
    make -j"$jobs" CC="$CC" CFLAGS="$CFLAGS -D_FILE_OFFSET_BITS=64" libbz2.a
    cp libbz2.a "$prefix/lib/"
    cp bzlib.h "$prefix/include/"
  )
  cmake_build expat "$work/expat" -DEXPAT_SHARED_LIBS=OFF -DEXPAT_BUILD_TOOLS=OFF -DEXPAT_BUILD_EXAMPLES=OFF \
    -DEXPAT_BUILD_TESTS=OFF -DEXPAT_BUILD_DOCS=OFF
  cmake --install "$work/build-expat"
  make -C "$work/lz4/lib" -j"$jobs" BUILD_SHARED=no PREFIX="$prefix" install
  cp -R "$work/protozero/include/protozero" "$work/libosmium/include/osmium" "$work/json/include/nlohmann" "$prefix/include/"

  echo '== osmium'
  cmake_build osmium "$work/osmium-tool" -DBUILD_TESTING=OFF -DWITH_LZ4=ON \
    -DCMAKE_MODULE_PATH="$work/libosmium/cmake" -DOSMIUM_INCLUDE_DIR="$prefix/include" \
    -DPROTOZERO_INCLUDE_DIR="$prefix/include" -DBoost_USE_STATIC_LIBS=ON \
    -DCMAKE_EXE_LINKER_FLAGS="$ldflags"

  dir=$work/pack-osmium
  mkdir -p "$dir/LICENSES"
  licence osmium-tool LICENSE.txt
  licence libosmium LICENSE
  cp "$ROOT/licenses/protozero.txt" "$ROOT/licenses/protozero-folly.txt" "$dir/LICENSES/"
  licence json LICENSE.MIT
  licence zlib LICENSE
  licence bzip2 LICENSE
  licence expat COPYING
  licence lz4 lib/LICENSE
  licence boost LICENSE_1_0.txt
  finish osmium osmium-tool "$work/build-osmium/src/osmium"
fi

if builds tilemaker; then
  echo '== libraries of tilemaker'
  (
    cd "$work/lua/src"
    # shellcheck disable=SC2086
    # without loading of compiled Lua modules, which a static Lua cannot do
    for f in *.c; do
      case $f in lua.c | luac.c) ;; *) $CC $CFLAGS -DLUA_USE_POSIX -c "$f" ;; esac
    done
    ar rcs "$prefix/lib/liblua.a" ./*.o
    cp lua.h luaconf.h lualib.h lauxlib.h "$prefix/include/"
  )
  (
    cd "$work/sqlite"
    # shellcheck disable=SC2086
    $CC $CFLAGS -DSQLITE_OMIT_LOAD_EXTENSION -DSQLITE_DQS=0 -c sqlite3.c -o sqlite3.o
    ar rcs "$prefix/lib/libsqlite3.a" sqlite3.o
    cp sqlite3.h sqlite3ext.h "$prefix/include/"
  )
  cmake_build shapelib "$work/shapelib" -DBUILD_APPS=OFF -DBUILD_SHAPELIB_CONTRIB=OFF -DBUILD_TESTING=OFF
  cmake --install "$work/build-shapelib"
  cp -R "$work/rapidjson/include/rapidjson" "$prefix/include/"

  echo '== tilemaker'
  cmake_build tilemaker "$work/tilemaker" -DTILEMAKER_BUILD_STATIC=ON -DTM_VERSION="v$(version_of tilemaker)" \
    -DLUA_INCLUDE_DIR="$prefix/include" -DLUA_LIBRARY="$prefix/lib/liblua.a" -DLUA_MATH_LIBRARY= \
    -DCMAKE_EXE_LINKER_FLAGS="$ldflags" ${libatomic[@]+"${libatomic[@]}"}

  dir=$work/pack-tilemaker
  mkdir -p "$dir/LICENSES"
  licence tilemaker LICENCE.txt
  licence shapelib LICENSE-MIT
  licence rapidjson license.txt
  licence boost LICENSE_1_0.txt
  # these two state their terms in the source only
  sed -n '/^\* Copyright (C)/,/^\*\*\*/p' "$work/lua/src/lua.h" >"$dir/LICENSES/lua.txt"
  sed -n '1,/^\*\*\*\*/p' "$work/sqlite/sqlite3.h" >"$dir/LICENSES/sqlite.txt"
  # parts that tilemaker carries in its own source
  ext=$work/tilemaker/include/external
  sed -n '1,/\*\//p' "$ext/libpopcnt.h" >"$dir/LICENSES/libpopcnt.txt"
  sed -n '1,/\*\//p' "$work/tilemaker/src/external/streamvbyte_isadetection.h" >"$dir/LICENSES/streamvbyte-isadetection.txt"
  sed -n '/^\/\/ Adapted/,/^\/\/ .*SOFTWARE\.$/p' "$work/tilemaker/src/visvalingam.cpp" >"$dir/LICENSES/visvalingam.txt"
  sed -n '/^\/\*/,/\*\//p;/\*\//q' "$work/tilemaker/include/geometry/correct.hpp" >"$dir/LICENSES/geometry-correct.txt"
  cp "$work/boost/LICENSE_1_0.txt" "$dir/LICENSES/kaguya.txt"
  for f in libdeflate protozero protozero-folly vtzero streamvbyte polylabel pmtiles-cpp sqlite_modern_cpp; do cp "$ROOT/licenses/$f.txt" "$dir/LICENSES/"; done
  for f in "$dir"/LICENSES/*; do [ -s "$f" ] || { echo "empty licence: $f" >&2; exit 1; }; done
  finish tilemaker tilemaker "$work/build-tilemaker/tilemaker"
fi

ls -l "$out"
