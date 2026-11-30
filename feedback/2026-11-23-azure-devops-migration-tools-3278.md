Retrospective: azure-devops-migration-tools #3278 Remove-E2EObjects.ps1 deletes other scenarios' fields

# Retrospective: #3278 (Remove-E2EObjects.ps1 deletes other scenarios' fields)

Sources: `.specify/reviews/retro-transcript.md`, read against `definition-of-workflow-engineering.md` (DoW), `wkr.md`, `workflow.json`, `AGENTS.md` and `CLAUDE.md`. Turns are cited by timestamp. The transcript was too large to read in one pass. I read it in sections and searched it, and I skipped most of the compaction summary (lines 2911 to 3050).

## 1. Deviations

**D1. Refining was done without its steps, and the item never entered Refining.**
- At 11/20 12:15:48 the brief said: "Do NOT run move-state.ps1, manager.ps1, advance.ps1 or Test-StageGate.ps1 … Martin moves the item on the board." It also said to keep the record in an uncommitted `.specify/wkr/3278.md`.
- The worker wrote Scope, Reproduction, Cause and the rest, with no rubber duck and no architecture check. At 12:19:54 it admitted: "No, I haven't done either… I didn't load the refine skill's checklist."
- The worker reported "refined" and stopped while the board still said Approved. At 12:58:48: "Nobody moved it to Refining when this worker started."
- At 13:02:30 the manager then moved it "through Refining to Refined" without the steps. At 15:10:33 the manager admitted: "Your item was moved through Refining without the workflow's steps." The re-run of the steps at 15:13 got `#3278 already Refined`.

**D2. The item reached Specified without a recorded move and without the Specifying work.**
- At 11/21 13:45:06 the worker renamed itself `[#3278][Specified]`. No `advance.ps1` or move result appears anywhere. This breaks "never say a stage is done unless the move has succeeded, and quote the result."
- The Spec, Personas, Red team, MCP, API and Refactor sections were drafted while the item was in Refined (12:59:33).
- The `bugfix` route (`specify workflow run bugfix`) was never run. The bug assessment was only written at 11/23 09:28, after the item was already in Specified. No `specify workflow run` call appears anywhere in the transcript, for nkda-refine or for bugfix.

**D3. `spec-reconcile-required` was used for missing steps.**
- At 09:28:14 the worker ran `set-blocked.ps1 -Why spec-reconcile-required` because "the bug assessment step … never ran." The manager told it to do this at 09:27:13.
- The DoW defines that tag only for "the agreed spec cannot be met as written". At that point no spec had been agreed.

**D4. Answers to Martin's questions were recorded without quote, date or who gave them.**
- At 09:22:42 each question was edited to read like "Answer: B, rename all fields. (for Martin) answered".
- The DoW requires each answer to be "quoted with the date and who gave it".

**D5. The gate was answered with the worker's own wording.**
- At 09:26:56 the worker offered a button labelled "Spec agreed". Martin clicked it (09:56:20), and the worker recorded `Spec agreed: Spec agreed` and cleared the block. The Ready check later refused it as a stock phrase (09:59:46).
- At 10:00:21 and again at 10:20:25 the worker supplied example wording: "For example: 'Cleanup only removes the issue's own objects, full clean needs -All…'". Martin's final words at 10:52:53 copy the first half of that example: "Cleanup only removes the issue's own objects, full clean needs -All".
- Those words do not cover R1a, R3, R3a or R4 to R9, or the Q-3 choice to skip fields only. The rule says to record Martin's own words for what he approved.

**D6. The spec was edited after it was presented, before approval.**
- At 10:20:08, while showing Martin the spec, the worker fixed an R3/R3a contradiction and reordered the requirements (commit `d0d01c0f`).
- The spec-agreed binding was taken afterwards, so this is procedurally sound. But Martin was shown a summary table, not the full assessment, which conflicts with "showing what he is approving in full".

**D7. The outcome checks were rewritten after Ready, without Martin.**
- At 13:03:26 and 13:04:02, in Validating, the worker replaced the `## Outcome checks` section with new commands.
- The DoW says outcome checks are defined in Specifying and "Martin agreed these checks at the Definition of Ready". Changing them later needs his approval again, but none was asked for.

**D8. Output Done items 5 and 6 never happened.**
- No architecture check of the diff and no blind review appear in the transcript (searches for "blind", "arch-check" and "architecture-reviewer" find only the retro). The item still moved to Validating at 12:46:45.
- The completion report was written only at 13:17:06, after the move.

**D9. The Definition of Done's "real end-to-end migration" was not run for the changed scenarios.**
- At 18:08:40 the worker said 20 scenarios were skipped, "including `fields`, `procdef` and `picklists`, the ones whose field names this change renamed". It still went ahead to ready and auto-merge at 90%.

**D10. Merging was started without Martin.**
- At 18:08:05 the worker ran `mcp__ccd_pr__set_auto_merge enabled:true`, citing `CLAUDE.md`: "Turn auto-merge on only when confidence is 90% or higher."
- `AGENTS.md`/`CLAUDE.md` ("Merging still needs Martin") and `wkr.md` ("otherwise tell the manager it is ready for Martin to merge") say the opposite. No Martin approval appears.

**D11. The paths were widened without his yes.**
- At 12:22:26 the worker added `E2EAzDo.psm1`, the regression report, `.github/copilot-instructions.md` and `.github/workflows/*.yml` to `paths:`, and only told the manager.
- In Building it also edited `platform/specs/architecture.md` (11:02:16) and created `platform/specs/e2e-harness/cleanup.md` (11:40:08), neither of which is in the listed paths. #3322 (10:22:56) later put "docs for your systems" in scope.

**D12. The chat name used the wrong system name.**
- The worker used `e2e harness` until the manager renamed it to `e2e-harness` (12:56:16). `wkr.md` says to use the system name from the repo's list.

**D13. There was no watch.**
- `watch.ps1 -Id` is never run. The worker relied on the manager's messages throughout.

## 2. Constraints

**C1. The original brief contradicted the DoW.**
- It forbade the move scripts and committing the record (12:15:48). The DoW says the worker moves its own item and commits the item folder.
- This produced D1 and the "why are you set to Approved" confusion.

**C2. The manager's instructions kept changing, and some went against the rules.**
- At 13:02:30 it said to edit `"moveComments": false` locally and never commit it. The worker refused (13:02:47).
- At 13:23:41 it said "Run retro now, then pr-ready", but `wkr.md` says to run retro after the merge (13:23:46).
- At 13:13:06 it called the outcome-gate problem a defect, then at 13:14:24 corrected itself: "it isn't a defect… run gate-done.ps1".
- About 15 "update from origin/main" messages changed the workflow under a live item: #3313 to #3337.

**C3. The old plugin's hook refused `gh pr create`.**
- At 12:47:29 the hook said: "Issue #3278 has not been started… Test-StageGate.ps1".
- `Test-StageGate.ps1` then failed: "package file not found … platform/development/work-packages/3278.md" (12:54:19).
- The hook could not be satisfied until #3329 turned the plugin off.

**C4. The Ready check's stock-phrase rule conflicts with button answers.**
- A one-click "Spec agreed" button was refused (09:59:46). The refusal message did not say what counts as "own words".

**C5. A move refusal gave a misleading message.**
- At 11:39:12 the refusal said "the done checks (build, tests, proof) did not pass" right after `done-checks.ps1` exited 0 (11:37:29). The retry passed with no change.

**C6. The docs check accepts only docs under `platform/specs/<system>/`.**
- At 11:39:42 it refused the real changed docs (`architecture.md`, the regression report). That forced a new `cleanup.md`, and the true edits were moved out of `## Docs updated` into prose (11:40:23).

**C7. The confidence check failed on format and did not say so.**
- `- Confidence: 90%` failed silently as "below the minimum". The format needed (`Confidence:` on its own line plus `Reasons:`) is not in `wkr.md` (11:22:35 to 11:23:03).

**C8. The outcome-checks runner and gate were hard to follow.**
- The runner expands `$` in commands (13:03:57).
- The pass marker goes to `.specify/reviews/outcome-checks.md`, but `advance.ps1` never reads it (13:12:42). Only `gate-done.ps1 -Gate outcome` works, which `wkr.md` does not mention.
- `gate-done` also wrote a second `## Outcome done` section (13:16:01).

**C9. The shared proof lock caused repeated failures.**
- pr-ready failed on "another proof has held the test orgs for an hour; giving up" (14:45:05 and 16:12:25).
- Proofs were voided because the manager deleted objects while they were running (13:39:43).
- A live test was flaky under contention (14:46:15).
- #3337 fixed the queueing only at 17:12.

**C10. The auto-merge result was misleading.**
- Auto-merge was enabled, but `autoMergeRequest` showed `null` because of the merge queue (18:08:59 to 18:09:25).

**C11. The app refused to bind the PR.**
- `bind_pr` was denied as "Unsanctioned Communication" (13:23:30).

**C12. The guard re-drafted the PR on any write.**
- Any write, including to `%TEMP%`, put the PR back to draft until #3329 (13:12:54).

**C13. The rules disagree about merging.**
- `CLAUDE.md`'s auto-merge rule conflicts with "Merging still needs Martin" (D10).

## 3. Corrections by Martin

**M1. "im not sure i udnertahd the context, can you explain teh malpping and what the issie is as if to an idiot" (12:18:36).**
- The first report used jargon and assumed context. It should have said plainly what the item is and what is being asked of Martin.

**M2. "HAve you done a rubber duck and archtectre checks ?" (12:19:48).**
- The worker should have run the refine checklist (rubber duck, architecture check) before reporting "refined".

**M3. "why are you set ot approved when you are refining?" (12:58:34).**
- The item should have been moved to Refining when the worker was assigned (the "Assigned" shift) and the chat named for it.

**M4. "wht do i care aboutr this ask" (09:58:39), then "you make the decison based on whats needed for both" (09:59:31).**
- The question of which item owns `Remove-E2EObjects.ps1` came from the manager and was not Martin's to decide.
- `ask-martin` (one option surviving) should have settled it: #3258 is in `src/` and never touches the script.

**M5. "Show me the spec" (10:19:52).**
- The worker had asked for his "own words" without first showing the full spec. `wkr.md` says to show what he is approving in full.

**M6. A second answer was needed for the gate (10:52:53).**
- His first "Spec agreed" (a button) was rejected after he gave it.
- The gate should never be offered as a button with a fixed phrase, and its first presentation should ask for his words.

**M7. The manager relayed "manage your agents and keep them in line. They are to follow the workflow" (15:37:32).**
- This was Martin correcting the manager-and-worker system as a whole after D1. Both should have followed the DoW from the first turn.

**M8. "Yes, run it" (12:53:57) and "Yes, use open-pr.ps1" (13:42:07).**
- Martin was asked twice to decide how to get past a stale plugin hook. The second answer came after it had already been resolved.
- Tooling should not need Martin to decide workarounds.

## 4. Changes needed

**N1. A brief must not override the DoW.**
- The manager and spawn template should always point at `wkr.md` and never say "don't run advance or move" or "don't commit the record".
- Reason: this caused D1, C1, M3 and M7.

**N2. Make "Assigned" (Approved to Refining) a move the worker makes at Start.**
- Add an `advance.ps1` step to `wkr.md` Start and refuse the move to Refined unless the item was in Refining.
- The manager should never move an item through a state for it.
- Reason: D1, M3.

**N3. Require a quoted move result before every rename, and have the guard refuse a rename that does not match the board.**
- Reason: D2.

**N4. Require the route workflow (`specify workflow run bugfix` and the others) to have run, with its run id recorded, before Specifying can be left.**
- Add a check type such as `workflowRun` to the `Specifying>Specified` shift.
- Reason: D2, D3.

**N5. Add a blocked reason for steps that were missed, such as `steps-missing`.**
- Keep `spec-reconcile-required` for agreed specs only.
- Reason: D3.

**N6. Make `noOpenQuestions` require each answer to quote Martin with a date, or provide a script that records it.**
- Reason: D4.

**N7. Spec gate wording in `wkr.md`/`ask-martin`.**
- Show the full spec first, never offer a fixed-phrase button, never suggest example wording, and require his words to name what he agrees to.
- The refusal message should say what qualifies.
- Reason: D5, D6, C4, M5, M6.

**N8. Re-bind the outcome checks at Ready.**
- Include `## Outcome checks` in the spec-agreed hash, and refuse `Validating>…` if the checks changed after binding without a new approval.
- Reason: D7.

**N9. Add arch-check and blind-review checks to `Building>Validating`.**
- Use an `open-findings` check over their review files, and require the completion report before the move.
- Reason: D8.

**N10. Make done-checks/proof fail when a scenario touched by the diff is "not covered".**
- Or require Martin's waiver.
- Reason: D9.

**N11. Settle the merge rule in one place.**
- Either `CLAUDE.md`'s auto-merge at 90% or above is the approved exception to "Merging still needs Martin", or it is removed.
- `wkr.md` should name the one that applies and how to verify it with the merge queue (`mergeQueueEntry`).
- Reason: D10, C10, C13.

**N12. Widening `paths:` must go through the scope question to Martin and be recorded.**
- The docs for the item's systems should be in `paths` from the start.
- Reason: D11.

**N13. Put the exact formats of the checks in `wkr.md`.**
- Cover `Confidence:` and `Reasons:`, the outcome-check lines (no `$`), and the use of `gate-done.ps1` for both gates.
- Have every refusal print the failing check's own detail.
- Reason: C5, C7, C8.

**N14. Let `docs-check` accept a named doc anywhere the system's doc list covers it, not only `platform/specs/<system>/`.**
- Reason: C6.

**N15. Freeze workflow changes for items in flight, or batch them.**
- The manager should send one consolidated update rather than about 15.
- Manager instructions that conflict with `wkr.md` (retro timing, local config edits) should be fixed in the manager, not relayed.
- Reason: C2.

**N16. Remove or disable old plugin hooks in every repo that adopts the new workflow before any worker starts.**
- Reason: C3, M8.

**N17. Give the proof lock a queue and an owner, and never delete proof objects while their run holds the lock.**
- #3337 already does the queueing.
- Reason: C9.

**N18. Have `ask-martin` drop questions whose answer the worker can find itself or that come from another agent's concern.**
- Reason: M4.

**N19. The first report to Martin should be in plain words, with what is being asked of him.**
- Reason: M1.

**N20. Run `watch.ps1` at Start, as `wkr.md` requires.**
- Reason: D13.
