#!/usr/bin/env bash
# Unit tests for lib.sh. Run from anywhere: ./actions/planning-lint/lib.test.sh
# shellcheck disable=SC1091,SC2016
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1
. ./lib.sh

passed=0
failed=0

check() {
	local what="$1" want="$2" got="$3"
	if [ "$want" = "$got" ]; then
		passed=$((passed + 1))
	else
		failed=$((failed + 1))
		printf '✗ %s\n  want: %s\n  got:  %s\n' "$what" "$(printf '%q' "$want")" "$(printf '%q' "$got")"
	fi
}

kinds=$(printf 'Defence\nRelease')
table=$(printf 'Initiative\tEpic\nEpic\tFeature,Story\nFeature\t\nStory\tTask\nTask\t')

# --- the kind a milestone title declares ---------------------------------

check 'kind: a defence' Defence "$(milestone_kind 'Defence: Part 2' "$kinds")"
check 'kind: a release' Release "$(milestone_kind 'Release: v2.0' "$kinds")"
check 'kind: no prefix yields nothing' '' "$(milestone_kind 'Part 2' "$kinds")"

# The colon and space are part of the prefix, so a title merely starting with
# the word does not count.
check 'kind: the word alone is not a prefix' '' "$(milestone_kind 'Defence rehearsal' "$kinds")"
check 'kind: the prefix must start the title' '' "$(milestone_kind 'Re: Defence: Part 2' "$kinds")"

# --- what to say about a milestone ---------------------------------------

check 'milestone: an emptied one should close' close \
	"$(milestone_verdict Defence 2026-10-01 2026-11-30 0)"

# An empty milestone is not also reported as late: closing it is the answer.
check 'milestone: an emptied overdue one is only closed' close \
	"$(milestone_verdict Defence 2026-01-01 2026-11-30 0)"

check 'milestone: an overdue defence is an error' \
	'error a defence date cannot move, so cut scope' \
	"$(milestone_verdict Defence 2026-11-08 2026-11-30 8)"

check 'milestone: an overdue release is a warning' \
	'warning a release date may move, or cut scope' \
	"$(milestone_verdict Release 2026-11-08 2026-11-30 3)"

check 'milestone: an overdue one of no kind is a warning' \
	'warning overdue, and its title declares no kind' \
	"$(milestone_verdict '' 2026-11-08 2026-11-30 3)"

check 'milestone: due today is not overdue' '' \
	"$(milestone_verdict Defence 2026-11-30 2026-11-30 4)"
check 'milestone: due tomorrow is not overdue' '' \
	"$(milestone_verdict Defence 2026-12-01 2026-11-30 4)"
check 'milestone: no due date cannot be overdue' '' \
	"$(milestone_verdict Defence '' 2026-11-30 4)"

# A year boundary is where a non-ISO comparison would go wrong.
check 'milestone: a date in a past year is overdue' \
	'error a defence date cannot move, so cut scope' \
	"$(milestone_verdict Defence 2025-12-31 2026-01-01 2)"

# --- an issue targeted after its milestone -------------------------------

late_target 2026-12-01 2026-11-08 && r=yes || r=no
check 'target: after the due date is a contradiction' yes "$r"
late_target 2026-11-01 2026-11-08 && r=yes || r=no
check 'target: before the due date is fine' no "$r"
late_target 2026-11-08 2026-11-08 && r=yes || r=no
check 'target: the same day is fine' no "$r"
late_target '' 2026-11-08 && r=yes || r=no
check 'target: no target date says nothing' no "$r"
late_target 2026-12-01 '' && r=yes || r=no
check 'target: no due date says nothing' no "$r"

# --- the sub-issue graph against the hierarchy ---------------------------

check 'graph: an epic under an initiative is fine' '' \
	"$(bad_parent Initiative Epic "$table")"
check 'graph: a story under an epic is fine' '' \
	"$(bad_parent Epic Story "$table")"
check 'graph: a feature under an epic is fine' '' \
	"$(bad_parent Epic Feature "$table")"
check 'graph: a task under a story is fine' '' \
	"$(bad_parent Story Task "$table")"

bad_parent Story Task "$table" >/dev/null && r=0 || r=1
check 'graph: a legal pair returns zero' 0 "$r"

check 'graph: an epic under a task is refused, because a task is a leaf' \
	'`Task` is a leaf, so nothing hangs below it.' \
	"$(bad_parent Task Epic "$table")"

check 'graph: a feature is a leaf too' \
	'`Feature` is a leaf, so nothing hangs below it.' \
	"$(bad_parent Feature Task "$table")"

check 'graph: a task under an epic is refused, and the legal ones are named' \
	'`Epic` may hold Feature, Story, and `Task` is not one of them.' \
	"$(bad_parent Epic Task "$table")"

check 'graph: an epic under an epic is refused' \
	'`Epic` may hold Feature, Story, and `Epic` is not one of them.' \
	"$(bad_parent Epic Epic "$table")"

bad_parent Epic Task "$table" >/dev/null && r=0 || r=1
check 'graph: an illegal pair returns one' 1 "$r"

# A level the table does not mention is the vocabulary's problem, not the pair's.
check 'graph: an unknown parent is not judged' '' \
	"$(bad_parent Saga Epic "$table")"

printf '\n%d passed, %d failed\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
