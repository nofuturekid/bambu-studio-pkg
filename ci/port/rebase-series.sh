#!/bin/bash
# Starts a port of the package's patch series onto an upstream release.
#
#   ci/port/rebase-series.sh <upstream tag> <upstream clone> <package dir>
#
# <upstream clone> is a full clone of bambulab/BambuStudio (git am --3way needs the base
# blobs). <package dir> holds the PKGBUILD and the patches (this repository's root). The
# script checks out <upstream tag> on branch port/<upstream tag> and applies the series in
# the order of prepare() (ci/port/series.sh) with git am --3way, one commit per patch file
# whose subject is the file name. The patch files mix formats (git format-patch, plain
# git diff, diff -u with a free-text preamble), so each one is wrapped in a minimal mail
# first; ci/port/export-series.sh writes them back.
#
# Exit 0: the whole series applied. Run ci/port/export-series.sh next.
# Exit 2: a patch conflicts and git am stopped with the conflict in the tree. Resolve it,
#   git add the files, git am --continue (or git am --skip to drop a patch upstream already
#   contains), repeat until the series is in, then export.
set -euo pipefail
# Never create symlinks in the work tree, whatever a tree or patch says.
git() { command git -c core.symlinks=false "$@"; }

tag=$1
up=$2
dir=$(realpath "$3")
here=$(dirname "$(realpath "$0")")
if ! [[ $tag =~ ^[vV][0-9]+(\.[0-9]+){3}$ ]]; then
	echo "not an upstream release tag: $tag" >&2
	exit 1
fi
mapfile -t series < <(bash "$here/series.sh" "$dir")

mbox=$(mktemp -d)
trap 'rm -rf "$mbox"' EXIT
i=0
for name in "${series[@]}"; do
	i=$((i + 1))
	# The diff starts at the first "diff --git" line, or at a "--- " line followed by "+++ ".
	start=$(awk '/^diff --git /{print NR; exit} prev ~ /^--- / && /^\+\+\+ /{print NR-1; exit} {prev=$0}' "$dir/$name")
	[ -n "$start" ] || {
		echo "no diff in $name" >&2
		exit 1
	}
	{
		echo "From 0000000000000000000000000000000000000000 Mon Sep 17 00:00:00 2001"
		echo "From: port <port@localhost>"
		echo "Date: Thu, 1 Jan 1970 00:00:00 +0000"
		echo "Subject: [PATCH] $name"
		echo
		echo "---"
		tail -n "+$start" "$dir/$name"
	} >"$(printf '%s/%04d.mbox' "$mbox" "$i")"
done

cd "$up"
git am --abort 2>/dev/null || true
git checkout -q --detach "$tag"
git checkout -q -B "port/$tag"
git config user.name port
git config user.email port@localhost
git config merge.conflictStyle diff3

applied() { # the series patches that have a commit on the port branch
	git log --reverse --format=%s "$tag..HEAD" | sed 's/^\[PATCH\] //'
}
if git am -q --3way "$mbox"/*.mbox; then
	echo "series applied on $tag:"
	applied | sed 's/^/  /'
	# git am --3way drops a patch whose change upstream already has (no commit for it).
	for name in "${series[@]}"; do
		applied | grep -qxF "$name" || echo "  not applied, upstream already contains it: $name"
	done
	exit 0
fi
echo "conflict in: $(git am --show-current-patch=raw | sed -n 's/^Subject: \[PATCH\] //p' | head -1)"
git diff --name-only --diff-filter=U
exit 2
