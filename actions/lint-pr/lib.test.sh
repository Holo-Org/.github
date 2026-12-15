#!/usr/bin/env bash
# Unit tests for lib.sh. Run from anywhere: ./actions/lint-pr/lib.test.sh
#
# The expected failure messages are Markdown, so backticks inside single quotes
# are code spans. lib.sh is sourced by a path only valid at run time.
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

kinds=$(printf 'feat\nfix\ndocs\nci')
components=$(printf 'engine\nserver\nsetup\nuncategorized')

# --- the branch ----------------------------------------------------------

check_branch 'feat/engine/add-the-thing' "$kinds" "$components" >/dev/null
check 'branch: a good name returns zero' 0 $?

check 'branch: a good name says nothing' '' \
	"$(check_branch 'feat/engine/add-the-thing' "$kinds" "$components")"

# A slug may carry slashes of its own; only the first two segments are read.
check 'branch: a slug may contain slashes' '' \
	"$(check_branch 'fix/server/handle/the/edge/case' "$kinds" "$components")"

check 'branch: two segments is refused' \
	'The branch is `feat/engine`, and a branch must read `<kind>/<component>/<slug>`.' \
	"$(check_branch 'feat/engine' "$kinds" "$components")"

check 'branch: no segments is refused' \
	'The branch is `mybranch`, and a branch must read `<kind>/<component>/<slug>`.' \
	"$(check_branch 'mybranch' "$kinds" "$components")"

check 'branch: an unknown kind is refused, and the kinds are listed' \
	'The branch kind is `feature`, and it must be one of: feat, fix, docs, ci.' \
	"$(check_branch 'feature/engine/thing' "$kinds" "$components")"

check 'branch: an unknown component is refused, and the components are listed' \
	'The branch component is `client`, and this repository has: engine, server, setup, uncategorized.' \
	"$(check_branch 'feat/client/thing' "$kinds" "$components")"

check 'branch: an empty slug is refused' \
	'The branch has no slug after `feat/engine/`.' \
	"$(check_branch 'feat/engine/' "$kinds" "$components")"

# A kind that is only a prefix of a legal one must not pass on the strength of it.
check 'branch: a kind matching only as a prefix is refused' \
	'The branch kind is `fea`, and it must be one of: feat, fix, docs, ci.' \
	"$(check_branch 'fea/engine/thing' "$kinds" "$components")"

# --- the component exception ---------------------------------------------

check 'exception: read from its own line' 'the migration and its caller land together' \
	"$(component_exception 'Some text.

Component exception: the migration and its caller land together

More text.')"

check 'exception: trailing whitespace is dropped' 'a reason' \
	"$(component_exception 'Component exception: a reason   ')"

check 'exception: absent yields nothing' '' \
	"$(component_exception 'No exception here.')"

# --- the component labels ------------------------------------------------

one=$(printf 'component: Engine\nrelease: patch')
two=$(printf 'component: Engine\ncomponent: Server')
three=$(printf 'component: Engine\ncomponent: Server\ncomponent: Setup')
none=$(printf 'release: patch\nacting: human')

check 'components: exactly one is accepted and printed' 'Engine' \
	"$(check_components "$one" 'A body.')"

check_components "$one" 'A body.' >/dev/null
check 'components: exactly one returns zero' 0 $?

check 'components: none is refused' \
	'This pull request has no `component:` label, and it needs exactly one.' \
	"$(check_components "$none" 'A body.')"

# The stack is the normal answer, so it is named before the exception is.
check 'components: two without a reason is refused, and the stack comes first' \
	'This pull request has two components (Engine, Server), and one concern takes one.
Build it as a stack, one layer per component, closing the issue from the top.
If they really cannot land apart, say why on a line of its own:

    Component exception: <reason>' \
	"$(check_components "$two" 'A body with no exception.')"

check 'components: two with a reason is accepted' \
	'Engine
Server' \
	"$(check_components "$two" 'Component exception: they cannot land apart.')"

check 'components: three is refused even with a reason' \
	'This pull request has 3 components, and at most two are ever allowed.' \
	"$(check_components "$three" 'Component exception: they cannot land apart.')"

# A label that merely contains the prefix is not a component.
check 'components: the prefix must start the label' \
	'This pull request has no `component:` label, and it needs exactly one.' \
	"$(check_components 'note: see component: Engine for context' 'A body.')"

# --- the release labels --------------------------------------------------

check 'release: none says nothing' '' "$(check_release "$none")"
check 'release: one says nothing' '' "$(check_release "$one")"
check 'release: two is refused' \
	'This pull request has 2 `release:` labels, and a merge causes one bump.' \
	"$(check_release "$(printf 'release: minor\nrelease: patch')")"

# --- the branch against the label ----------------------------------------

check 'agreement: the label matches the branch, ignoring case' '' \
	"$(check_branch_component 'feat/engine/thing' 'Engine')"

check 'agreement: a mismatch is refused' \
	'The branch says the component is `engine` and the label says `Server`.' \
	"$(check_branch_component 'feat/engine/thing' 'Server')"

# --- the component against the linked issue ------------------------------

issue=$(printf 'Engine\nServer')

check 'issue: a component the issue covers says nothing' '' \
	"$(check_issue_component 'Engine' "$issue")"

check 'issue: an issue with no components says nothing either way' '' \
	"$(check_issue_component 'Engine' '')"

check 'issue: a component the issue does not cover is refused' \
	'The component is `Setup`, and the linked issue covers: Engine, Server.
Either the issue is missing a component or this change belongs elsewhere.' \
	"$(check_issue_component 'Setup' "$issue")"

# --- the closing reference -----------------------------------------------

check 'ref: Closes' 'closes 37' "$(closing_ref 'Closes #37')"
check 'ref: Part of' 'part-of 15' "$(closing_ref 'Part of #15')"
check 'ref: case does not matter' 'closes 9' "$(closing_ref 'closes #9')"
check 'ref: nor when it is all capitals' 'closes 9' "$(closing_ref 'CLOSES #9')"
check 'ref: none yields nothing' '' "$(closing_ref 'no reference here')"
check 'ref: an empty Closes yields nothing' '' "$(closing_ref 'Closes #')"

# --- the chain of issues in a stack --------------------------------------

# Issue 3 is blocked by 2, and 2 by 1. 5 and 6 block each other. Reading 9 fails.
# shellcheck disable=SC2329
blockers_of() {
	case "$1" in
	3) echo 2 ;;
	2) echo 1 ;;
	5) echo 6 ;;
	6) echo 5 ;;
	9) return 1 ;;
	esac
}
# shellcheck disable=SC2329
body_of() {
	case "$1" in
	40) printf '## Related issue\n\n%s\n' "$bottom" ;;
	41) printf '## Related issue\n\n%s\n' "$middle" ;;
	*) return 1 ;;
	esac
}
stack='{ "pull_requests": [ { "number": 40, "merged_at": "2026-11-30T14:00:16Z" },
	{ "number": 41 }, { "number": 42 } ] }'

check 'below: a merged layer is left out' '41' "$(layers_below "$stack" 42)"
check 'below: nothing is below the bottom' '' "$(layers_below "$stack" 40)"
check 'below: nothing is below a layer whose lower ones all merged' '' "$(layers_below "$stack" 41)"
check 'below: nearest first' '42
41
40' "$(layers_below '{ "pull_requests": [ { "number": 40 }, { "number": 41 },
	{ "number": 42 }, { "number": 43 } ] }' 43)"

depends_on 3 2
check 'depends: directly' 0 $?
depends_on 3 1
check 'depends: through another issue' 0 $?
depends_on 1 3
check 'depends: not the other way round' 1 $?
depends_on 5 1
check 'depends: a cycle ends' 1 $?
depends_on 9 1
check 'depends: a graph that cannot be read is neither' 2 $?

bottom='Closes #1' middle='Closes #2'
check 'chain: each issue blocked by the one below passes' '' "$(check_stack_issue "$stack" 42 3)"
check 'chain: the bottom layer has nothing to follow' '' "$(check_stack_issue "$stack" 40 7)"
check 'chain: a layer above a merged one is not bound to its issue' '' "$(check_stack_issue "$stack" 41 7)"

middle='No issue: a typo'
check 'chain: a layer with no issue is passed over' '' "$(check_stack_issue "$stack" 42 2)"

middle='Part of #2'
check 'chain: layers for the same issue pass' '' "$(check_stack_issue "$stack" 42 2)"
check 'chain: an unrelated issue is refused' \
	'This layer is for #7 and the one below it, #41, is for #2, which does not block it. If the work does depend on it, record that: `gh issue edit 7 --add-blocked-by 2`. If not, take this pull request out of the stack.' \
	"$(check_stack_issue "$stack" 42 7)"
check_stack_issue "$stack" 42 7 >/dev/null
check 'chain: an unrelated issue returns one' 1 $?
check 'chain: a graph that cannot be read is refused' \
	'Reading what blocks #9 failed, so the stack could not be checked.' \
	"$(check_stack_issue "$stack" 42 9)"

# --- one-line lists ------------------------------------------------------

check 'commas: a list becomes one line' 'a, b, c' "$(commas <<<"$(printf 'a\nb\nc')")"
check 'commas: one item has no comma' 'a' "$(commas <<<'a')"

# --- the title -----------------------------------------------------------

# The convention's limit is 85 columns on the commit title, so the pull
# request number is part of the measurement. A flat 77-column rule on the
# title alone would reject this one, whose commit title is only 84.
long='module: a subject of precisely seventy-eight characters, counted with the area'
check 'fixture: that title really is 78 characters' 78 "${#long}"

check 'title: 78 characters is fine with a two-digit number' \
	"$long (#53)" \
	"$(check_title "$long" 53)"

check 'title: the same title is one too long with a four-digit number' \
	'The commit title would be 86 columns and the limit is 85, so the title is 1 too long.' \
	"$(check_title "$long" 1234)"

check 'title: a double space is refused' 'The title contains a double space.' \
	"$(check_title 'module: double  space' 1)"
check 'title: a capitalised area is refused' \
	'The title must read `<area>: <subject>`, with a lowercase area and a lowercase verb.' \
	"$(check_title 'Module: lowercase subject' 1)"
check 'title: a capitalised subject is refused' \
	'The title must read `<area>: <subject>`, with a lowercase area and a lowercase verb.' \
	"$(check_title 'module: Capitalised' 1)"
check 'title: a missing space after the colon is refused' \
	'The title must read `<area>: <subject>`, with a lowercase area and a lowercase verb.' \
	"$(check_title 'module:nospace' 1)"
check 'title: a trailing full stop is refused' 'The title must end in a letter or a digit.' \
	"$(check_title 'module: trailing period.' 1)"
check 'title: a slash in the area is allowed' 'build/tool: set up the project (#7)' \
	"$(check_title 'build/tool: set up the project' 7)"

check_title 'module: do the thing' 1 >/dev/null
check 'title: a good title returns zero' 0 $?
check_title 'bad' 1 >/dev/null
check 'title: a bad title returns one' 1 $?

# --- the Related issue section -------------------------------------------

check 'issue: a reference is printed as the merge command writes it' 'Closes #37' \
	"$(issue_ref 'closes #37')"
check 'issue: an empty Closes is refused, not ignored' \
	'Related issue has a `Closes #` with no issue number.' \
	"$(issue_ref 'Closes #')"
check 'issue: no reference at all is refused' \
	'Related issue must say `Closes #123`, `Part of #123`, or `No issue: <reason>`.' \
	"$(issue_ref 'nothing here')"

issue_ref 'Closes #12' >/dev/null
check 'issue: a good reference returns zero' 0 $?
issue_ref 'nothing' >/dev/null
check 'issue: a bad reference returns one' 1 $?

issue_ref 'No issue: a typo in the README' >/dev/null
check 'no issue: a reason is accepted' 0 $?
check 'no issue: there is no trailer' '' "$(issue_ref 'No issue: a typo in the README')"
check 'no issue: the reason is printed, trimmed and whatever the case' 'a typo: one word' \
	"$(no_issue_reason '  no Issue :  a typo: one word  ')"
check 'no issue: without a reason is refused' \
	'Related issue says `No issue` without a reason. Write `No issue: <why none is needed>`.' \
	"$(issue_ref 'No issue:')"
check 'no issue: the bare words are refused the same way' \
	'Related issue says `No issue` without a reason. Write `No issue: <why none is needed>`.' \
	"$(issue_ref 'No issue')"
check 'no issue: prose beginning with the words is not the marker' \
	'Related issue must say `Closes #123`, `Part of #123`, or `No issue: <reason>`.' \
	"$(issue_ref 'No issue covers this.')"
check 'no issue: a leftover empty Closes is refused' \
	'Related issue has a `Closes #` with no issue number.' \
	"$(issue_ref $'Closes #\nNo issue: a typo')"

# --- at most one issue per pull request ----------------------------------

check 'refs: every closing keyword GitHub reads, colons and case included' \
	'#1
#2
#3
#4
#5
#6
#7
#8
#9' \
	"$(issue_refs 'close #1, closes #2, Closed #3, fix #4, FIXES #5, fixed: #6,
resolve #7, Resolves:#8 and part of #9')"

check 'refs: another repository is its own issue' 'holo-org/area#12' \
	"$(issue_refs 'Fixes Holo-Org/Area#12')"

check 'refs: the same issue twice is one' '#37' \
	"$(issue_refs 'Closes #37, as the summary says: closes #37')"

check 'refs: a bare mention and a word ending in a keyword are not references' '' \
	"$(issue_refs 'See #14, which prefixes #15 and enclosed #16.')"

check 'one: a single issue passes' '' \
	"$(one_issue $'## Summary\n\nWhy.\n\n## Related issue\n\nCloses #37')"

check 'one: a second issue in the Summary is refused' \
	'The description names #37, #40, and a pull request closes at most one issue. Split it, or mention the others without a closing keyword, such as `see #123`.' \
	"$(one_issue $'## Summary\n\nFixes #40.\n\n## Related issue\n\nCloses #37')"

check 'one: two under Related issue are refused, not cut to the first' \
	'The description names #3, #5, and a pull request closes at most one issue. Split it, or mention the others without a closing keyword, such as `see #123`.' \
	"$(one_issue $'## Related issue\n\nCloses #3\nCloses #5')"

check 'one: a guidance comment naming issues does not count' '' \
	"$(one_issue "$(strip_comments <<<$'<!-- Closes #1, fixes #2 -->\nCloses #3')")"

check 'one: no issue, and another mentioned plainly, passes' '' \
	"$(one_issue $'## Summary\n\nFollows see #4.\n\n## Related issue\n\nNo issue: a typo')"
check 'one: no issue, and a keyword in the Summary, is refused' \
	'Related issue says there is none, and the description names #4. Keep the one that is true, or mention the issue as `see #4`.' \
	"$(one_issue $'## Summary\n\nFixes #4.\n\n## Related issue\n\nNo issue: a typo')"

one_issue 'Closes #1' >/dev/null
check 'one: a single issue returns zero' 0 $?
one_issue 'Closes #1, fixes #2' >/dev/null
check 'one: two issues return one' 1 $?

printf '\n%d passed, %d failed\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
