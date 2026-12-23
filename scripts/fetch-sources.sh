#!/usr/bin/env bash
# Downloads the sources named in sources.txt and checks them. Usage: fetch-sources.sh FOLDER
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"
dir=${1:?folder for the sources}
mkdir -p "$dir"

parts | while read -r name _ _ sum url; do
  file=$dir/$(archive_of "$name")
  if [ -f "$file" ] && sha256_is "$file" "$sum"; then continue; fi
  echo "fetching $url"
  curl --fail --silent --show-error --location --proto '=https' --retry 3 --max-time 600 --output "$file.part" "$url" </dev/null
  if ! sha256_is "$file.part" "$sum"; then
    echo "wrong checksum: $url" >&2
    sha256 "$file.part" >&2
    exit 1
  fi
  mv "$file.part" "$file"
done
echo "all sources are in $dir"
