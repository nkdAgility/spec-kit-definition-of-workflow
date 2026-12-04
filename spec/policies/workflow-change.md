# Policy: changing the workflow

| | |
|---|---|
| Status | **Approved by the operator, 2026-11-18**, as a starting point: approve first, adapt later. |
| Applies to | Both Definitions of Workflow, the designs, and everything in this repo that carries them out (extensions, presets, overlays, bundles). |

## Why

The workflow is approved before it has been used. It will be wrong in places. This policy makes sure it gets better in small, visible steps rather than drifting.

## The rules

1. **Adapt as each repo is adopted.** Repos move onto the workflow one at a time. Each adoption is the main point to inspect the workflow and change it, using what that repo showed.
2. **One change at a time.** Each change to the workflow is small, has a single purpose, and is its own release of this repo.
3. **Every change starts from something seen.** Each change names the evidence behind it: an item, a repo adoption, or the operator's feedback. A preference alone isn't enough.
4. **The operator approves the exact wording.** A change to the workflow's text applies only once the operator has approved its wording.
5. **The upgrade test must pass.** No change is released if the upgrade test fails.
6. **Every change can be undone.** Each repo pins a catalogue version, so it can go back to the previous release.
7. **Record what changed and why.** The release notes say what changed, the evidence for it, and which repos it affects.
8. **Look back after each adoption.** Once a repo is on the workflow, look at what worked and what didn't. Each problem becomes a proposed change under these rules.
