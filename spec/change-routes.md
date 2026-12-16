# Change routes (draft for the operator's approval)

Every change to a repo travels one of four routes. A route says:
- what starts the change;
- who makes it;
- what the operator approves;
- how it reaches main;
- what evidence it leaves.

All four routes use the same board and the same guard. The guard decides what is allowed by the route a change declares, not by one-off exceptions.

## The routes

| | 1. Product engineering | 2. Content creation | 3. Repo workflow | 4. nkda-speckit core |
|---|---|---|---|---|
| What it changes | Product code, tests, infrastructure | Product copy and content | The repo's Definition of Workflow: `.specify/memory/workflow.json` and the repo's own rules | Anything nkda-speckit syncs: scripts, commands, overlays, presets, the default workflow, the guard |
| Started by | An approved item | A content item | A finding from a retrospective, a worker or the manager | A problem issue on nkda-speckit |
| Made by | The item's worker | The item's worker | The repo's manager, in the main checkout | The nkda-speckit session |
| The operator approves | WP, spec, outcome (as now) | The wording | The exact wording of any rule change | The exact wording of any rule, prompt or hook change |
| Reaches main by | Pull request and merge queue | The `content-item` workflow (not built; until then the `directToMain` content kind) | A commit straight to main | A commit here, then the sync to every repo |
| Evidence | The current Definition of Done | The approved wording and the diff | Finding, wording, approval, commit | Issue, wording, approval, tests passing, sync pull requests, managers told to pull |

Workers make changes only through routes 1 and 2. A finding about the workflow goes to the manager, and the manager decides whether it is route 3 or route 4.

## What gets built

1. **Recorded approval for routes 3 and 4.** `record-approval.ps1` gains a `-Change <id>` form. It stores the operator's words and the sha256 of the exact text approved, in board state under `changes`, as WP and spec approvals are stored now. A change is identified by its finding or issue number.
2. **The route on the commit.** A route 3 commit's subject starts `workflow:`. A route 4 commit is the sync itself, as now.
3. **The guard checks routes 3 and 4:**
   - **Route 3:**
     - an edit to `workflow.json` or the repo's rules is allowed only in the main checkout, never in a worker's worktree;
     - a push straight to main is allowed only for `workflow:` commits that touch only those files, and only when board state holds an approval whose hash matches the committed text.
   - **Route 4:** unchanged. Synced files reach main only through the sync.
   - The one-off `workflow.json` exceptions drafted on 2026-12-16 are dropped in favour of this.
4. **Route 4 as a script.** `change.ps1` runs the steps this session now does by hand:
   - check that the approval is recorded;
   - run the tests;
   - commit and push;
   - sync to every repo and admin-merge each sync pull request;
   - tell each manager to pull.

   The delivery plugin's `control-change` skill is the starting point.
5. **Route 2** is named in the guard and on the board, and waits for the content workflow.
6. **Tests** for each guard rule and for `record-approval.ps1 -Change`.

## Rule wording to approve

**manager.md** replaces the sentence added on 2026-12-16 ("You own this repo's Definition of Workflow...") with:

> You own this repo's Definition of Workflow: `.specify/memory/workflow.json` and the repo's own rules. Change them from what retrospectives and workers show. Bring the operator the exact wording, record the approval with `record-approval.ps1 -Change <finding>`, then commit it in the main checkout as `workflow: <what changed>` and push it straight to main. Pass to the nkda-speckit session only what needs a change to the files it syncs.

**worker.md**, added to its list of rules:

> You never change a workflow, a rule or a shared file. A finding about the process goes to the manager in one line.

## Open points

- **Route 3 rules:** which files count as "the repo's own rules"? The proposal: `workflow.json`, `AGENTS.md`, the repo's `CLAUDE.md` and its notes file. Not `.specify/extensions/**`, which is route 4.
- **Route 2 interim:** while the content workflow is unbuilt, copy changes keep using each repo's `directToMain` content kind.
