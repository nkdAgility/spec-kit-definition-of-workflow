Retrospective: azure-devops-migration-tools #3256 Test Case step and parameter references are silently left pointing at source IDs when Shared Steps/Parameter are not migrated

# Retrospective review: #3256 (Test Case step and parameter references left on source)

## 1. Deviations

**D1. Refining skipped the `nkda-refine` workflow, and the refinement was written outside the item record.**
The brief (turn 11/20 12:15:45) said to write ".specify/wkr/3256.md, which is not committed or posted". The worker wrote that file by hand (12:19:43). It ran no `nkda-refine` and wrote no `Rubber duck` or `Architecture check` section, although the Refining>Refined policy requires both. The Definition of Workflow also requires "its approach and paths have been checked against the repo's architecture rules". The transcript shows no architecture check at any stage, and none in Output Done either: the Definition of Workflow's Output Done item 5 has no matching step.

**D2. The item was moved to Refined by the manager, not by its policy.**
Manager, 13:02:24: "I've moved #3256 to Refined (refinement done)." No `advance.ps1` or `move-state.ps1` run by the worker checked the Refining exit policy.

**D3. Martin's approval was of three decisions, not of the WP as written.**
Martin, 12:21:28: "aproved". The worker recorded it as "Martin approved the three recommendations". The Refined policy requires "Martin has approved the WP as written". The worker later used this as the reason for the move to Specifying (15:11:15: "Refinement done and Martin approved the three decisions").

**D4. The item reached Specified with no spec.**
Manager, 15:17:05: "#3256's policy passed and it moved to Specified." The worker, 15:17:42: "this worktree has no spec or bug assessment, so the check let the move through with nothing behind it." So the Bug sections (Cause, Proposed fix) were judged present when no assessment existed. The bugfix route never ran: its run was refused (15:11:55). The assessment was later written by hand through the `speckit-bug-assess` skill, after the item was already in Specified.

**D5. The spec gate was answered outside the workflow run.**
`wkr.md` says to resume the run with Martin's verdict as the gate input. No run existed, so the "Spec agreed" (11/23 09:09:31) was recorded with `Add-Content` ("Spec agreed: Spec agreed") and `spec-agreed.ps1`. The "spec shown in full" requirement was met only by a summary plus an attached file (11/21 12:59:17).

**D6. The approved spec was changed after agreement, and the change was then undone.**
At 11:09:16 the worker added a "Docs unchanged: docs-site" line to the agreed assessment and tagged the item for re-approval. Martin answered "Spec agreed" (12:09:22). By then the worker had already reverted the line (11:10:45). Martin's second agreement therefore answered a version that no longer existed. The worker, 12:09:27: "No new approval is needed".

**D7. Retro ordering, and the item folder deleted before the retro.**
The worker invoked `retro` while the item was In review, before the merge (14:49:14), then abandoned it. It deleted `specs/3256-…/` in the same step (14:49:25), so the retro cannot read the item record.

**D8. The PR was marked ready before the In review policy was met.**
`pr-ready.ps1` marked #3335 ready (19:07:27) before the automated reviewers had reported. Review findings from Codex and CodeRabbit then arrived after Martin said "Merged it" (11/24 09:05:33), and two code fixes followed.

**D9. A misfitting blocked reason was used.**
11/24 15:03:45: "with the reason `more-information-needed`. `set-blocked.ps1` has no reason for 'waiting on test capacity', so that was the closest fit."

**D10. The worker failed to report and to watch.**
The worker, 11/29 15:23:06: "`pr-ready.ps1` passed … at 20:01 on 11-28 … I didn't report it then." The worker rules say to report when the item moves or is ready, and to watch the item with `watch.ps1`. The transcript never shows `watch.ps1` being run.

**D11. A PR was put back to draft while it was in the merge queue, with `gh pr ready --undo` and no reason in the rules.**
11/29 15:25:32: `gh pr ready 3335 --undo; git merge … origin/main`. This was done after Martin had queued the PR, and it made the PR a draft while queued. The worker then ran `git reset --hard` (15:26:58). The auto-mode check had refused that command on 11/23 10:12:13.

**D12. The worker asked Martin to merge when the rules made it ready.**
11/29 15:23:06: "merge #3335 now, or leave it?" Martin replied: "Whyt were you wating? Did it pass the policies?"

**D13. Auto-merge and Auto-fix rules were not applied when first due.**
Auto-fix was turned on only after the manager's 11/27 09:49:34 message ("turn Auto-fix on for #3335"). `wkr.md` says to turn it on "as soon as it is open". The confidence figures also disagree: 90% was given for the PR body (14:54:56), and 88% was given to the manager after the merge (15:49:16).

**D14. Changes were made outside the Purpose.**
At 15:55:16 the worker edited the scenario config for a pool-leftover problem, and moved the pool's items into `pool-leftovers` and released the pool project. It said `E2EPool.ps1` was out of scope, but it still acted on pool state. This is borderline; the transcript does not show Martin's agreement to it.

## 2. Constraints

**C1. The brief contradicted the worker rules.**
The brief said "Do NOT run move-state.ps1, manager.ps1, advance.ps1 or Test-StageGate.ps1" and said to record the refinement in `.specify/wkr/`. `wkr.md` (adopted 15:10:21) required the opposite. The worker had to ask Martin (13:02:50), and the manager then replaced its own brief: "replacing my earlier brief on workflow tools".

**C2. `moveComments` was true on main.**
It made every move post on the issue, which conflicts with the rule against procedural text. The worker was told to make a local, skip-worktree config edit (13:27:19) until main changed.

**C3. The route workflow could not run.**
"`specify workflow run bugfix` … refused … as undermining oversight" (15:12:22). The process offers no permitted way to run its own required workflow.

**C4. A policy check passed with no evidence.**
The Specifying>Specified check passed with no assessment (D4), which misleads the board.

**C5. Moving a file voided an approval.**
`bug-to-item.ps1` voided Martin's approval when it moved byte-identical text: "Martin's last 'Spec agreed:' line is older than the version presented to him" (10:09:28). The manager reversed its instruction (10:12:09), and #3321 was needed to fix it.

**C6. There is no blocked reason for capacity waits.**
None of the blocked reasons covers "waiting for a WIP slot" (09:19:32) or "waiting on test-org capacity" (11/24 15:03:45).

**C7. Refusals did not say what failed.**
`advance.ps1` / `gate-done.ps1` refused with "the done checks (build, tests, proof) did not pass" without showing which (13:27:53). `open-pr.ps1` said only "the PR stays a draft: it is not complete" (15:36:37). The confidence check needed an undocumented "Reasons:" format (12:42:51, "as #3278 found").

**C8. Shared-file drift and process bugs repeatedly blocked `pr-ready`.**
Causes outside the item included the branch-name bug that created duplicate PR #3336 (17:22:52), guard drift (11/26 19:03:48), the Workflow.psm1 mismatch (11/27 08:43:19), #3360 (09:49:34) and #3361 (11/28 12:06:23). Each needed a merge and a rerun of about two hours.

**C9. Test-org capacity blocked progress for days.**
Concurrent proofs left scratch projects behind, and proof runs were voided by the deletions (13:39:26). The target org hit its 1,000-project limit (19:10:09), the pool code crashed on HTML (11/26 10:44:59), and pool leftovers broke a release (15:55:16).

**C10. The guard re-drafted PRs for writes to %TEMP%.**
Manager, 13:06:43: "any delete or write command run from your worktree puts your PR back to draft, even when the target is %TEMP%."

**C11. The guard cannot undo a mistaken draft.**
The only way back to ready is a `pr-ready` rerun of about two hours. Restoring a PR that is already in the merge queue is not possible (15:26:58).

**C12. The rule source changed mid-item at least a dozen times.**
These were #3313 to #3364, each relayed by the manager, including where the record lives (#3317), where the assessment lives (#3320/#3321), the docs rule (#3322), pushing (#3327) and auto-merge (#3364).

## 3. Corrections by Martin

**M1. "Yes, set it up" (13:27:01).**
Martin had to authorise the worker to move its own item, because the brief forbade it. The process should have given one consistent instruction set from the start (C1).

**M2. Via the manager, 15:37:22.**
"manage your agents and keep them in line. They are to follow the workflow". The worker had waited idle on a blocked route. The process should have had a permitted route, or a defined fallback such as the assessment skill.

**M3. "Spec agreed" twice (11/23 09:09:31 and 12:09:22).**
The second was asked for because of a spec edit the worker had already reverted. The process should not re-open the gate for a docs waiver that the worker could avoid; the manager pointed out it could document the system instead.

**M4. "Merged it" (11/24 09:05:33) when the PR had not merged.**
Martin acted on a PR the rules called ready, which was behind main with a failing check and reviews still outstanding. Ready should have meant the automated reviews were in and the branch could merge (D8).

**M5. "Yes, accept" (11/26 15:40:49).**
The worker asked Martin for an exception on review-raised missing live checks. This was a legitimate gate, but it was recorded only in a PR thread and not as `evidence-waived` / Q-n on the item.

**M6. "whats the ppool left over issue" (15:55:07).**
Martin had to ask what was blocking. The worker should have reported it unprompted.

**M7. "So if this PRE ois opne and green its read ytop merge. If its not ready to merge then you are not ofllowing the rules" (11/29 15:22:36), then "Whyt were you wating? Did it pass the policies?" (15:24:48).**
The worker had not reported a passing `pr-ready` for about 19 hours, and then asked for a merge decision. It should have reported at once, turned auto-merge on by the confidence rule, or stated that it was not ready and why.

**M8. Manager relays of Martin's rules.**
These were the naming rule (12:58:09), the systems.md system name (12:55:55) and Auto-fix (11/27 09:49:34). Each was a correction the rules did not yet carry.

## 4. Changes needed

1. **Make worker briefs generated by the manager conform to `wkr.md`.** No brief may forbid the scripts `wkr.md` requires, or name a different record location. *Reason:* C1 and M1.
2. **Make the policy checks fail on an absent document.** The Specifying>Specified section checks must require that a working spec or assessment file exists and is non-empty. Refining>Refined must refuse a move made by anyone without its sections, Rubber duck and Architecture check included. *Reason:* D2, D4 and C4.
3. **Make Refined require Martin's approval of the WP itself**, as a "Refined approved:" line bound to the record. Approval of the decisions alone should not pass. *Reason:* D3.
4. **Allow the route workflows in the permission settings**, or define the skill fallback (`speckit-bug-assess` plus `bug-to-item`) in `wkr.md` as an equal route. *Reason:* C3 and M2.
5. **Bind the spec approval to the file's hash, not to its path or presentation time.** #3321 did this; keep it as a rule. *Reason:* C5.
6. **Add a blocked reason for capacity waits**, for example `waiting-for-capacity`, covering a WIP slot or the test orgs. *Reason:* D9 and C6.
7. **Make `advance`, `gate-done`, `open-pr` and `pr-ready` print each failed check and its output.** Document the confidence file format ("Confidence: NN%" plus "Reasons:" with bullets) in `wkr.md`. *Reason:* C7.
8. **Allow `pr-ready` only once every automated reviewer has reported**, or 10 minutes have passed since the last push with no review, as In review's policy already says. *Reason:* D8 and M4.
9. **Make retro order explicit in `wkr.md`.** Keep the item record until the retro has run, or have the retro read it from the merged PR. Remove the pre-merge retro prompt. *Reason:* D7.
10. **Make watching and reporting enforceable.** Require `pr-ready` and proofs to run as tracked tasks. Make `watch.ps1` mandatory once a PR is open, reporting to Martin and the manager when a long run ends. *Reason:* D10, M6 and M7.
11. **Add a rule never to re-draft or change a PR that is in the merge queue.** Before any branch edit, check `mergeQueueEntry`. Allow restoring ready status without a full rerun when the head has not changed. *Reason:* D11 and C11.
12. **State auto-merge and Auto-fix in `wkr.md` as steps taken when the PR is opened**, with one recorded confidence figure that the PR body and the reports both use. *Reason:* D12, D13 and M7.
13. **Record exceptions Martin grants (M5) as Q-n and `evidence-waived` on the item**, not only in a review thread. *Reason:* the traceability the Questions rule requires.
14. **Stop the guard from re-drafting for writes outside the repo.** #3329 did this; keep it. *Reason:* C10.
15. **Freeze shared-process changes for an item in flight, or batch them.** Make drift checks compare against the item's base `sharedCommit`, not the latest main. *Reason:* C8 and C12.
16. **Isolate test-org capacity per item** (the pool), and make the harness exclude pool leftovers in every scenario query. *Reason:* C9 and D14.
17. **Write the manager-relayed rules into the rule files before relaying them**, so the worker reads them and does not have to be told: chat naming with the systems.md system, and Auto-fix. *Reason:* M8.
