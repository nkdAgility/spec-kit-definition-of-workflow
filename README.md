# nkda-speckit

The shared Spec Kit pieces for nkdAgility engineering and content work. The spec is in `spec/`, and its layout is in `spec/layout.md`. Spec Kit is pinned in `tests/upgrade/speckit-version.txt` (now v1.5.0).

## Why

AI agents can now do most of the engineering work on a repo: refining an item, writing the spec, building it, reviewing it and opening the pull request. Left to themselves they drift. They skip steps, mark work done that isn't, edit outside their scope, and ask the operator about everything or nothing. Instructions alone don't hold them, because an agent can read a rule and still not follow it.

nkda-speckit keeps the agents to a defined way of working, and shows that they kept to it:

- **The workflow is code.** Each step of the Definition of Workflow is a state with an exit policy that a script checks. An item doesn't move until the evidence is there, whatever the agent says.
- **The operator decides only what is the operator's.** The operator approves the item, the refinement and the spec, and answers questions the agents can't settle. Everything else runs without asking.
- **Every step leaves evidence.** Approvals are stored in the operator's own words, bound to a hash of what was shown. Reviews, proofs and moves are recorded against the commit they covered.
- **Work flows.** WIP limits and a pull system keep a few items moving to done, rather than many started.
- **One framework, many repos.** Each repo owns its own Definition of Workflow and improves it from its retrospectives. What they share lives here and reaches them all by sync.

It is built on GitHub Spec Kit, extending it rather than forking it.
## How it works

### The core workflow

Two kinds of agent session run the work:

- **The manager**, one per repo (`commands/manager.md`, `scripts/manager.ps1`), walks the board. It pulls approved items within the WIP limits, starts a worker for each one, finds work that has hung, and lists only what waits on the operator.
- **The worker**, one per item (`commands/wkr.md`), works in its own worktree. It takes the item through its states to a merged pull request, and asks the operator only what is the operator's to decide.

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
- Adoption is itself a workflow, `nkda-adopt`: it sets up the board, moves the docs into `docsRoot`, reconciles the existing items and carries over the old system.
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

- **Extensions:** `common` (blind review, claims check, cold read, completion report, confidence, approvals) and `engineering-checks`.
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

- **The repo's loop.** The manager owns its repo's Definition of Workflow: `.specify/memory/workflow.json` and the repo's own rules. It changes them from what its retrospectives and its workers show. The operator approves the exact wording of a rule change, and the manager commits it straight to main. The manager makes these changes itself: the nkda-speckit session refuses any request to make them on a manager's behalf.
- **The shared loop.** The manager passes to this repo only what needs a change to the shared pieces, meaning anything nkda-speckit syncs: the scripts, commands, overlays, the default workflow and the guard. That change is made here, approved and tested here, and reaches every repo by sync.

Workers never change a workflow: they report to their manager. The guard treats the synced files as controlled, so a repo can't change them except through the sync.

A manager changes its repo's workflow by route 3 (`spec/change-routes.md`): it records the operator's approval of the exact text with `record-approval.ps1 -Change`, commits it in the main checkout as `workflow: ...` and pushes it to main. The guard lets the commit through only if each file matches the approved text.

## Install into a project (until the catalogues exist)

```powershell
specify workflow add bugfix
specify workflow add assess
specify extension add <this repo>/extensions/common --dev
specify extension add <this repo>/extensions/engineering-checks --dev
specify preset add --dev <this repo>/presets/engineering
specify workflow overlay add <this repo>/workflows/overlays/engineering-speckit.yml
specify workflow overlay add <this repo>/workflows/overlays/engineering-bugfix.yml
specify workflow overlay add <this repo>/workflows/overlays/engineering-assess.yml
```

The project must also have `.specify/memory/done-checks.json`, which names its build and test commands.

## Adopt a repo

See `spec/adopting-a-repo.md`. It covers installing Spec Kit and these pieces into the repo (step 0), then `specify workflow run nkda-adopt`.

## Run the tests

```powershell
Invoke-Pester tests/unit                   # workflow, manager and guard
```

## Run the upgrade test

```powershell
pwsh tests/upgrade/run.ps1                 # pinned version
pwsh tests/upgrade/run.ps1 -SpecKit v1.5.0 # a candidate version
```

## What is built

| Piece | Path | State |
|---|---|---|
| `common` extension | `extensions/common/` | Built. Blind review, claims check, cold read, completion report, approval preview/apply/bind/check. |
| `engineering-checks` extension | `extensions/engineering-checks/` | Built. Challenge, architecture check, guard, intake, done checks, end-to-end scenarios, PR and merge-queue scripts. |
| Workflow as code | `extensions/engineering-checks/workflow/` | Built. The approved Definition of Workflow as data (`workflow.default.json`); `move-state.ps1` is the only way state changes and checks the policy first; `manager.ps1` pulls within WIP limits, finds hung work and writes what waits on the operator. Board adapters: GitHub (the issue's built-in Status) and a file board for tests. WIP limits and hang times are placeholders until the operator sets them. |
| Adoption | `workflows/adopt/`, `scripts/adopt-*.ps1` | Built. The `nkda-adopt` workflow: board set-up, docs conversion plan (approved by the operator) applied with `git mv`, reconcile dry run (approved by the operator) applied through recorded moves, carry-over from the old system, and a final check. |
| Refining | `workflows/refine/` | Built. The `nkda-refine` workflow. |
| `engineering` preset | `presets/engineering/` | Built. Wraps stock `specify` (the Agreed gate) and `implement` (Definition of Done). |
| Engineering overlays | `workflows/overlays/` | Built for `speckit`, `bugfix` and `assess`. |
| `engineering` bundle | `bundles/engineering/` | Manifest written. Installing it needs the catalogues, which need a release. |
| Upgrade test | `tests/upgrade/run.ps1`, `.github/workflows/upgrade-test.yml` | Built. Passes on v1.5.0. |
| `architecture`, `testing`, `docs` extensions | | Not built yet. |
| `content` extension, preset, `content-item` workflow and bundle | | Not built yet. |
| Catalogues | `catalogs/` | Not built yet. They need a first release to point at. |

## What building it established (Spec Kit v1.4.1, code and probe)

- **A non-zero `shell` exit fails the step and stops the run.** Confirmed in code and by probe, so D3 holds.
- **Guards block only on exit 2.** On a timeout or a dispatcher error, the dispatcher returns 2 and blocks. A handler's own exit code is passed through, so a guard must exit 2 to block. If the guard's command can't be found, it lets the call through. The upgrade test checks the guard really blocks.
- **A guard's `scripts:` path is relative to the extension**, for example `ps: scripts/guard.ps1`. Spec Kit adds `pwsh` itself. Written any other way, the guard silently allows everything.
- **Overlay anchors must be stock step ids.** An overlay can't anchor on a step it adds itself. Steps inserted at the same anchor keep the order they appear in the file.
- **The bundle schema is `1.0`**, not 1.1 as the design says. It has no `provides.bundles`.
- **The stock `bugfix` and `assess` workflows are not installed by `init`.** Each needs `specify workflow add`.
- **Not built yet: the design's do-while loop round `implement`.** For now, a failed done check stops the run, and you resume it after the fix. The next thing to try is an overlay that replaces `implement` with a loop.
