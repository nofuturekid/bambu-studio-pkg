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

marker=$(grep -oE '==> (Retrieving sources|Validating source files|Starting (prepare|pkgver|build|package)\(\)|Finished making)' "$log" | tail -n 1 || true)
case $marker in
*'Retrieving sources'* | *'Validating source'*) stage='fetching or validating the sources' ;;
*'prepare()'*) stage='prepare(): a patch does not apply' ;;
*'pkgver()'*) stage='pkgver()' ;;
*'build()'*) stage='build(): compile or link' ;;
*'package()'*) stage='package()' ;;
*'Finished making'*) stage='after makepkg (package check)' ;;
*) stage='container setup (pacman, dependencies)' ;;
esac
echo "Stage: $stage"
echo
echo "Error lines (last 30):"
echo
echo '~~~~~~'
grep -E 'error|Error|ERROR|FAILED|Hunk #[0-9]+ FAILED|hunks? FAILED|==> ERROR' "$log" | tail -n 30 | cut -c1-300 || true
echo '~~~~~~'
echo
echo "Last 60 log lines:"
echo
echo '~~~~~~'
tail -n 60 "$log" | cut -c1-300
echo '~~~~~~'
