#!/bin/bash
# Writes the series of a finished port back into the package directory.
#
#   ci/port/export-series.sh <upstream tag> <upstream clone> <package dir>
#
# Expects branch port/<upstream tag> from ci/port/rebase-series.sh with the whole series
# applied: one commit per patch file, its subject the file name. For each commit:
#   - the patch file still produces exactly that commit (git apply onto the commit's parent
#     gives the same tree): the file is kept byte for byte;
#   - otherwise the file is rewritten: its preamble (the text before the diff) followed by
#     the commit's diff.
# A patch of the series without a commit (dropped with git am --skip because upstream
# contains it) is deleted from the package directory; ci/auto-port/pkgbuild.py then drops
# it from the PKGBUILD. Commits can neither add nor rename patch files.
set -euo pipefail
# Never create symlinks in the work tree, whatever a tree or patch says.
git() { command git -c core.symlinks=false "$@"; }

tag=$1
up=$2
dir=$(realpath "$3")
here=$(dirname "$(realpath "$0")")
mapfile -t series < <(bash "$here/series.sh" "$dir")

cd "$up"
if [ -d "$(git rev-parse --git-path rebase-apply)" ]; then
	echo "git am is still in progress" >&2
	exit 1
fi
if [ "$(git rev-parse --abbrev-ref HEAD)" != "port/$tag" ]; then
	echo "not on port/$tag" >&2
	exit 1
fi
git merge-base --is-ancestor "$tag" HEAD
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
	echo "uncommitted changes in $up" >&2
	exit 1
fi
# Captured first: a failing git diff must fail the export, not pass the check.
series_diff=$(git diff --no-color --no-ext-diff --no-textconv "$tag" HEAD)
if grep -qE '^\+(<<<<<<<|\|\|\|\|\|\|\||>>>>>>>)( |$)' <<<"$series_diff"; then
	echo "conflict markers in the series" >&2
	exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mapfile -t commits < <(git rev-list --reverse "$tag..HEAD")
declare -A seen=()
last=-1
for c in "${commits[@]}"; do
	[ "$(git rev-list --count --no-walk=unsorted "$c^@")" = 1 ] || {
		echo "$c is a merge" >&2
		exit 1
	}
	name=$(git log -1 --format=%s "$c" | sed 's/^\[PATCH\] //')
	pos=-1
	for i in "${!series[@]}"; do
		[ "${series[$i]}" = "$name" ] && pos=$i
	done
	if [ "$pos" -lt 0 ] || [ -n "${seen[$name]:-}" ]; then
		echo "commit $c ('$name') is not one patch of the series, or a second one for it" >&2
		exit 1
	fi
	[ "$pos" -gt "$last" ] || {
		echo "commit $c ('$name') is out of the series order" >&2
		exit 1
	}
	last=$pos
	seen[$name]=1
	# Does the file as it is still give exactly this commit?
	keep=false
	if GIT_INDEX_FILE="$tmp/index" git read-tree "$c^" &&
		GIT_INDEX_FILE="$tmp/index" git apply --cached "$dir/$name" 2>/dev/null &&
		[ "$(GIT_INDEX_FILE="$tmp/index" git write-tree)" = "$(git rev-parse "$c^{tree}")" ]; then
		keep=true
	fi
	if [ "$keep" = true ]; then
		echo "unchanged: $name"
		continue
	fi
	start=$(awk '/^diff --git /{print NR; exit} prev ~ /^--- / && /^\+\+\+ /{print NR-1; exit} {prev=$0}' "$dir/$name")
	{
		[ "$start" -le 1 ] || head -n "$((start - 1))" "$dir/$name"
		git diff --no-color --no-ext-diff --no-textconv --no-renames "$c^" "$c"
	} >"$tmp/new"
	mv "$tmp/new" "$dir/$name"
	echo "rewritten: $name"
done
for name in "${series[@]}"; do
	if [ -z "${seen[$name]:-}" ]; then
		rm -f "$dir/$name"
		echo "dropped: $name"
	fi
done
