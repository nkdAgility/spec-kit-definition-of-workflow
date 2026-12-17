# Workflows

Four Spec Kit workflows that run work through the Definition of Workflow, and three overlays that add its gates to the stock `speckit`, `bugfix` and `assess` workflows.

All of them need the [workflow-gates](../extensions/workflow-gates/README.md) extension: every shell step calls one of its scripts under `.specify/extensions/workflow-gates/scripts/`. Install the `governed-delivery` bundle first; [Install into a project](../README.md#install-into-a-project) shows how. They need PowerShell 7.4+, git and the GitHub CLI signed in. They run with any integration (`integration: auto` uses the project's own).

**Side effects.** These workflows change the GitHub repository they run in: they move issues between board states, write the item's record, commit, open pull requests and, in `nkda-bug` and `nkda-bug-rework`, merge them through the merge queue. Try them first in a disposable repository.

Every `gate` step stops for a person's verdict (`approve` or `reject`). A run that pauses at a gate is continued with `specify workflow resume <run id>`, or non-interactively by passing the verdict input.

## adopt-workflow-gates: Adopt a repo

Moves a repository onto the workflow.

| | |
|---|---|
| Inputs | `repo` (owner/name; empty for the current one), `integration`, `docs_verdict`, `reconcile_verdict` |
| Steps | set up the board → plan the docs conversion (agent) → **gate: approve the docs plan** → apply it (`git mv`, history kept) → plan the reconcile of work in flight → **gate: approve the reconcile** → apply it → carry over open items → final check |

## refine-item: Refine an item

Takes one item from Approved to Refined.

| | |
|---|---|
| Inputs | `item` (`#123`), `integration`, `wp_verdict` |
| Steps | intake → move to Refining → refine: read the source of truth, set scope, reproduce a bug (agent) → **gate: approve the work package** → move to Refined through its policy |

## nkda-bug: one Bug from Approved to Closed

One Bug through the whole workflow, started from a shell. Each state move is a policy check; each piece of judgement is one agent call.

| | |
|---|---|
| Inputs | `issue`, `from` (`Approved`, or `Specifying` to pick up a stopped run), `integration`, `wp_verdict`, `spec_verdict` |
| Steps | **Refining:** refine (agent) → **gate: approve the work package**. **Specifying:** end-to-end scenarios and the spec (agent), spec checks → **gate: agree the spec**. **Building:** fix until build, tests and docs pass (at most three rounds), tests, blind review and confidence (agent), end-to-end proof, completion report. **Closing:** open the pull request, merge through the queue, close the issue |

## nkda-bug-rework: back to Building after a rejected result

A new run for a Bug whose `nkda-bug` run ended after Building began: a failed done check, open blind-review findings or a rejected result.

| | |
|---|---|
| Inputs | `issue`, `integration`, `findings` (the reasons, or the findings file to fix) |
| Steps | check the item is still in Building with an agreed spec → the Building and Closing steps of `nkda-bug`, with the findings given to the fix |

## Overlays

`overlays/workflow-gates-speckit.yml`, `workflow-gates-bugfix.yml` and `workflow-gates-assess.yml` add the workflow's gates and evidence steps to the stock workflows of the same name. Add them with `specify workflow overlay add`.

## Testing

CI runs on Linux. The upgrade test installs the release packages into a fresh Spec Kit project, resolves the overlaid `speckit` workflow's step order, and runs the workflow engine's failure and timeout paths. The workflows are in daily use in four repositories.

## Licence and changes

MIT ([LICENSE](../LICENSE)). Changes are in [CHANGELOG.md](../CHANGELOG.md).
