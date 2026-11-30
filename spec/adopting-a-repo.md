# Adopting a repo

| | |
|---|---|
| Status | The rule and the steps are **approved by Martin, 2026-11-19**. |

## Rule

Adopting a repo includes a reconcile: the workflow is set up on the repo's board (types, states and tags), and every open item is moved to the state its evidence supports, from a dry run Martin approves. Nothing is given a state its evidence does not support.

## Steps

0. **Install Spec Kit and the workflow pieces into the repo.** Adoption runs as a Spec Kit workflow (`nkda-adopt`), so the repo needs Spec Kit first.
   - `specify init --here --integration <the repo's agent> --script ps`. This writes `.specify/` (templates, memory, run state), the agent's command or skill files, and the guard hook in the agent's hook configuration. All of it is committed to the repo.
   - Add the stock workflows the overlays extend: `specify workflow add bugfix` and `specify workflow add assess`.
   - Install the pieces from this repo: the `common` and `engineering-checks` extensions, the `engineering` preset, the three overlays, and the `nkda-refine` and `nkda-adopt` workflows. Once the catalogues exist, this is one `specify bundle install engineering`.
   - Check that what `specify init` writes into `.agents/` fits the docs layout: `.agents/` holds agent set-up only.
1. **Set up the workflow on the board.**
   - Create any missing types: Product Backlog Item, Bug and Feedback, plus Package if the repo uses it. Existing items of other types are listed for Martin to decide on, not converted.
   - Add the states, each mapped to its category. On GitHub they are the options of the Status field; on Azure DevOps they are states in the process.
   - Create the tags: `Expedite`, `blocked`, `class-c-approved` and `evidence-waived`.
   - Write the repo's settings in `.specify/memory/workflow.json`: the order, whether it uses Package, the board details and the WIP limits.
2. **Convert the docs to the docs layout** (`repo-settings.md`).
   - Move each existing source-of-truth file into `docs/specs/` with `git mv`, so its history is kept. Where one file has to be split or merged, move it first, then edit it in a separate commit, so history follows the move.
   - Leave guides for people in `docs/`, and decisions in `docs/adr/`.
   - Strip `.agents/` down to agent set-up, and point its entry files at `docs/specs/`.
   - Strip .agents/ down to agent set-up, and point its entry files at docs/specs/.
   - List the repo's systems and their source paths.
   - Where a repo has nothing yet, create the layout with what is true today.
3. **Reconcile the work in flight (dry run).** For each open item, propose a new state from its old one. Then check that state's policy against the item's evidence. If the evidence doesn't support the proposed state, propose the state it does support, and list what is missing.
4. **Martin approves the dry run.** He gets one list: each item, its old state, its new state, and why.
5. **Apply it** through `move-state`, with "adopted from <old state>" as the reason for each move.
6. **Carry over from the old system.**
   - An item with a live WKR keeps it, and its WKR file is created from what the old system holds.
   - Status comments are kept.
   - Old state labels are removed only after the new states are set.
   - The repo's old Definition of Workflow is marked as replaced, and the old tool is switched off so it no longer sets the board's Status. The old definition is retired once the repo meets every intent.
7. **Check it with one manager pass.** Every open item must be in a valid state. A state over its WIP limit after adoption is listed and worked down: nothing new is pulled into it until it is back within its limit. Limits are never raised to fit the adoption. The attention list is shown to Martin.

## How Spec Kit runs it

`specify workflow run nkda-adopt` runs steps 1 to 7 in order:

| Step | Spec Kit step | Script or command |
|---|---|---|
| 1. Board | `shell` | `adopt-board.ps1` |
| 2. Docs plan | `prompt`, with a time limit | `commands/adopt-docs.md`, which writes `.specify/adopt/docs-plan.md` |
| 2. Martin approves the docs plan | `gate` | |
| 2. Docs moved | `shell` | `adopt-docs-apply.ps1`, which runs the plan's `git mv` lines |
| 3. Reconcile dry run | `shell` | `adopt-plan.ps1`, which writes `.specify/adopt/reconcile.md` |
| 4. Martin approves the dry run | `gate` | |
| 5. Apply | `shell` | `adopt-apply.ps1` |
| 6. Carry over | `shell` | `adopt-carry.ps1` |
| 7. Check | `shell` | `adopt-check.ps1` |

- A failing script stops the run, and a hung agent step is stopped at its time limit.
- At a gate, the run pauses. Martin resumes it with `specify workflow resume <run id> --input approve`, or stops it by rejecting.
- The run state in `.specify/workflows/runs/` records what has run, so a stopped adoption resumes where it left off.
- The guard blocks hand edits to board state and pushes to `main` throughout.

The scripts and commands are in `extensions/engineering-checks/`. The workflow is `workflows/adopt/workflow.yml`.
