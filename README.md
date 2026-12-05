# bambu-studio-pkg

Arch Linux packages of [BambuStudio](https://github.com/bambulab/BambuStudio), the slicer for
Bambu Lab printers, with a few crash fixes that upstream has not released yet. GitHub Actions
watches the upstream releases, builds each new one in an Arch Linux container and publishes
it as a GitHub release.

This is an unofficial package. It is not made or endorsed by Bambu Lab.

## Channels

| Package             | Built from                                                                 | Published as                             |
| ------------------- | -------------------------------------------------------------------------- | ---------------------------------------- |
| `bambu-studio`      | the latest upstream release                                                | a normal GitHub release, marked latest   |
| `bambu-studio-beta` | the newest upstream pre-release, only while its version is above stable    | a GitHub pre-release                     |

`bambu-studio-beta` installs the same files and `provides`/`conflicts` `bambu-studio`, so
pacman replaces one with the other. When a stable release overtakes the beta, no further
beta is built until upstream publishes a newer pre-release; switch back by installing the
stable package.

## Install

Download the `.pkg.tar.zst` and `SHA256SUMS` from the
[latest release](https://github.com/nofuturekid/bambu-studio-pkg/releases/latest) (or the
newest pre-release for the beta), then:

```sh
sha256sum -c SHA256SUMS
sudo pacman -U bambu-studio-*-x86_64.pkg.tar.zst
```

The app installs to `/opt/BambuStudio` with a `/usr/bin/bambu-studio` launcher, a desktop
entry and icons. Updates are not automatic: install the next release the same way.

**Bambu network plugin:** the proprietary `libbambu_networking` plugin (cloud printing,
LAN discovery, camera) is not part of this package. As with every BambuStudio build, the app
offers to download it from Bambu Lab on first start, into `~/.config/BambuStudio/plugins`.

## Release contract

Tools that mirror these releases rely on this; it does not change:

- Release tag: exactly `v<pkgver>-<pkgrel>`, e.g. `v2.9.2.62.r0.g23a33758-2` (stable) or
  `v2.9.2.62.r0.g23a33758-2.1` (beta).
- Assets: exactly one `<pkgname>-<pkgver>-<pkgrel>-x86_64.pkg.tar.zst` and `SHA256SUMS`.
- Stable releases are normal releases (marked latest), beta releases are pre-releases.
- The release notes name the upstream tag and the exact upstream commit that was built.

`pkgver` comes from `git describe` on the upstream commit (`v02.09.02.62` at commit
`23a33758…` gives `2.9.2.62.r0.g23a33758`); `pkgrel` comes from the [PKGBUILD](PKGBUILD) on
`main`. Beta packages get that `pkgrel` plus `.1` (`2` becomes `2.1`), so a beta release
never has the tag or file name of a stable one, even when upstream promotes a pre-release
to stable under the same tag.

## What the package changes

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

- Git source pinned to a commit instead of a tarball; no checksum churn on updates.
- `-DBBL_INTERNAL_TESTING=0`: upstream defaults it to 1, which moves all settings to
  `~/.config/BambuStudioInternal`, so profiles and login seem gone on first start.
- `-fmacro-prefix-map` and an `$ORIGIN` RPATH for the bundled libraries, so the binaries do
  not point into the build tree.
- `options=(!lto !debug strip)`: the bundled ffmpeg does not build with LTO, and the debug
  package would be 1.4 GB. For crash analysis, enable `debug` and build locally.

The reasons and history behind each of these are in [docs/build-notes.md](docs/build-notes.md).

## Known issue

Upstream [#12066](https://github.com/bambulab/BambuStudio/issues/12066): started from a
terminal, the app can exit silently a few seconds after start, because the downloaded network
plugin closes file descriptor 8. Starting it with fd 8 taken avoids it:
`bambu-studio 8</dev/null`.

## Building

[`.github/workflows/build.yml`](.github/workflows/build.yml) and
[`build-channel.yml`](.github/workflows/build-channel.yml):

- **Every 6 hours** (and on **Run workflow**) `plan` ([`ci/plan.sh`](ci/plan.sh)) reads the
  upstream releases, picks the stable and, if newer, the beta release, and resolves each tag
  to its commit. Per channel, `check` looks for the release tag; if it exists, the channel
  is done. Otherwise `build` pins its own copy of the PKGBUILD to that commit
  ([`ci/pin.sh`](ci/pin.sh); nothing is committed), builds it and checks that the package
  file name is exactly the planned one, and `release` publishes it.
- **Failures** (a patch does not apply, the build fails, the release tag is taken) open an
  issue titled `Build failed: <channel> <upstream tag>` with the failing stage, a log excerpt
  and the run link. While that issue is open, scheduled and dispatched runs skip that
  channel's build of that upstream tag (`check` logs a notice with the issue link) instead
  of rebuilding and commenting every 6 hours. Closing the issue, e.g. with `Fixes #<n>` in
  the pull request that fixes the build, lets the next run build again; a new upstream tag
  is built regardless (its issue title differs). Dry runs and runs off `main` are not
  skipped, so a fix branch can be tested. A failed `plan` opens `Build failed: plan`, and
  each later failed `plan` comments on it (no skip: `plan` is cheap); a pre-release with an
  unexpected tag name is skipped with a warning instead. Nothing is closed or fixed
  automatically.
- **Pull requests** run `verify` (namcap, fetch the commit pinned in the PKGBUILD, apply the
  patches, run `pkgver()`, check the stable and beta rewrites of `ci/pin.sh`; no compile)
  and `required`, the check the `main` ruleset requires.
- **Run workflow** off `main`, or with `dry_run`, builds and uploads the package as a
  workflow artifact; nothing is published and no issue is opened.
- Pushing a tag builds nothing: release tags are created by the workflow.

One build per channel runs at a time; stable and beta run in parallel. The build runs as an
unprivileged user in an Arch Linux container (image pinned by digest). On the 4 vCPU / 16 GB
runner the job count comes from free memory (about 2 GB per compiler job, so `-j4`), with
extra swap as a safety net for the final links; a cold build takes about 2 h 40 min. ccache
is kept between runs with `actions/cache`: runs on `main` save it, every run restores the
newest one.

### Maintaining the package

- **A patch stops applying on a new upstream release:** refresh it (or drop it if upstream
  merged the fix) in a pull request, and move the pin in the PKGBUILD to that release in the
  same pull request so `verify` tests it: `_tag`, `_commit` (the commit the tag resolves to,
  `gh api repos/bambulab/BambuStudio/commits/<tag> --jq .sha`) and the `pkgver` line (what
  `pkgver()` prints; `verify` fails otherwise). After the merge the next scheduled run builds
  it.
- **Rebuild a version that is already released** (a patch change, a new dependency):
  raise `pkgrel`. The next scheduled run publishes `v<pkgver>-<pkgrel+1>` for stable
  (`v<pkgver>-<pkgrel+1>.1` for beta). `pkgrel` applies to both channels and stays as it is when upstream moves. Never
  lower it: that would publish already released versions again under a lower release number.
- **GitHub turns off schedules** in public repositories after 60 days without repository
  activity; `keepalive.yml` re-enables the scheduled workflows monthly so that does not happen silently.

Local build (the pin in the PKGBUILD):

```sh
MAKEFLAGS=-j4 CMAKE_BUILD_PARALLEL_LEVEL=4 makepkg -s
```

Budget about 2 GB of RAM per job and ~15 GB of disk for the build tree. After an interrupted
build, `makepkg -e` resumes on the existing tree without re-extracting.

## License

AGPL-3.0-or-later, see [LICENSE](LICENSE), the same as BambuStudio. The patches are
modifications of BambuStudio (and OrcaSlicer) code and must stay under its license; the
PKGBUILD started from the AUR package, whose 0BSD terms allow that. One license for the
whole repository keeps it simple.
