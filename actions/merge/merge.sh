#!/usr/bin/env bash
# Squash-merges a pull request, composing the commit from the pull request
# itself. Everything it decides is in lib.sh; this file does the talking to
# GitHub.
#
# A refusal is a successful run: the script explains itself on the pull
# request and exits zero. A non-zero exit means the script itself broke.
#
# Refusal messages are Markdown, so backticks in single quotes are code spans.
# shellcheck disable=SC1091,SC2016
set -uo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# GH_TOKEN, GH_REPO, PR, COMMENT_ID, COMMENT_BODY and ACTOR all come from
# action.yml, which is the only caller. set -u reports a missing one rather
# than letting a default paper over it.

react() {
	[ -n "$COMMENT_ID" ] || return 0
	gh api --silent -X POST \
		"repos/$GH_REPO/issues/comments/$COMMENT_ID/reactions" \
		-f content="$1" || true
}

refuse() {
	printf 'refused: %s\n' "$1"
	react "-1"
	gh api --silent -X POST "repos/$GH_REPO/issues/$PR/comments" -f body="$1"
	exit 0
}

# refused_by_github <message> passes on why GitHub would not merge, with a link
# to the pull request lint's comment when it has something to fix.
refused_by_github() {
	local report
	report=$(lint_report "$(gh api --paginate "repos/$GH_REPO/issues/$PR/comments" --jq '.[]' |
		jq -s '.')")
	refuse "GitHub refused the merge.

\`\`\`
$1
\`\`\`${report:+

The pull request lint says what to fix in [its comment]($report).}"
}

# kept <reason> says on the pull request why the merged branch is still there.
kept() {
	printf 'branch kept: %s\n' "$1"
	gh api --silent -X POST "repos/$GH_REPO/issues/$PR/comments" \
		-f body="Merged. The branch \`$branch\` is still there: $1" || true
}

# open_with <base|head> <branch> prints the other open pull requests whose base
# or head is the branch, as "#1, #2".
open_with() {
	local value="$2"
	[ "$1" = base ] || value="${GH_REPO%%/*}:$2"
	gh api --paginate -X GET "repos/$GH_REPO/pulls" -f state=open -f "$1=$value" \
		--jq ".[] | select(.number != $PR) | \"#\(.number)\"" |
		paste -sd ',' - | sed 's/,/, /g'
}

# delete_branch deletes the branch that was just merged, or says why it keeps
# it. The merge has landed by now, so nothing here may fail the run.
delete_branch() {
	local ref above above_head now rebased=no users tip out

	[ "$option" = delete ] || return 0
	[ "$(jq -r '.head.repo.full_name // ""' <<<"$pr")" = "$GH_REPO" ] || return 0
	[ "$branch" != "$(jq -r '.base.repo.default_branch' <<<"$pr")" ] || return 0

	# GitHub rebases the layer above from the old commits a few seconds after
	# the merge. A head that never moves means that rebase did not go through.
	read -r above above_head <<<"$([ -z "$stack" ] || layer_above "$members" "$PR")"
	if [ -n "$above" ]; then
		for _ in $(seq 1 30); do
			if now=$(gh api "repos/$GH_REPO/pulls/$above" --jq '.head.sha') &&
				[ "$now" != "$above_head" ]; then
				rebased=yes
				break
			fi
			sleep 4
		done
		if [ "$rebased" = no ]; then
			kept "GitHub has not rebased #$above, the next layer, off it. Rebase that layer, then delete the branch."
			return 0
		fi
	fi

	if ! users=$(open_with base "$branch"); then
		kept "reading which pull requests are based on it failed."
		return 0
	fi
	if [ -n "$users" ]; then
		kept "it is the base of $users. Rebase onto \`$(jq -r '.base.ref' <<<"$pr")\`, then delete the branch."
		return 0
	fi
	if ! users=$(open_with head "$branch") || [ -n "$users" ]; then
		kept "another open pull request may still merge it${users:+: $users}."
		return 0
	fi

	ref=$(jq -rn --arg b "$branch" '$b | split("/") | map(@uri) | join("/")')
	if ! tip=$(gh api "repos/$GH_REPO/git/ref/heads/$ref" --jq '.object.sha'); then
		printf 'the branch %s is already gone\n' "$branch"
		return 0
	fi
	if [ "$tip" != "$head" ]; then
		kept "it has moved since the merge, so it may hold work that has not landed."
		return 0
	fi
	if ! out=$(gh api -X DELETE "repos/$GH_REPO/git/refs/heads/$ref" 2>&1); then
		printf '%s\n' "$out"
		kept "GitHub refused to delete it."
		return 0
	fi
	printf 'deleted the branch %s\n' "$branch"
}

# A comment has to say /merge, and "/merged" does not. Without a body there is
# no way to tell, so nothing is assumed and nothing is acknowledged: the
# manual path has no comment to react to anyway.
if [ -n "$COMMENT_ID" ]; then
	word=$(printf '%s' "$COMMENT_BODY" | tr -d '\r' | head -1 | awk '{ print $1 }')
	if [ "$word" != /merge ]; then
		printf 'the comment begins with "%s", not /merge; nothing to do\n' "$word"
		exit 0
	fi
	react eyes
fi

# author_association would answer a different question: it reports membership,
# not whether this person may push. An unknown or absent actor fails the
# request and lands on "none", so the check cannot be skipped into.
permission=$(gh api "repos/$GH_REPO/collaborators/$ACTOR/permission" \
	--jq '.permission' 2>/dev/null || echo none)
case "$permission" in
admin | write | maintain) ;;
*) refuse "\`/merge\` is for people with write access, and yours is \`$permission\`." ;;
esac

option=delete
if [ -n "$COMMENT_ID" ]; then
	option=$(merge_option "$COMMENT_BODY") || refuse "$option"
fi

pr=$(gh api "repos/$GH_REPO/pulls/$PR") || exit 1
branch=$(jq -r '.head.ref' <<<"$pr")

state=$(jq -r '.state' <<<"$pr")
[ "$state" = open ] || refuse "This pull request is $state."

# A stack member merges on its own, but only once every layer below it has,
# because a call on a higher layer lands all the unmerged ones under it and the
# composed message belongs to just one of them. Measured; see
# docs/automation-bot.md.
stack=$(jq -r '.stack.number // ""' <<<"$pr")
if [ -n "$stack" ]; then
	members=$(gh api "repos/$GH_REPO/stacks/$stack") || exit 1
	if ! blockers=$(stack_blockers "$members" "$PR"); then
		refuse "This pull request says it is in stack #$stack, and that stack does not
list it. Nothing here can tell which layers come below it, so the merge is
refused rather than guessed at."
	fi
	if [ -n "$blockers" ]; then
		count=$(grep -c . <<<"$blockers")
		[ "$count" = 1 ] && plural=layer || plural=layers
		refuse "This is not the lowest unmerged layer of stack #$stack. Merging it would
land the $count $plural below it as well, all carrying this commit's message.
Merge #$(head -1 <<<"$blockers") first."
	fi
fi

head=$(jq -r '.head.sha' <<<"$pr")
author=$(jq -r '.user.login' <<<"$pr")
title="$(jq -r '.title' <<<"$pr") (#$PR)"
body=$(jq -r '.body // ""' <<<"$pr" | strip_comments)
summary=$(section '## Summary' <<<"$body")
reference=$(issue_trailer "$(section '## Related issue' <<<"$body")")

commits=$(mktemp)
trap 'rm -f "$commits"' EXIT
gh api --paginate "repos/$GH_REPO/pulls/$PR/commits" --jq '.[]' | jq -s '.' >"$commits" || exit 1

message=$(commit_body "$summary" "$reference" "$(coauthors "$commits" "$author")")

printf 'merging as:\n%s\n\n%s\n' "$title" "$message"

# A stack takes the asynchronous API, which is the only one that will touch one.
# Everything else takes the synchronous path, which is shorter and needs no
# polling.
if [ -n "$stack" ]; then
	request=$(jq -n --arg t "$title" --arg b "$message" --arg s "$head" \
		'{commit_title: $t, commit_message: $b, sha: $s, merge_method: "squash",
		  merge_action: "direct_merge", bypass_rules: true}')
	if ! out=$(gh api -X PUT "repos/$GH_REPO/pulls/$PR/merge-async" --input - \
		<<<"$request" 2>&1); then
		printf '%s\n' "$out"
		refused_by_github "$out"
	fi

	uuid=$(jq -r '.details.uuid // ""' <<<"$out")
	status=$(jq -r '.status // ""' <<<"$out")

	# Rules are evaluated when the merge runs and not when it is requested, so a
	# refusal arrives here rather than above.
	for _ in $(seq 1 30); do
		[ "$(async_verdict "$status")" = wait ] || break
		[ -n "$uuid" ] || break
		sleep 4
		out=$(gh api "repos/$GH_REPO/pulls/$PR/merge-async/$uuid" 2>&1) || break
		status=$(jq -r '.status // ""' <<<"$out")
	done

	case "$(async_verdict "$status")" in
	merged)
		react rocket
		printf 'merged as %s\n' "$(jq -r '.details.sha // "?"' <<<"$out")"
		delete_branch
		exit 0
		;;
	queued)
		react eyes
		refuse "This went into a merge queue instead of merging, so it has not landed
yet and the queue may still eject it. Nothing is wrong; watch the pull request."
		;;
	wait)
		refuse "The merge is still running after two minutes. It may yet land; the
pull request will say so."
		;;
	esac

	printf '%s\n' "$out"
	refused_by_github "$(jq -r '.details.message // .' <<<"$out" 2>/dev/null || printf '%s' "$out")"
fi

# --admin asks to bypass only the rules this app is a bypass actor for, which
# is the branch lock and nothing else: a failing check or a missing approval
# still refuses the merge.
if out=$(gh pr merge "$PR" --squash --admin \
	--subject "$title" --body "$message" --match-head-commit "$head" 2>&1); then
	react rocket
	printf 'merged\n'
	delete_branch
	exit 0
fi

printf '%s\n' "$out"
refused_by_github "$out"
