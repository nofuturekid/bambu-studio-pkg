#!/bin/bash
# Opens one issue per channel and upstream tag when a scheduled build fails, or comments on
# the open one when it fails again (called by .github/workflows/build-channel.yml). Closes
# nothing.
#
# Usage: ci/report-failure.sh <channel> <upstream tag> <commit> <failed job> [excerpt.md]
#        ci/report-failure.sh plan  (the plan job failed: no channel or tag is known)
# Env: GH_TOKEN (issues: write), GITHUB_REPOSITORY, RUN_URL.
set -euo pipefail

channel=$1 tag=${2:-} commit=${3:-} job=${4:-plan} excerpt=${5:-}
if [ "$channel" = plan ]; then
	title="Build failed: plan"
	intro="The scheduled run failed in the **plan** job (reading the upstream releases, ci/plan.sh); no channel was built."
else
	title="Build failed: $channel $tag"
	intro="The scheduled **$channel** build of upstream [\`$tag\`](https://github.com/bambulab/BambuStudio/releases/tag/$tag) (commit \`$commit\`) failed in the **$job** job."
fi

body=$(mktemp)
trap 'rm -f "$body"' EXIT
{
	echo "$intro"
	echo
	if [ -n "$excerpt" ] && [ -s "$excerpt" ]; then
		cat "$excerpt"
	else
		echo "No build log excerpt (the build did not start or did not fail)."
	fi
	echo
	echo "Run: $RUN_URL"
	echo
	echo "Nothing is retried automatically beyond the next scheduled run. Fix the patches or the PKGBUILD in a pull request (raise \`pkgrel\` if the upstream version is already released)."
} >"$body"

number=$(gh issue list -R "$GITHUB_REPOSITORY" --state open --limit 200 --json number,title |
	jq -r --arg t "$title" '[.[] | select(.title == $t) | .number] | first // empty')
if [ -n "$number" ]; then
	gh issue comment "$number" -R "$GITHUB_REPOSITORY" --body-file "$body"
	echo "commented on #$number"
else
	gh issue create -R "$GITHUB_REPOSITORY" --title "$title" --label bug --body-file "$body"
fi
