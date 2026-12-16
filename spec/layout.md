# Repository layout

| | |
|---|---|
| Status | **Approved by the operator, 2026-11-18.** |
| Rule | New top-level folders, or changes to this layout, need the operator's approval. |

```
nkda-speckit/
├─ notes.md                      the operator's facts and decisions
├─ README.md                     what the repo is, how to install it
│
├─ spec/                         the specification: what the process is
│  ├─ index.md                   what each spec file covers, and its approval status
│  ├─ layout.md                  this file
│  ├─ definition-of-workflow-engineering.md  feedback, bug, feature, feature with riders
│  ├─ definition-of-workflow-content.md      new piece, derivatives, syndication, other content routes
│  ├─ adopting-a-repo.md         how a repo moves onto the workflow: board set-up and reconcile
│  ├─ repo-settings.md           what each repo chooses within the workflow, and how it maps onto a board
│  ├─ open-questions.md          what is not decided yet
│  ├─ policies/
│  │  └─ workflow-change.md      core policy: workflow changes are small steps, inspected and adapted
│  ├─ design-engineering.md      moved from speckit-cleanroom once approved
│  └─ design-content.md          moved from speckit-cleanroom once approved
│
├─ extensions/                   Spec Kit extensions (skills)
│  ├─ common/                    used by engineering and content (detail below)
│  ├─ architecture/              the five architecture checks and the architecture review
│  ├─ testing/                   test safety net, tests-first, failing tests, test levels
│  ├─ docs/                      keep docs in step with code, the docs checks
│  ├─ workflow-gates/        challenge, variants, observability, board, capture
│  └─ content/                   panel lenses, settings, thesis, derive, syndicate
│
├─ presets/
│  ├─ engineering/               Ready and Done wording added to the stock prompts
│  └─ content/                   voice, registers, rulings, panel definitions
│
├─ workflows/
│  ├─ overlays/                  workflow-gates-speckit, workflow-gates-bugfix, workflow-gates-assess
│  ├─ refine/                    refine-item: Refining an item
│  ├─ adopt/                     adopt-workflow-gates: adopting a repo
│  └─ content-item/              the content workflow
│
├─ bundles/
│  ├─ engineering/               one install for code repos
│  └─ content/                   one install for the Hub
│
├─ catalogs/                     one catalogue file per component type
├─ tests/upgrade/                probe project, fake agent, a script per route
└─ .github/workflows/            upgrade-test.yml, release.yml
```

## extensions/agent-evidence

```
extensions/agent-evidence/
├─ extension.yml                 the manifest Spec Kit reads
├─ commands/
│  ├─ blind-review.md            a second AI reviews the change, seeing only the diff, the issue and the rules
│  ├─ claims-check.md            labels every claim: verified, documented, inference or unknown
│  ├─ cold-read.md               a reader who didn't write the text says what they understood
│  └─ completion-report.md       what was done, how it was tested, what was not done
└─ scripts/
   ├─ approval-preview.ps1       shows exactly what will be written, and where, before a gate
   ├─ approval-apply.ps1         writes it only after approval at the gate
   ├─ approval-bind.ps1          records a fingerprint of what was approved, next to the approval
   └─ approval-check.ps1         before a later step, checks the text still matches that fingerprint;
                                 if it doesn't, the step stops and asks for approval again
```

Every file name says what the file does. The same naming applies to the other extensions when they are built.
