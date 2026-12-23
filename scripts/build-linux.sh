#!/usr/bin/env bash
# Runs build.sh in the pinned manylinux_2_28 container, without network. Usage: build-linux.sh SOURCES OUT
# Needs docker, or podman with CONTAINER_ENGINE=podman.
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"
src=$(cd "${1:?folder of the sources}" && pwd)
mkdir -p "${2:?folder for the result}"
out=$(cd "$2" && pwd)

# AlmaLinux 8 with a current GCC, tag 2026.12.19-1; programs built in it run with glibc 2.28 and newer
case $(uname -m) in
  x86_64) image=quay.io/pypa/manylinux_2_28_x86_64@sha256:70ef1f19865cfe172f19bc340a8937d119f29a00822803ae3f1880a6e5ae4de7 ;;
  aarch64) image=quay.io/pypa/manylinux_2_28_aarch64@sha256:1f465d74b21124b939ef162897c89b92d97d287e3e82480618edd5a9ae5126a6 ;;
  *) echo "no container for $(uname -m)" >&2; exit 1 ;;
esac

"${CONTAINER_ENGINE:-docker}" run --rm --network none \
  -v "$ROOT:/repo:ro" -v "$src:/sources:ro" -v "$out:/out" \
  "$image" bash /repo/scripts/build.sh /sources /out
