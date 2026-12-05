#!/bin/bash
# Tells whether a channel's release is already published (called by
# .github/workflows/build-channel.yml before the build and again before publishing).
#
# Usage: ci/release-state.sh <release tag> <package file name>
# Prints "none" (tag absent: build and publish) or "published" (the release exists and holds
# the package: nothing to do). Fails when the tag exists without that package, e.g. an
# upstream pre-release that was promoted to stable: both channels would need the same tag.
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
