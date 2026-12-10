# Holo-Org/.github

Shared GitHub Actions workflows, templates and planning conventions for the
Holo-Org organisation.

## Contents

| Path | What it is |
|---|---|
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | How to file an issue and how to shape a change |
| [`.github/ISSUE_TEMPLATE`](.github/ISSUE_TEMPLATE) | The issue forms and the five Agile templates |
| [`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md) | The pull request template, whose headings `/merge` parses |
| [`planning`](planning) | The label vocabulary and the closed vocabularies the lints check against |
| [`.github/labels.yml`](.github/labels.yml) | This repository's own components, as every repository has |
| [`.github/workflows/mirror.yml`](.github/workflows/mirror.yml) | Reusable workflow that mirrors a repository to another GitHub repository over SSH |
| [`.github/workflows/merge.yml`](.github/workflows/merge.yml) | Reusable workflow behind the `/merge` command |
| [`.github/workflows/label-sync.yml`](.github/workflows/label-sync.yml) | Reusable workflow that applies the label vocabulary to a repository |
| [`.github/workflows/lint-pr.yml`](.github/workflows/lint-pr.yml) | Reusable workflow that checks a pull request against the conventions |
| [`.github/workflows/project-sync.yml`](.github/workflows/project-sync.yml) | Reusable workflow that keeps a repository's board in step |
| [`.github/workflows/planning-lint.yml`](.github/workflows/planning-lint.yml) | Reusable workflow that reports the planning contradictions nightly |
| [`actions/merge`](actions/merge) | The composite action behind `/merge`, usable as a step on its own |
| [`actions/lint-pr`](actions/lint-pr) | The composite action behind the pull request lint, which reads a description with the merge action's parser |
| [`actions/project-sync`](actions/project-sync) | The composite action that computes what the board shows |
| [`actions/planning-lint`](actions/planning-lint) | The composite action behind the nightly planning lint |
| [`workflow-templates`](workflow-templates) | Starter workflows offering the caller stubs from the Actions UI |
| [`rulesets`](rulesets) | Ruleset definitions to apply to repositories in this organisation |
| [`.github/workflows/ci.yml`](.github/workflows/ci.yml) | Lints this repository's own workflows, actions, shell, rulesets, templates and planning files, and runs the actions' tests |

## Planning

How work is described and scheduled, issue types and their fields, the
hierarchy, milestones, and what the board shows, is in
[docs/planning.md](docs/planning.md), with the label vocabulary in
[docs/labels.md](docs/labels.md) and the automation in
[docs/project-automation.md](docs/project-automation.md).

## Contributing

Consuming repositories track `@main`, so anything merged here reaches the whole
organisation immediately. On each pull request CI lints every workflow and the
shell inside it, lints and unit-tests the actions' scripts, and validates the
action, starter workflow and ruleset definitions; run the same checks locally
with `actionlint`, `shellcheck`, `shfmt`, `yq` and `jq`, and the tests with
`./actions/merge/lib.test.sh`. The linter versions CI uses are pinned by
checksum at the top of `ci.yml` and are bumped by hand.

## Mirroring

Any repository here can mirror itself to another GitHub repository, typically
an Epitech delivery repository, by setting a `MIRROR_URL` variable and adding a
short caller workflow. Repositories without that variable skip the job entirely.

See [docs/mirroring.md](docs/mirroring.md) for setup and troubleshooting.

## Merging

Nobody presses the merge button. Pull requests merge through a `/merge` comment,
because the default branch is locked and the organisation's automation app is
the only actor that may write to it. The commit message is composed from the pull request, its
title, its Summary section, its linked issue and its co-authors, so it no longer
depends on whoever presses the button, and because an app makes the merge rather
than `GITHUB_TOKEN`, a release workflow can react to the push.

See [docs/merging.md](docs/merging.md) for setup, what it refuses and why, and
the manual fallback.

## Branch protection

[`rulesets`](rulesets) holds the recommended rulesets: a reviewed pull request
with green CI on the default branch, a lock that reserves merging for the
organisation's automation app, and protection for release tags. The two branch
rulesets are deliberately separate, because their bypass lists are what keep the
app from being a way around review.

See [docs/rulesets.md](docs/rulesets.md) for what each one contains and the order
to apply them in, and [docs/automation-bot.md](docs/automation-bot.md) for the
app itself and the permissions it needs.

## Reporting a vulnerability

Report it privately, through
[Report a vulnerability](https://github.com/Holo-Org/.github/security/advisories/new)
on this repository's Security tab, which opens a draft advisory only the
maintainers can read. Do not open a public issue or pull request about it. A
flaw here can reach every repository that calls these workflows, and the
organisation secrets they are given.

This is a section rather than a `SECURITY.md` on purpose: GitHub would use a
`SECURITY.md` in this repository, wherever it sits, as the policy of every
repository in the organisation that has none of its own.
