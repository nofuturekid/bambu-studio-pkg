#!/bin/bash
# Builds the package inside the Arch container (called by .github/workflows/build.yml).
# Runs as root in the container, compiles as the unprivileged user "builder".
#
# Mounts:  /work/pkg  a copy of the repository tree without .git (PKGBUILD, patches),
#                     writable by the build
#          /trusted   ci/ and tests/ of the trusted commit, read-only (this script runs
#                     from there, so the build cannot rewrite it while bash reads it)
#          /cache     ccache, restored and saved by actions/cache on the host
#          /out       receives the built package
# Env:     HOST_UID, HOST_GID  the runner user; every mount is handed back to it at exit,
#          so the host can save the cache and upload the package.
set -euo pipefail
trap 'chown -R "$HOST_UID:$HOST_GID" /work/pkg /cache /out' EXIT

# The image ships the pacman keyring without its secret key; without a new one, the
# archlinux-keyring upgrade hook fails with "There is no secret key available to sign with".
pacman-key --init
# Arch does not support partial upgrades: -Syu, so the image digest pins only the starting
# point and every build uses the current toolchain.
pacman -Syu --noconfirm --needed --disable-sandbox git ccache
useradd -m builder

# ccache for every makepkg compile (makepkg puts /usr/lib/ccache/bin first in PATH).
sed -i 's/^BUILDENV=(\(.*\)!ccache/BUILDENV=(\1ccache/' /etc/makepkg.conf
grep -q '^BUILDENV=.* ccache' /etc/makepkg.conf || { echo "ccache not enabled in makepkg.conf" >&2; exit 1; }

mkdir -p /cache/ccache /work/src /work/build /work/logs
chown -R builder:builder /work /cache /out

# The build runs upstream code (cmake, dependency downloads) without root and without sudo,
# so every dependency is installed here first; makepkg then runs without -s.
runuser -u builder -- bash -c 'cd /work/pkg && makepkg --printsrcinfo' >/work/srcinfo
mapfile -t deps < <(sed -nE 's/^\s*(make)?depends = ([^ <>=]+).*/\2/p' /work/srcinfo | sort -u)
[ ${#deps[@]} -gt 10 ] || { echo "dependency parsing failed" >&2; exit 1; }
pacman -S --noconfirm --needed --disable-sandbox "${deps[@]}"

# RAM, not cores, is the limit: the GUI sources take ~2 GB per compiler job (a 12-thread
# machine peaked at 20.6 GiB with -j10). Jobs = (available GiB - 4 GiB reserve) / 2,
# capped at the CPU count: -j4 on a 4 vCPU / 16 GB runner. The host adds swap as a
# safety net for the final links, it is not meant to be used for compiling.
avail=$(awk '/^MemAvailable/{print int($2/1048576)}' /proc/meminfo)
jobs=$(( (avail - 4) / 2 ))
[ "$jobs" -gt "$(nproc)" ] && jobs=$(nproc)
[ "$jobs" -ge 1 ] || jobs=1
echo "available memory ${avail} GiB, $(nproc) CPUs: $jobs parallel jobs"

# CCACHE_SLOPPINESS: libslic3r(_gui) use precompiled headers (SLIC3R_PCH, -include *.gch);
# without pch_defines,time_macros ccache refuses those compiles. BUILDDIR is fixed and both
# channels have pkgbase=bambu-studio (ci/pin.sh), so $srcdir ($BUILDDIR/$pkgbase/src, part of
# the -fmacro-prefix-map flags and the -I paths) is the same in every run and the cache hits.
# shellcheck disable=SC2016 # $? and $rc belong to the inner shell
runuser -u builder -- env HOME=/home/builder \
  MAKEFLAGS="-j$jobs" CMAKE_BUILD_PARALLEL_LEVEL="$jobs" \
  SRCDEST=/work/src BUILDDIR=/work/build PKGDEST=/out LOGDEST=/work/logs \
  CCACHE_DIR=/cache/ccache CCACHE_MAXSIZE=5G \
  CCACHE_SLOPPINESS=pch_defines,time_macros \
  bash -c 'cd /work/pkg && ccache --zero-stats >/dev/null && rc=0 && makepkg --noconfirm --nocheck || rc=$?; ccache --show-stats; exit $rc'
