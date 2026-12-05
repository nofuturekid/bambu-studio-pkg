#!/bin/bash
# Prints the patch series of a package directory, one file name per line, in the order the
# PKGBUILD's prepare() applies them (the order of their first mention there). Every name is
# checked: NNNN-<name>.patch, a regular file in the directory, and listed in source=().
#
# Usage: ci/port/series.sh <package dir>
set -euo pipefail

dir=$1
pkgbuild=$dir/PKGBUILD
[ -f "$pkgbuild" ] || {
	echo "series.sh: no PKGBUILD in $dir" >&2
	exit 1
}
mapfile -t names < <(sed -n '/^prepare() {$/,/^}$/p' "$pkgbuild" |
	grep -oE '[0-9]{4}-[A-Za-z0-9._-]+\.patch' | awk '!seen[$0]++')
[ ${#names[@]} -gt 0 ] || {
	echo "series.sh: prepare() applies no patches" >&2
	exit 1
}
for n in "${names[@]}"; do
	if [ -L "$dir/$n" ] || [ ! -f "$dir/$n" ]; then
		echo "series.sh: $n is not a regular file in $dir" >&2
		exit 1
	fi
	grep -qxF "	'$n'" "$pkgbuild" || {
		echo "series.sh: $n is not in source=()" >&2
		exit 1
	}
done
printf '%s\n' "${names[@]}"
