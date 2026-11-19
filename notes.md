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
- 2026-11-19: Martin's decision: the engineering state after Refining is named Refined (a wait column). The Definition of Ready is the gate out of Specified (spec agreed in his words, no open decisions).
- 2026-11-19: Martin's decision: when an item is pulled from Approved into Refining (a free Refining WIP slot), it is given a WKR. The same WKR manages it from Refining through to Closed or Removed.
- 2026-11-19: Martin's decision: a work item type called Package groups items (for example several Feedback items) that move through the states as one. The Package is the parent (GitHub sub-issues, ADO parent/child); the WKR points at the Package, not its children. Using Package is optional per repo.
- 2026-11-19: Martin's decision: each WKR watches its backlog item (and its children) for changes. A manager runs the watchdog: it respects the WIP limits, checks each WKR is moving or waiting for a known reason, and brings problems to Martin's attention.
- 2026-11-19: Martin's decision: Output Done and Outcome Done each pass when 100% of their deterministic measures pass and their probabilistic measures reach 85% confidence, unless the agent thinks it can do better at a reasonable resource cost. Wording for the Definition of Workflow not yet approved.
- 2026-11-19: Martin's decision: adopting a repo includes a reconcile. Work already in flight is brought onto the new workflow, and the workflow is set up on the repo's board.
