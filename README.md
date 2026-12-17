# spec-kit-definition-of-workflow

[![Build and release](https://github.com/nkdAgility/spec-kit-definition-of-workflow/actions/workflows/release.yml/badge.svg)](https://github.com/nkdAgility/spec-kit-definition-of-workflow/actions/workflows/release.yml)
[![Upgrade test](https://github.com/nkdAgility/spec-kit-definition-of-workflow/actions/workflows/upgrade-test.yml/badge.svg)](https://github.com/nkdAgility/spec-kit-definition-of-workflow/actions/workflows/upgrade-test.yml)
[![Release](https://img.shields.io/github/v/release/nkdAgility/spec-kit-definition-of-workflow)](https://github.com/nkdAgility/spec-kit-definition-of-workflow/releases)
[![Licence: MIT](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)
[![Spec Kit 1.5.x](https://img.shields.io/badge/Spec%20Kit-1.5.x-6f42c1)](https://github.com/github/spec-kit)

**Hold AI coding agents to your workflow.** Every state move is checked in code, a guard runs before every tool call, and every approval and proof is recorded. It extends [GitHub Spec Kit](https://github.com/github/spec-kit); it doesn't fork it.

For teams that let agents refine, specify, build, review and merge work, and need to know the agents kept to the way of working rather than just being told to.

## Three loops

The work runs in three feedback loops. The inner one delivers an item. The two outer ones improve the workflow itself: one inside each repo, and one shared by every repo.

### 1. The Spec Kit loop: one item, gated at every move

<img src="docs/images/delivery-loop.svg" alt="An item moves Approved, Refining, Specifying, Building, In review, Closed. At each move move-state.ps1 checks the exit policy and refuses the move, saying what is missing, until the evidence is recorded.">

A worker takes one item through its states with the stock Spec Kit commands (specify, plan, tasks, implement). It can't move the item itself: `move-state.ps1` checks the exit policy for each move and refuses until the evidence is there. The guard runs before every tool call, reviews run in fresh context, and approvals are bound to a hash of what the approver saw.

### 2. The repo loop: each repo improves its own Definition of Workflow

<img src="docs/images/repo-loop.svg" alt="A worker closes an item; a blind retrospective compares the transcript with the Definition of Workflow; the manager proposes a change to the repo's workflow or rules; the approver agrees the exact wording; it is committed to main, checked by the guard; the next items run on the new workflow.">

When an item closes, a fresh agent writes a blind retrospective of the worker's session against the Definition of Workflow. The repo's manager turns the findings into a change to the repo's own `workflow.json` or rules. The approver agrees the exact wording, and the guard lets the commit through only if it matches what was approved.

### 3. The shared loop: one change here reaches every repo

<img src="docs/images/shared-loop.svg" alt="Managers of repos A, B and C send evidence only to this repository; the change is made, tested and released here; the approver agrees the exact rule wording; it is synced to every repo, pinned by sharedCommit.">

What only a change to the shared pieces can fix (scripts, commands, overlays, the guard, the default workflow) comes here as evidence: what happened, and where. The change is made, tested and released here, and reaches every adopting repo by sync.

## Quick start

Run this in the root of a git repository that Spec Kit has initialised (`specify init --here`):

```powershell
$r = 'https://github.com/nkdAgility/spec-kit-definition-of-workflow/releases/latest/download'
specify extension catalog add "$r/catalog.json" --name definition-of-workflow --install-allowed
specify preset catalog add "$r/catalog.presets.json" --name definition-of-workflow --install-allowed
specify bundle catalog add "$r/catalog.bundles.json" --id definition-of-workflow --policy install-allowed
specify bundle add governed-delivery
```

That installs both extensions and the preset at one version. Add the workflows and overlays next ([Install into a project](#install-into-a-project)), then run `specify workflow run adopt-workflow-gates`.

**You need:**
- Spec Kit 1.5.x. It is tested on v1.5.1; install it with `uv tool install specify-cli --from git+https://github.com/github/spec-kit.git@v1.5.1`.
- PowerShell 7.4 or later, on Windows, Linux or macOS. CI tests on Linux.
- git.
- The GitHub CLI, signed in (`gh auth login`).

Each [release](https://github.com/nkdAgility/spec-kit-definition-of-workflow/releases) attaches the packages, their catalogs and SHA256SUMS.

| Component | What it is |
|---|---|
| [workflow-gates](extensions/workflow-gates/README.md) | The board, gates, guard, manager and worker |
| [agent-evidence](extensions/agent-evidence/README.md) | Blind review, claims check, cold read, confidence, recorded approvals |
| [definition-of-done](presets/definition-of-done/README.md) | Wraps specify (Agreed gate) and implement (Definition of Done) |
| [governed-delivery](bundles/governed-delivery/README.md) | All three, at one version |

## Feedback

- **Repos that use this framework** feed back through issues. Each repo's manager files an issue here for anything that needs a change to the shared pieces. The issue says what happened and where, gives the evidence, and links to the original retrospective. Issues are for members and collaborators.
- **Everyone else** posts in [Discussions](https://github.com/nkdAgility/spec-kit-definition-of-workflow/discussions). Discussions are monitored, and a maintainer turns one into an issue when there is work to do.

See [CONTRIBUTING.md](CONTRIBUTING.md), and [SECURITY.md](SECURITY.md) for reporting a security problem privately.

The design notes are in `spec/`, and the layout is in `spec/layout.md`. Spec Kit is pinned in `tests/upgrade/speckit-version.txt`.
## Why

AI agents can now do most of the engineering work on a repo: refining an item, writing the spec, building it, reviewing it and opening the pull request. Left to themselves they drift. They skip steps, mark work done that isn't, edit outside their scope, and ask the operator about everything or nothing. Instructions alone don't hold them, because an agent can read a rule and still not follow it.

It keeps the agents to a defined way of working, and shows that they kept to it:

- **The workflow is code.** Each step of the Definition of Workflow is a state with an exit policy that a script checks. An item doesn't move until the evidence is there, whatever the agent says.
- **The approver decides only what is theirs.** The approver (the human who owns the repo's work) approves the item, the refinement and the spec, and answers questions the agents can't settle. Everything else runs without asking.
- **Every step leaves evidence.** Approvals are stored in the operator's own words, bound to a hash of what was shown. Reviews, proofs and moves are recorded against the commit they covered.
- **Work flows.** WIP limits and a pull system keep a few items moving to done, rather than many started.
- **One framework, many repos.** Each repo owns its own Definition of Workflow and improves it from its retrospectives. What they share lives here and reaches them all by sync.

It is built on GitHub Spec Kit, extending it rather than forking it.
## How it works

### The core workflow

Two kinds of agent session run the work:

- **The manager**, one per repo (`commands/manager.md`, `scripts/manager.ps1`), walks the board. It pulls approved items within the WIP limits, starts a worker for each one, finds work that has hung, and lists only what waits on the operator.
- **The worker**, one per item (`commands/worker.md`), works in its own worktree. It takes the item through its states to a merged pull request, and asks the operator only what is the operator's to decide.

An item changes state only through `move-state.ps1` or `advance.ps1`. Each checks the exit policy for that move in code, and refuses the move with a message saying what is missing. The board is the GitHub issue's built-in Status field; a file board is used in the tests.

### How a repo adds its own Definition of Workflow

- A repo puts its own `.specify/memory/workflow.json` in place. It replaces `workflow.default.json` as a whole (the two are not merged) and is validated on load. It must use the four core categories: Proposed, In Progress, Completed and Removed. Completed and Removed have exactly one state each. Within that, the repo names its own states.
- What a repo typically sets:
  - `e2eProof` and `e2eTargeted`: its proof commands;
  - `sliceLayers` and `productPaths`;
  - `nonCodePaths`;
  - `operatorOnly`: commands only the operator runs, such as a deploy;
  - `directToMain`: the kinds of commit that may go straight to main;
  - its WIP limits and merge method.
- Adoption is itself a workflow, `adopt-workflow-gates`: it sets up the board, moves the docs into `docsRoot`, reconciles the existing items and carries over the old system.
- Shared changes reach each repo by a sync from this repo. Each repo records the commit it has in `sharedCommit`.

### The default Definition of Workflow

**States and WIP limits:**

| State | Category | WIP limit |
|---|---|---|
| Proposed, Approved, Refined | Proposed | none |
| Refining | Proposed | 2 |
| Specifying, Building, Validating | In Progress | 2 each |
| Specified | In Progress | none |
| In review | In Progress | 3 |
| Closed | Completed | none |
| Removed | Removed | none |

**Exit policies:**

| Move | What must be true |
|---|---|
| Proposed → Approved | The operator's decision |
| Approved → Refining | A worker is assigned |
| Refining → Refined | The WP has these sections: Scope, Sources read, Permanent names, Vertical slice, Rubber duck, and an Architecture check with no open findings. A Bug also needs a Reproduction on main. A PBI needs Intent and outcome. Feedback needs Feature changed. The operator's approval of the WP is recorded. |
| Refined → Specifying | A product outcome in the operator's words |
| Specifying → Specified | The spec is agreed by the operator, or approved automatically (a Bug at 90% confidence or more). End-to-end scenarios are named. A PBI also needs Spec, Personas, Red team, MCP story, API story and Refactor assessment. A Bug needs Cause and Proposed fix. |
| Specified → Building | The spec is agreed. The item record has `purpose:` and `paths:`. No open decisions or questions remain. |
| Building → In review | A `Slice reached:` line. Output done evidence at or above the minimum confidence. Docs reconciled. Build and tests pass. A clean blind review of the current commit. A full end-to-end proof that still stands. |
| In review → Validating or Closed | The pull request is merged and the retrospective is written |
| Validating → Closed | An `Outcome:` line with the operator's verdict, and the retrospective |
| Any → Removed | A `Removed because:` line |

Where a repo sets `itemDocs: artifacts`, an item's documents (record, spec, plan, analysis, retrospective) are kept as artifacts on the item's issue. They are published as they change and restored in a new worktree. Without that setting they are files in the worktree.

### The Spec Kit features used

- **Extensions:** `agent-evidence` (blind review, claims check, cold read, completion report, confidence, approvals) and `workflow-gates`.
- **Workflows as code:** `specify workflow run` and `resume`, with gates that pause for the operator. They are run through `wf-run.ps1`.
- **Overlays** on the stock `speckit`, `bugfix` and `assess` workflows. They insert steps around stock specify, plan, tasks and implement: intake, challenge, spec bar, e2e scenarios, spec agreed, analyze until clean, blind review, confidence, output gate, proof, open PR and merge queue.
- **A preset** that wraps stock `specify` (the Agreed gate) and `implement` (the Definition of Done).
- **The `pre_tool_use` event:** the guard runs before every tool call.
- **The stock commands:** `/speckit.specify`, `plan`, `tasks`, `analyze` and `implement`.

### How the agent is kept to the workflow

- **Gates are code, not prose.** Every state move is checked by script. A shell step that exits non-zero stops the run, and an open-findings check turns a review into a hard stop.
- **The guard fails closed.** It blocks:
  - pushes to main;
  - the operator's commands;
  - edits outside the item's `paths:`;
  - hand edits to run state;
  - archiving a session while work is outstanding;
  - resuming a run past a gate the operator has not approved.
- **Reviews use fresh context.** The blind review, the retrospective and the code-change judge each run as a new agent that never sees the worker's reasoning.
- **Workflow runs are scoped.** They get an explicit allow list and one fixed way to call scripts.
- **Proofs stand until code changes.** Targeted runs check a change quickly while iterating. Only a full proof lets the work go to review, and it stands until code changes (`code-changed.ps1`).

### The evidence

- **`board-state.json`, per item:**
  - every move, with its time and reason;
  - the operator's approvals, in the operator's words, with the sha256 of what was shown (re-checked at the gate);
  - the blind review, with the hash and head commit it reviewed;
  - the end-to-end proof, with the commit it ran on;
  - verdicts on whether code changed.
- **Spec Kit run state:** each step's result.
- **The item record and its sections:** the policies read these. They are published as artifacts on the issue.
- **The pull request:** `Slice reached` and Output done evidence.
- **The retrospective:** a blind analysis of each item against the Definition of Workflow. Its findings become issues here.

### Who changes the workflow

There are two improvement loops.

- **The repo's loop.** The manager owns its repo's Definition of Workflow: `.specify/memory/workflow.json` and the repo's own rules. It changes them from what its retrospectives and its workers show. The operator approves the exact wording of a rule change, and the manager commits it straight to main. The manager makes these changes itself: this repo's maintainers refuse any request to make them on a manager's behalf.
- **The shared loop.** The manager passes to this repo only what needs a change to the shared pieces, meaning anything this repo syncs: the scripts, commands, overlays, the default workflow and the guard. That change is made here, approved and tested here, and reaches every repo by sync.

Workers never change a workflow: they report to their manager. The guard treats the synced files as controlled, so a repo can't change them except through the sync.

A manager changes its repo's workflow by route 3 (`spec/change-routes.md`): it records the operator's approval of the exact text with `record-approval.ps1 -Change`, commits it in the main checkout as `workflow: ...` and pushes it to main. The guard lets the commit through only if each file matches the approved text.

## Install into a project

First install the bundle ([Quick start](#quick-start)). Then add the stock workflows that the overlays extend, and this repo's workflows and overlays from the release:

```powershell
specify workflow add bugfix
specify workflow add assess
gh release download -R nkdAgility/spec-kit-definition-of-workflow -p 'workflows-*.zip' -O workflows.zip
Expand-Archive workflows.zip .specify/nkda-workflows -Force
foreach ($o in 'speckit','bugfix','assess') { specify workflow overlay add ".specify/nkda-workflows/overlays/workflow-gates-$o.yml" }
foreach ($w in 'adopt','refine','bug','bug-rework') { specify workflow add ".specify/nkda-workflows/$w" --dev }
```

The project must also have `.specify/memory/done-checks.json`, which names its build and test commands.

To work on these components, install them from a clone instead: `specify extension add <clone>/extensions/workflow-gates --dev`, `specify preset add --dev <clone>/presets/definition-of-done`, and the same for `agent-evidence`.

## Adopt a repo

See `spec/adopting-a-repo.md`. It covers installing Spec Kit and these pieces into the repo (step 0), then `specify workflow run adopt-workflow-gates`.

## Run the tests

```powershell
./build.ps1 -Stage Test                    # unit tests (workflow, manager, guard) and manifest lint
```

## Run the upgrade test

```powershell
pwsh tests/upgrade/run.ps1                 # pinned version
pwsh tests/upgrade/run.ps1 -SpecKit v1.6.0 # a candidate version
```

## What is built

| Piece | Path | State |
|---|---|---|
| `agent-evidence` extension | `extensions/agent-evidence/` | Built. Blind review, claims check, cold read, completion report, approval preview/apply/bind/check. |
| `workflow-gates` extension | `extensions/workflow-gates/` | Built. Challenge, architecture check, guard, intake, done checks, end-to-end scenarios, PR and merge-queue scripts. |
| Workflow as code | `extensions/workflow-gates/workflow/` | Built. The approved Definition of Workflow as data (`workflow.default.json`); `move-state.ps1` is the only way state changes and checks the policy first; `manager.ps1` pulls within WIP limits, finds hung work and writes what waits on the operator. Board adapters: GitHub (the issue's built-in Status) and a file board for tests. WIP limits and hang times are placeholders until the operator sets them. |
| Adoption | `workflows/adopt/`, `scripts/adopt-*.ps1` | Built. The `adopt-workflow-gates` workflow: board set-up, docs conversion plan (approved by the operator) applied with `git mv`, reconcile dry run (approved by the operator) applied through recorded moves, carry-over from the old system, and a final check. |
| Refining | `workflows/refine/` | Built. The `refine-item` workflow. |
| `definition-of-done` preset | `presets/definition-of-done/` | Built. Wraps stock `specify` (the Agreed gate) and `implement` (Definition of Done). |
| Engineering overlays | `workflows/overlays/` | Built for `speckit`, `bugfix` and `assess`. |
| `governed-delivery` bundle | `bundles/governed-delivery/` | Manifest written. Installed through the catalog attached to each release. |
| Upgrade test | `tests/upgrade/run.ps1`, `.github/workflows/upgrade-test.yml` | Built. Passes on v1.5.1. |
| `architecture`, `testing`, `docs` extensions | | Not built yet. |
| `content` extension, preset, `content-item` workflow and bundle | | Not built yet. |
| Catalogs | `build.ps1 -Stage Package` | Built per release: `catalog.json`, `catalog.presets.json` and `catalog.bundles.json` are attached to each GitHub release. |

## What building it established (Spec Kit v1.4.1, code and probe)

- **A non-zero `shell` exit fails the step and stops the run.** Confirmed in code and by probe, so D3 holds.
- **Guards block only on exit 2.** On a timeout or a dispatcher error, the dispatcher returns 2 and blocks. A handler's own exit code is passed through, so a guard must exit 2 to block. If the guard's command can't be found, it lets the call through. The upgrade test checks the guard really blocks.
- **A guard's `scripts:` path is relative to the extension**, for example `ps: scripts/guard.ps1`. Spec Kit adds `pwsh` itself. Written any other way, the guard silently allows everything.
- **Overlay anchors must be stock step ids.** An overlay can't anchor on a step it adds itself. Steps inserted at the same anchor keep the order they appear in the file.
- **The bundle schema is `1.0`**, not 1.1 as the design says. It has no `provides.bundles`.
- **The stock `bugfix` and `assess` workflows are not installed by `init`.** Each needs `specify workflow add`.
- **Not built yet: the design's do-while loop round `implement`.** For now, a failed done check stops the run, and you resume it after the fix. The next thing to try is an overlay that replaces `implement` with a loop.
