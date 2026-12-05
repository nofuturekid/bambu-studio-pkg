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
# commit), pkgver, pkgrel (from the PKGBUILD in this checkout) and the release tag
# v<pkgver>-<pkgrel>. Whether that release already exists is decided per channel by the
# check job, after the channel's concurrency group lets it run.
#
# Env: GH_TOKEN (read access to public repositories is enough), GITHUB_OUTPUT.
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
beta=$(jq -r '[.[] | select(.prerelease and (.draft | not)) | .tag_name] | .[]' <<<"$releases" |
	sort -V | tail -n 1)

entry() { # <channel> <pkgname> <tag>
	local channel=$1 pkgname=$2 tag=$3 commit ver pkgver
	[[ $tag =~ ^v[0-9]+(\.[0-9]+){3}$ ]] || die "$channel: unexpected upstream tag '$tag'"
	# commits/<ref> peels annotated tags to the commit.
	commit=$(gh api "repos/$upstream/commits/$tag" --jq .sha)
	[[ $commit =~ ^[0-9a-f]{40}$ ]] || die "$channel: could not resolve $tag to a commit"
	# The same transformation as pkgver() in the PKGBUILD (git describe on the tagged commit:
	# zero commits since the tag). The build checks the package file name against it.
	ver=$(sed -E 's/^v0?//; s/\.0([0-9])/.\1/g' <<<"$tag")
	pkgver="$ver.r0.g${commit:0:8}"
	echo "$channel: $tag -> $commit -> $pkgname $pkgver-$pkgrel" >&2
	echo "| $channel | \`$tag\` | \`$commit\` | $pkgname | v$pkgver-$pkgrel |" >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
	jq -cn --arg channel "$channel" --arg pkgname "$pkgname" --arg tag "$tag" \
		--arg commit "$commit" --arg pkgver "$pkgver" --arg pkgrel "$pkgrel" \
		'{channel: $channel, pkgname: $pkgname, upstream_tag: $tag, commit: $commit,
      pkgver: $pkgver, pkgrel: $pkgrel, release_tag: "v\($pkgver)-\($pkgrel)"}'
}

[ -n "$stable" ] || die "no upstream stable release found"
{
	echo "| channel | upstream tag | commit | package | release tag |"
	echo "| --- | --- | --- | --- | --- |"
} >>"${GITHUB_STEP_SUMMARY:-/dev/null}"

entries=("$(entry stable bambu-studio "$stable")")
if [ -n "$beta" ] && [ "$beta" != "$stable" ] &&
	[ "$(printf '%s\n%s\n' "$stable" "$beta" | sort -V | tail -n 1)" = "$beta" ]; then
	entries+=("$(entry beta bambu-studio-beta "$beta")")
else
	echo "beta: newest pre-release ${beta:-(none)} is not above stable $stable, no beta build" >&2
	echo "beta: newest pre-release \`${beta:-none}\` is not above stable, no beta build" >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
fi

matrix=$(printf '%s\n' "${entries[@]}" | jq -cs '{include: .}')
echo "matrix=$matrix" >>"$GITHUB_OUTPUT"
