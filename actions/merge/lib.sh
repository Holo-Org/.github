#!/usr/bin/env bash
# Pure helpers for composing a squash commit from a pull request. Nothing here
# touches the network, so lib.test.sh can exercise all of it.
#
# Refusal messages are Markdown, posted as a pull request comment, so the
# backticks in them are code spans rather than command substitution.
# shellcheck disable=SC2016

# Removes HTML comments, including ones spanning several lines, so the
# guidance inside the pull request template is never read as prose.
strip_comments() {
	awk '
		{
			line = $0
			out = ""
			while (1) {
				if (incomment) {
					i = index(line, "-->")
					if (i == 0) {
						line = ""
						break
					}
					incomment = 0
					line = substr(line, i + 3)
					continue
				}
				i = index(line, "<!--")
				if (i == 0) {
					out = out line
					break
				}
				out = out substr(line, 1, i - 1)
				line = substr(line, i + 4)
				incomment = 1
			}
			if (!incomment || out != "") print out
		}
	'
}

# Drops leading and trailing blank lines.
trim_blank() {
	awk '
		{ lines[NR] = $0 }
		END {
			first = 1
			last = NR
			while (first <= NR && lines[first] ~ /^[[:space:]]*$/) first++
			while (last >= first && lines[last] ~ /^[[:space:]]*$/) last--
			for (i = first; i <= last; i++) print lines[i]
		}
	'
}

# section <heading> reads a comment-free body on stdin and prints that
# heading's lines, stopping at the next heading. The heading must match
# exactly, so "## Summary" never picks up "## Summary by CodeRabbit".
section() {
	awk -v want="$1" '
		/^#/ {
			inside = ($0 == want)
			next
		}
		inside { print }
	' | trim_blank
}

# issue_trailer <related-issue-section> prints the canonical `Closes #123` or
# `Part of #123`, or nothing when the section has neither.
issue_trailer() {
	local found
	found=$(grep -oiE '(closes|part of)[[:space:]]+#[0-9]+' <<<"$1" | head -1 || true)
	[ -n "$found" ] || return 0
	case "$found" in
	[Cc]loses*) printf 'Closes #%s\n' "${found##*#}" ;;
	*) printf 'Part of #%s\n' "${found##*#}" ;;
	esac
}

# coauthors <commits-json> <pull-request-author> prints one Co-authored-by
# trailer per other person who wrote part of the branch, in the order first
# seen.
#
# Only commit authors and Co-authored-by trailers count. Committers do not:
# rebasing a branch onto its base makes the rebaser the committer of every
# commit on it, and rebasing somebody's work is not co-writing it.
#
# Apps are dropped, by the linked account's type or a login ending in [bot],
# and so is the pull request author, who is the squash commit's own author.
coauthors() {
	jq -r --arg me "$2" '
		def trailers:
			.commit.message
			| split("\n")
			| map(select(test("^[ \t]*co-authored-by[ \t]*:"; "i")))
			| map(capture("co-authored-by[ \t]*:[ \t]*(?<name>[^<]+)<(?<email>[^>]+)>"; "i"))
			| map({
					name: (.name | sub("[ \t]+$"; "")),
					email: (.email | gsub("^[ \t]+|[ \t]+$"; "")),
					login: "",
					type: "User"
				})
			| .[];

		[ .[]
			| ( { name: .commit.author.name, email: .commit.author.email,
						login: (.author.login // ""), type: (.author.type // "User") },
					trailers )
		]
		| map(select(.name != null and .email != null and .name != "" and .email != ""))
		| map(select(.type != "Bot"))
		| map(select(.login | endswith("[bot]") | not))
		| map(select(.login != $me))
		| reduce .[] as $p ({ seen: {}, out: [] };
				($p.email | ascii_downcase) as $k
				| if .seen[$k] then .
					else { seen: (.seen + { ($k): true }), out: (.out + [$p]) }
					end)
		| .out
		| map("Co-authored-by: \(.name) <\(.email)>")
		| .[]
	' "$1"
}

# lint_report <comments-json> prints the link to the pull request lint's comment
# when it lists something to fix, or nothing. lint-pr.sh writes both the marker
# and the heading this looks for.
lint_report() {
	jq -r '
		map(select(.body | startswith("<!-- holo-org: pull-request-lint -->")))
		| map(select(.body | test("### Conventions: [0-9]+ to fix")))
		| .[0].html_url // ""' <<<"$1"
}

# stack_blockers <stack-json> <pull-request> prints the number of every layer
# below this one that has not merged, lowest first, and returns 1 when the pull
# request is not in the stack at all. Nothing printed means this is the lowest
# unmerged layer, which may be merged on its own.
#
# The test is on merged_at and not on position, because positions do not
# renumber when a layer lands: the second layer of a two-layer stack stays at
# position 2 with the merged one still listed. Measured; see automation-bot.md.
stack_blockers() {
	local idx
	idx=$(jq -r --argjson me "$2" '.pull_requests | map(.number) | index($me) // "null"' <<<"$1")
	if [ "$idx" = null ]; then
		return 1
	fi
	jq -r --argjson i "$idx" '
		.pull_requests[:$i] | map(select(.merged_at == null) | .number) | .[]' <<<"$1"
}

# async_verdict <status> prints what the asynchronous merge result means:
# wait, merged, queued, failed, or unknown.
#
# enqueued is final for the request and is not a merge: the queue can still
# eject the pull request, so it is reported as queued and never as merged.
async_verdict() {
	case "$1" in
	pending) printf 'wait\n' ;;
	merged) printf 'merged\n' ;;
	enqueued) printf 'queued\n' ;;
	failed) printf 'failed\n' ;;
	*) printf 'unknown\n' ;;
	esac
}

# layer_above <stack-json> <pull-request> prints the number and head commit of
# the open layer directly on top of this one, or nothing when there is none.
layer_above() {
	jq -r --argjson me "$2" '
		(.pull_requests | map(.number) | index($me)) as $i
		| if $i == null then empty else .pull_requests[$i + 1] // empty end
		| select(.state == "open") | "\(.number) \(.head.sha)"' <<<"$1"
}

# merge_option <comment> prints what the comment's first line asks to do with
# the merged branch, delete or keep, or prints why it is not understood and
# returns 1.
merge_option() {
	local rest
	rest=$(tr -d '\r' <<<"$1" | head -1 | awk '{ $1 = ""; sub(/^ /, ""); print }')
	case "$rest" in
	'') printf 'delete\n' ;;
	--keep) printf 'keep\n' ;;
	*)
		printf '`/merge` does not know what `%s` means. It takes `--keep`, to keep the branch, or nothing.\n' \
			"$(tr -d '`' <<<"$rest")"
		return 1
		;;
	esac
}

# commit_body <summary> <issue-trailer> <coauthor-trailers> prints the body.
commit_body() {
	local trailers
	trailers=$(printf '%s\n%s\n' "$2" "$3" | grep -v '^$' || true)
	printf '%s\n\n%s\n' "$1" "$trailers" | trim_blank
}
