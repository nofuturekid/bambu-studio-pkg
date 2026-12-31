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

Open upstream pull requests, each dropped once a release contains it:

| Patch | Upstream                                                     | Fix                                                                                                                                                                                                                                                |
| ----- | ------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 0003  | [#12518](https://github.com/bambulab/BambuStudio/pull/12518) | Out-of-bounds writes to the filament maps: first slice of an imported 3MF aborts ([#12091](https://github.com/bambulab/BambuStudio/issues/12091)). Ported to 2.9.2 without the `FilamentGroupUtils` hunk, which 2.9.2 replaced with its own check. |
| 0004  | [#12750](https://github.com/bambulab/BambuStudio/pull/12750) | Crash deleting an object that was moved to another plate.                                                                                                                                                                                          |
| 0005  | [#12472](https://github.com/bambulab/BambuStudio/pull/12472) | Use-after-free in the object list on GTK (Arrange).                                                                                                                                                                                                |
| 0006  | [#12938](https://github.com/bambulab/BambuStudio/pull/12938) | Invalid D-Bus object path, a second instance aborts (SIGABRT). Merged upstream after 2.9.2.62.                                                                                                                                                     |
| 0007  | [#12303](https://github.com/bambulab/BambuStudio/pull/12303) | Five GUI crash fixes ported from OrcaSlicer.                                                                                                                                                                                                       |
| 0009  | [#13422](https://github.com/bambulab/BambuStudio/pull/13422) | With a single instance, a 3MF opened from the file manager is added to the open scene instead of replacing the project; a Bambu project asks.                                                                                                      |
| 0010  | [#12506](https://github.com/bambulab/BambuStudio/pull/12506) | A dropdown closes before its selection is handled, so it no longer covers a dialog and holds the pointer.                                                                                                                                          |
| 0011  | [#13515](https://github.com/bambulab/BambuStudio/pull/13515) | Crash changing the filament when instances are selected.                                                                                                                                                                                           |
| 0012  | [#12358](https://github.com/bambulab/BambuStudio/pull/12358) | Skip Objects shows the bed image on the first open.                                                                                                                                                                                                |
| 0013  | [#12876](https://github.com/bambulab/BambuStudio/pull/12876) | Use-after-free in floating vertical shells: the same project could give different G-code.                                                                                                                                                          |
| 0014  | [#13678](https://github.com/bambulab/BambuStudio/pull/13678) | The 3D view keeps the keyboard focus after selecting an object (Delete, Ctrl+C, Ctrl+V).                                                                                                                                                           |
| 0015  | [#12754](https://github.com/bambulab/BambuStudio/pull/12754) | The 3D canvases load only once initialized. Ported to 2.9.2; needed by 0017.                                                                                                                                                                       |
| 0016  | [#12755](https://github.com/bambulab/BambuStudio/pull/12755) | Only drags started in the 3D view rotate or pan it.                                                                                                                                                                                                |
| 0017  | [#11821](https://github.com/bambulab/BambuStudio/pull/11821) | Native Wayland, opt-in (see below). Ported to 2.9.2.                                                                                                                                                                                               |

**Native Wayland** (0017) is off by default: enable Preferences > General > "Native Wayland
(experimental)" and restart, or start with `GDK_BACKEND=wayland`. `GDK_BACKEND=x11` forces
XWayland. The patch builds wxWidgets with EGL, so the 3D views use EGL instead of GLX under
X11 too, and pins the wxWidgets fork to a commit (`deps/wxWidgets/wxWidgets.cmake`); move the
pin when a new release needs a newer fork.

**Toolbar zoom jump** (0018) backports wxWidgets
[e8bf4b6bc5ab](https://github.com/wxWidgets/wxWidgets/commit/e8bf4b6bc5ab7c5c3a85af03600875c24b46587c)
to that fork: a click on "Add" in the toolbar opens a modal dialog, GTK cancels a zoom gesture
that never began, and the 3D view zoomed out around the button. Drop it once
bambulab/wxWidgets contains the fix.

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
  ([`ci/pin.sh`](ci/pin.sh); nothing is committed), builds it, checks that the package
  file name is exactly the planned one and runs the smoke test, and `release` publishes it.
- **Smoke test** ([`ci/smoke-in-container.sh`](ci/smoke-in-container.sh)), after every
  build in a fresh container: install the package, `namcap` (no error beyond
  [`tests/namcap-allowed-errors.txt`](tests/namcap-allowed-errors.txt)), slice
  [`tests/cube-20mm.stl`](tests/cube-20mm.stl) headless with the `bambu-studio` CLI under
  `xvfb-run` (X1 Carbon, 0.20 mm Standard, Bambu PLA Basic system profiles; exit 0,
  `plate_1.gcode` with 100 layers, `result.json` with `return_code` 0, the project 3MF), and
  start the GUI with the cube ([`ci/gui-start.sh`](ci/gui-start.sh)), as a native Wayland
  client and under X11, in a headless `sway` with software rendering: a screenshot must show
  the build plate and the cube in the 3D view, with no dialog open. The CLI cannot render its
  plate thumbnail in the container (GLFW finds no display it can use), so the slice is
  checked, not the picture.
- **Failures** (a patch does not apply, the build fails, the release tag is taken) open an
  issue titled `Build failed: <channel> <upstream tag>` with the failing stage, a log excerpt
  and the run link. While that issue is open, scheduled and dispatched runs skip that
  channel's build of that upstream tag (`check` logs a notice with the issue link) instead
  of rebuilding and commenting every 6 hours. Closing the issue, e.g. with `Fixes #<n>` in
  the pull request that fixes the build, lets the next run build again; a new upstream tag
  is built regardless (its issue title differs). Dry runs and runs off `main` are not
  skipped, so a fix branch can be tested. A failed `plan` opens `Build failed: plan`, and
  each later failed `plan` comments on it (no skip: `plan` is cheap); a pre-release with an
  unexpected tag name is skipped with a warning instead. A failure in `prepare()` or
  `build()` starts the [auto-port](#auto-port); anything else waits for a human.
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

### Auto-port

When a channel build fails because upstream broke the patches,
[`auto-port.yml`](.github/workflows/auto-port.yml) repairs it without a human:

1. **Detect** (after every `build` run on `main`; [`ci/auto-port/detect.sh`](ci/auto-port/detect.sh)):
   an open `Build failed: <channel> <tag>` issue opened by the workflow, failed in
   `prepare()` (a patch does not apply) or `build()` (compile or link), for the tag
   `ci/plan.sh` plans now, and no failure issue of that tag, open or closed, is labelled
   `auto-port`. The label is set when the port starts and stays on the issue after it
   closes: **one attempt per upstream tag**, also after a landed port (a later failure of
   the same tag is left to a human). When stable and beta fail on the same tag, one port
   serves both issues.
2. **Port** (Claude through the Agent SDK, [claude-workflows](https://github.com/nofuturekid/claude-workflows)
   pinned by SHA, Opus): applies the series in `prepare()` order onto the tag with
   `git am --3way` ([`ci/port/rebase-series.sh`](ci/port/rebase-series.sh)), resolves
   conflicts, fixes compile errors the patches cause (it gets the failure excerpt), drops a
   patch only when upstream contains it, and writes the series back
   ([`ci/port/export-series.sh`](ci/port/export-series.sh): an unchanged patch file stays byte
   for byte). It has a read-only token, no secret (it signs in to the
   Claude API through workload identity federation; the ids are the repository variables
   `ANTHROPIC_*`), no shell, no web tools, edits only in the upstream clone, and reaches git only through the
   checked operations of [`ci/port/port_mcp.py`](ci/port/port_mcp.py), run from a read-only
   copy of the base commit. Nothing is built in this job.
3. **Publish** (no Claude): takes only the series' patch files, derives the PKGBUILD
   ([`ci/auto-port/pkgbuild.py`](ci/auto-port/pkgbuild.py): pin moved to the tag (always
   with `ci/pin.sh stable`, also for a beta-only port, so `main` may then pin a pre-release
   tag and `verify` checks that tag; every channel build pins its own tag anyway), dropped
   patches out of `source=()`, `sha256sums=()` and `prepare()`, checksums; `pkgrel`
   unchanged) and commits to `port/<tag>` through the API, so GitHub signs the commit.
4. **Gate build**: [`build-channel.yml`](.github/workflows/build-channel.yml) on exactly that
   commit (full `makepkg` in the container with ccache, `namcap`, the smoke test), with
   `ci/`, `tests/` and the workflow from the base commit.
5. **Independent review**: a second Claude run with a fresh context, read-only, no shell:
   each patch still does what it is for, every drop is backed by an upstream commit, nothing
   beyond the port. It answers `MERGE` or `REJECT`.
6. **Gate** (no Claude, from the base commit; [`ci/auto-port/gate.sh`](ci/auto-port/gate.sh)):
   gate build succeeded on the head, review said `MERGE`, only the series' patch files
   (changed or dropped) and the PKGBUILD differ, the PKGBUILD is byte for byte the derived
   one, the head is GitHub-verified on top of the base, and `main` has not moved. Only then
   is the check run `required` set on the head: green when the gate build and the gate
   passed, red otherwise.
7. **One fix round**: if anything after the port fails, the porter gets the gate build
   excerpt, the gate reasons and the review once, and steps 3-6 run again. No further retry.
8. **Land**: pull request `Port patches onto upstream <tag>` (`Fixes #<issue>`; the
   porter's notes follow in a code block that no line of them can end
   ([`ci/auto-port/pr_body.py`](ci/auto-port/pr_body.py)), with closing keywords and
   mentions defused, so nothing in them closes issues or notifies anyone), squash-merged
   by the workflow on exactly the gated head (a commit GitHub signs; linear; the required
   check is set; no approvals required). The failure issues are then
   closed and checked closed, and only then `build.yml` is dispatched (a channel with an
   open failure issue is skipped); it builds both channels as usual (stable: release,
   beta: pre-release). When nothing lands (dry run, gave up, cancelled), `port/<tag>` is
   deleted.
9. **Report**: the outcome (landed with the PR and build run, or gave up with the failing
   step) is commented on the failure issue; the release job comments the release link
   there too.

Limits: only patch files change. A break that needs a PKGBUILD change (a new dependency,
a CMake flag) or that no patch causes is left to a human, as is a failure of the smoke
test or the release. A dropped patch leaves stale mentions in comments of the PKGBUILD and
in this README; tidy them by hand. The gate build runs upstream code, so a hostile upstream
release could fake its own result; the independent review is what judges the patches.
Both Claude jobs read the upstream tree: upstream text can try to steer them (prompt
injection). The hard gates (patch
files only, derived PKGBUILD, gate build from the base commit) bound what that can change,
but not what a patch does. Text the Claude jobs write (pull request body, findings) is
public. Landing needs `main` unchanged from the start of the run to the merge (1-3 h); if
it moved (a merge in between), the gate or the land job refuses, the run reports the port
as given up, and the tag stays labelled. A cancelled run reports nothing and also leaves
the tag labelled. Restart either as under **Stopping it**.

Landing needs two repository settings: **Settings → Actions → General → Allow GitHub
Actions to create and approve pull requests**, and **squash merging** allowed (repository
setting and the `main: pull request` ruleset's allowed merge methods). GitHub's rebase merge
rewrites the commits without a signature, which the `main (no bypass)` ruleset rejects.

**Testing:** Run workflow (`auto-port`) with a channel, an upstream tag and `dry_run`
(always a dry run off `main`): everything up to the gate runs, nothing lands, no issue is
touched, and `port/<tag>` is deleted again. Only one run waits in the `auto-port`
concurrency group: a dispatch still waiting is replaced by a later run (e.g. after a build).

**Stopping it:** disable the `auto-port` workflow (Actions → auto-port → Disable workflow).
To stop one tag, label its failure issue `auto-port`. To port a tag again (after it gave
up, `main` moved or the run was cancelled), remove the `auto-port` label from every failure
issue of that tag, open or closed, delete the `port/<tag>` branch if it is still there, and
start a build (or dispatch `auto-port` with `dry_run` off).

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
