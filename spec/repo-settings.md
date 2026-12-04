# Repo settings

The settings each repo chooses within the Definition of Workflow. Each repo records its own in `.specify/memory/workflow.json`. Status: draft.

| Repo | Outcome Done | Uses Package | Board |
|---|---|---|---|
| azure-devops-migration-tools | Validating after release (Definition of Workflow, c8f9f1a): real-system checks pass in Building before the PR; Validating follows merge and release; Bugs skip it. | Not set | GitHub issues |
| azure-devops-migration-platform | Validating after release (Definition of Workflow, c8f9f1a): real-system checks pass in Building before the PR; Validating follows merge and release; Bugs skip it. | Not set | GitHub issues |
| NKDAContent-Hub | Validating after release (Definition of Workflow, c8f9f1a): real-system checks pass in Building before the PR; Validating follows merge and release; Bugs skip it. | Not set | Not set |

## How the workflow maps onto a board

| Workflow | GitHub | Azure DevOps |
|---|---|---|
| Package and its children | Sub-issues | Parent/child links |
| States | A single-select issue field (`NKDA-STATE`) holding the exact state; the built-in Status shows the state's category (Proposed → Backlog, In Progress → In progress, In review → In review, Completed → Done, Removed → Not planned). State labels are never used. | States in the process, each mapped to its category |
## Docs layout (every repo)

Decided by the operator, 2026-11-19. The source of truth is `docs/specs/`. The rest of `docs/` is for people.

```
docs/
├─ *.md                      for people: guides, getting started, how-to (by audience)
├─ adr/                      decisions, and why
└─ specs/                    the detail, the source of truth
   ├─ lexicon.md             terms and naming, for every system
   ├─ architecture.md        how the systems fit together
   ├─ rules.md               rules that apply to every system
   ├─ seams.md               every seam between systems, and its contract
   └─ {system}/
      ├─ README.md           what the system is and does
      ├─ architecture.md
      ├─ rules.md
      ├─ contracts.md        the seams it owns
      └─ behaviour.md        what it does, as built and proven
```

- `.agents/` holds agent set-up only (reading order, routing, task profiles). It holds no source of truth, and its entry files point to `docs/specs/`.
- Each repo lists its systems and the source paths that belong to each. The docs check works out which `docs/specs/{system}/` files a change must update from the paths it touched.