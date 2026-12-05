#!/bin/bash
# Pull request check inside the Arch container (called by .github/workflows/build.yml):
# lint the PKGBUILD, fetch the pinned upstream tag, apply the patches (prepare()) and run
# pkgver(). Catches a bad pin, a patch that no longer applies and PKGBUILD errors without
# compiling anything.
#
# Mounts:  /work/pkg  the repository checkout
# Env:     HOST_UID, HOST_GID  the runner user, who gets the checkout back at exit.
set -euo pipefail
trap 'chown -R "$HOST_UID:$HOST_GID" /work/pkg' EXIT

pacman -Syu --noconfirm --needed --disable-sandbox git namcap
useradd -m builder
mkdir -p /work/src /work/build
chown -R builder:builder /work

namcap /work/pkg/PKGBUILD
# --nobuild: fetch and verify the sources, run prepare() (patches) and pkgver(); no compile.
# --nodeps: the build dependencies are not needed for that.
runuser -u builder -- env HOME=/home/builder SRCDEST=/work/src BUILDDIR=/work/build \
  bash -c 'cd /work/pkg && makepkg --printsrcinfo >/dev/null && makepkg --nobuild --nodeps --noconfirm'
