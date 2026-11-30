#!/usr/bin/env bash
# Checks a repository's planning for the contradictions nobody notices by hand,
# and closes the milestones that have emptied. Everything it decides is in
# lib.sh; this file talks to GitHub and reports.
#
# It runs on a schedule, so failing the job is how anybody finds out. Errors
# fail it; an overdue release is only a warning, because a release date is
# allowed to move.
# shellcheck disable=SC1091,SC2016
set -uo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# GH_TOKEN and GH_REPO come from action.yml. The conventions travel with this
# action, two levels up from its own directory.
conventions="$GITHUB_ACTION_PATH/../../planning/conventions.yml"
owner=${GH_REPO%%/*}
repo=${GH_REPO##*/}
today=$(date -u +%Y-%m-%d)

kinds=$(yq -r '.milestone_kinds[]' "$conventions")
table=$(yq -r '.hierarchy[] | [.level, (.children | join(","))] | @tsv' "$conventions")

errors=()
warnings=()
closed=()

# --- milestones ----------------------------------------------------------

while IFS=$'\t' read -r number title due open; do
	[ -n "$number" ] || continue
	kind=$(milestone_kind "$title" "$kinds")
	while IFS= read -r verdict; do
		[ -n "$verdict" ] || continue
		case "$verdict" in
		close)
			if gh api --silent -X PATCH "repos/$GH_REPO/milestones/$number" -f state=closed 2>/dev/null; then
				closed+=("$title")
			else
				warnings+=("Could not close \`$title\`, whose last issue has closed.")
			fi
			;;
		error\ *) errors+=("\`$title\` was due $due and ${verdict#error }.") ;;
		warning\ *) warnings+=("\`$title\` was due $due and ${verdict#warning }.") ;;
		esac
	done <<<"$(milestone_verdict "$kind" "$due" "$today" "$open")"
done <<<"$(gh api --paginate "repos/$GH_REPO/milestones?state=open" \
	--jq '.[] | [.number, .title, (.due_on // "" | split("T")[0]), .open_issues] | @tsv')"

# --- issues: target dates and the sub-issue graph ------------------------

issues=$(gh api graphql --paginate -f query="
{ repository(owner:\"$owner\", name:\"$repo\"){
    issues(first:100, after:null){
      pageInfo{ hasNextPage endCursor }
      nodes{ number state
        milestone{ title dueOn }
        parent{ number }
        issueFieldValues(first:30){ nodes{
          ... on IssueFieldValueCommon { field{ ... on IssueFieldCommon { name } } }
          ... on IssueFieldSingleSelectValue { name }
          ... on IssueFieldDateValue { value } } } } } } }" 2>/dev/null |
	jq -c '[.data.repository.issues.nodes[]? | {
    number, state,
    milestone: (.milestone.dueOn // "" | split("T")[0]),
    parent: (.parent.number // null),
    level: ([.issueFieldValues.nodes[]? | select(.field.name == "Hierarchy") | .name] | first // ""),
    target: ([.issueFieldValues.nodes[]? | select(.field.name == "Target date") | .value] | first // "")
  }]' | jq -s 'add // []')

# A level is read from every issue, open or closed, because a parent may have
# closed while its children have not.
levels=$(jq -r '.[] | select(.level != "") | "\(.number)\t\(.level)"' <<<"$issues")
level_of() { awk -v n="$1" -F'\t' '$1 == n { print $2 }' <<<"$levels"; }

while IFS=$'\t' read -r number target due parent level; do
	[ -n "$number" ] || continue
	if late_target "$target" "$due"; then
		errors+=("#$number is targeted $target, after its milestone's due date of $due.")
	fi
	if [ -n "$parent" ] && [ -n "$level" ]; then
		parent_level=$(level_of "$parent")
		if [ -n "$parent_level" ] && ! out=$(bad_parent "$parent_level" "$level" "$table"); then
			errors+=("#$number is a \`$level\` under #$parent, a \`$parent_level\`. $out")
		fi
	fi
done <<<"$(jq -r '.[] | select(.state == "OPEN")
  | [.number, .target, .milestone, (.parent // ""), .level] | @tsv' <<<"$issues")"

# --- report --------------------------------------------------------------

{
	printf '## Planning lint\n\n'
	if [ "${#closed[@]}" -gt 0 ]; then
		printf '### Closed, their last issue having closed\n\n'
		for c in "${closed[@]}"; do printf -- '- `%s`\n' "$c"; done
		printf '\n'
	fi
	if [ "${#errors[@]}" -gt 0 ]; then
		printf '### To fix\n\n'
		for e in "${errors[@]}"; do printf -- '- %s\n' "$e"; done
		printf '\n'
	fi
	if [ "${#warnings[@]}" -gt 0 ]; then
		printf '### Worth a look\n\n'
		for w in "${warnings[@]}"; do printf -- '- %s\n' "$w"; done
		printf '\n'
	fi
	if [ "${#errors[@]}" -eq 0 ] && [ "${#warnings[@]}" -eq 0 ] && [ "${#closed[@]}" -eq 0 ]; then
		printf 'Nothing to report.\n'
	fi
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"

for e in "${errors[@]}"; do printf '::error::%s\n' "$e"; done
for w in "${warnings[@]}"; do printf '::warning::%s\n' "$w"; done

[ "${#errors[@]}" -eq 0 ] || exit 1
