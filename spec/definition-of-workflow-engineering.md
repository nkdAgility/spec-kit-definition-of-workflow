# Definition of Workflow: engineering

| | |
|---|---|
| Status | **Approved by Martin, 2026-11-19** (revised wording; first approved 2026-11-18 as a starting point). Changes follow `policies/workflow-change.md`. |
| Scope | How work moves from Martin saying something to the work being done, in every engineering repo. |
| Mechanics | `spec/design-engineering.md` covers the overlays, gates and checks. |

## Names

- **WKR:** the chat that manages one item, from the moment it is pulled into Refining until it is Closed or Removed. It points at the item, or at the Package if the item is in one.
- **WP (Work Package):** the work a WKR is carrying out.
- **Spec:** the Spec Kit working spec. It is temporary and is deleted once it has been reconciled into the docs.
- **Source of truth:** the repo's documentation, kept up to date as each item is built.

## Types

| Type | What it is |
|---|---|
| Product Backlog Item | Something new. |
| Bug | A fault in something that exists, which can be shown to happen. |
| Feedback | A small change to, or point about, something that exists. It is assessed first, and may or may not be built. |
| Package | A parent that groups items, for example several Feedback items, which move through the states as one. Optional: each repo says whether it uses it. |

In a repo that uses Package:

- The Package is the parent: GitHub sub-issues, or Azure DevOps parent/child links.
- Only the Package moves through the states. Its children stay where they are until they close with it.
- The WKR, the status comment, the spec and the checks all belong to the Package.
- Each child gets its own section and its own checks in the spec.
- The PR names the Package and every child, and closes them all.
- A child dropped from the Package goes back to Proposed as its own item.
- WIP limits count Packages, not children.

## State categories

Every state belongs to one category, and the category says whether work on the item has started.

| Category | Meaning |
|---|---|
| Proposed | Work has not started. |
| In Progress | Work has started. |
| Completed | Finished: done. |
| Removed | Finished: dropped. |

## States

Each state has its own WIP limit. A wait column holds items until the next state has a free slot, or until Martin decides.

| # | Category | State | Kind | Policy to leave |
|---|---|---|---|---|
| 1 | Proposed | **Proposed** | wait (Martin) | **Decided:** Martin approves spending effort on refining it, in his words. Where Package is used, the grouping is agreed here. If he says no, the item goes to Removed with a reason. |
| 2 | Proposed | **Approved** | wait | **Assigned:** when Refining has a free slot, the oldest candidate is pulled (an `Expedite` one first) and given a WKR. |
| 3 | Proposed | **Refining** | work | **Understood:** the right things are gathered. The source-of-truth docs for the area have been read, and the paths and scope are known. A Bug is reproduced on `main`. |
| 4 | Proposed | **Refined** | wait | **Pulled:** when Specifying has a free slot, the item is pulled, and "started" is recorded. |
| 5 | In Progress | **Specifying** | work | The spec meets its type's bar (below). Each outcome check is defined so a machine can run it: the system, the command, and what a pass looks like. |
| 6 | In Progress | **Specified** | wait (Martin) | **Definition of Ready:** a "Spec agreed:" line in Martin's words, and no open "Decisions for Martin". |
| 7 | In Progress | **Building** | work | **Output Done** (below). |
| 8 | In Progress | **Validating** | work (automated) | **Outcome Done** (below). If a check fails, the item goes back to Building. |
| 9 | In Progress | **In review** | work | **Merged:** the PR names the item, passes CI, and merges through the merge queue. |
| 10 | Completed | **Closed** | | "Finished" is recorded. |
| – | Removed | **Removed** | | A reason is recorded. |

**The order of 8 and 9 is set per repo:**

- **azure-devops-migration-tools and azure-devops-migration-platform:** Validating, then In review. The work is proven on the test organisations before it merges.
- **NKDAContent-Hub:** In review, then merged and deployed, then Validating.

**Pull order:** oldest first. An item tagged `Expedite` goes first.

**Moving forward.** An item moves to the next state as soon as the policy to leave its current one passes; nobody has to move it. Checks that a script can run are run automatically. A decision of Martin's pauses the item until he gives it. A pull from a wait column happens as soon as the next state has a free slot, in the pull order. Every move records its reason.

**Watching.** Each WKR watches its item, and the Package's children, for changes and acts on them. A manager runs a watchdog: it pulls work only within the WIP limits, checks every In Progress item is either moving or waiting for a known reason, restarts a hung step once, and brings anything it cannot resolve to Martin's attention.

**Questions.** Every question about an item has an id on that item (`Q-1`, `Q-2`, …) and an entry in its Questions section: the question, the options if any, who it is for, and whether it is open or answered. An answer is recorded against its id, quoted with the date and who gave it, so each question can be followed from asked to answered.

- A question for the reporter or a customer is asked on the issue or work item, as its own comment naming the id. The item is tagged `blocked`, waiting on the reporter.
- A question for Martin is asked in chat, never on the issue, and the item is tagged `blocked`, waiting on Martin.
- A reply names the id it answers. The WKR's watch records it against that question, wherever it arrives.
- The manager lists every open question across items and repos, oldest first, with its item, its id and how long it has waited.

## The spec's bar, by type

| Type | Bar |
|---|---|
| Product Backlog Item | Each of these is complete and closed: Spec, Personas, Rubber duck, Red team, MCP story, API story, Architecture check, Refactor assessment. |
| Bug | The reproduction, the cause and the proposed fix. |
| Feedback | Light: the outcome and the checks, and the existing feature it changes. |
| Package | The bar of its strongest child type, with a section for each child. |

## Output Done: quality checks on the change

1. Up to date with `main`.
2. A fresh full build passes.
3. The full test suite passes.
4. The docs are reconciled:
   - every area the docs map names for this change is updated, or marked unchanged with a reason;
   - every discrepancy is Resolved or N/A;
   - the spec folder is deleted in the same change.
5. The architecture check has no open findings.
6. The blind review has no open findings. The reviewer sees only the diff, the item and the rules.
7. The completion report says what was done, how it was tested, and what was not done.

## Outcome Done: it works for real

Every outcome check defined in Specifying is run against the real system and passes, including each child's or rider's checks. Martin agreed these checks at the Definition of Ready, so no further approval is needed here.

## Passing Output Done and Outcome Done

They are separate gates, and the same policy applies to each one on its own:

- **Automated checks:** every check a script or test runs and judges by its result must pass, 100% of them.
- **Manually run validation:** every validation the WKR carries out and judges itself has a confidence figure. Together they must reach at least 85%.

A gate passes when all of its automated checks pass and its manual validation reaches 85%, unless the WKR judges it can raise the confidence at a reasonable resource cost. In that case it does that first and records why. The confidence figure and its reasons are recorded with that gate's evidence. If any automated check fails, or the confidence is below 85%, that gate does not pass and the item does not move on.

For Output Done, the automated checks are the build, the tests and the docs check, and the manual validation includes the reviews. For Outcome Done, the automated checks are the scripted outcome checks, and the manual validation includes runs on the real system that the WKR inspects itself.

## Feedback

1. You tell the AI the feedback and who it came from. The AI writes a Feedback issue, shows it to you, and creates it when you say yes.
2. When it is assessed, you decide what it becomes:
   - **built as Feedback**, when it is a small change to an existing feature: it goes through the states with the light bar;
   - grouped into a **Package**, with other items;
   - a **Bug** or a **Product Backlog Item**: the AI creates the new issue and closes the Feedback with a link;
   - **nothing**: the reason is recorded, and it goes to Removed.

## Tags

| Tag | Meaning |
|---|---|
| `Expedite` | Pulled first. |
| `blocked` | Waiting on Martin's answer. The item keeps its state. |
| `class-c-approved` | A recorded exception Martin granted. |
| `evidence-waived` | A recorded exception Martin granted. |

## Not decided yet

- The WIP limit for each state.
- Whether a started item can go back to Proposed.
- How big Feedback can be before it must become a Product Backlog Item.
- In a repo that uses Package: whether every item must be inside one, and whether splitting one big item is also a Package.
- Where the source of truth lives: split between `.agents/` and `docs/`, or `docs/specs/{system}/`.
- Whether `Expedite` gets past WIP limits, who can set it, and how many items may have it at once.
