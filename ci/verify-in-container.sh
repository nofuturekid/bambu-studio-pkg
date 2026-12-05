#!/bin/bash
# Pull request check inside the Arch container (called by .github/workflows/build.yml):
# lint the PKGBUILD, fetch the pinned upstream tag, apply the patches (prepare()) and run
# pkgver(). Catches a bad pin, a patch that no longer applies and PKGBUILD errors without
# compiling anything. Then checks that ci/pin.sh rewrites this PKGBUILD into the stable and
# beta variants the scheduled build uses.
#
# Mounts:  /work/pkg  a copy of the repository checkout, without .git
# Env:     HOST_UID, HOST_GID  the runner user, who gets the copy back at exit.
set -euo pipefail
trap 'chown -R "$HOST_UID:$HOST_GID" /work/pkg' EXIT

# The image ships the pacman keyring without its secret key; without a new one, the
# archlinux-keyring upgrade hook fails with "There is no secret key available to sign with".
pacman-key --init
pacman -Syu --noconfirm --needed --disable-sandbox git namcap
useradd -m builder
mkdir -p /work/src /work/build
chown -R builder:builder /work

namcap /work/pkg/PKGBUILD
# --nobuild: fetch and verify the sources, run prepare() (patches) and pkgver(); no compile.
# --nodeps: the build dependencies are not needed for that.
runuser -u builder -- env HOME=/home/builder SRCDEST=/work/src BUILDDIR=/work/build \
  bash -c 'cd /work/pkg && makepkg --printsrcinfo >/dev/null && makepkg --nobuild --nodeps --noconfirm'

# ci/pin.sh, run on copies with the pin of this PKGBUILD: the stable rewrite must change
# nothing, the beta rewrite must give bambu-studio-beta replacing bambu-studio, with
# pkgrel <pkgrel>.1 (the release tag ci/plan.sh plans for beta).
pin() { sed -n "s/^$1=//p" /work/pkg/PKGBUILD; }
for channel in stable beta; do
  mkdir -p "/work/pin-$channel"
  cp /work/pkg/PKGBUILD "/work/pin-$channel/"
  (cd "/work/pin-$channel" && bash /work/pkg/ci/pin.sh "$channel" "$(pin _tag)" "$(pin _commit)" "$(pin pkgver)")
done
chown -R builder:builder /work/pin-stable /work/pin-beta
diff -u /work/pkg/PKGBUILD /work/pin-stable/PKGBUILD
runuser -u builder -- bash -c 'cd /work/pin-beta && makepkg --printsrcinfo' >/work/beta.srcinfo
for want in 'pkgbase = bambu-studio' 'pkgname = bambu-studio-beta' 'provides = bambu-studio' 'conflicts = bambu-studio' "pkgrel = $(pin pkgrel)\\.1"; do
  grep -qE "^[[:space:]]*$want\$" /work/beta.srcinfo || {
    cat /work/beta.srcinfo
    echo "beta PKGBUILD: missing '$want'" >&2
    exit 1
  }
done
echo "ci/pin.sh: stable unchanged, beta is bambu-studio-beta $(pin pkgver)-$(pin pkgrel).1 (pkgbase bambu-studio, provides/conflicts bambu-studio)"
