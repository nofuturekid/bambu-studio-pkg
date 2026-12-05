# Build notes

Background for the [PKGBUILD](../PKGBUILD): why it deviates from the
[AUR package](https://aur.archlinux.org/packages/bambu-studio) it started from, and how the
patches came about. The README has the short version.

## Deviations from the AUR package, and why

- **Git source pinned to a commit** instead of a GitHub tarball. `pkgver()` derives the
  version from `git describe` counted from `_tag` (`2.8.4.57.r0.gf977235e`), so it needs no
  hand-maintenance and also works when pinning an untagged commit for an unreleased fix (done once for
  2.8.2.61.r13, the splash-screen fix of upstream PR #11533, included since 2.8.3). No
  tarball checksum churn. CI pins the commit the upstream tag resolves to at build time.
- **`options=(!lto !debug strip)`**: `debug` (a `bambu-studio-debug` split package with the
  DWARF info, so `coredumpctl debug` resolves to file:line) is off because that package is
  1.4 GB; enable it temporarily for crash analysis (upstream #12091, the 3MF slice crash:
  the first slice of an imported 3MF aborts; restart + Recover works). The CI build expects
  exactly one package, so a debug build is a local build. `!lto` stays: the bundled ffmpeg
  fails to build with LTO.
- **The job-count fix is a patch** (0002), not a `sed`: upstream's `OpenSSL.cmake` overwrites
  the job cap for every dependency configured after it. As a patch it fails loudly when
  upstream moves that code; a `sed` would silently do nothing.
- **Open upstream PRs as patches** (0003-0007, adopted with v02.09.01.70), each the PR's
  combined diff at the time: #12518 (out-of-bounds writes to the filament maps, the #12091
  slice abort with `_GLIBCXX_ASSERTIONS`), #12750 and #12472 (object-list crashes on GTK),
  #12938 (second-instance SIGABRT over D-Bus), #12303 (five GUI crash fixes from
  OrcaSlicer). Drop each once a release contains it; if one stops applying on a new release,
  check whether upstream merged it before refreshing it.
- **Move to v02.09.02.62:** 0001, 0002, 0004, 0005, 0007 apply unchanged (offsets only).
  0006 (#12938) was merged upstream after that tag, so it stays until the next release.
  0003 (#12518, open and conflicting upstream) was ported: its `FilamentGroupUtils.cpp` hunk
  is dropped, because 2.9.2 reworked `update_used_filament_values` to throw a `RuntimeError`
  ("grouping result does not cover filament N") instead of writing out of bounds; the other
  hunks (`full_fff_config` write-back of `filament_volume_map`, `calc_most_used_extruder`
  bounds check, `build_nozzle_groups` clamp) are kept. Upstream #13351 (issue #13326) fixes
  the same `full_fff_config` write-back plus the `sync_ams_list` sizing; if it lands, shrink 0003.
- **0008: Boost does not configure with CMake 4.5.** The build container runs `pacman -Syu`
  on every build; between a build with cmake 4.4.5 and one with cmake 4.5.1,
  `dep_Boost-configure` started failing in `libs/locale/CMakeLists.txt:231`
  (`source_group(TREE ...)`: `.../include/boost/locale` "is not a prefix of file"
  `.../include/boost/locale.hpp`), with `deps/Boost/Boost.cmake` unchanged. 0008 adds a
  patch for the downloaded Boost sources and applies it with `git apply --directory`,
  because `git apply` inside a work tree silently skips patches otherwise (upstream's own
  macOS Boost patch is skipped that way in these builds).
- The former 0003 (ParamTooltip without GTK grab, #12364) is in v02.09.01.70 and was
  dropped.
- **`-fmacro-prefix-map`** in `build()` plus a patchelf RPATH cleanup in `package()` clean
  up the "Package contains reference to $srcdir" warning as far as it can be cleaned:
  assert/`__FILE__` strings and the bundled ffmpeg RPATHs are fixed (RUNPATH is `$ORIGIN`).
  The warning itself still fires: what remains is build metadata embedded by design,
  ffmpeg's baked configure line (`avutil_configuration()`) and OpenCV's build info table,
  which records the compile flags including the prefix-map flag itself. Harmless; scrubbing
  string constants in the binaries would misreport the build. Deliberately not
  `-ffile-prefix-map`: makepkg's debug option maps the DWARF paths to `/usr/src/debug`, and
  that must survive for gdb.
- **`-DBBL_INTERNAL_TESTING=0`**: upstream defaults it to 1, which appends "Internal" to
  `SLIC3R_APP_KEY` and moves all data to `~/.config/BambuStudioInternal`; the first launch
  then looks like every profile and login is gone. `BBL_RELEASE_TO_PUBLIC=1` does not imply
  it; the flags are independent.

## Build resources

- RAM, not cores, limits the job count: the GUI sources take ~1.5-2 GB per compiler job.
  `-j15` ran a 26 GiB machine out of memory; a 12-thread machine peaked at 20.6 GiB with
  `-j10`. `ci/build-in-container.sh` therefore computes the jobs as (available GiB - 4 GiB
  reserve) / 2, capped at the CPU count.
- ccache only helps when sources and flags are identical, so `$srcdir`
  (`$BUILDDIR/$pkgbase/src`, part of the `-fmacro-prefix-map` flags and the `-I` paths) is
  constant inside the container: `BUILDDIR` is fixed, and the beta rewrite keeps
  `pkgbase=bambu-studio`, so stable and beta share cache hits.
  The precompiled headers need `CCACHE_SLOPPINESS=pch_defines,time_macros`, or ccache
  refuses those compiles. With a warm cache a same-version rebuild is several times faster
  than a cold one.
- The build runs upstream code (cmake, dependency downloads), so it runs as an unprivileged
  user without sudo: all depends/makedepends are installed as root first (from
  `makepkg --printsrcinfo`), then `makepkg` runs without `-s`. Publishing is a separate job
  that never runs upstream code, so the token that can create releases never exists where
  the build ran.
- The Arch image ships its pacman keyring without the local secret key, so the container
  scripts run `pacman-key --init` before `pacman -Syu`; otherwise every `archlinux-keyring`
  upgrade logs "There is no secret key available to sign with" from its install hook.

## Channels and release tags

- The beta rewrite (`ci/pin.sh beta`) sets `pkgrel=<pkgrel>.1` next to the package name.
  Without it, an upstream pre-release that is promoted to stable under the same tag would
  give both channels the release tag `v<pkgver>-<pkgrel>`: the stable build would find the
  beta release under its tag and fail. `ci/plan.sh` plans the same `<pkgrel>.1` for beta,
  and the build checks the package file name against it.
- A failed channel build opens `Build failed: <channel> <upstream tag>`; while it is open,
  publishing runs skip that channel and tag in `check` (`ci/report-failure.sh --find`), so
  a broken build is not retried and commented on every 6 hours. The fixing pull request
  closes it (`Fixes #<n>`). Dry runs ignore it, so a fix branch can be built first.

## Known issue: silent exit when started from a terminal

Upstream #12066 lives in the downloaded network plugin, not in this build: it closes file
descriptor 8, and the app can exit a few seconds after start. Starting it with fd 8 taken
avoids it, e.g. with a small wrapper script earlier in `PATH`:

```sh
#!/bin/sh
exec /usr/bin/bambu-studio "$@" 8</dev/null
```

## Comparing with the AUR package

To see what the AUR maintainer changed since this package split off:

```sh
git fetch https://aur.archlinux.org/bambu-studio master
git diff FETCH_HEAD -- PKGBUILD    # a different layout: read, don't merge
```
