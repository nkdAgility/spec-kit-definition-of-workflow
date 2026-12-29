# Definition of Workflow: engineering

## Names

- **WKR:** the chat that delivers one item, or one parent and all its items. It is given when the item or parent is pulled into Refining, and stays with it until it is Closed or Removed.
- **WP (Work Package):** what one pull request delivers: one item on its own, or a section of a parent's spec that lists the items built together. It is not an issue and not a level on the board. Each WP is built on its own branch from `main` and delivered by its own pull request.
- **Spec:** the Spec Kit working spec. Each item has one folder, `specs/<issue>-<name>/`, holding its record (`item.md`: Purpose, paths, and decisions; the operator's approvals are kept in board state, never in the record) and Spec Kit's `spec.md`, `plan.md` and `tasks.md`. A repo chooses where that folder is kept, with `itemDocs` in its `workflow.json`: `files` (the default), where it is committed on the item's branch, or `artifacts`, where it is a local working copy that is never committed and each file in it is published as a Markdown artifact on the item's issue, which is the record the checks read. Either way, specs are not kept: once the real-system checks have passed, what was decided and built is reconciled into the docs; with `files` the folder is deleted in the same pull request, before it is marked ready.
- **Source of truth:** the repo's documentation, kept up to date as each item is built.

## Types

| Type | What it is |
|---|---|
| Product Backlog Item | Something new. |
| Bug | A fault in something that exists, which can be shown to happen. |
| Feedback | A small change to, or point about, something that exists. It is assessed first, and may or may not be built. |

A parent is a Product Backlog Item that groups several items, to keep GitHub Actions runs to a minimum:

- There are two levels only: the parent, and its items as sub-issues. There is no level between them.
- The parent has one spec, which covers every item. The items have no specs of their own.
- While the parent is specified, its spec groups the items into WPs.
- One WKR owns the parent. It builds each WP on its own branch from `main`, with one pull request per WP.
- The parent waits in Building while its items move through the rest of the states with their WPs, and is Closed once they are all finished.
- An item the operator rejects from the parent is removed as a sub-issue, becomes its own item, and is specified on its own. The parent's spec drops it from its WP.

## State categories

Every state belongs to one category, and the category says whether work on the item has started.

| Category | Meaning |
|---|---|
| Proposed | Work has not started. |
| In Progress | Work has started. |
| Completed | Finished: done. |
| Removed | Finished: dropped. |

## States

The four categories are the core: **Proposed** (not started), **In Progress** (started), **Completed** and **Removed** (finished). Every repo has at least one state in each, and exactly one in Completed and one in Removed. A repo chooses its own states in its `workflow.json`: the states below are the template it starts from, and it may rename, remove or add states. Each state has its own WIP limit. A wait column holds items until the next state has a free slot, or until the operator decides.

| # | Category | State | Kind | Policy to leave |
|---|---|---|---|---|
| 1 | Proposed | **Proposed** | wait (the operator) | **Decided:** the item is in Approved. The operator moves it, or tells the manager to move it; that is the approval. A worker never moves an item out of Proposed. Nothing is written on the issue. If he says no, the item goes to Removed with a reason. An item already done in code goes to Closed, with a "Done by:" line naming the commit or pull request that did it. |
| 2 | Proposed | **Approved** | wait | **Assigned:** when Refining has a free slot, the oldest candidate is pulled (in the pull order) and given a WKR, a new one or the one it names. |
| 3 | Proposed | **Refining** | work | **Refined:** each WP records: (1) for each option, by type: a Product Backlog Item, its intent and outcome, what a customer can do afterwards that they cannot today, and the hypothesis and the signal that would show it; a Bug, that it happens, reproduced on `main`, with what happens and what should; a Feedback, the existing feature it changes and what changes; (2) for a WP of several options, unless all are Bugs: its own intent and outcome, what a customer can do once all of them are delivered together; (3) its scope: what it includes (each option by id), what it excludes, and the `paths` it may touch; (4) that each step in its plan is a vertical slice: it says where a user sees or uses the result (`Shows:`), and names each of the repo's layers (`sliceLayers`, if it sets them) or "not needed: <reason>". The operator's approval cannot be recorded until every step passes. Its approach and paths have been checked against the repo's architecture rules with no open findings, and the operator has approved the WP as written, or it was approved automatically (`autoApprove`). |
| 4 | Proposed | **Refined** | wait | **Pulled:** when Specifying has a free slot, the item is pulled, and "started" is recorded. |
| 5 | In Progress | **Specifying** | work | The spec meets its type's bar (below). The spec names the end-to-end scenarios that apply. The operator has approved the spec, whatever the item's type: a "Spec agreed:" line in his words, or automatic approval where `autoApprove` covers the type. |
| 6 | In Progress | **Specified** | wait (the operator) | **Agreed:** a "Spec agreed:" line in the operator's words, and no open "Decisions for the operator". |
| 7 | In Progress | **Building** | work | **Output Done** (below). |
| 8 | In Progress | **In review** | work | **Merged:** the PR names the item, passes CI, has been reviewed by every automated reviewer (or 10 minutes have passed since the last push with no review), has every finding fixed and its thread resolved, and merges through the merge queue. |
| 9 | In Progress | **Validating** | wait | **Outcome Done** (below). After merge and release, the item waits here until its signal can be read, including validation with real users, recorded as a wait. Every type goes through Validating, Bugs included: a Bug closes only once its check on the released work passes (the operator, 2026-12-16). |
| 10 | Completed | **Closed** | | "Finished" is recorded. |
| – | Removed | **Removed** | | A reason is recorded. |

A parent moves through the states itself until Building, and waits there while its items are worked. Its items wait in Approved until then. Each item enters Building when its WP is started, and moves on with its WP through Validating and In review to Closed when the WP's pull request merges. The parent is Closed when every item is Closed or Removed and at least one is Closed. If every item is Removed, the parent goes to Removed.

The merge method is the repo's `mergeMethod` in `workflow.json`: `squash` (the default), `merge` or `rebase`.

**Validating always follows merge and release:** In review, merged and deployed, then Validating. An outcome can only be read after release.

**Pull order:** an item tagged `Expedite` first, and it may enter a state that is full; then an item in the current focus (the repo's `focus` tag); then the oldest. `Expedite` counts only with the operator's explicit approval, recorded in his words (`record-approval.ps1 -Id <n> -Name Expedite -Words "<his words>"`). An agent never adds the tag on its own. Without the approval, the tag is ignored and the item is pulled in the usual order.

**Moving forward.** An item moves to the next state as soon as the policy to leave its current one passes; nobody has to move it. Checks that a script can run are run automatically. A decision of the operator's pauses the item until he gives it. A pull from a wait column happens as soon as the next state has a free slot, in the pull order. Every move records its reason. The policy is checked whenever the item's evidence changes (the `auto-advance` hook, after each write to the item's record or reviews), on every manager pass, and on the watch timer while the item waits; a worker never says a stage is done unless the move has succeeded.

**Config is fixed per item.** An item keeps the `workflow.json` it had when it entered Refining. A later change applies to items that enter Refining after it, and to one already under way only when the operator says so. A sync writes only tracked files and leaves nothing untracked in a worker's worktree.

**Retrospective.** Before an item closes, its worker runs `retro`: a blind reviewer reads the worker's transcript, turn by turn, against the Definition of Workflow, the worker rules and the repo's rules, and reports deviations, constraints the process imposed, every correction the operator had to make, and the changes needed, each with the turn quoted. The note is kept as `retro.md` on the item's issue. The manager passes its link to the nkda-speckit session, which brings the operator any rule change, worded exactly, for his approval. An item cannot be Closed until its note exists.

**Releasing a change to the shared workflow.** A change to nkda-speckit is synced into a repo by the nkda-speckit session only, once the operator has approved its wording: straight to `main` where the repo allows it, otherwise through a pull request. The repo's MANAGER is told when it reaches `main`.

**Importing a backlog.** When a repo adopts the workflow, a backlog kept in files is imported with `import-backlog.ps1`. A dry run first lists each item with its type and state. Once the operator approves the list, each item becomes an issue of that type in Proposed, linked to its source file.

**Items never move back.** An item only ever moves forward, or to Removed. When it is stuck, it keeps its state and is tagged `blocked` plus one tag saying why, so the manager and the worker know what needs doing: `spec-reconcile-required` (the agreed spec cannot be met as written) or `more-information-needed` (an answer the worker cannot find itself). With `spec-reconcile-required`, the worker revises the spec, records what it found, and asks the operator to approve the new version; the product code the revision affects is not changed while the tag is on, and the rest of the work carries on. When the cause is settled the tags are removed (`set-blocked.ps1 -Clear`) and the work carries on. If the operator does not approve a revised spec, the item stays tagged until he decides.

**Watching.** Each WKR watches its item, and a parent's WPs, for changes and acts on them. A manager runs a watchdog: it pulls work only within the WIP limits, checks every In Progress item is either moving or waiting for a known reason, restarts a hung step once, checks in with each worker on a cadence, asking whether it is following the rules, whether it is still working, and what it needs to move forward, and brings anything it cannot resolve to the operator's attention.

**Questions.** A question reaches the operator only when the spec cannot be reconciled with what the item needs, and the review in `ask-approver` leaves two or more valid options. Every question has an id on the item (`Q-1`, `Q-2`, …) and an entry in its Questions section while it is open: the question, who it is for, and `open`.

- A question for the reporter or a customer is asked on the issue or work item, as its own comment naming the id. The item is tagged `blocked`, waiting on the reporter.
- A question for the operator is asked in chat, never on the issue, and the item is tagged `blocked`, waiting on the operator.
- When the answer arrives, it is reconciled into the spec and the files it affects, and the question is removed. The answer is not kept as a line of its own: the spec says what was decided, and the version history of the item's documents shows the change.
- A question already answered is never asked again. It is asked again only if the spec later cannot be reconciled with what is needed.
- The manager lists every open question across items and repos, oldest first, with its item, its id and how long it has waited.

## The spec's bar, by type

Every item goes through every stage and writes every section its type asks for. A small item does the same, just smaller: each section is as long as the item needs, and a one-line change can have a one-line section.

| Type | Bar |
|---|---|
| Product Backlog Item | Each of these is complete and closed: Spec, Personas, Red team, MCP story, API story, Refactor assessment. |
| Bug | The reproduction, the cause and the proposed fix. |
| Feedback | Light: the outcome and the checks, and the existing feature it changes. |

## Architecture steps

Architecture is the bedrock of the system. These eight steps are mandatory. Each is its own step, run by its own checker, and is complete only when its evidence is in.

| Step | Rule | Evidence |
|---|---|---|
| 1. Screaming | Folders, modules and names say what the business does. | Every folder, module and name touched, and the term in the lexicon that each one matches. |
| 2. Hexagonal | The core depends on no infrastructure. Storage, web, API, MCP and outside services are adapters behind ports the core owns. | What the core code touched references, and the port and adapter of each outside service. |
| 3. Modular monolith | Each module owns its data, and others reach it only through its contract. | Every call and data read between modules, and the contract each one goes through. |
| 4. API and MCP | The API and the MCP tools are adapters over the same use cases, with the same names. | The API operation and the MCP tool of each use case touched, side by side. |
| 5. Everything is in the docs | Systems, seams, interactions, data contracts, storage locations, authentication and access are all written in the architecture docs. | The line of the docs for each one touched, next to the code it describes. |
| 6. One architecture | There are no contradictions and no duplicate names. | Each name and fact touched, and the one place that defines it. |
| 7. Docs come first | An approved change is written into the docs as if it had always been there, and the code is then fixed to match. | Each place where the docs and the code differ, or the lines that show they agree. |
| 8. Only needed dependencies | Each page, API call and MCP tool loads only what it uses. A change breaks this rule when it adds loading that isn't used, or makes existing unused loading worse. Unused loading that this item caused is a finding, even when it is already on main. Any other unused loading already on main is a note, and goes to the item that fixes slow loading. | Everything each page, API call and MCP tool touched loads, followed from its entry point to storage, and where each thing is used. |

Every line of evidence names a file and line that the checker opened. A line that does not is marked unverified, and the step still needs at least one verified line of code and one of the docs. A step ends as holds, broken or not affected, with a reason. Each step also checks the repo's own architecture rules for its subject. A step that gives no usable evidence in three runs stops the work, and the operator is told which step and why. The operator's next reply allows three more runs.

All eight steps run on each proposal before it goes to the operator, again once it is in the docs, and on finished code before review. Questions, go-aheads and messages do not start them. An architecture opinion given in chat says that it has not been checked. No proposal passes with a rule broken, and in finished code each broken rule is a blocker.

When the integrated docs are checked, only a fault in the docs holds the request. A fault that is only in the code goes on the leftovers list once, for the operator to decide, unless it is lost data or a security or privacy hole.

Every check covers the whole product, filtered to the parts this item touches. Those parts are everything the item has changed since it started, in every pull request, merged or not, and all other code, screens and docs that hold the same rule, name or data, or that use what it changed. Every round has this same scope.

From the second round on, a new finding in code that has not changed since the last round is a blocker only if it is lost data or a security or privacy hole. Any other goes on the leftovers list once, for the operator to decide.

## Output Done: we built it right

1. Up to date with `main`.
2. A fresh full build passes.
3. The full test suite passes.
4. The docs are reconciled:
   - every system the change touches has its docs updated to describe what the item added, named on the item under `## Docs updated` with a phrase the doc contains; or it is marked unchanged with a reason that was in the spec the operator approved;
   - every discrepancy is Resolved or N/A.

   Before the pull request is marked ready, the item's folder and every temporary workflow file (`.specify/bugs/`, `.specify/assessments/`, `.specify/reviews/`, `.specify/wkr/`) are removed in the same change, so nothing temporary reaches `main`.
5. The architecture check has no open findings.
6. The blind review and the eight architecture steps, run on the whole product filtered to the parts this item touches, have no open blockers. Minor findings are listed in the completion report and never hold a merge. The reviewer sees only the product, the item and the rules, never the worker's reasoning. There is one review per head commit.
7. The completion report says what was done, how it was tested, and what was not done.
8. It works on the real system: the end-to-end scenarios the spec names pass in the merge queue, on the combined result.
9. The operator has approved, together, every small change made to the spec while building. A small change made for a good reason does not stop the work. A change is small when the scope and outcome stay as approved, every acceptance check still stands, and it changes no permanent name, data contract or rule for who can see or do what. Any change they reject is put back.

## Outcome Done: did we meet the intended outcome

Bugs have no Outcome Done: a Bug is finished when it is fixed and passes Output Done. For every other item, Refining records either its own Outcome Criteria (the hypothesis, the signal that would show it, and a read-by date) or the goal whose signal it contributes to. An item whose signal belongs to a goal closes at release, and the goal carries the "Outcome:" line. Otherwise Outcome Done is reached when the signal has been read after release and gives the operator enough evidence to decide: met, not met, or inconclusive, recorded as an "Outcome:" line in his words. If the read-by date passes with no signal, the operator decides. Impact (the business result) is not judged per item.

## Passing Output Done and Outcome Done

They are separate gates, and the same policy applies to each one on its own:

- **Automated checks:** every check a script or test runs and judges by its result must pass, 100% of them.
- **Manually run validation:** every validation the WKR carries out and judges itself has a confidence figure. Together they must reach at least 85%.

A gate passes when all of its automated checks pass and its manual validation reaches 85%, unless the WKR judges it can raise the confidence at a reasonable resource cost. In that case it does that first and records why. The confidence figure and its reasons are recorded with that gate's evidence. If any automated check fails, or the confidence is below 85%, that gate does not pass and the item does not move on.

For Output Done, the automated checks are the build, the tests and the docs check; the end-to-end scenarios run in the merge queue, and the manual validation includes the reviews and runs on the real system that the WKR inspects itself. Outcome Done is not a set of checks: it is the operator's decision on the signal.

## Product outcome and worker outcome

- **Product outcome:** what the product is being improved towards now, in the operator's words. It decides which work is selected. It is recorded in `.specify/memory/product-outcome.md` as `Outcome: <what>` and `Words: <what the operator said>`. No spec is started without one: Refined to Specifying fails until it is there.
- **Worker outcome (the Purpose):** the one outcome a worker exists to deliver. It governs the worker's focus. A worker cannot start Building without it: Specified to Building fails unless the item record's front matter has `purpose:` and `paths:`.

## The worker's Purpose decides scope

A worker delivers one outcome, its Purpose. The item's record, `specs/<issue>-<name>/item.md`, opens with it, in one or two sentences, and with the `paths` the item may edit. Refining writes both, and the operator agrees them when he agrees the spec.

- Asked for something outside it, the worker answers: "This worker is working on {Purpose}; {the ask} is outside it. Do you want to add it to my scope?" It acts only on a yes, then adds it to the Purpose.
- A problem it finds while working on its item is its to fix within it: a bug, a gap, a leftover or a failing test. Only a problem too large for the item goes to the operator, through the manager, and the operator decides.
- A bug or a required refactor is never handed back: the Definition of Done places it.

Product code (`productPaths` in `.specify/memory/workflow.json`) is changed only for an item in Building or In review, or in Validating while its own pull request is still open, and only inside its `paths`, which it reaches only through Refining, the operator's approval of the spec and the Agreed gate. The guard blocks any other edit to it, including one on a branch with no item.

A worker's chat is named `[<type>#<id>][<state>] - <system> - <topic>`, for example `[BUG#3389][Specified] - e2e-harness - Clean leftovers before creating`. `<type>` is the type of the item the worker was created for: `BUG` for a Bug, `PBI` for a Product Backlog Item, `FBK` for a Feedback item. The chat is and renamed each time the item changes state.

The guard enforces it. An edit outside the `paths`, or a build, test or end-to-end run when the `paths` include no product code (`productPaths` in `.specify/memory/workflow.json`), asks the operator. The guard fails closed: if it errors, the call is blocked. A GitHub rate limit is not an error of the guard: it uses the pull request state it last read, lets a local edit through, and blocks only a push until it can read the state again.

## Draft until ready

A pull request is a draft while anything it needs is not in it: an uncommitted or unpushed change on its branch, a shared file not yet copied in, or an open check or rule. It is marked ready only when all of these are done. Any agent that edits a file on a branch with a pull request marks that pull request draft first.

Changes reach `main` by pull request. A repo whose `workflow.json` sets `directToMain` may also push to `main` directly, but only commits of the kinds it lists, each touching only that kind's paths. Such a change may be made in the main checkout without an item.

`operatorOnly`: commands only the operator runs. An agent that needs one gives it to the operator.

The guard enforces this. Before an edit, or a shell command that writes, on a branch whose pull request is not a draft, it marks the pull request draft, and blocks the edit if it cannot. It refuses `gh pr ready` and the ready-for-review mutation, and any `gh pr create` without `--draft`. A pull request is marked ready only through `pr-ready.ps1`, which first checks that the working tree is clean, the branch matches its remote, the shared copies match their source, the item meets the policy for In review (the build and tests included), and the pull request's required CI checks have passed. `open-pr.ps1` opens every pull request as a draft; `merge.ps1` marks it ready through `pr-ready.ps1`.

## Feedback

1. You tell the AI the feedback and who it came from. The AI writes a Feedback issue, shows it to you, and creates it when you say yes.
2. When it is assessed, you decide what it becomes:
   - **built as Feedback**, when it is a small change to an existing feature: it goes through the states with the light bar;
   - grouped with other options into one **WP**;
   - a **Bug** or a **Product Backlog Item**: the AI creates the new issue and closes the Feedback with a link;
   - **nothing**: the reason is recorded, and it goes to Removed.
3. No agent creates an issue without the operator's explicit approval in chat. Feedback from another agent is not filed: a problem it found is fixed by the item that found it. Nothing is kept only in a chat or a session. What is left is read from the backlog: when asked what remains, the answer is the board's open items.

**Briefs and issues.** A brief, an issue and a Refining record describe the problem only: what happens, where, and the evidence for it. They name no solution, design or fix. A worker treats its brief as a claim, never as the truth: it sets aside any solution the brief names, finds the actual problem, checks it against the system and the evidence, and assesses it itself.

## Tags

| Tag | Meaning |
|---|---|
| `Expedite` | Pulled first; not held by a WIP limit. Only with the operator's recorded approval. |
| `focus` (the repo's own tag) | Pulled after `Expedite`, before the rest; held by WIP limits. |
| `blocked` | Stuck; it keeps its state. A second tag says why. |
| `spec-reconcile-required` | The agreed spec cannot be met as written; a revised spec waits for the operator's approval. The product code it affects is locked. |
| `more-information-needed` | Waiting for an answer the worker cannot find itself. |
| `class-c-approved` | A recorded exception the operator granted. |
| `evidence-waived` | A recorded exception the operator granted. |
