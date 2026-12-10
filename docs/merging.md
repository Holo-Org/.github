# Merging with `/merge`

A comment of `/merge` on a pull request squash-merges it, with the commit
message composed from the pull request itself. Nobody merges by hand: the
default branch is locked, and the organisation's automation app is the only
actor allowed to write to it.

Two things make that worth the trouble. The commit message stops depending on
whoever happens to press the button, and the merge is made by an app and not by
`GITHUB_TOKEN`, so a release workflow can react to the push. Merges made with
`GITHUB_TOKEN` trigger nothing at all.

## What the commit looks like

For a pull request numbered 53, titled `engine: turn keys and buttons into
actions from the settings file`, whose Summary reads as the template asks:

```
engine: turn keys and buttons into actions from the settings file (#53)

The Client no longer reads fixed keys: each Action takes its keys and gamepad
buttons from `settings.zon`, which the Engine finds and writes with commented
defaults.

Closes #37
Co-authored-by: A Colleague <colleague@example.com>
```

| Part | Comes from |
|---|---|
| Title | The pull request title with ` (#53)` appended, because GitHub only adds the number to titles it composes itself |
| Body | The `## Summary` section, with HTML comments removed |
| Footer | The reference from `## Related issue`, unless it says `No issue:`, then one `Co-authored-by` trailer per other person who wrote part of the branch |

Committers are deliberately not co-authors. Rebasing a branch onto its base
makes the rebaser the committer of every commit on it, and rebasing somebody
else's work is not co-writing it. So the trailers come from commit authors and
from `Co-authored-by` lines in the branch's own commit messages, and nothing
else.

## One-time organisation setup

1. The automation app must exist and hold the permissions in
   [`automation-bot.md`](automation-bot.md), with its private key in the
   `MERGE_APP_PRIVATE_KEY` organisation secret and its client id in the
   `MERGE_APP_CLIENT_ID` organisation variable.
2. Each repository needs the two rulesets from [`rulesets.md`](rulesets.md):
   `review` for the approval and the checks, and `restrict updates` to take the
   merge button away from everybody but the app.

Apply `restrict updates` **last**, once `/merge` works in that repository. The
lock stops everyone merging, so a repository locked before the command works
cannot be merged into at all.

The merge job runs in the calling repository's `merge` environment, which
GitHub creates empty the first time the job runs, so the organisation secret
and variable serve it as before. A repository can keep the key from every other
workflow, including one a pull request adds: give its `merge` environment a
deployment branch rule for its default branch alone, hold the key as the
environment's `MERGE_APP_PRIVATE_KEY` secret and the client id as its
`MERGE_APP_CLIENT_ID` variable, and drop the repository from the organisation
secret's and variable's selected repositories. `/merge` runs on the default
branch, so it passes the rule; a manual run from another branch does not.

## Per-repository setup

Add `.github/workflows/merge.yml`:

```yaml
name: Merge

on:
  issue_comment:
    types: [created]

jobs:
  merge:
    uses: Holo-Org/.github/.github/workflows/merge.yml@main
    secrets: inherit
```

It is also offered as a starter workflow: **Actions → New workflow → Merge on
/merge**.

The file has to be on the default branch. `issue_comment` only fires for
workflows that are already there, so the stub does nothing while it sits in a
pull request, including its own.

## What it refuses, and why

`/merge` does not judge the pull request. It asks GitHub to merge, and passes on
the answer. What a pull request must satisfy is in two other places: the
repository's rulesets, which GitHub enforces, and the pull request lint, which
the rulesets require. When GitHub refuses and the lint has something to fix, the
comment links to the lint's own.

So a repository whose rulesets do not require its CI and the lint merges whatever
it is told to. See [rulesets.md](rulesets.md).

It refuses by itself only what GitHub would let through, and what it cannot
understand:

| Refusal | Reason |
|---|---|
| The commenter lacks write access | GitHub sees the app asking, not the commenter. Checked with the collaborator permission API, not `author_association`, which reports membership rather than whether somebody may push |
| The pull request is not open | GitHub does not always refuse a closed one. Of two tried, the synchronous path merged one |
| It is not the lowest unmerged layer of its stack | Merging it would land every unmerged layer below it too, all carrying this commit's message. The refusal names the one to merge first |
| Anything but `--keep` follows `/merge` on its line | A mistyped `--keep` would otherwise delete the branch it meant to save |

A refusal is a **successful** run: the bot explains itself in a comment, puts a
👎 on the `/merge` comment, and exits zero. A red run means the bot itself
broke, not that the pull request was unacceptable.

On the way, `/merge` reacts 👀 when it starts and 🚀 when the merge lands.

## The branch afterwards

Once the merge has landed, `/merge` deletes the pull request's branch.
`/merge --keep` leaves it alone. A branch in a fork and the default branch are
never touched.

It also keeps the branch, and comments to say why, when:

| Kept because | What to do |
|---|---|
| Another open pull request is based on it | Usually a chain nobody registered as a stack. Rebase that pull request, then delete the branch |
| GitHub has not rebased the next layer of the stack within two minutes | Usually a conflict. Rebase the layer, then delete the branch |
| Another open pull request merges the same branch | Deleting it would close that pull request |
| Somebody pushed to it after the merge | Those commits have not landed anywhere |
| GitHub refused the deletion | Look for a ruleset covering the branch |

A deleted branch can be brought back with **Restore branch** on the pull
request.

Turn off a repository's own **Automatically delete head branches** setting. It
deletes without any of these checks, and it ignores `--keep`.

## Stacks

A member of a registered stack merges like anything else, once every layer below
it has merged. `/merge` reads the stack, and refuses with the number of the layer
to merge first when something below is still open. Each layer lands as its own
squash commit with its own message, composed from its own pull request.

The layers may close different issues, as long as those issues depend on each
other; [CONTRIBUTING.md](../CONTRIBUTING.md#stacks) has the rule. `/merge` does
not check it. The pull request lint does, and it runs again on each layer when
GitHub rebases it, so it has always judged a layer in its stack by the time that
layer can merge. That holds only where the lint is a required check; see
[rulesets.md](rulesets.md).

Two things worth knowing while working through a stack. The layers above are
rebased onto the base branch automatically after one lands, within seconds when
measured but with no promise from GitHub, and their checks then start again, so
a second `/merge` straight away is likely to be refused. And
positions never renumber, so the top layer of a two-layer stack stays at
`position: 2` after the bottom one merges; it is `merged_at` on the layers below
that decides, not the position.

A chain of ordinary pull requests, one based on another's head without `gh
stack`, is not a stack. It has `stack: null` and merges through the synchronous
path like any other pull request, which also means nothing rebases the dependent
branches for you. `gh stack link` turns one into a stack.

## The manual fallback

When the comment path is unavailable, pass a pull request number instead:

```yaml
jobs:
  merge:
    uses: Holo-Org/.github/.github/workflows/merge.yml@main
    with:
      pull-request: '53'
    secrets: inherit
```

Or use the action directly as one step of a larger workflow, minting the token
yourself:

```yaml
- uses: actions/create-github-app-token@64ab729a6294000f5aa4a4bc0b73d1f32bc45510 # v3.3.0
  id: token
  with:
    client-id: ${{ vars.MERGE_APP_CLIENT_ID }}
    private-key: ${{ secrets.MERGE_APP_PRIVATE_KEY }}

- uses: Holo-Org/.github/actions/merge@main
  with:
    token: ${{ steps.token.outputs.token }}
    pull-request: '53'
```

## How it is tested

The parsing and composing live in
[`actions/merge/lib.sh`](../actions/merge/lib.sh) and have no network in them,
so [`lib.test.sh`](../actions/merge/lib.test.sh) exercises all of it and CI runs
those tests on every pull request. They cover the awkward cases: CodeRabbit
appending its own `## Summary by CodeRabbit` heading, guidance text inside HTML
comments, an empty `Closes #`, a rebased commit whose committer must not become
a co-author, and an app among the commit authors.

## Troubleshooting

| What you see | What it means |
|---|---|
| Nothing happens | The stub is not on the default branch, or the comment does not start with the word `/merge`. `/merged` and `/merge-please` are ignored deliberately. |
| Skipped runs after every comment | Every comment raises an `issue_comment` event, so review bots that comment on each one produce a run the job's condition skips immediately. A skipped job costs no minutes and never mints a token, so this is working as intended. |
| `/merge` is for people with write access | The commenter is not a collaborator with push rights on that repository. Organisation membership is not enough. |
| `Cannot update this protected ref` | The app is not in the bypass list of the `restrict updates` ruleset, or it is there in `pull_request` mode and not `always`. |
| `Required status check "…" is expected` | That check is required by a ruleset and has not passed on this commit, or never reported. Right after a push it may simply not have finished. |

## Limitations

- A merge queue is not handled. If one is ever enabled on the default branch,
  a stack merge can come back `enqueued`, which is final for the request and is
  not a merge: the queue can still eject the pull request. The command reports
  that it was queued and stops rather than claiming it landed.
- A pull request whose own branch changes the command is awkward to test.
  `issue_comment` fires for the copy of the workflow on the default branch, so
  a change to `/merge` itself cannot be exercised by commenting on the pull
  request that makes it. Merge it, then try the next one.
