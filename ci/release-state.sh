#!/bin/bash
# Tells whether a channel's release is already published (called by
# .github/workflows/build-channel.yml before the build and again before publishing).
#
# Usage: ci/release-state.sh <release tag> <package file name>
# Prints "none" (tag absent: build and publish) or "published" (the release exists and holds
# the package: nothing to do). Fails when the tag exists without that package, e.g. an
# upstream pre-release that was promoted to stable: both channels would need the same tag,
# and when a draft release for the tag is left over from a failed upload.
#
# Env: GH_TOKEN, GITHUB_REPOSITORY.
set -euo pipefail

[ $# -eq 2 ] || {
	echo "usage: release-state.sh <tag> <package>" >&2
	exit 2
}
tag=$1 pkg=$2
err=$(mktemp)
trap 'rm -f "$err"' EXIT

if ! gh api "repos/$GITHUB_REPOSITORY/git/ref/tags/$tag" --silent 2>"$err"; then
	if grep -q 'HTTP 404' "$err"; then
		# gh release create uploads to a draft first; an upload that failed halfway leaves a
		# draft without a tag. Publishing again would put a second release next to it.
		# (Drafts are only listed for a token with contents: write, i.e. in the release job.)
		drafts=$(gh api "repos/$GITHUB_REPOSITORY/releases?per_page=100" \
			--jq "[.[] | select(.draft and .tag_name == \"$tag\")] | length")
		if [ "$drafts" -gt 0 ]; then
			echo "::error::a draft release for $tag exists (a failed upload?); delete it, then rerun" >&2
			exit 1
		fi
		echo none
		exit 0
	fi
	cat "$err" >&2
	exit 1
fi

if assets=$(gh api "repos/$GITHUB_REPOSITORY/releases/tags/$tag" --jq '.assets[].name' 2>"$err"); then
	if grep -qxF "$pkg" <<<"$assets" && grep -qxF SHA256SUMS <<<"$assets"; then
		echo published
		exit 0
	fi
	echo "::error::release $tag exists but does not hold $pkg and SHA256SUMS (assets: $(echo "$assets" | paste -sd ' '))" >&2
elif grep -q 'HTTP 404' "$err"; then
	echo "::error::tag $tag exists without a release; this channel cannot publish under it" >&2
else
	cat "$err" >&2
fi
exit 1
