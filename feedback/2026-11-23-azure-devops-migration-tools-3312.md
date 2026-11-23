Retrospective: azure-devops-migration-tools #3312 Pipeline migration keeps the source repository id when the definition's repository has no properties

# Retrospective: azure-devops-migration-tools #3312, the pipeline repository not remapped when the definition's repository has no properties

The transcript covers one worker session, from 11/20 11:51 to 11/23 11:04. The worker opens as a free-standing fix brief and is later moved onto the Spec Kit workflow. At the end it opens PR #3323 and starts the retro, before the merge. The transcript stops when the worker finds the first retro review covered the wrong session.

## 1. Deviations

**D1. The item went from the issue straight to product code, with no stage and no move.**
- The brief told the worker to fix the bug and not to run the move tools. It wrote `BuildDefinitionRepositoryMap.cs` at 11:53 and edited `AzureDevOpsPipelineProcessor.cs`. At that point #3312 was in Proposed, with no Refining, no spec and no Ready gate.
- The DoW says product code changes only "for an item in Building, Validating or In review".
- The worker admits it at 12:22: "I read 'do NOT run move-state.ps1 … ' as permission to skip the workflow altogether, and went straight from the issue to code. That was wrong."
- It also pushed `fix/3312-pipeline-repo-map` at 12:00 while the item had no state.

**D2. States were moved by hand through Refining, Refined, Specifying and Specified, with the work for each skipped.**
- 13:21: one command wrote a hand-made `.specify/wkr/3312.md`, and the moves "Proposed -> Approved", "Approved -> Refining", then "Refining -> Refined (Understood)", "Refined -> Specifying", "Specifying -> Specified" ran within about a minute.
- No `nkda-refine` run, rubber duck or architecture check existed as its own step. No bug assessment was written, and `bug-to-item.ps1` was not run.
- The peer session confirmed it at 14:36: "the bugfix route was never run … and the states were moved by hand."

**D3. A peer's relay was treated as Martin's approval for the first move.**
- 13:03: on MANAGER-ADMT's message, the worker set `"moveComments": false` and ran dry-run moves.
- It then asked Martin for his words, which was correct. His "This is approved" became the `Approved:` line.
- The `WKR:` line was filled with "MANAGER-ADMT" on the worker's own choice ("I'll name MANAGER-ADMT unless you tell me otherwise"), not from a rule.

**D4. The spec was written into chat by hand and presented as the Ready gate.**
- At 13:23 the worker showed a hand-written spec and asked "QUESTION 2: Do you agree the #3312 spec as written?". No gate of a workflow run had paused.
- wkr.md: "When a run pauses at a gate, stop and ask Martin … Never answer a gate yourself."

**D5. A later stage's work was asserted before that stage, and earlier evidence was reused instead of rerun.**
- `speckit-bug-test` (09:13 on 11/23): "I ran the reproduction, the new tests and the regression scenarios against this code earlier in this session, so I'm recording those results." Most of those runs were on the old branch, before the item reached Building.
- `speckit-bug-fix` was given "the fix is already applied in commits 062c732b, 33f1ec11" and asked only to record it. The code had been written before Ready and was cherry-picked in at 09:07.

**D6. Code from before approval was carried into Building.**
- The peer instruction at 12:50 said to treat the branch's code "as input to the spec only". At 09:07 on 11/23 the worker cherry-picked both commits from `fix/3312-pipeline-repo-map` unchanged.

**D7. Temporary workflow files were committed.**
- 09:05 on 11/22: `git add specs .specify/bugs` committed `.specify/bugs/pipeline-repo-map/assessment.md`.
- 09:13 on 11/23: `.specify/bugs` fix.md and test.md were committed.
- wkr.md says these files must be removed before ready. MANAGER-ADMT had to tell the worker at 10:09 that "nothing under .specify/bugs|… is tracked, or pr-ready will refuse". It was untracked at 10:14.

**D8. A gate input was edited by hand after Martin's approval.**
- 10:17 on 11/23: after the docs check refused, the worker copied the two `Docs unchanged` lines into `item.md` "just above your approval".
- The lines matched what Martin had approved. Even so, the record was edited after approval to make a check pass. That is close to working round a failing check, which wkr.md forbids: "never skipped or worked round". The worker did report it to MANAGER-ADMT.

**D9. A rebase resolved by moving files aside.**
- 10:46 on 11/23: the rebase stopped. The worker moved the untracked `.specify/bugs` files, and also a tracked file, to `amt3312-bugs-bak`, then restored the tracked file.
- No product harm is shown. But the worker moved a file it did not intend to and had to correct it.

**D10. The retro was run before the merge.**
- 11:02 on 11/23: the worker started `retro` on MANAGER-ADMT's request, while the retro skill says "Run this once the item's pull request has merged". The worker noted the conflict but went ahead.

**D11. `pr-ready.ps1` was run while the item folder deletion was still being pushed, and CI was not shown.**
- 10:51: the worker removed `specs/3312-…` with "nothing to reconcile into the docs", pushed and ran `pr-ready.ps1`. The run timed out, and the transcript ends without its result.

**D12. Questions were not recorded as the DoW requires.**
- QUESTIONs 1 to 6 were asked in chat. No Questions section with ids on the item is shown, and the item was not tagged `blocked` while it waited on Martin. The only exceptions are the `spec-reconcile-required` periods.

**D13. The chat name uses "Pipelines" as the system.**
- The DoW wants the system from `systems.md`, which is "rest-client". The worker used "Pipelines" and also guessed the state: "'Proposed' is my guess at the state".

**D14. Scratch projects from a failed proof run were left.**
- 09:44 on 11/23: "The failed run left its own scratch projects … `amte2e-p11230914-*`." Cleanup was deferred, and the transcript does not show it done.

## 2. Constraints

**C1. The original brief contradicted the workflow.**
- "do NOT run move-state.ps1, manager.ps1, advance.ps1 or Test-StageGate.ps1 … Martin moves the item on the board himself."
- At the same time the brief asked for the full fix, a draft PR and ready. No route through the DoW was possible under it.

**C2. A hook named a tool from another workflow.**
- 12:00: "PreToolUse:PowerShell hook error: … Start it first with the move-work-to-next-state skill (Test-StageGate.ps1 …)."
- This repo had adopted Spec Kit (#3311). The local `Test-StageGate.ps1` edits a different package file, and the hook's source could not be found ("I couldn't find where that hook lives").
- AGENTS.md still documents `Test-StageGate.ps1` for the status comment. That contradicts "no status comments".

**C3. Peer sessions sent conflicting instructions.**
- At 12:50, Spec Kit clean-room: "Until #3313 merges, do nothing on #3312".
- At 13:02, MANAGER-ADMT: "Move #3312 yourself, now … set "moveComments": false".
- At 14:36, clean-room again: "do not hand-move states".
- The worker had to pick between them ("Your two sessions also disagree").

**C4. move-state allowed hand moves through every stage with no evidence.**
- Refining, Refined, Specifying and Specified all accepted moves from a hand-written record with no assessment or refine run. Only the Ready gate refused.

**C5. The Ready gate gave a misleading refusal.**
- "no 'Spec agreed:' line with Martin's own words (a stock phrase does not count)". The real cause was the missing `Working spec`/`Spec presented` lines.
- The peer confirmed it: "The refusal message is the check's fixed text and hides that reason". As a result, Martin was wrongly asked to reword (QUESTION 3).

**C6. `specify workflow run` failed on Windows.**
- The intake step's single quotes broke on text with an apostrophe or spaces: "A positional parameter cannot be found that accepts argument 'Pipelines'". The step's `-Reason` failed the same way.
- Later fixed in #3316.

**C7. The nested prompt step could not write.**
- The refine step runs in a separate session: "I couldn't write the refine record to `.specify/wkr/3312.md`: write permission was refused". So the workflow runner could not complete Refining at all.

**C8. Items never move back, so there was no way to redo the skipped stages properly.**
- "refused: #3312 cannot move Specified -> Refined". The workaround was `spec-reconcile-required` applied to steps that were skipped, not to an agreed spec that could not be met.

**C9. The record location changed during the item.**
- First `.specify/wkr/3312.md`, then `specs/3312-…/item.md` (#3317), then the assessment had to move into `specs/` (#3320).
- Each change needed manual migration of the record.

**C10. The spec hash was line-ending sensitive.**
- The worker raised it at 09:05 on 11/22, and it was fixed in #3318.

**C11. `bug-to-item.ps1` did not carry the `Docs unchanged` lines, and `docs-check.ps1` reads them only from `item.md`.**
- So an approved waiver was invisible to the check (10:17 on 11/23). Fixed in #3322 per the manager.

**C12. The docs check required docs for systems with no doc folder.**
- `platform/specs/rest-client/` and `e2e-harness/` did not exist, and creating them was outside the agreed paths. This forced a spec revision and a second approval (QUESTION 6) just to record "Docs unchanged".

**C13. The proof convention was not stated up front.**
- `proof.ps1` expects each scenario's `config.json` to exit 0 and its assert to take `-Src`/`-Tgt`. The scenario failed the proof until it was reshaped (09:42 on 11/23).

**C14. The process changed under the worker five times.**
- Manager messages said "update your worktree from origin/main" with #3317, #3318, #3319, #3320, #3321 and #3322 while the item was in flight. Some arrived during running checks, which forced waits and reruns.

**C15. `retro-transcript.ps1` picked the wrong session.**
- The first retro review covered "the nested refine run, … not this worker session".

**C16. `open-pr.ps1` opened the PR, then failed.**
- It printed the PR URL and then failed with "not ready: specs/3312-… is still here". The PR was opened, but the script reported failure.

## 3. Corrections by Martin

**M1. 12:21 on 11/20, "no you will move it".**
- The worker had stopped and asked Martin to move #3312 on the board himself.
- Instead: a worker brief should never forbid the move tools, and the worker rules should have made clear that the worker moves its own item.

**M2. 12:50, relayed by the clean-room session: "Martin asked me to correct #3312: stop, and redo it through this repo's workflow, not the engineering-delivery plugin."**
- The worker had offered to run `nkda-engineering-delivery`.
- Instead: the repo's rules (AGENTS.md, the hook) should not point to the old plugin, and the worker should have started from `wkr.md`.

**M3. 13:02, relayed by MANAGER-ADMT: "a worker moves its own item as soon as its work changes state. You don't wait for anyone."**
- This corrected the worker waiting for #3313.
- Instead: give one consistent instruction source. The workflow should say that the worker moves the item.

**M4. 14:36, relayed: "Martin's 'Spec agreed' was valid … you must not ask him to reword it."**
- The worker had asked Martin to reword his approval (QUESTION 3) because of the misleading refusal (C5).
- Instead: the refusal should have named the missing `Spec presented` line.

**M5. 15:37, relayed: "manage your agents and keep them in line. They are to follow the workflow."**
- The worker had asked QUESTION 4, whether to run the steps by hand or wait for the runner fix.
- Instead: wkr.md should say what to do when the runner is broken (run the route's skills directly). The question was a process question, not Martin's.

**M6. 09:04 on 11/22, relayed: "it doesn't move back. If steps are missing, set it blocked with spec-reconcile-required."**
- Instead: the rule should cover the case of skipped steps.

**M7. Martin had to answer several gate questions that the process should have handled.**
- QUESTION 1: the `Approved:` wording.
- QUESTION 3: a reword that was never needed.
- QUESTION 4: a process question.
- QUESTION 6: a re-approval caused only by the docs-check gap (C12).

## 4. Changes needed

1. **Worker briefs must not override the workflow.** A brief that forbids the move tools, or bans every state-move tool, should be refused or flagged at the worker's Start.
   - Why: D1, C1, M1.
2. **Every state move needs its stage's evidence.**
   - Refining → Refined should need a completed `nkda-refine` run record, with Sources read, Scope, Reproduction, Rubber duck and Architecture check written by the run.
   - Specifying → Specified should need the route's artefact (for a Bug, `assessment.md` brought on with `Spec presented`).
   - Why: D2, C4.
3. **The guard should block product code edits and pushes when the item is not in Building, Validating or In review, including on branches with no item.** Here 11:53 to 12:00 on 11/20 went through.
   - Why: D1.
4. **Ready gate refusals must name the actual missing line** (`Working spec`, `Spec presented`, `Spec version`), not the fixed "stock phrase" text.
   - Why: C5, M4.
5. **Remove references to `Test-StageGate.ps1` and nkda-engineering-delivery from AGENTS.md and the PR hook** in repos on the Spec Kit workflow. The "Issue status comment" section also contradicts "write nothing procedural".
   - Why: C2, M2.
6. **One instruction source for workers.** Peer-session instructions about process should come only from the manager, and wkr.md should say a worker follows the manager when peers conflict.
   - Why: C3, M3.
7. **Make `specify workflow run` work on Windows, and let nested prompt steps write the item's record.** Until then, wkr.md should say: "If the runner fails, run the route's skills directly in this session."
   - Why: C6, C7, M5.
8. **Add a rule for items that reached a state with steps skipped:** keep the state, tag `spec-reconcile-required`, fill in the missing work, and get Martin's approval again.
   - Why: C8, M6.
9. **Make `bug-to-item.ps1` carry `Docs unchanged:` lines onto the record**, so an approved waiver is never invisible.
   - Why: C11, D8.
10. **Let docs-check accept "no system doc exists" without a spec revision**, or have Refining record `Docs unchanged` before the first approval.
    - Why: C12, M7 (QUESTION 6).
11. **State the proof convention** (`config.json` exits 0, assert takes `-Src`/`-Tgt`) in the e2e-harness docs or in refine.
    - Why: C13.
12. **Have the route's commit step refuse to stage `.specify/bugs|assessments|reviews|wkr`.**
    - Why: D7.
13. **Pin the workflow version for an item in flight, or batch process changes.** Workers should not be told to rebase onto new workflow rules while checks run.
    - Why: C9, C14.
14. **Make `retro-transcript.ps1` select the worker session, not nested runner sessions, and enforce running retro only after the merge**, or change the rule to allow it before.
    - Why: C15, D10.
15. **Make `open-pr.ps1` report "PR opened as draft; not ready because …" instead of failing**, and run the folder removal before the ready check.
    - Why: C16.
16. **Enforce the Questions section and the `blocked` tag when a worker asks Martin**, for example with an `ask.ps1` that records the question by id and sets the tag.
    - Why: D12.
17. **Say in the stage commands that evidence must be produced in the stage it belongs to, on the current commit.** Earlier results may be cited but not recorded as that stage's checks.
    - Why: D5, D6.
18. **Name the chat from `systems.md` and the board's actual state**, and have the Start step print both.
    - Why: D13.
