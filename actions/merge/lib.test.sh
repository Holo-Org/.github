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
	"$(issue_trailer "$(strip_comments <"$work/template.md" | section '## Related issue')")"

check 'issue: Part of with a number' 'Part of #15' \
	"$(issue_trailer "$(strip_comments <"$work/review-bot.md" | section '## Related issue')")"

check 'issue: any case of Closes closes' 'Closes #3' "$(issue_trailer 'CLOSES #3')"
check 'issue: any case of Part of does not' 'Part of #3' "$(issue_trailer 'PART OF #3')"

check 'issue: an empty Closes yields nothing' '' \
	"$(issue_trailer "$(strip_comments <"$work/empty.md" | section '## Related issue')")"

check 'issue: no issue yields nothing' '' "$(issue_trailer 'No issue: a typo')"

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

check 'body: no issue leaves only the co-authors' \
	'A summary.

Co-authored-by: A B <a@b.example>' \
	"$(commit_body 'A summary.' '' 'Co-authored-by: A B <a@b.example>')"

check 'body: no issue and no trailers is the summary alone' 'A summary.' \
	"$(commit_body 'A summary.' '' '')"

check 'body: no summary leaves no blank line above the trailers' 'Closes #37' \
	"$(commit_body '' 'Closes #37' '')"

# --- the command ---------------------------------------------------------

check 'command: /merge alone deletes the branch' delete "$(merge_option '/merge')"
check 'command: --keep keeps it' keep "$(merge_option '/merge   --keep  ')"
check 'command: only the first line counts, with or without a CR' delete \
	"$(merge_option $'/merge\r\n\nThanks, --keep it up!')"
check 'command: a mistyped option is refused' \
	'`/merge` does not know what `--kep` means. It takes `--keep`, to keep the branch, or nothing.' \
	"$(merge_option '/merge --kep')"
merge_option '/merge --keep now' >/dev/null
check 'command: anything after --keep is refused' 1 $?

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

heads=$(
	cat <<'JSON'
{ "number": 31, "pull_requests": [
    { "number": 40, "state": "open", "head": { "sha": "aaa" } },
    { "number": 41, "state": "open", "head": { "sha": "bbb" } },
    { "number": 42, "state": "closed", "head": { "sha": "ccc" } } ] }
JSON
)
check 'stack: the layer above comes with its head' '41 bbb' "$(layer_above "$heads" 40)"
check 'stack: a closed layer above does not count' '' "$(layer_above "$heads" 41)"
check 'stack: nothing is above the top' '' "$(layer_above "$heads" 42)"

# --- the link to the lint's comment --------------------------------------

comments=$(
	cat <<'JSON'
[ { "html_url": "u1", "body": "### Conventions: 2 to fix, quoted by a person" },
  { "html_url": "u2", "body": "<!-- holo-org: pull-request-lint -->\n### Conventions: 2 to fix\n\n- the title" } ]
JSON
)
check 'report: the lint comment is found by its marker' u2 "$(lint_report "$comments")"
check 'report: a clear lint has nothing to point at' '' \
	"$(lint_report '[{ "html_url": "u2", "body": "<!-- holo-org: pull-request-lint -->\n### Conventions: all clear" }]')"
check 'report: no comments means no link' '' "$(lint_report '[]')"

# --- the asynchronous result --------------------------------------------

check 'async: pending means keep waiting' wait "$(async_verdict pending)"
check 'async: merged means merged' merged "$(async_verdict merged)"
check 'async: failed means failed' failed "$(async_verdict failed)"

# enqueued is final for the request and is not a merge.
check 'async: enqueued is queued, never merged' queued "$(async_verdict enqueued)"
check 'async: anything else is unknown' unknown "$(async_verdict surprise)"

printf '\n%d passed, %d failed\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
