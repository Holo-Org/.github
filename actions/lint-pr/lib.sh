#!/usr/bin/env bash
# Pure checks on a pull request's shape. Nothing here touches the network, so
# lib.test.sh can exercise all of it.
#
# The description is read with the merge command's own parser, so what the lint
# accepts is what /merge will compose the commit from.
#
# Failure messages are Markdown, posted as a pull request comment, so backticks
# inside single quotes are code spans.
# shellcheck disable=SC1091,SC2016
. "$(dirname "${BASH_SOURCE[0]}")/../merge/lib.sh"

# has_line <needle> reads a newline-delimited list on stdin and returns 0 when
# one line equals the needle exactly.
has_line() {
	grep -qxF -- "$1"
}

# values <prefix> reads labels on stdin and prints the part after the prefix,
# one per line. The prefix has to begin the line, and the comparison is literal:
# a label that merely mentions the prefix is not one of its values.
values() {
	awk -v p="$1" 'index($0, p) == 1 { print substr($0, length(p) + 1) }'
}

# commas reads a newline-delimited list on stdin and prints it on one line.
commas() {
	paste -sd, - | sed 's/,/, /g'
}

# check_title <title> <pr-number> prints why the title is unacceptable and
# returns 1, or prints the commit title and returns 0. The convention's limit
# is 85 columns on the commit title, so the number is part of the measurement.
check_title() {
	local title="$1" number="$2" composed
	composed="$title (#$number)"

	if [ "${#composed}" -gt 85 ]; then
		printf 'The commit title would be %d columns and the limit is 85, so the title is %d too long.\n' \
			"${#composed}" "$((${#composed} - 85))"
		return 1
	fi
	case "$title" in
	*"  "*)
		printf 'The title contains a double space.\n'
		return 1
		;;
	esac
	if ! grep -qE '^[a-z0-9/-]+: [a-z]' <<<"$title"; then
		printf 'The title must read `<area>: <subject>`, with a lowercase area and a lowercase verb.\n'
		return 1
	fi
	if ! grep -qE '[[:alnum:]]$' <<<"$title"; then
		printf 'The title must end in a letter or a digit.\n'
		return 1
	fi

	printf '%s\n' "$composed"
}

# has_no_issue <related-issue-section> returns 0 when a line declares that the
# pull request has no issue, whether or not it goes on to say why.
has_no_issue() {
	grep -qiE '^[[:space:]]*no issue[[:space:]]*(:|$)' <<<"$1"
}

# no_issue_reason <related-issue-section> prints the reason given for having no
# issue, or nothing when none is given.
no_issue_reason() {
	grep -iE '^[[:space:]]*no issue[[:space:]]*:' <<<"$1" | head -1 |
		sed -E 's/^[^:]*:[[:space:]]*//; s/[[:space:]]*$//'
}

# issue_ref <related-issue-section> prints the canonical trailer, or nothing
# when the section says why there is no issue, or prints why neither holds and
# returns 1.
issue_ref() {
	local text="$1" trailer
	trailer=$(issue_trailer "$text")
	if [ -n "$trailer" ]; then
		printf '%s\n' "$trailer"
		return 0
	fi
	if grep -qiE '(closes|part of)[[:space:]]*#' <<<"$text"; then
		printf 'Related issue has a `Closes #` with no issue number.\n'
	elif has_no_issue "$text"; then
		[ -z "$(no_issue_reason "$text")" ] || return 0
		printf 'Related issue says `No issue` without a reason. Write `No issue: <why none is needed>`.\n'
	else
		printf 'Related issue must say `Closes #123`, `Part of #123`, or `No issue: <reason>`.\n'
	fi
	return 1
}

# issue_refs <text> prints each distinct issue that a closing keyword or "part
# of" names, one per line, lowercased: `#12`, or `owner/repo#12` for another
# repository. GitHub closes an issue on close, fix or resolve in any tense, in
# any case, with or without a colon, and across repositories.
issue_refs() {
	grep -oiE '(^|[^[:alnum:]_])(close[sd]?|fix(e[sd])?|resolve[sd]?|part[[:space:]]+of)[[:space:]]*:?[[:space:]]*([[:alnum:]_.-]+/[[:alnum:]_.-]+)?#[0-9]+' <<<"$1" |
		grep -oE '([[:alnum:]_.-]+/[[:alnum:]_.-]+)?#[0-9]+$' |
		tr '[:upper:]' '[:lower:]' | sort -u
}

# one_issue <body> prints why the body names more issues than it may and returns
# 1: one, or none when Related issue says there is none. The whole body counts,
# not only Related issue: GitHub closes whatever the description names, and the
# Summary becomes the commit body, whose keywords close issues again once it
# lands on the default branch.
one_issue() {
	local refs count names
	refs=$(issue_refs "$1")
	count=$(grep -c . <<<"$refs" || true)
	names=$(paste -sd ',' - <<<"$refs" | sed 's/,/, /g')
	if [ "$count" -gt 1 ]; then
		printf 'The description names %s, and a pull request closes at most one issue. Split it, or mention the others without a closing keyword, such as `see #123`.\n' \
			"$names"
		return 1
	fi
	if [ "$count" -eq 1 ] && has_no_issue "$(section '## Related issue' <<<"$1")"; then
		printf 'Related issue says there is none, and the description names %s. Keep the one that is true, or mention the issue as `see %s`.\n' \
			"$names" "$names"
		return 1
	fi
}

# check_branch <branch> <kinds> <components> prints why the branch name is
# unacceptable and returns 1, or prints nothing and returns 0. The kinds and
# components are newline-delimited.
check_branch() {
	local branch="$1" kinds="$2" components="$3" kind rest component slug

	case "$branch" in
	*/*/*) ;;
	*)
		printf 'The branch is `%s`, and a branch must read `<kind>/<component>/<slug>`.\n' "$branch"
		return 1
		;;
	esac

	kind=${branch%%/*}
	rest=${branch#*/}
	component=${rest%%/*}
	slug=${rest#*/}

	if ! has_line "$kind" <<<"$kinds"; then
		printf 'The branch kind is `%s`, and it must be one of: %s.\n' \
			"$kind" "$(commas <<<"$kinds")"
		return 1
	fi
	if ! has_line "$component" <<<"$components"; then
		printf 'The branch component is `%s`, and this repository has: %s.\n' \
			"$component" "$(commas <<<"$components")"
		return 1
	fi
	if [ -z "$slug" ]; then
		printf 'The branch has no slug after `%s/%s/`.\n' "$kind" "$component"
		return 1
	fi
}

# component_exception <body> prints the reason given for carrying two
# components, or nothing when none is given.
component_exception() {
	sed -n 's/^[[:space:]]*Component exception:[[:space:]]*//p' <<<"$1" |
		head -1 | sed 's/[[:space:]]*$//'
}

# check_components <labels> <body> prints why the component labels are
# unacceptable and returns 1, or prints the accepted component and returns 0.
# A second component is allowed only when the body says why they cannot land
# apart, because the normal answer is a stack rather than an exception.
check_components() {
	local labels="$1" body="$2" found count reason
	found=$(values 'component: ' <<<"$labels")
	count=$(grep -c . <<<"$found" || true)

	case "$count" in
	0)
		printf 'This pull request has no `component:` label, and it needs exactly one.\n'
		return 1
		;;
	1)
		printf '%s\n' "$found"
		return 0
		;;
	2)
		reason=$(component_exception "$body")
		if [ -z "$reason" ]; then
			printf 'This pull request has two components (%s), and one concern takes one.\n' \
				"$(commas <<<"$found")"
			printf 'Build it as a stack, one layer per component, closing the issue from the top.\n'
			printf 'If they really cannot land apart, say why on a line of its own:\n'
			printf '\n    Component exception: <reason>\n'
			return 1
		fi
		printf '%s\n' "$found"
		return 0
		;;
	*)
		printf 'This pull request has %d components, and at most two are ever allowed.\n' "$count"
		return 1
		;;
	esac
}

# check_release <labels> prints why the release labels are unacceptable and
# returns 1, or prints nothing and returns 0.
check_release() {
	local found count
	found=$(values 'release: ' <<<"$1")
	count=$(grep -c . <<<"$found" || true)
	if [ "$count" -gt 1 ]; then
		printf 'This pull request has %d `release:` labels, and a merge causes one bump.\n' "$count"
		return 1
	fi
}

# check_branch_component <branch> <component-label-value> prints why they
# disagree and returns 1, or prints nothing and returns 0.
check_branch_component() {
	local branch="$1" label="$2" rest from_branch
	rest=${branch#*/}
	from_branch=${rest%%/*}
	if [ "$(tr '[:upper:]' '[:lower:]' <<<"$from_branch")" != \
		"$(tr '[:upper:]' '[:lower:]' <<<"$label")" ]; then
		printf 'The branch says the component is `%s` and the label says `%s`.\n' \
			"$from_branch" "$label"
		return 1
	fi
}

# check_issue_component <component> <issue-components> prints why the pull
# request's component is not one the issue claims and returns 1, or prints
# nothing and returns 0. An issue with no components says nothing either way.
check_issue_component() {
	local component="$1" issue="$2"
	[ -n "$issue" ] || return 0
	if ! has_line "$component" <<<"$issue"; then
		printf 'The component is `%s`, and the linked issue covers: %s.\n' \
			"$component" "$(commas <<<"$issue")"
		printf 'Either the issue is missing a component or this change belongs elsewhere.\n'
		return 1
	fi
}

# closing_ref <body> prints "closes" or "part-of" and the issue number, or
# nothing when the body carries no reference.
closing_ref() {
	local found
	found=$(grep -oiE '(closes|part of)[[:space:]]+#[0-9]+' <<<"$1" | head -1 || true)
	[ -n "$found" ] || return 0
	case "$found" in
	[Pp]*) printf 'part-of %s\n' "${found##*#}" ;;
	*) printf 'closes %s\n' "${found##*#}" ;;
	esac
}

# layers_below <stack-json> <pull-request> prints every layer under this one that
# has not merged, nearest first. GitHub keeps a merged layer in the stack, but
# its work is on the base branch, so the layer above no longer depends on it.
layers_below() {
	jq -r --argjson me "$2" '
		(.pull_requests | map(.number)) as $all
		| ($all | index($me)) as $i
		| if $i == null then empty
		  else .pull_requests[:$i] | map(select(.merged_at == null) | .number) | reverse | .[] end' <<<"$1"
}

# depends_on <issue> <other> returns 0 when the issue is blocked by the other,
# directly or through further issues, 1 when it is not, and 2 when the graph
# could not be read. The caller defines blockers_of <issue>, which prints the
# issues blocking one.
depends_on() {
	local goal="$2" queue="$1" seen=" $1 " next issue blocker found
	while [ -n "$queue" ]; do
		next=
		for issue in $queue; do
			found=$(blockers_of "$issue") || return 2
			for blocker in $found; do
				[ "$blocker" != "$goal" ] || return 0
				case "$seen" in
				*" $blocker "*) continue ;;
				esac
				seen="$seen$blocker "
				next="$next $blocker"
			done
		done
		queue=${next# }
	done
	return 1
}

# check_stack_issue <stack-json> <pull-request> <issue> prints why the issue may
# not follow that of the nearest layer below that has one and returns 1, or
# prints nothing and returns 0. The caller defines blockers_of, as above, and
# body_of <pull-request>, which prints a description.
check_stack_issue() {
	local stack="$1" pr="$2" issue="$3" layer body reference below
	for layer in $(layers_below "$stack" "$pr"); do
		if ! body=$(body_of "$layer"); then
			printf 'Reading #%s, a layer below this one, failed, so the stack could not be checked.\n' "$layer"
			return 1
		fi
		reference=$(issue_ref "$(strip_comments <<<"$body" | section '## Related issue')") || continue
		[ -n "$reference" ] || continue
		below=${reference##*#}
		[ "$below" != "$issue" ] || return 0

		depends_on "$issue" "$below"
		case $? in
		0) return 0 ;;
		2) printf 'Reading what blocks #%s failed, so the stack could not be checked.\n' "$issue" ;;
		*)
			printf 'This layer is for #%s and the one below it, #%s, is for #%s, which does not block it. ' \
				"$issue" "$layer" "$below"
			printf 'If the work does depend on it, record that: `gh issue edit %s --add-blocked-by %s`. ' \
				"$issue" "$below"
			printf 'If not, take this pull request out of the stack.\n'
			;;
		esac
		return 1
	done
}
