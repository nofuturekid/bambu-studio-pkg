#!/bin/bash
# Landing gate of the auto-port. Runs in a checkout of BASE (main when the port started) with
# HEAD fetched; it runs none of the port's code. Every check must hold; each failed one is
# printed and written to GITHUB_OUTPUT as part of `reasons`.
#
# Env: BASE, HEAD, BASE_REF (the branch that must still point at BASE: main, or the branch
#      a dry run started from), CI_RESULT, CI_SHA (build-channel.yml's result and the commit
#      it built), VERDICT (the independent review), TAG, COMMIT, PKGVER (the upstream release),
#      GH_TOKEN, GITHUB_REPOSITORY, GITHUB_OUTPUT.
set -uo pipefail

reasons=()
no() {
	echo "::error::gate: $1"
	reasons+=("$1")
}

# 0. This script and everything it reads come from the trusted base, never from the port.
[ "$(git rev-parse HEAD)" = "$BASE" ] || no "the gate does not run from $BASE"
[ -z "$(git status --porcelain --untracked-files=no)" ] || no "the base checkout is modified"

# 1. The full build (makepkg in the container, namcap, the smoke test) passed on exactly
#    the commit that would land.
[ "$CI_RESULT" = success ] || no "the gate build result is '$CI_RESULT', not success"
[ "$CI_SHA" = "$HEAD" ] || no "the gate build tested '$CI_SHA', not the head $HEAD"

# 2. The independent review said MERGE.
[ "$VERDICT" = MERGE ] || no "review verdict is '$VERDICT', not MERGE"

# 3. Only patch files of main's series (changed or deleted) and the PKGBUILD differ; the
#    patch files are plain files.
mapfile -t series < <(bash ci/port/series.sh .)
if ! changes=$(git diff --no-renames --name-status "$BASE" "$HEAD"); then
	no "git diff $BASE $HEAD failed"
fi
while IFS=$'\t' read -r status path; do
	[ -n "$path" ] || continue
	if [ "$path" = PKGBUILD ] && [ "$status" = M ]; then
		continue
	fi
	if printf '%s\n' "${series[@]}" | grep -qxF "$path" && { [ "$status" = M ] || [ "$status" = D ]; }; then
		continue
	fi
	no "the port changes '$path' ($status); only the series' patch files (changed or dropped) and the PKGBUILD may change"
done <<<"$changes"
while read -r mode _ _ path; do
	[ "$mode" = 100644 ] || no "$path has mode $mode, not a regular file"
done < <(git ls-tree "$HEAD" -- "${series[@]}")

# 4. The PKGBUILD is exactly what ci/auto-port/pkgbuild.py derives from main's PKGBUILD and
#    the port's patch files: the pin moved to the release, dropped patches gone, checksums.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/patches"
for p in "${series[@]}"; do
	if git cat-file -e "$HEAD:$p" 2>/dev/null; then
		git cat-file blob "$HEAD:$p" >"$work/patches/$p"
	fi
done
if python3 -I ci/auto-port/pkgbuild.py . "$work/patches" "$TAG" "$COMMIT" "$PKGVER" >"$work/PKGBUILD"; then
	git cat-file blob "$HEAD:PKGBUILD" | cmp -s - "$work/PKGBUILD" ||
		no "the PKGBUILD is not the one derived from main's and the patch files"
else
	no "ci/auto-port/pkgbuild.py refused the port's patch files"
fi

# 5. HEAD is a GitHub-verified commit directly on top of BASE, and BASE_REF has not moved.
verified=$(gh api "repos/$GITHUB_REPOSITORY/commits/$HEAD" --jq .commit.verification.verified)
[ "$verified" = true ] || no "head commit signature not verified"
[ "$(git rev-parse "$HEAD^")" = "$BASE" ] || [ "$(git rev-parse "$HEAD^^" 2>/dev/null)" = "$BASE" ] ||
	no "$HEAD is not one or two commits on top of $BASE"
ref=$(gh api "repos/$GITHUB_REPOSITORY/git/ref/heads/$BASE_REF" --jq .object.sha)
[ "$ref" = "$BASE" ] || no "$BASE_REF moved from $BASE to $ref"

if [ ${#reasons[@]} -eq 0 ]; then
	echo "gate: all checks passed for $HEAD"
	echo "ok=true" >>"$GITHUB_OUTPUT"
else
	echo "ok=false" >>"$GITHUB_OUTPUT"
	{
		echo "reasons<<GATE_EOF"
		printf -- '- %s\n' "${reasons[@]}"
		echo "GATE_EOF"
	} >>"$GITHUB_OUTPUT"
fi
