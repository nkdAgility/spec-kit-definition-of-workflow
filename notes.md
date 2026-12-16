# Notes from Martin

- 2026-11-18: The catalogue is a new repo, `nkda-speckit` (decided in speckit-cleanroom; see its `notes.md` and `design-engineering.md` §12).
- 2026-11-18: Martin's instruction: the intended workflows (feedback, bug, feature, feature with riders) are stored here as part of this repo's spec, as its Definition of Workflow (`spec/definition-of-workflow.md`). Still a draft; not approved.
- 2026-11-18: Martin's instruction: create the repo on GitHub, private. Created as `nkdAgility/nkda-speckit` (private); `origin` set. Nothing pushed.
- 2026-11-18: Martin: he must approve the layout of this repo. Not yet approved. The `spec/` folder was chosen by the agent, not by Martin, and is part of what needs approval.
- 2026-11-18: Martin wants a core policy on incremental workflow changes, so the workflow can be inspected and adapted. Wording not yet given or approved.
- 2026-11-18: Martin's decision: "approve the layout". The layout shown to him, including the `spec/` folder and the named files in `extensions/common`, is approved and recorded in `spec/layout.md`.
- 2026-11-18: Martin's decision: two Definitions of Workflow, one for engineering and one for content, as two files (`spec/definition-of-workflow-engineering.md`, `spec/definition-of-workflow-content.md`). Layout updated to match. Both workflow files are still drafts, not approved.
- 2026-11-18: Martin's decision: approve the whole spec first, then adapt it as each repo is adopted. Both Definitions of Workflow, both designs (now in `spec/`) and the workflow-change policy are approved, with best-effort defaults for every open question, each listed in its file.
- 2026-11-18: Martin: speckit-cleanroom is throwaway. Everything that matters lives here.
- 2026-11-19: Martin's standing decision: pushing to this repo needs no further say-so.
- 2026-11-19: Martin's decision: adopt an engineering repo before building the content pieces. The pilot is azure-devops-migration-tools.
- 2026-11-19: Martin's decision: Feedback can be built as Feedback, going through the states itself, when it is small and on an existing feature. Otherwise it becomes a Bug or Product Backlog Item, a rider, or is removed. The Definition of Workflow's 'no code for feedback' needs rewording to match; wording not yet approved.
- 2026-11-27: Martin's decision (supersedes 2026-11-19): the wait states are named Refined (after Refining) and Specified (after Specifying), as the board's NKDA-STATE options already are (corrected 2026-11-30, Martin: "The board's options are Refined and Specified ... use them"; no states are renamed or added). The gate out of Ready to build is Agreed (spec agreed in his words, no open decisions). The term "Definition of Ready" is not used. Package is retired: a WP is one option or several grouped, with one spec and one PR.
- 2026-11-19: Martin's decision: when an item is pulled from Approved into Refining (a free Refining WIP slot), it is given a WKR. The same WKR manages it from Refining through to Closed or Removed.
- 2026-11-19: Martin's decision: a work item type called Package groups items (for example several Feedback items) that move through the states as one. The Package is the parent (GitHub sub-issues, ADO parent/child); the WKR points at the Package, not its children. Using Package is optional per repo.
- 2026-11-19: Martin's decision: each WKR watches its backlog item (and its children) for changes. A manager runs the watchdog: it respects the WIP limits, checks each WKR is moving or waiting for a known reason, and brings problems to Martin's attention.
- 2026-11-19: Martin's decision: Output Done and Outcome Done each pass when 100% of their deterministic measures pass and their probabilistic measures reach 85% confidence, unless the agent thinks it can do better at a reasonable resource cost. Wording for the Definition of Workflow not yet approved.
- 2026-11-19: Martin's decision: adopting a repo includes a reconcile. Work already in flight is brought onto the new workflow, and the workflow is set up on the repo's board.
- 2026-11-19: Martin's rule: a Definition of Workflow defines only the way of working. Nothing else is permitted in it.
- 2026-11-19: Martin's decision: in every target repo the source of truth lives in docs/specs/ (detail: docs/specs/lexicon.md, architecture.md, rules.md, seams.md, and docs/specs/{system}/ per system). docs/ is the area for people (guides, adr/). .agents/ holds agent set-up only. On adoption, existing docs are converted to this layout, using git mv where possible to keep history.
- 2026-11-19: Martin's decision: each WP is a board item that moves through the states itself, with its own PR. A WKR manages one or more WPs.
- 2026-11-19: Martin's decision: a WKR's item is a Package or a multi-part Product Backlog Item. It sits in In Progress while its sub-items (the WPs) flow through the states. This reverses the earlier Package rule that only the Package moves; the Definition of Workflow wording is not yet changed.
- 2026-11-19: Martin's rule: state labels are hard denied. An item's state is the board's built-in status (on GitHub, the issue's built-in Status), never a label.
- 2026-11-19: Martin's rule: a repo's website (in azure-devops-migration-tools, the Hugo site under docs/) is not touched by adoption or by the docs layout. Its files are not moved, edited or added to.

- 2026-11-19: The spec root is a per-repo setting, `specRoot` in `.specify/memory/workflow.json` (default `docs/specs`). Where `docs/` is a website it lives outside it; migration-tools uses `platform/specs/`.

- 2026-11-19: A repo's own rules are followed, never overridden by the shared defaults. Where a repo sets a stricter bar (migration-tools: auto-merge only at 90% confidence or higher), the repo setting holds it (`mergeMinConfidence`) and the scripts enforce it.

- 2026-11-20: When Auto-fix is on for a pull request, its review comments are dealt with without asking: each is fixed, replied to with the commit that fixed it, and its thread resolved. One that is not fully fixed is replied to saying what is left, and stays open until it is.

- 2026-11-20: Martin never runs anything on the command line. Agents run every command, workflow and gate step; Martin decides and approves in chat, and an agent carries his answer into the run (a gate's verdict input), never answering a gate for him.

- 2026-11-20: The item being in its state is the approval: Martin moves it on the board or tells an agent to move it. Nothing procedural is written on issues, or anywhere else: no approval lines, no move records, no worker names. The workflow keeps its own records in the main checkout's .specify/manager/board-state.json.

- 2026-11-21: Specs are not kept (Martin). Each item has one folder, specs/<issue>-<name>/, holding its record (item.md) and Spec Kit's spec, plan and tasks, committed on the item's branch so it shows in the PR. Once the outcome checks pass, what was decided and built is written into the docs (specRoot) and the folder is deleted in the same PR, before it is marked ready.

- 2026-11-23: Doing things properly beats doing things fast (Martin). An option that saves time by cutting a corner is not valid while a proper option exists.

- 2026-11-26: The operator runs only the commands the workflow reserves for them (`operatorOnly`); agents run everything else. Replaces the 2026-11-20 note "Martin never runs anything on the command line".

- 2026-11-29: Agents challenge Martin where they think he is wrong, with the reason, rather than accepting what he says (Martin).

- 2026-11-29: Everything in nkda-speckit core works for every repo that syncs from it (Martin). A repo-specific shape (layers, systems, tools) is a per-repo setting, never a core default that only fits one repo.

- 2026-11-29: Paid resources are kept to a minimum (Martin): CI runs cost money. Changes are made and validated locally, then pushed together; review comments are all addressed first, then pushed once, never one push per comment.

- 2026-11-30: Permanent names (Martin): every name that cannot easily be changed later without a lot of work is listed in the spec and approved with it. A new permanent name needed part way through blocks the item until the operator approves it.

- 2026-11-30: Scope of the nkda-speckit session (Martin): it manages nkda-speckit, and in subscribing repos only adapts the nkda-speckit pieces. It never takes any action that affects a product.

- 2026-11-30: Adoption ignores WIP limits (Martin): items go to the state their evidence supports, then the board is worked down until each limit is met. Limits are never raised to fit the adoption.

- 2026-11-30: The board is canonical (Martin: "What it says in github is canonical"). nkda-speckit follows the names on GitHub (states, fields, options); it never asks for them to be added or renamed to match nkda-speckit.

- 2026-11-30: One owner (Martin): the nkda-speckit session holds full control of nkda-speckit and its sync into subscribing repos. Every change goes through it only; no other session changes nkda-speckit or syncs it.

- 2026-12-01: Grouped work (Martin): the intent is to minimise GitHub Actions consumption. A parent issue holds its items as sub-issues, with one spec on the parent. The spec groups the items into work packages (sections, not issues). One worker owns the parent and builds one branch and one PR per work package. An item rejected from the parent leaves it and gets its own spec. The test for any change here: does it cut Actions runs?

- 2026-12-02: Outcome Done is the operator's decision on the signal. The evidence for it may be runnable checks, or the operator looking at it and approving; each item says which. Adopted items' prose outcome checks are not rewritten as commands. (Replaces a 2026-12-01 note that said they were.)

- 2026-12-02: nkda-speckit's own work is tracked as issues in nkdAgility/nkda-speckit (Martin), each with its type and NKDA-STATE. Notes go on the issue; specs and other item documents are kept as artifacts on the issue, not in the repo.

- 2026-12-02: nkda-speckit runs in lite mode (Martin): all work state is on its issues; no pull requests; one item at a time, committed directly to main.

- 2026-12-02: Agent requests to nkda-speckit (Martin): this session files them, approves them and takes them through the process itself. It asks Martin only when a request conflicts with stated intent, or when there is a better way than the one asked for. Rule text still needs his approval of the exact wording.

- 2026-12-02: Name the role, not the person: nkda-speckit's text says "the operator", not Martin's name (the operator's instruction).

- Docs may carry a short ban list: a "Forbidden:" line on a rule, and a "Not:" line in the glossary for retired names, so reviews and the lint can check against them. Everything else in the docs is stated positively. (#15, ADMP adoption)
- 2026-12-02: The manager hands work items to workers, and each worker works its item to completion: through every state to Closed, its own retro and close included. The manager makes only these moves: an item out of Proposed on the operator's word (to Approved, to Removed with his reason, or to Closed naming what did it), and the first state of an item it files. (Changed 2026-12-04, #121.) It takes no other part in an item's states or its close: when a slot frees, it hands the item to a worker, and the worker moves it in.

- 2026-12-03: Managers stay in their lane (the operator). They never pass nkda-speckit proposed rule changes, wording or fixes; they pass only the information needed to assess the rule (what happened, where, the evidence). nkda-speckit decides the change; the operator approves its wording.

- 2026-12-03: No duplicate items, ever (the operator). A Bug, Feedback item or feature is never filed when the board already holds it.

- 2026-12-03: The Hub sync goes directly to the Hub's main (the operator), not through a pull request.

- 2026-12-03: A detached HEAD is not approved (the operator). A worker's worktree is always on its item's branch.

- 2026-12-03: Gatekeeper on every change this session proposes or makes (the operator): before proposing it, ask: is this a good idea? Is it good practice? Is there a better way that is more consistent with what already exists? Say the answer when it changes the proposal.

- 2026-12-03: Policies, not rules (the operator). Some policies are general; some belong to a workflow move. nkda-speckit defines the general policies and those for its own states; each repo's workflow adds its own move policies and further general ones. Every policy is referable by an ID.

- 2026-12-03: An item's documents (designs, reviews) live as artifacts on its issue, never as local files in nkda-speckit (the operator).

- 2026-12-03: Prove once where it lands (the operator: 'we run the tests... they pass, we merge'). The combined result is proved in the merge queue, not each PR on its exact commit.

- 2026-12-03: The operator: run all the appropriate end-to-end scenarios, then merge if they pass. No separate proof ritual.

- 2026-12-03: Commits name the issues they finish with 'Fixes #N' (or 'Fixes owner/repo#N' across repos) so the issues close automatically (the operator).

- 2026-12-04: Applying Expedite to an item requires the operator's explicit approval (the operator).

- 2026-12-04: Before the operator is asked to approve a spec, every assumption in it is listed and validated (the operator).

- 2026-12-04: Every number an agent writes says whether it is an issue or a pull request (and its repo when not obvious), and is a link wherever it can be (the operator).

- 2026-12-04: At the start of every session, and before any sync, check the latest Spec Kit release (gh api repos/github/spec-kit/releases/latest) against the version pinned in wkr.md, and tell the operator, with a link, when a newer one is out (the operator).

- 2026-12-07: A worker's PR names its item with 'Refs #N', never a closing keyword: the merge must not close the item; it closes when it reaches Closed (the operator, #133). nkda-speckit's own commits still use 'Fixes #N' (the 2026-12-03 note).

- 2026-12-07: No new work is started on a repo that has an open PR. A sync to ADMT or ADMP updates the open sync PR's branch, or waits for it to merge, and never opens a second PR (the operator).

- 2026-12-07: All work in hand is finished before any new work is started. No exceptions (the operator).

- 2026-12-09: Every merge this session does is an admin merge (gh pr merge <n> --admin --merge), never the merge queue or auto-merge; a sync PR to ADMT or ADMP is admin merged as soon as it is opened, without asking (the operator).

- 2026-12-16: Feedback to this repo arrives as issues in nkdAgility/spec-kit-definition-of-workflow, filed by the repo's manager: what happened, where, the evidence, and a link to each original retro note on its item's issue. Retros are linked, never copied; `feedback/` takes no new files (the operator). Replaces the 2026-12-02 note that this session files agent requests itself.

- 2026-12-16: A change to a repo's own workflow or settings is that repo's manager's to make. When a manager asks this session for one, the answer is a refusal that tells the manager to make the change itself; this session changes only what nkda-speckit syncs (the operator).

- 2026-12-16: CI runs the tests on Windows until the unit tests pass on Linux; then it moves to Linux only (the operator).


- 2026-12-16: No agent, this session included, writes a comment on an issue or pull request without the operator's approval of that comment (the operator).

- 2026-12-16: One issue per root cause, and work fixes root causes. A new finding that matches an existing root cause adds its source (repo and item, with a link to the retro that found it) to that issue's References list in the body; it never opens a new issue and never adds a comment. The References are built from the retros (the operator).

- 2026-12-16: Every issue is linked back to the retro or retros that found it, so its lineage can be followed: a root-cause issue's body lists each source (repo and item, with a link to its retro) and each issue folded into it; an issue closed into a root cause gets a 'Root cause: #n' line in its body (the operator).

- 2026-12-16: Whenever a new finding is linked to a root-cause issue, the issue body is reconciled, not just appended to: its statement of the cause, its known impacts and its references are rewritten to reflect everything now known, including the impacts the new source adds (the operator).

- 2026-12-16: One CI run at a time across every workflow in this repo, and at most one queued (concurrency group 'ci', never cancel-in-progress); a newer run replaces the queued one. Push in batches, never one commit per push (the operator).


- 2026-12-16: A failure is never found on CI (the operator). The tests run locally first, riskiest first, stopping at the first failure; the pre-push hook (.githooks/pre-push, core.hooksPath) runs build.ps1 -Stage Test before every push.

