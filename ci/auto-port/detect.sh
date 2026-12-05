#!/bin/bash
# Decides whether and what the auto-port ports (detect job of .github/workflows/auto-port.yml).
#
# After a build run (EVENT=workflow_run): the open "Build failed: <channel> <tag>" issues
# that build-channel.yml opened (author github-actions) for a failure in prepare() (a patch
# does not apply) or build() (compile or link), whose tag is still the one ci/plan.sh plans
# for that channel, and whose tag no failure issue labelled "auto-port" names, open or closed
# (the label marks a tag the auto-port already took on and stays on the issue after it is
# closed: one attempt per tag, also after a landed port, so a later failure of the same tag
# goes to a human). The first such tag is ported (stable before beta); when stable and beta
# fail on the same tag, one port serves both issues.
#
# Dispatched (EVENT=workflow_dispatch): INPUT_CHANNEL and INPUT_TAG, whatever the issues
# say. INPUT_DRY_RUN, or a run off main, makes it a dry run: everything up to the gate runs,
# nothing lands, no issue is touched.
#
# Env: EVENT, INPUT_CHANNEL, INPUT_TAG, INPUT_DRY_RUN, REF_NAME, OUT_DIR (failure context
#      for the porter is written to $OUT_DIR/build-failure.md), GH_TOKEN, GITHUB_REPOSITORY,
#      GITHUB_OUTPUT.
# Outputs: port, dry_run, channel, tag, commit, pkgname, pkgver, pkgrel, release_tag, prev,
#          issues (numbers separated by spaces), base_ref.
set -euo pipefail

tag_re='^[vV][0-9]+(\.[0-9]+){3}$'
out() { echo "$1=$2" | tee -a "$GITHUB_OUTPUT"; }
nothing() {
	echo "$1"
	out port false
	exit 0
}

prev=$(sed -n 's/^_tag=//p' PKGBUILD)
[[ $prev =~ $tag_re ]] || {
	echo "::error::unexpected _tag '$prev' in the PKGBUILD"
	exit 1
}
# The failure issues build-channel.yml opened, open, as JSON lines {number, channel, tag,
# stage, labels}. Only issues by github-actions count: anyone can open an issue with that title.
failures=$(gh issue list -R "$GITHUB_REPOSITORY" --state open --limit 200 --json number,title,author,body,labels |
	jq -c '.[] | select(.author.login == "app/github-actions") |
		(.title | capture("^Build failed: (?<channel>stable|beta) (?<tag>[vV][0-9]+(\\.[0-9]+){3})$")) as $t |
		select($t != null) |
		{number, channel: $t.channel, tag: $t.tag,
		 stage: ((.body | capture("(?m)^Stage: (?<s>.*)$").s) // ""),
		 labels: [.labels[].name], body}')

# Tags the auto-port already took on: any failure issue by github-actions labelled
# "auto-port", in any state. To port a tag again, remove the label from its issues.
ported=$(gh issue list -R "$GITHUB_REPOSITORY" --state all --label auto-port --limit 500 --json title,author |
	jq -c '[.[] | select(.author.login == "app/github-actions") |
		(.title | capture("^Build failed: (?:stable|beta) (?<tag>[vV][0-9]+(\\.[0-9]+){3})$")) | .tag] | unique')

if [ "$EVENT" = workflow_dispatch ]; then
	channel=$INPUT_CHANNEL tag=$INPUT_TAG
	[[ $tag =~ $tag_re ]] || {
		echo "::error::not an upstream release tag: '$tag'"
		exit 1
	}
	[[ $channel =~ ^(stable|beta)$ ]] || {
		echo "::error::unknown channel '$channel'"
		exit 1
	}
	dry_run=false
	if [ "$INPUT_DRY_RUN" = true ] || [ "$REF_NAME" != main ]; then
		dry_run=true
	fi
else
	[ "$REF_NAME" = main ] || nothing "not on main"
	dry_run=false
	# The tags ci/plan.sh plans now, per channel: a failure for an older tag is history.
	plan=$(mktemp)
	GITHUB_OUTPUT=$plan GITHUB_STEP_SUMMARY=/dev/null bash ci/plan.sh >/dev/null
	current=$(sed -n 's/^matrix=//p' "$plan" | jq -c '[.include[] | {channel, tag: .upstream_tag}]')
	candidate=$(jq -sc --argjson cur "$current" --argjson ported "$ported" '
		[.[] | select(.tag as $t | $ported | index($t) | not) |
			select(.stage | startswith("prepare()") or startswith("build()")) |
			select({channel, tag} as $c | $cur | index($c))] |
		sort_by(.channel != "stable") | first // empty' <<<"$failures")
	[ -n "$candidate" ] || nothing "no failure issue to port (open, tag never taken on, prepare()/build(), current tag)"
	channel=$(jq -r .channel <<<"$candidate")
	tag=$(jq -r .tag <<<"$candidate")
	[[ $tag =~ $tag_re ]]
fi

# Every open failure issue of this tag (stable and beta) is fixed by the port. A dry run
# touches none.
issues=""
if [ "$dry_run" = false ]; then
	issues=$(jq -sr --arg tag "$tag" '[.[] | select(.tag == $tag) | .number] | sort | map(tostring) | join(" ")' <<<"$failures")
fi
mkdir -p "$OUT_DIR"
{
	echo "# Build failure that started this port"
	echo
	jq -sr --arg tag "$tag" '.[] | select(.tag == $tag) | "## \(.channel) \(.tag) (issue #\(.number))\n\n\(.body)\n"' <<<"$failures"
} >"$OUT_DIR/build-failure.md"

if gh api "repos/$GITHUB_REPOSITORY/branches/port/$tag" --silent 2>/dev/null; then
	nothing "branch port/$tag exists: a port of $tag ran already (delete the branch to port again)"
fi

entry=$(bash ci/plan.sh --entry "$channel" "$tag")
out port true
out dry_run "$dry_run"
out channel "$channel"
out tag "$tag"
for key in commit pkgname pkgver pkgrel release_tag; do
	out "$key" "$(jq -r ".$key" <<<"$entry")"
done
out prev "$prev"
out issues "$issues"
out base_ref "$REF_NAME"
