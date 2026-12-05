#!/bin/bash
# Decides what the scheduled build looks at (called by the plan job in
# .github/workflows/build.yml). Reads the upstream releases and writes one matrix entry per
# channel to $GITHUB_OUTPUT (matrix={"include":[...]}):
#
#   stable  the latest upstream release (not a pre-release, not a draft) -> bambu-studio
#   beta    the newest upstream pre-release, only if its version is above stable
#           -> bambu-studio-beta
#
# Each entry carries the upstream tag, the commit it resolves to (the build pins that
# commit), pkgver, pkgrel (from the PKGBUILD in this checkout; <pkgrel>.1 for beta, as
# ci/pin.sh rewrites it, so a beta tag never equals a stable one) and the release tag
# v<pkgver>-<pkgrel>. Whether that release already exists is decided per channel by the
# check job, after the channel's concurrency group lets it run.
#
# Env: GH_TOKEN (read access to public repositories is enough), GITHUB_OUTPUT.
#
# ci/plan.sh --entry <stable|beta> <upstream tag> prints the one matrix entry for that tag
# instead (the auto-port builds the tag it ports, which need not be the current one).
set -euo pipefail

upstream=bambulab/BambuStudio

die() {
	echo "::error::$*" >&2
	exit 1
}

pkgrel=$(sed -n 's/^pkgrel=//p' PKGBUILD)
[[ $pkgrel =~ ^[1-9][0-9]*$ ]] || die "unexpected pkgrel '$pkgrel' in the PKGBUILD"

# The newest 100 releases are plenty: only the latest stable and the prereleases above it
# matter.
releases=$(gh api "repos/$upstream/releases?per_page=100")
stable=$(gh api "repos/$upstream/releases/latest" --jq .tag_name)
# Upstream tags look like v02.09.02.62, once V02.00.03.54. A pre-release with any other
# name is skipped with a warning, so it cannot stop the stable build.
tag_re='^[vV][0-9]+(\.[0-9]+){3}$'
jq -r --arg re "$tag_re" '.[] | select(.prerelease and (.draft | not)) | .tag_name |
	select(test($re) | not) | "::warning::skipping upstream pre-release \(.) (unexpected tag name)"' <<<"$releases" >&2
# Sorted without the v/V, so the case of the prefix does not decide the order.
beta=$(jq -r --arg re "$tag_re" '.[] | select(.prerelease and (.draft | not)) | .tag_name |
	select(test($re))' <<<"$releases" | sed -E 's/^[vV](.*)$/\1 &/' | sort -V -k1,1 | tail -n 1 | cut -d' ' -f2)

entry() { # <channel> <pkgname> <tag> <pkgrel>
	local channel=$1 pkgname=$2 tag=$3 pkgrel=$4 commit ver pkgver
	[[ $tag =~ ^[vV][0-9]+(\.[0-9]+){3}$ ]] || die "$channel: unexpected upstream tag '$tag'"
	# commits/<ref> peels annotated tags to the commit.
	commit=$(gh api "repos/$upstream/commits/$tag" --jq .sha)
	[[ $commit =~ ^[0-9a-f]{40}$ ]] || die "$channel: could not resolve $tag to a commit"
	# The same transformation as pkgver() in the PKGBUILD (git describe on the tagged commit:
	# zero commits since the tag). The build checks the package file name against it.
	ver=$(sed -E 's/^[vV]0?//; s/\.0([0-9])/.\1/g' <<<"$tag")
	pkgver="$ver.r0.g${commit:0:8}"
	echo "$channel: $tag -> $commit -> $pkgname $pkgver-$pkgrel" >&2
	echo "| $channel | \`$tag\` | \`$commit\` | $pkgname | v$pkgver-$pkgrel |" >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
	jq -cn --arg channel "$channel" --arg pkgname "$pkgname" --arg tag "$tag" \
		--arg commit "$commit" --arg pkgver "$pkgver" --arg pkgrel "$pkgrel" \
		'{channel: $channel, pkgname: $pkgname, upstream_tag: $tag, commit: $commit,
      pkgver: $pkgver, pkgrel: $pkgrel, release_tag: "v\($pkgver)-\($pkgrel)"}'
}

if [ "${1:-}" = --entry ]; then
	case ${2:-} in
	stable) entry stable bambu-studio "$3" "$pkgrel" ;;
	beta) entry beta bambu-studio-beta "$3" "$pkgrel.1" ;;
	*) die "usage: plan.sh --entry <stable|beta> <upstream tag>" ;;
	esac
	exit 0
fi

[ -n "$stable" ] || die "no upstream stable release found"
{
	echo "| channel | upstream tag | commit | package | release tag |"
	echo "| --- | --- | --- | --- | --- |"
} >>"${GITHUB_STEP_SUMMARY:-/dev/null}"

entries=("$(entry stable bambu-studio "$stable" "$pkgrel")")
# Compared without the v/V (entry above has checked that stable starts with one).
if [ -n "$beta" ] && [ "${beta:1}" != "${stable:1}" ] &&
	[ "$(printf '%s\n%s\n' "${stable:1}" "${beta:1}" | sort -V | tail -n 1)" = "${beta:1}" ]; then
	entries+=("$(entry beta bambu-studio-beta "$beta" "$pkgrel.1")")
else
	echo "beta: newest pre-release ${beta:-(none)} is not above stable $stable, no beta build" >&2
	echo "beta: newest pre-release \`${beta:-none}\` is not above stable, no beta build" >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
fi

matrix=$(printf '%s\n' "${entries[@]}" | jq -cs '{include: .}')
echo "matrix=$matrix" >>"$GITHUB_OUTPUT"
