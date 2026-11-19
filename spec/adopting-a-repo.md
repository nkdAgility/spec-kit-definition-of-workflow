# Adopting a repo

| | |
|---|---|
| Status | The rule is **approved by Martin, 2026-11-19**. The steps below it are a **draft, not approved**. |

## Rule

Adopting a repo includes a reconcile: the workflow is set up on the repo's board (types, states and tags), and every open item is moved to the state its evidence supports, from a dry run Martin approves. Nothing is given a state its evidence does not support.

## Steps (draft)

1. **Set up the workflow on the board.**
   - Create any missing types: Product Backlog Item, Bug and Feedback, plus Package if the repo uses it. Existing items of other types are listed for Martin to decide on, not converted.
   - Add the states, each mapped to its category. On GitHub they are the options of the Status field; on Azure DevOps they are states in the process.
   - Create the tags: `Expedite`, `blocked`, `class-c-approved` and `evidence-waived`.
   - Write the repo's settings in `.specify/memory/workflow.json`: the order, whether it uses Package, the board details and the WIP limits.
2. **Reconcile the work in flight (dry run).** For each open item, propose a new state from its old one. Then check that state's policy against the item's evidence. If the evidence doesn't support the proposed state, propose the state it does support, and list what is missing.
3. **Martin approves the dry run.** He gets one list: each item, its old state, its new state, and why.
4. **Apply it** through `move-state`, with "adopted from <old state>" as the reason for each move.
5. **Carry over from the old system.**
   - An item with a live WKR keeps it, and its WKR file is created from what the old system holds.
   - Status comments are kept.
   - Old state labels are removed only after the new states are set.
   - The repo's old Definition of Workflow is marked as replaced, and retired once the repo meets every intent.
6. **Check it with one manager pass.** Every open item must be in a valid state, no WIP limit may already be broken, and the attention list must be shown to Martin.
