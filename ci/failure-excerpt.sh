#!/bin/bash
# Turns a failed build log into a short Markdown excerpt for the failure issue (called by
# .github/workflows/build-channel.yml). The first line names the makepkg stage that failed,
# taken from the last "==> Starting ...()" marker in the log.
#
# Usage: ci/failure-excerpt.sh <build log> > excerpt.md
set -euo pipefail

log=$1
if [ ! -s "$log" ]; then
	echo "Stage: before the build (no build log; see the run for the failing step)"
	exit 0
fi

marker=$(grep -oE '==> (Retrieving sources|Validating source files|Starting (prepare|pkgver|build|package)\(\)|Finished making|Smoke test setup|Smoke test)' "$log" | tail -n 1 || true)
case $marker in
*'Retrieving sources'* | *'Validating source'*) stage='fetching or validating the sources' ;;
*'prepare()'*) stage='prepare(): a patch does not apply' ;;
*'pkgver()'*) stage='pkgver()' ;;
*'build()'*) stage='build(): compile or link' ;;
*'package()'*) stage='package()' ;;
*'Finished making'*) stage='after makepkg (package check)' ;;
*'Smoke test setup'*) stage='smoke test setup (pacman: mirror, network or package install; ci/smoke-in-container.sh)' ;;
*'Smoke test'*) stage='smoke test (namcap, headless slice, GUI start; ci/smoke-in-container.sh)' ;;
*) stage='container setup (pacman, dependencies)' ;;
esac
block() { # <text>: a fenced code block that no line of the text can close early
	local n fence
	n=$(sed -nE 's/^ {0,3}(~+).*/\1/p' <<<"$1" | awk '{ if (length > m) m = length } END { print m + 0 }')
	[ "$n" -ge 6 ] || n=5
	printf -v fence '%*s' $((n + 1)) ''
	fence=${fence// /\~}
	printf '%s\n%s\n%s\n' "$fence" "$1" "$fence"
}

echo "Stage: $stage"
echo
echo "Error lines (last 30):"
echo
block "$(grep -E 'error|Error|ERROR|FAILED|Hunk #[0-9]+ FAILED|hunks? FAILED|==> ERROR' "$log" | tail -n 30 | cut -c1-300 || true)"
echo
echo "Last 60 log lines:"
echo
block "$(tail -n 60 "$log" | cut -c1-300)"
