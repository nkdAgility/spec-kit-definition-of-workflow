# Repo settings

The settings each repo chooses within the Definition of Workflow. Each repo records its own in `.specify/memory/workflow.json`. Status: draft.

| Repo | Outcome Done | Uses Package | Board |
|---|---|---|---|
| azure-devops-migration-tools | Before merge: Validating, then In review. Proven on the test organisations before it merges. | Not set | GitHub issues |
| azure-devops-migration-platform | Before merge: Validating, then In review. Proven on the test organisations before it merges. | Not set | GitHub issues |
| NKDAContent-Hub | After deployment: In review, merged and deployed, then Validating. | Not set | Not set |

## How the workflow maps onto a board

| Workflow | GitHub | Azure DevOps |
|---|---|---|
| Package and its children | Sub-issues | Parent/child links |
| States | Options of the Status field | States in the process, each mapped to its category |