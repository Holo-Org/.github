# Contributing

Two paths through this file. If you are reporting something, whether a defect, a
gap, an idea or a question, start at [filing an issue](#filing-an-issue). If you
are writing a change, start at [working on a change](#working-on-a-change).

The planning model behind it is in [docs/planning.md](docs/planning.md). That
one says why an issue is typed the way it is; this one says what to do.

## Filing an issue

Every issue carries a type, and the type decides which fields it gets. Pick it
from what you are reporting, not from how urgent it feels:

| You are reporting | Type |
|---|---|
| Something is broken | Bug |
| It works but should be better: faster, cleaner, more compatible, better tested | Improvement |
| You cannot build, install or package the project | Build |
| The documentation is wrong, missing or unclear | Documentation |
| You do not understand something, or a decision needs settling | Question |

The forms in the New issue menu set the type for you, so use them instead of a
blank issue. From the command line, pass it:

```bash
gh issue create --repo Holo-Org/<repo> --type Bug --title '…'
```

The Initiative, Epic, Feature, Story and Task templates are the maintainers'
planning vocabulary. A report you file stays the report it is: when the work is
scheduled, those are created underneath it. So nothing you file gets retyped out
from under you, and the thread you opened stays where the outcome is discussed.

What makes a report useful is the same everywhere. What you did, what happened,
what you expected instead, and the smallest case that still shows it. Version,
platform and configuration if they could possibly matter.

## Working on a change

### Branches

A branch name says what kind of change it is and which component it touches,
since the commit title carries neither:

```
<kind>/<component>/<short-slug>
```

The kind is one of `feat`, `fix`, `docs`, `build`, `ci`, `refactor`, `cleanup`,
`perf`, `test` or `deps`, from the list in
[`planning/conventions.yml`](planning/conventions.yml). The component is a
`component:` label value from this repository, lowercased; its list is in that
repository's `.github/labels.yml`. The slug is a few words with hyphens.

So `feat/nix/pin-the-zig-toolchain`, `docs/hosting/explain-the-dns-records`,
`fix/web-hydration/match-the-server-markup`.

The lint mentions a branch name that does not fit, but does not block the merge
over it. Renaming a pushed branch costs a force-push, and a wrong name costs
nothing to live with.

### Commits

One concern per commit. A commit is a patch that can go through revisions, so
amending and rebasing your branch into a coherent set of patches is encouraged.

The title reads `<area>: <imperative summary>`, lowercase except proper names.
The area is finer than the component and the list is open: reuse whatever the
log already says, so a component like `Engine` might hold `engine`, `world` and
`ecs`.

The hard limit is 85 columns on the commit title Git will store, which includes
the area and the ` (#123)` that merging appends. The lint refuses a title
over it, so measure the whole thing. Aim shorter: past about fourteen words a
title stops being readable at a glance, and usually means a commit doing more
than one thing.

The body records the decisions the diff cannot show, the ones somebody tracing
the history of a line would want to find. At most two paragraphs of three lines
each, no line over 85 columns. Leave it out when the title says everything.

The footer is trailer lines only, one `Key: value` per line, two blank lines
after the body. `Co-authored-by:` and the issue reference live there, and the
merge command writes both for you.

A title or body that will not fit these limits means the commit does too much.
Split it.

### Pull requests

A pull request closes at most one issue. If yours would close two, it is two
pull requests, either independent or one on top of the other. The lint refuses a
description that names a second issue with a closing keyword or `Part of`,
anywhere in it; mention another issue as `see #123` instead.

Not every change has an issue. When nobody reported it and nobody planned it,
such as a broken link or a fix found on the way to something else, say so under
`## Related issue` and give the reason:

```
No issue: <why none is needed>
```

Do not open an issue only to have a number, and do not borrow a closed or
loosely related one. Open one when there is something to discuss, to schedule,
or to leave for somebody else. The reviewer judges the reason.

A pull request also carries one `component:` label. A change touching two
components is two concerns, and the usual answer is a stack, one layer per
component, closing one issue between them.

Where two components cannot land apart, such as a change and the single caller
that would otherwise break, add a line to the description:

```
Component exception: <why they cannot land apart>
```

The lint then allows the second label and quotes your reason back. Try the stack
first.

The template is a machine contract, not a suggestion. The merge command parses
your description to compose the commit, so two headings have to be there and
have to be spelled exactly:

- `## Summary` becomes the commit body. Empty means nothing to merge with.
- `## Related issue` has to contain `Closes #123`, `Part of #123` or
  `No issue: <reason>`. A `Closes #` with no number is refused instead of
  ignored.

Guidance inside HTML comments is stripped, so leave the template's prompts in
place.

### Stacks

A stack is a chain of pull requests, each based on the branch of the one below,
registered with GitHub so that it rebases and retargets the rest when a layer
lands. Build one to split a change by component, or to carry on working while
the previous pull request is in review.

Basing one branch on another is not enough to make a stack. Register it, bottom
layer first:

```bash
gh stack link 41 42 43
```

Each layer follows the rules above, so each names one issue or none:

- Where several layers share an issue, the topmost of them says `Closes #123`
  and the others `Part of #123`, so the issue closes once.
- Where the issue changes from one layer to the next, the upper one has to be
  blocked by the lower one, directly or through other issues. Record it with
  `gh issue edit <upper> --add-blocked-by <lower>`. If neither waits on the
  other, the pull requests do not belong in one stack.
- A `Part of` layer is no exception. When the layers above need what it delivers
  but its issue is itself blocked by theirs, the edit above is refused as a
  cycle: the issue is two jobs, one that comes before the layers above and one
  that comes after. Split it, so that what the lower layers deliver has an issue
  of its own, which they close and which the upper issue is blocked by.
- A layer with `No issue:` can sit anywhere. The layers around it are compared
  as if it were not there.

Linking a stack does not run the lint again, so a chain it refuses may only show
up at the next push, edit or label, or when GitHub rebases the layer.

### Merging

Nobody presses the button. A comment of `/merge` on the pull request
squash-merges it, with the commit composed from the pull request itself, then
deletes the branch if nothing else needs it. `/merge --keep` leaves the branch.
See [docs/merging.md](docs/merging.md) for what it refuses and why.

## Labels

You need none of them to contribute. `component:` is described above, and
`external: first-issue` and `help-wanted` mark issues picked out for newcomers,
though nothing stops you taking another one. The rest is in
[docs/labels.md](docs/labels.md).
