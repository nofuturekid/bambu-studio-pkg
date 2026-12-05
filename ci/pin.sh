#!/bin/bash
# Pins the PKGBUILD in the current directory to one upstream release for one channel.
# Called by .github/workflows/build-channel.yml before the build, and by
# ci/verify-in-container.sh to check the rewrite. Never committed: CI changes only its own
# checkout, so main keeps its signed history.
#
# Usage: ci/pin.sh <stable|beta> <upstream tag> <commit sha> <pkgver>
#   stable  keeps pkgname=bambu-studio
#   beta    pkgname=bambu-studio-beta, provides and conflicts bambu-studio (same files);
#           pkgbase=bambu-studio keeps makepkg's $srcdir ($BUILDDIR/$pkgbase/src) the same
#           as stable, so both channels share ccache hits; pkgrel=<pkgrel>.1, so the beta
#           package and release tag never equal a stable one, even when upstream promotes
#           a pre-release to stable under the same tag (ci/plan.sh plans the same pkgrel)
set -euo pipefail

die() {
	echo "pin.sh: $*" >&2
	exit 1
}

[ $# -eq 4 ] || die "usage: pin.sh <stable|beta> <tag> <commit> <pkgver>"
channel=$1 tag=$2 commit=$3 pkgver=$4

# The values come from the upstream API and end up in sed expressions and the PKGBUILD:
# only accept the exact shapes.
[[ $tag =~ ^[vV][0-9]+(\.[0-9]+){3}$ ]] || die "unexpected tag '$tag'"
[[ $commit =~ ^[0-9a-f]{40}$ ]] || die "unexpected commit '$commit'"
[[ $pkgver =~ ^[0-9]+(\.[0-9]+){3}\.r[0-9]+\.g[0-9a-f]{8,}$ ]] || die "unexpected pkgver '$pkgver'"

set_line() { # <variable> <value>: replace the one top-level assignment, fail if absent
	grep -q "^$1=" PKGBUILD || die "no '$1=' line in the PKGBUILD"
	sed -i "s/^$1=.*/$1=$2/" PKGBUILD
	grep -qx "$1=$2" PKGBUILD || die "could not set $1"
}

set_line _tag "$tag"
set_line _commit "$commit"
set_line pkgver "$pkgver"
grep -qF "#commit=\$_commit\"" PKGBUILD || die "the upstream source is not pinned by _commit"

case $channel in
stable)
	grep -qx 'pkgname=bambu-studio' PKGBUILD || die "expected pkgname=bambu-studio"
	;;
beta)
	grep -qx 'pkgname=bambu-studio' PKGBUILD || die "expected pkgname=bambu-studio"
	grep -q '^\(pkgbase\|provides\|conflicts\)=' PKGBUILD && die "the PKGBUILD already sets pkgbase/provides/conflicts"
	sed -i "s/^pkgname=bambu-studio\$/pkgbase=bambu-studio\npkgname=bambu-studio-beta\nprovides=('bambu-studio')\nconflicts=('bambu-studio')/" PKGBUILD
	grep -qx 'pkgname=bambu-studio-beta' PKGBUILD || die "could not set pkgname"
	pkgrel=$(sed -n 's/^pkgrel=//p' PKGBUILD)
	[[ $pkgrel =~ ^[1-9][0-9]*$ ]] || die "unexpected pkgrel '$pkgrel'"
	set_line pkgrel "$pkgrel.1"
	;;
*) die "unknown channel '$channel'" ;;
esac
