#!/usr/bin/env bash
# Unit tests for lib.sh. Run from anywhere: ./actions/merge/lib.test.sh
#
# The expected refusal messages are Markdown, so backticks inside single
# quotes are code spans. lib.sh is sourced by a path only valid at run time.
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

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cat >"$work/template.md" <<'MD'
<!-- Keep this pull request small and focused. -->

## Summary

<!-- One or two sentences. What does this do and why?
     This becomes the body of the squash commit. -->

The widget no longer reads its settings from the environment: each one takes
its values from the configuration file instead.

## Related issue

<!-- Use "Closes #123" to close it on merge. -->

Closes #37

## Reviewer focus

Nothing tricky.
MD

cat >"$work/review-bot.md" <<'MD'
## Summary

The summary a person wrote.

## Related issue

Part of #15

<!-- This is an auto-generated comment: summarize by coderabbit.ai -->

## Summary by CodeRabbit

- **New Features**
  - Something a review bot appended.
MD

cat >"$work/empty.md" <<'MD'
## Summary

<!-- One or two sentences. What does this do and why? -->

## Related issue

Closes #
MD

# --- the Summary section -------------------------------------------------

check 'summary: taken from the template' \
	'The widget no longer reads its settings from the environment: each one takes
its values from the configuration file instead.' \
	"$(strip_comments <"$work/template.md" | section '## Summary')"

# A review bot that appends its own "## Summary by ..." heading must not be
# mistaken for the section, which is why the heading is matched exactly.
check 'summary: a bot heading beginning "## Summary" is not it' \
	'The summary a person wrote.' \
	"$(strip_comments <"$work/review-bot.md" | section '## Summary')"

check 'summary: empty when only the guidance comment is there' '' \
	"$(strip_comments <"$work/empty.md" | section '## Summary')"

check 'summary: a heading that is absent yields nothing' '' \
	"$(strip_comments <"$work/template.md" | section '## Nonexistent')"

# --- the Related issue section -------------------------------------------

check 'issue: Closes with a number' 'Closes #37' \
	"$(issue_ref "$(strip_comments <"$work/template.md" | section '## Related issue')")"

check 'issue: Part of with a number' 'Part of #15' \
	"$(issue_ref "$(strip_comments <"$work/review-bot.md" | section '## Related issue')")"

check 'issue: an empty Closes is refused, not ignored' \
	'Related issue has a `Closes #` with no issue number.' \
	"$(issue_ref "$(strip_comments <"$work/empty.md" | section '## Related issue')")"

check 'issue: no reference at all is refused' \
	'Related issue must say `Closes #123` or `Part of #123`.' \
	"$(issue_ref 'nothing here')"

issue_ref 'Closes #12' >/dev/null
check 'issue: a good reference returns zero' 0 $?
issue_ref 'nothing' >/dev/null
check 'issue: a bad reference returns one' 1 $?

# --- one issue per pull request ------------------------------------------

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
	"$(one_issue "$(strip_comments <"$work/template.md")")"

check 'one: a second issue in the Summary is refused' \
	'The description names #37, #40, and a pull request closes exactly one issue. Split it, or mention the others without a closing keyword, such as `see #123`.' \
	"$(one_issue "$(strip_comments <"$work/template.md" | sed 's/configuration file instead/configuration file instead, which fixes #40/')")"

check 'one: two under Related issue are refused, not cut to the first' \
	'The description names #3, #5, and a pull request closes exactly one issue. Split it, or mention the others without a closing keyword, such as `see #123`.' \
	"$(one_issue $'## Related issue\n\nCloses #3\nCloses #5')"

check 'one: a guidance comment naming issues does not count' '' \
	"$(one_issue "$(strip_comments <<<$'<!-- Closes #1, fixes #2 -->\nCloses #3')")"

one_issue 'Closes #1' >/dev/null
check 'one: a single issue returns zero' 0 $?
one_issue 'Closes #1, fixes #2' >/dev/null
check 'one: two issues return one' 1 $?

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

# --- co-authors ----------------------------------------------------------

# Every commit carries both an author and a committer, equal for an ordinary
# commit. Here the second commit has been rebased, so its committer is
# somebody who did not write it, and the third was made by an app.
cat >"$work/commits.json" <<'JSON'
[
	{ "commit": { "author": { "name": "First Author", "email": "first@example.com" },
	              "committer": { "name": "First Author", "email": "first@example.com" },
	              "message": "module: the first change" },
	  "author": { "login": "first-author", "type": "User" },
	  "committer": { "login": "first-author", "type": "User" } },
	{ "commit": { "author": { "name": "Second Author", "email": "second@example.com" },
	              "committer": { "name": "The Rebaser", "email": "rebaser@example.com" },
	              "message": "module: the second change\n\nCo-authored-by: A Pairing Colleague <pair@example.com>" },
	  "author": { "login": "second-author", "type": "User" },
	  "committer": { "login": "the-rebaser", "type": "User" } },
	{ "commit": { "author": { "name": "Helpful App[bot]", "email": "app@example.com" },
	              "committer": { "name": "Helpful App[bot]", "email": "app@example.com" },
	              "message": "module: a change an app made" },
	  "author": { "login": "helpful-app[bot]", "type": "Bot" },
	  "committer": { "login": "helpful-app[bot]", "type": "Bot" } },
	{ "commit": { "author": { "name": "Second Author", "email": "second@example.com" },
	              "committer": { "name": "Second Author", "email": "second@example.com" },
	              "message": "module: the same author again" },
	  "author": { "login": "second-author", "type": "User" },
	  "committer": { "login": "second-author", "type": "User" } }
]
JSON

# Rebasing somebody's work is not co-writing it, so The Rebaser must not
# appear. The trailer must: ^ and $ anchor to the whole string in jq's regex
# engine, so an anchored pattern silently matched nothing here.
check 'coauthors: authors and trailers, in the order first seen' \
	'Co-authored-by: Second Author <second@example.com>
Co-authored-by: A Pairing Colleague <pair@example.com>' \
	"$(coauthors "$work/commits.json" first-author)"

check 'coauthors: a rebase does not make the rebaser a co-author' 0 \
	"$(coauthors "$work/commits.json" first-author | grep -c 'The Rebaser' || true)"

check 'coauthors: an app is never a co-author' 0 \
	"$(coauthors "$work/commits.json" first-author | grep -c 'Helpful App' || true)"

check 'coauthors: the pull request author is never a co-author' \
	'Co-authored-by: First Author <first@example.com>
Co-authored-by: A Pairing Colleague <pair@example.com>' \
	"$(coauthors "$work/commits.json" second-author)"

echo '[]' >"$work/none.json"
check 'coauthors: no commits means no trailers' '' \
	"$(coauthors "$work/none.json" first-author)"

# --- the whole body ------------------------------------------------------

check 'body: summary, reference and trailers' \
	'A summary.

Closes #37
Co-authored-by: A B <a@b.example>' \
	"$(commit_body 'A summary.' 'Closes #37' 'Co-authored-by: A B <a@b.example>')"

check 'body: no trailers leaves no trailing blank line' \
	'A summary.

Part of #15' \
	"$(commit_body 'A summary.' 'Part of #15' '')"

# --- stacks --------------------------------------------------------------

# pull_requests is ordered bottom first, which is the order the create endpoint
# takes them in.
two=$(
	cat <<'JSON'
{ "number": 28, "pull_requests": [
    { "number": 26, "merged_at": null },
    { "number": 27, "merged_at": null } ] }
JSON
)
bottom_merged=$(
	cat <<'JSON'
{ "number": 28, "pull_requests": [
    { "number": 26, "merged_at": "2026-11-30T14:00:16Z" },
    { "number": 27, "merged_at": null } ] }
JSON
)
three=$(
	cat <<'JSON'
{ "number": 31, "pull_requests": [
    { "number": 40, "merged_at": null },
    { "number": 41, "merged_at": null },
    { "number": 42, "merged_at": null } ] }
JSON
)

check 'stack: the bottom layer has no blockers' '' "$(stack_blockers "$two" 26)"
stack_blockers "$two" 26 >/dev/null
check 'stack: the bottom layer returns zero' 0 $?

check 'stack: the top layer is blocked by the bottom' 26 "$(stack_blockers "$two" 27)"

# Positions never renumber, so the top layer stays at position 2 after the
# bottom merges. Only merged_at says it may now go.
check 'stack: once the bottom merged, the top has no blockers' '' \
	"$(stack_blockers "$bottom_merged" 27)"

check 'stack: a middle layer is blocked only by what is below it' 40 \
	"$(stack_blockers "$three" 41)"
check 'stack: the top of three is blocked by both below' '40
41' "$(stack_blockers "$three" 42)"

stack_blockers "$two" 99 >/dev/null
check 'stack: a pull request outside the stack returns one' 1 $?

# --- the asynchronous result --------------------------------------------

check 'async: pending means keep waiting' wait "$(async_verdict pending)"
check 'async: merged means merged' merged "$(async_verdict merged)"
check 'async: failed means failed' failed "$(async_verdict failed)"

# enqueued is final for the request and is not a merge.
check 'async: enqueued is queued, never merged' queued "$(async_verdict enqueued)"
check 'async: anything else is unknown' unknown "$(async_verdict surprise)"

# --- the latest run per check name ---------------------------------------

# A commit keeps every run ever attached to it, so the gate has to pick.
runs=$(
	cat <<'JSON'
[ { "name": "lint",  "id": 1, "started_at": "2026-11-30T10:00:00Z", "status": "completed", "conclusion": "failure" },
  { "name": "lint",  "id": 2, "started_at": "2026-11-30T10:05:00Z", "status": "completed", "conclusion": "success" },
  { "name": "build", "id": 3, "started_at": "2026-11-30T10:01:00Z", "status": "completed", "conclusion": "success" } ]
JSON
)

check 'runs: one per name survives' 2 \
	"$(latest_runs "$runs" | jq 'length')"
check 'runs: the newer lint wins, so the stale failure is dropped' success \
	"$(latest_runs "$runs" | jq -r '.[] | select(.name == "lint") | .conclusion')"
check 'runs: the other name is kept' success \
	"$(latest_runs "$runs" | jq -r '.[] | select(.name == "build") | .conclusion')"

# The API does not promise an order, so the newest must win either way round.
reversed=$(jq -c 'reverse' <<<"$runs")
check 'runs: order in the response does not matter' success \
	"$(latest_runs "$reversed" | jq -r '.[] | select(.name == "lint") | .conclusion')"

# This is the case that refused a merge for good: two events in the same second,
# the first run cancelled by the second.
cancelled=$(
	cat <<'JSON'
[ { "name": "lint", "id": 1, "started_at": "2026-11-30T10:00:00Z", "status": "completed", "conclusion": "cancelled" },
  { "name": "lint", "id": 2, "started_at": "2026-11-30T10:00:00Z", "status": "completed", "conclusion": "success" } ]
JSON
)
check 'runs: a cancellation in the same second loses to the later id' success \
	"$(latest_runs "$cancelled" | jq -r '.[0].conclusion')"

# A newer run still going must keep the gate waiting, not pass on an old success.
still_going=$(
	cat <<'JSON'
[ { "name": "lint", "id": 1, "started_at": "2026-11-30T10:00:00Z", "status": "completed", "conclusion": "success" },
  { "name": "lint", "id": 2, "started_at": "2026-11-30T10:05:00Z", "status": "in_progress", "conclusion": null } ]
JSON
)
check 'runs: a newer unfinished run is the one that counts' in_progress \
	"$(latest_runs "$still_going" | jq -r '.[0].status')"

check 'runs: no runs at all yields an empty array' 0 "$(latest_runs '[]' | jq 'length')"

printf '\n%d passed, %d failed\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
