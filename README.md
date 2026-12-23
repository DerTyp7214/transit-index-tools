# transit-index-tools

Ready-to-run builds of two programs for OpenStreetMap data:

- [osmium-tool](https://osmcode.org/osmium-tool/) cuts, filters and converts OpenStreetMap files.
- [tilemaker](https://github.com/systemed/tilemaker) makes vector map tiles from them.

Both projects publish their current versions as source code only. This repository compiles that source, unchanged, into
programs that run without installing anything else.

**These builds are unofficial.** This repository is not affiliated with or endorsed by osmium-tool, tilemaker or
OpenStreetMap.

## Versions and platforms

| Program | Version | Built with |
| --- | --- | --- |
| osmium-tool | 1.19.1 | libosmium 2.23.1, protozero 1.8.2 |
| tilemaker | 3.2.0 | Lua 5.4.9 |

All parts and their versions are listed in [sources.txt](sources.txt).

| Platform | Needs |
| --- | --- |
| `linux-x64`, `linux-arm64` | glibc 2.28 or newer (for example Debian 10, Ubuntu 20.04, RHEL 8); not Alpine, which has no glibc |
| `darwin-arm64` | a Mac with Apple silicon, macOS 13 or newer |

Every library except the system's own is inside the program. Lua profiles for tilemaker cannot load compiled Lua
modules.

## Download

The files are on the [releases page](https://github.com/DerTyp7214/transit-index-tools/releases):

- `osmium-tool-<version>-<platform>.tar.gz` holds the program `osmium`
- `tilemaker-<version>-<platform>.tar.gz` holds the program `tilemaker`
- `...-sources.tar` holds the source code of all parts and the build scripts
- `SHA256SUMS` holds the checksums

Each program archive also contains `SOURCES.txt` (the parts it was built from) and the folder `LICENSES`.

### Check a download

Put `SHA256SUMS` beside the downloaded files, then:

```sh
sha256sum --check --ignore-missing SHA256SUMS        # Linux
shasum -a 256 --check --ignore-missing SHA256SUMS    # macOS
```

GitHub also signs a statement of which workflow run made each file. With the [GitHub CLI](https://cli.github.com/):

```sh
gh attestation verify osmium-tool-1.19.1-linux-x64.tar.gz --repo DerTyp7214/transit-index-tools
```

The macOS programs are signed ad hoc, not with an Apple developer certificate. macOS may refuse to start one that was
downloaded with a browser. After checking the file, `xattr -d com.apple.quarantine <program>` allows it.

## How it is built

The workflow [build.yml](.github/workflows/build.yml) runs on GitHub's own machines:

1. `scripts/fetch-sources.sh` downloads the source archives named in `sources.txt` and checks each SHA-256.
2. `scripts/build.sh` compiles everything. On Linux it runs in the
   [manylinux_2_28](https://github.com/pypa/manylinux) container, without network.
3. `scripts/check.sh` tests the archives on systems that did not build them: the programs start, need only the system's
   libraries, cut, filter and convert a small file, and make a small PMTiles file.
4. For a tag `v*`, the files are published as a release.

To build on your own Linux computer with Docker (for Podman, set `CONTAINER_ENGINE=podman`):

```sh
scripts/fetch-sources.sh sources
scripts/build-linux.sh sources out
sh scripts/check.sh out
```

The first step can be skipped with the unpacked `...-sources.tar` of a release: its folder `sources` holds the archives of
that program, and only that program is built. `scripts/check.sh` wants both.

On a Mac with Xcode's command line tools and CMake, use `scripts/build.sh` in place of `scripts/build-linux.sh`.

## Problems

- The programs themselves (wrong results, crashes, questions about their use): see the projects,
  [osmium-tool](https://github.com/osmcode/osmium-tool/issues) and
  [tilemaker](https://github.com/systemed/tilemaker/issues). Please check first that it also happens with a build of
  your own or your system's package, and say that you used an unofficial build.
- These builds (a program does not start, a library is missing, a file is wrong):
  [here](https://github.com/DerTyp7214/transit-index-tools/issues).

## Licences

- osmium-tool: GNU General Public License, version 3. The complete source of each released program is in the same
  release, in `osmium-tool-<version>-sources.tar`.
- tilemaker: FTWPL, a licence without conditions.
- The libraries inside the programs have their own licences. All texts are in the folder `LICENSES` of each archive.
- The scripts in this repository: [MIT](LICENSE).
