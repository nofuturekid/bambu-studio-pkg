#!/bin/bash
# Prepares the independent reviewer's material. Uses git only; runs no upstream or port code.
#
#   ci/auto-port/review-context.sh <prev tag> <tag> <old package dir> <new package dir> <out>
#
# <old package dir> is main (the series built on <prev tag>), <new package dir> the port's
# head (the series ported to <tag>). Writes:
#   <out>/upstream               bambulab/BambuStudio with history; branch old = the old
#                                series on <prev tag>, branch new = the new series on <tag>
#   <out>/patched                worktree of new: the code that would ship
#   <out>/range-diff.txt         old series vs new series
#   <out>/series.txt             each patch: kept, rewritten or dropped
#   <out>/upstream.stat          what upstream changed from <prev tag> to <tag>
#   <out>/upstream-touched.diff  those changes, limited to the files the series touches
set -euo pipefail

prev=$1 tag=$2
old=$(realpath "$3")
new=$(realpath "$4")
out=$(realpath -m "$5")
here=$(dirname "$(realpath "$0")")
for t in "$prev" "$tag"; do
	[[ $t =~ ^[vV][0-9]+(\.[0-9]+){3}$ ]] || {
		echo "bad tag: $t" >&2
		exit 1
	}
done

mkdir -p "$out"
up="$out/upstream"
git clone -q -c core.symlinks=false https://github.com/bambulab/BambuStudio.git "$up"
git -C "$up" config advice.detachedHead false

bash "$here/../port/rebase-series.sh" "$prev" "$up" "$old"
git -C "$up" branch -q -M "port/$prev" old
bash "$here/../port/rebase-series.sh" "$tag" "$up" "$new"
git -C "$up" branch -q -M "port/$tag" new
git -C "$up" worktree add -q --detach "$out/patched" new

git -C "$up" range-diff --no-color "$prev..old" "$tag..new" >"$out/range-diff.txt"
git -C "$up" diff --stat "$prev" "$tag" >"$out/upstream.stat"
mapfile -t touched < <(git -C "$up" diff --name-only "$prev" old; git -C "$up" diff --name-only "$tag" new)
mapfile -t touched < <(printf '%s\n' "${touched[@]}" | sort -u)
git -C "$up" diff "$prev" "$tag" -- "${touched[@]}" >"$out/upstream-touched.diff"
{
	while read -r name; do
		if [ ! -f "$new/$name" ]; then
			echo "dropped:   $name"
		elif cmp -s "$old/$name" "$new/$name"; then
			echo "unchanged: $name"
		else
			echo "rewritten: $name"
		fi
	done < <(bash "$here/../port/series.sh" "$old")
} >"$out/series.txt"
cat "$out/series.txt"
