Retrospective: azure-devops-migration-tools #3260 Plans and suites: Test Cases in an existing plan's root suite are not added on re-run

# Retrospective review: #3260 (root-suite Test Cases on re-run)

Sources: `.specify/reviews/retro-transcript.md`, `spec/definition-of-workflow-engineering.md` (DoW), `AGENTS.md`, `CLAUDE.md`, `commands/wkr.md`, `.specify/memory/workflow.json`. The transcript ends at the retro step (11:22:54), so nothing after that is covered.

## 1. Deviations

**D1. Refining was done outside the workflow, and the item was moved without its steps.**
- The first brief (11/20 12:15:48) told the worker to write `.specify/wkr/3260.md` by hand. The sections it listed were "Scope; Sources read; Reproduction; Cause; Proposed fix; Outcome checks; Decisions for Martin". It did not ask for Rubber duck or Architecture check, and it said "Do NOT run move-state.ps1 … Martin moves the item on the board."
- The manager then moved the item without those steps (13:02:28): "I've moved #3260 through Refining to Refined (refinement done)." The manager confirmed this later (15:10:28): "Your item was moved through Refining without the workflow's steps".
- The DoW Refining policy needs a rubber duck and an architecture check. Neither existed when the item reached Refined.

**D2. `nkda-refine` and the `bugfix` workflow were never run through Spec Kit.**
- wkr.md says to run each state's workflows with `specify workflow run <workflow>`.
- After agreeing to follow wkr.md, the worker read `nkda-refine/workflow.yml` but did not run it. It added the two missing sections by hand, then called `Test-Move` directly on an object whose state it had changed in memory (15:14:28): `$item.state = 'Refining'; Test-Move …`.
- For Specifying it called the skill directly (15:17:19, `Skill speckit-bug-assess`) and said so (15:38:41): "I ran the bug route's assess step myself with its skill".
- Because the workflow was never started, there was no `specify workflow resume <run> --input …`. The gate was answered in chat only.

**D3. The Architecture check at Refining was the worker checking its own work.**
- At 15:13:49 the worker wrote the section itself, and reported it at 15:15:00: "the fix stays in the TFS Object Model client … so nothing breaks the repo's rules."
- No separate reviewer was used.

**D4. Outcome checks were not machine-runnable when the item left Specifying.**
- The DoW Specifying policy says: "Each outcome check is defined so a machine can run it: the system, the command, and what a pass looks like."
- The item moved to Specified at 15:17:54 with checks written as prose ("1. Re-run into an existing plan … exit 0.").
- The gap was only found in Validating (10:57:55): "the runner only accepts `- <what>: \`<command>\`` lines, and my Outcome checks section was prose."

**D5. The agreed outcome checks changed after Ready, and product code was added after Output Done.**
- In Validating (10:57:01) the worker created `tools/e2e/scenarios/testplans-3260/run.ps1`, which is under `productPaths` (`tools/`).
- At 10:57:21 it rewrote the Outcome checks section, including "Check 5 is not automated".
- The Output Done checks were not run again after the new product file was added. Martin was not asked to agree the changed checks, although the DoW says "Martin agreed these checks at the Definition of Ready".

**D6. The spec agreement was a button label, recorded by the worker.**
- The worker offered the button "Approve as proposed" (15:38:23). Martin clicked it (11/23 09:07:50).
- The worker then wrote "Spec agreed: Approve as proposed" and "Decided: 1 accept, no option; 2 yes; 3 yes" (09:08:43).
- workflow.json says "a stock phrase does not count". A phrase the worker wrote and the user clicked is a stock phrase, yet it passed.

**D7. The approval was bound to a file at a path Martin was never shown.**
- Martin approved `.specify/bugs/root-suite-rerun/assessment.md`. After that, the worker moved it into `specs/3260-…/assessment.md` (09:08:24) and wrote "Spec presented: … sha256 07571f…" after the approval.
- The content did not change, but the "presented" record was made after the fact.

**D8. Waiver lines were added to the record after approval, where the check would count them.**
- At 09:20:14 the worker added `Docs unchanged:` lines above the approval line. It said so at 10:14:51: "I had added mine to the item record after you approved. They sat above your approval line, so the check would have counted them as approved."
- The worker corrected this itself.

**D9. An approved decision rests on a fact that was wrong, and it was not re-approved.**
- Decision 3 told Martin that `main` "exits 0". The worker found that `main` already exits 1. It first revised the spec and asked for re-approval (10:14:11).
- It then restored the original assessment (10:18:29) and recorded the correction only in the item evidence: "The exit-code correction is recorded in the item's evidence instead" (10:20:05).
- It cleared `spec-reconcile-required` (10:23:26) without Martin approving the correction.

**D10. Output Done items 5, 6 and 7 were never run.**
- No architecture review of the diff and no blind review were run in Building.
- The completion report was written only at 11:15:34, after Output Done had passed.
- The move succeeded anyway (10:53:57): "moved #3260 Building -> Validating (OutputDone)".

**D11. Gate evidence was written by hand instead of through `gate-done.ps1`.**
- The Output done evidence was hand-edited (10:12:53) and the item was moved with `move-state.ps1`.
- The Outcome done section was also hand-written (11:03:41). That move was refused, and only then did the worker use `gate-done.ps1` (11:05:11).

**D12. Questions had no ids, and the item was not tagged `blocked` when waiting on Martin.**
- No question to Martin got a `Q-n` id or an entry in a Questions section.
- The item was not tagged blocked for the questions at 15:38 (assessment gate), 11:06:24 (push) or 11:16:39 (Auto-fix).
- The DoW requires both.

**D13. `ask-martin` was not used before asking.**
- wkr.md requires each option to be checked by a separate reviewer before Martin is asked. Neither question was checked this way:
  - 10:15:03: "Approve the waivers / Document in specs"
  - 10:19:54: "Waive docs-site / Write docs-site spec"
- Martin's answers at 10:18:03 and 10:20:53 show that one option did not survive the rules each time.

**D14. A force-push was attempted without asking.**
- At 11:17:10 the worker ran `git push -q --force-with-lease`, and the guard blocked it: "pushing to main or force-pushing is blocked".

**D15. The retro ran before the PR merged.**
- wkr.md says: "Once the pull request has merged, run `retro`". The retro skill says: "Run this once the item's pull request has merged".
- The manager asked for it early (11:22:42): "Run retro now, so only the merge is left". The worker complied while `pr-ready.ps1` was still running and the PR was still a draft.

**D16. Two CLAUDE.md Definition of Done items were not followed.**
- Docs were not regenerated with `GenerateDocs.ps1`. The worker asserted instead (09:19:46): "generated docs are unaffected".
- With confidence at 90% (11:06:42), CLAUDE.md says auto-merge goes on, and `mergeMinConfidence` is 90. The worker said (11:16:52): "I won't turn on auto-merge."

**D17. Scratch clean-up relied on inference.**
- The proof run's objects were identified by their timestamp prefix (10:54:21): "Mine is `amte2e-p11231024-*`: it started a minute after my move".
- The brief says "Delete only paths your own runs created". Nothing the proof printed confirmed that prefix was the worker's.

**D18. The record was not committed during Refining and Specifying.**
- From 11/20 to 11/22 the record and the assessment existed only as untracked files ("Nothing is committed"). The rule to commit the item folder on every change arrived later (#3317), so this was the brief at the time, not the worker.

## 2. Constraints

**C1. The briefs conflicted, and so did the repo rules.**
- The first brief forbade `move-state.ps1` and `Test-StageGate.ps1`.
- CLAUDE.md "Issue status comment" requires `Test-StageGate.ps1`.
- The DoW says a worker moves its own item.
- The worker correctly refused peer relays (13:02:35, 15:10:38: "I can't act on a relay, even one marked 'From Martin'"). Martin had to unblock it in chat (15:11:59).

**C2. "Items never move back" left no way to redo skipped work.**
- 15:14:42: "I couldn't move it back to Refining, because the workflow has no back-move from Refined."

**C3. `move-state.ps1 -WhatIf` gave a misleading answer.**
- It returned "#3260 already Refined" (15:13:50) instead of evaluating the policy. `Test-Move` takes no `-Id` (15:14:20), so the worker had to fake the state to test the policy.

**C4. The workflow changed under a live item at least ten times.**
- #3313–#3316, #3317, #3318, #3319, #3320, #3321, #3322 and #3324 each needed a rebase or merge.
- #3320 added the docs rule after Martin's approval, which forced the re-approval problem (10:14:51).

**C5. The docs check did not fit this change.**
- It first said "docs reconciled" (10:10), then failed once `## Docs updated` was added (10:13:15): "…is not under platform/specs/docs-site/".
- For docs-site, the user doc the change updated did not count. The worker (10:17:39): "a change that already documents itself still needs a waiver or a spec doc".
- The result was a spec file that duplicates the how-to page, which the worker had warned of (10:20:05: "That would duplicate the how-to page").

**C6. Paths excluded `platform/specs/` even though the docs check required writing there.**
- Manager guidance then contradicted Martin (10:20:26): "Don't widen paths for docs in the meantime". By then the worker had already widened the paths on Martin's word.

**C7. The outcome-check refusal message was wrong.**
- 11:03:41: "the automated outcome checks have not all passed …" — they had passed.
- The pass marker sits in `.specify/reviews/outcome-checks.md` until `gate-done.ps1` copies it. Nothing in wkr.md mentions `gate-done.ps1`.

**C8. The proof does not cover multi-step scenarios.**
- 10:14:51: "The proof lists the new scenario as not covered because it has several steps".

**C9. The Output Done move re-ran the full build, tests and proof.**
- It took about 30 minutes (10:23 to 10:53) right after an identical manual run.
- The manager meanwhile complained the worker was idle (10:27:33).

**C10. `pr-ready.ps1` refused because of drift on `main`**, which was outside the item (11:15:35: "shared file differs from its source"). It later hung past the 120-second timeout (11:17:29).

**C11. A pushed branch could not be rebased.**
- The guard blocks force-push, so after pushing, the only way to update was a merge commit (11:17:19), even though the worker had been rebasing until then.

**C12. Hard delete is not allowed on Azure DevOps.**
- 12:20:20: "VS800076: Hard deleting projects is not allowed". Scratch projects stay in the recycle bin, so clean-up can never be complete.

**C13. The `specAgreed` check accepted a worker-written button label** as Martin's words (see D6).

## 3. Corrections and redirections by Martin

- **11/20 15:11:59, "Yes, follow wkr.md".** This replaced the first brief.
  - Should have happened: the brief that started the worker should already have been wkr.md, so there was no non-workflow refinement to redo.
- **Relayed through MANAGER-ADMT, attributed to Martin:**
  - 13:02:28: "a worker moves its own item … You don't wait for anyone"
  - 15:10:28: "take it back through them"
  - Should have happened: the manager should not move an item through a work state without its steps.
- **11/23 10:17:27, "why do we need waivers?"** Martin questioned the waiver route the worker offered.
- **11/23 10:18:03, "if the ydont exist then you need to create them".** This corrected the worker's framing that writing new `platform/specs/` docs was optional or "filler".
  - Should have happened: the rules should say that a missing system doc is created, not waived, and that the item's paths cover its systems' docs.
- **11/23 10:20:53, "Write docs-site spec".** Martin picked the non-waiver route again.
  - Should have happened: the same rule should have settled it without a question.
- **Relayed manager correction, 10:14:51:** "prefer updating platform/specs/<system>/ … over adding a 'Docs unchanged' waiver."

Approvals alone ("Approve as proposed", "Yes, push and open") are not counted as corrections.

## 4. Changes needed

1. **Start every worker from wkr.md, and stop the manager moving items through work states.** Forbid a hand-written refinement brief.
   - Reason: D1, C1 and the 15:11 correction.
2. **Make `move-state`/`advance` refuse when the item's workflow run was not started with `specify workflow run`**, and record the run id on the item.
   - Reason: D2. Today a hand-written record passes.
3. **Make the Refining Architecture check name a separate reviewer**, and check for that reviewer in the policy.
   - Reason: D3.
4. **Check the outcome-check format in the Specifying>Specified policy**, with each check as `- <what>: \`<command>\``.
   - Reason: D4 and D5. The problem was found only in Validating.
5. **Bind the Outcome checks section into the approval fingerprint**, and re-run done checks when product paths change after Output Done.
   - Reason: D5.
6. **Make `specAgreed` reject text the worker offered as a reply button.** Alternatively, forbid gate buttons with approval wording.
   - Reason: D6 and C13.
7. **Record "Spec presented" before the gate question is asked, at the path shown.** Have `bug-to-item.ps1` run before the gate.
   - Reason: D7.
8. **Add Output Done items 5, 6 and 7 (architecture review, blind review, completion report) to the `Building>*` checks.**
   - Reason: D10. The policy passed without them.
9. **Name `gate-done.ps1` in wkr.md as the only way to record gate evidence**, and make move-state's refusal say "run gate-done.ps1 -Gate outcome".
   - Reason: D11 and C7.
10. **Enforce Questions ids and `blocked` tagging in the tooling** (`ask-martin` writes the Q-n entry and tag), and make `ask-martin` required before any wrap-up question.
    - Reason: D12 and D13.
11. **Docs rule:**
    - a missing `platform/specs/<system>/` is created, not waived;
    - an item's paths include its systems' spec docs (as #3322 later did);
    - for docs-site, the changed user page counts as the record.
    - Reason: C5, C6 and Martin's corrections at 10:17, 10:18 and 10:20.
12. **Never apply a new process rule retroactively to an approval already given**, or have the rule say how existing approvals are handled.
    - Reason: C4 and the 10:14 re-approval.
13. **When an approved spec turns out to rest on a false fact, require re-approval.** Do not allow the fix to be recorded only in the evidence.
    - Reason: D9.
14. **Retro timing:** make wkr.md, the retro skill and the manager agree. With `validatingBeforeMerge: true`, the retro has to come before Closed but can only follow the merge, so say this explicitly.
    - Reason: D15.
15. **Settle the conflict between CLAUDE.md auto-merge at 90% and wkr.md's "otherwise tell the manager it is ready for Martin to merge"**, and say whether `GenerateDocs.ps1` is part of Output Done.
    - Reason: D16.
16. **Make the proof print the prefix it used, and clean up its own scratch objects.** Also support multi-step scenarios.
    - Reason: D17, C8 and C12.
17. **Make `move-state -WhatIf` evaluate the policy, and give `Test-Move` an `-Id`.**
    - Reason: C3.
18. **Let the Output Done move reuse a current, recorded done-checks result for the same commit** instead of re-running it.
    - Reason: C9.
19. **Keep `pr-ready.ps1` from failing on shared-file drift that is already on `main`**, or sync before workers open PRs. Also give `pr-ready.ps1` a bounded wait.
    - Reason: C10.
20. **Say in wkr.md that after the first push the branch is updated by merging `main`, not rebasing.**
    - Reason: D14 and C11.
21. **Remove or reconcile the CLAUDE.md `Test-StageGate.ps1` status-comment rule** with "write nothing procedural on issues".
    - Reason: C1.
