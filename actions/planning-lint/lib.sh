#!/usr/bin/env bash
# Pure checks on the state of a repository's planning. Nothing here touches the
# network, so lib.test.sh can exercise all of it.
#
# Dates are ISO, so a string comparison is a date comparison.
#
# Messages are Markdown, written into the job summary, so backticks inside
# single quotes are code spans.
# shellcheck disable=SC2016

# milestone_kind <title> <kinds> prints the kind a milestone title declares, or
# nothing when it declares none. The kinds are newline-delimited.
milestone_kind() {
	local title="$1" kind
	while IFS= read -r kind; do
		[ -n "$kind" ] || continue
		case "$title" in
		"$kind: "*)
			printf '%s\n' "$kind"
			return 0
			;;
		esac
	done <<<"$2"
}

# milestone_verdict <kind> <due> <today> <open> prints one line per thing to say
# about a milestone, and nothing when it is healthy:
#
#   close                 its last issue has closed
#   error <why>           an overdue defence, whose date cannot move
#   warning <why>         an overdue release, or an overdue milestone of no kind
#
# A milestone with no due date cannot be overdue, and an empty one is not
# reported as late: closing it is the whole answer.
milestone_verdict() {
	local kind="$1" due="$2" today="$3" open="${4:-0}"

	if [ "$open" -eq 0 ]; then
		printf 'close\n'
		return 0
	fi
	[ -n "$due" ] || return 0
	[ "$due" \< "$today" ] || return 0

	case "$kind" in
	Defence) printf 'error a defence date cannot move, so cut scope\n' ;;
	Release) printf 'warning a release date may move, or cut scope\n' ;;
	*) printf 'warning overdue, and its title declares no kind\n' ;;
	esac
}

# late_target <target> <due> returns 0 when an issue's target date falls after
# its milestone's due date, which is a contradiction: the interim date it sets
# itself is later than the deadline it is working towards.
late_target() {
	[ -n "$1" ] && [ -n "$2" ] && [ "$1" \> "$2" ]
}

# bad_parent <parent-level> <child-level> <table> prints why the pair is not a
# legal parent and child and returns 1, or prints nothing and returns 0. The
# table is lines of "<level><tab><comma-separated children>", read from
# planning/conventions.yml.
#
# A level the table does not mention is not judged: an unknown level is the
# vocabulary's problem, not this pair's.
bad_parent() {
	local parent="$1" child="$2" level allowed
	while IFS=$'\t' read -r level allowed; do
		[ "$level" = "$parent" ] || continue
		if [ -z "$allowed" ]; then
			printf '`%s` is a leaf, so nothing hangs below it.\n' "$parent"
			return 1
		fi
		case ",$allowed," in
		*",$child,"*) return 0 ;;
		esac
		printf '`%s` may hold %s, and `%s` is not one of them.\n' \
			"$parent" "${allowed//,/, }" "$child"
		return 1
	done <<<"$3"
	return 0
}
