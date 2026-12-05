# bambu-studio-arch

An Arch Linux package of [BambuStudio](https://github.com/bambulab/BambuStudio), the slicer
for Bambu Lab printers, built from a pinned upstream release tag with a few crash fixes that
upstream has not released yet. GitHub Actions builds it in an Arch Linux container and
publishes each tagged build as a GitHub release.

This is an unofficial package. It is not made or endorsed by Bambu Lab.

## Install

Download the `.pkg.tar.zst` and `SHA256SUMS` from the
[latest release](https://github.com/nofuturekid/bambu-studio-arch/releases/latest), then:

```sh
sha256sum -c SHA256SUMS
sudo pacman -U bambu-studio-*-x86_64.pkg.tar.zst
```

The app installs to `/opt/BambuStudio` with a `/usr/bin/bambu-studio` launcher, a desktop
entry and icons. Updates are not automatic: install the next release the same way.

**Bambu network plugin:** the proprietary `libbambu_networking` plugin (cloud printing,
LAN discovery, camera) is not part of this package. As with every BambuStudio build, the app
offers to download it from Bambu Lab on first start, into `~/.config/BambuStudio/plugins`.

## What the package changes

Built from the tag pinned as `_tag` in the [PKGBUILD](PKGBUILD) (currently `v02.09.02.62`).
`pkgver()` derives the version from `git describe`, e.g. `2.9.2.62.r0.g23a33758`.

Crash fixes from open upstream pull requests, each dropped once a release contains it:

| Patch | Upstream                                                     | Fix                                                                                                                                                                                                                                                |
| ----- | ------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 0003  | [#12518](https://github.com/bambulab/BambuStudio/pull/12518) | Out-of-bounds writes to the filament maps: first slice of an imported 3MF aborts ([#12091](https://github.com/bambulab/BambuStudio/issues/12091)). Ported to 2.9.2 without the `FilamentGroupUtils` hunk, which 2.9.2 replaced with its own check. |
| 0004  | [#12750](https://github.com/bambulab/BambuStudio/pull/12750) | Crash deleting an object that was moved to another plate.                                                                                                                                                                                          |
| 0005  | [#12472](https://github.com/bambulab/BambuStudio/pull/12472) | Use-after-free in the object list on GTK (Arrange).                                                                                                                                                                                                |
| 0006  | [#12938](https://github.com/bambulab/BambuStudio/pull/12938) | Invalid D-Bus object path, a second instance aborts (SIGABRT). Merged upstream after 2.9.2.62.                                                                                                                                                     |
| 0007  | [#12303](https://github.com/bambulab/BambuStudio/pull/12303) | Five GUI crash fixes ported from OrcaSlicer.                                                                                                                                                                                                       |

Build fixes:

- **0001** does not link the deprecated libOSMesa (from the AUR package).
- **0002** makes the dependency build honour `CMAKE_BUILD_PARALLEL_LEVEL`: upstream's
  `OpenSSL.cmake` resets the job cap for every dependency configured after it. A patch, not a
  `sed`, so it fails loudly when upstream moves that code.
- **0008** lets the bundled Boost 1.84 configure with CMake 4.5 (`source_group(TREE)` in
  `libs/locale`).

Other deviations from the [AUR package](https://aur.archlinux.org/packages/bambu-studio),
which this PKGBUILD started from:

- Git source pinned to a tag instead of a tarball; no checksum churn on updates.
- `-DBBL_INTERNAL_TESTING=0`: upstream defaults it to 1, which moves all settings to
  `~/.config/BambuStudioInternal`, so profiles and login seem gone on first start.
- `-fmacro-prefix-map` and an `$ORIGIN` RPATH for the bundled libraries, so the binaries do
  not point into the build tree.
- `options=(!lto !debug strip)`: the bundled ffmpeg does not build with LTO, and the debug
  package would be 1.4 GB. For crash analysis, enable `debug` and build locally.

## Known issue

Upstream [#12066](https://github.com/bambulab/BambuStudio/issues/12066): started from a
terminal, the app can exit silently a few seconds after start, because the downloaded network
plugin closes file descriptor 8. Starting it with fd 8 taken avoids it:
`bambu-studio 8</dev/null`.

## Building

[`.github/workflows/build.yml`](.github/workflows/build.yml):

- **Pull requests** run `verify` (namcap, fetch the pinned tag, apply the patches, run
  `pkgver()`; no compile) and `required`, the check the `main` ruleset requires.
- **Run workflow** (workflow_dispatch) builds the package and uploads it as a workflow
  artifact. Nothing is published.
- **A tag `v<pkgver>-<pkgrel>`** (e.g. `v2.9.2.62.r0.g23a33758-2`) builds and publishes a
  release with the package and `SHA256SUMS`. The run fails if the tag does not match the
  PKGBUILD and the built package.

The build runs as an unprivileged user in an Arch Linux container (image pinned by digest).
On the 4 vCPU / 16 GB runner the job count comes from free memory (about 2 GB per compiler
job, so `-j4`), with extra swap as a safety net for the final links. ccache is kept between
runs with `actions/cache`; caches saved on `main` are what tag builds start from, so after
changing `_tag` or a patch, run the workflow on `main` once before tagging.

To release: bump `_tag` (and reset `pkgrel=1`) or raise `pkgrel`, set the `pkgver` line to
what `pkgver()` prints (the `verify` check fails otherwise), merge, then push the tag.

Local build:

```sh
MAKEFLAGS=-j4 CMAKE_BUILD_PARALLEL_LEVEL=4 makepkg -s
```

Budget about 2 GB of RAM per job and ~15 GB of disk for the build tree.

## License

AGPL-3.0-or-later, see [LICENSE](LICENSE), the same as BambuStudio. The patches are
modifications of BambuStudio (and OrcaSlicer) code and must stay under its license; the
PKGBUILD started from the AUR package, whose 0BSD terms allow that. One license for the
whole repository keeps it simple.
