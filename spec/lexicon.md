# Lexicon: the terms every repo shares

Approved by the operator, 2026-11-30. These are nkda-speckit's own terms, used the same way in every repo that syncs from it. Each repo also has its own
lexicon (`{docsRoot}/lexicon.md`) for its own terms. Read both. A repo may add terms; it never redefines one here.
Where the two disagree, that is a question for the operator. Use the term here, never a synonym.

## Work and its records

- **Item:** one thing on the board, an issue of one of the types below.
- **Option:** an item that is a candidate piece of work: a Product Backlog Item, a Bug or a Feedback.
- **Product Backlog Item:** an option for something new.
- **Bug:** an option for a fault that can be shown to happen.
- **Feedback:** an option that changes an existing feature.
- **Future:** a large item, broken down into options in refining.
- **Work package:** what one pull request delivers: one option on its own, or the options a parent's pre-build spec groups in one section. A parent has one pre-build spec and one pull request per work package. An item with more than one outcome a user can use is split into
  work packages, one for each. Each is a full vertical slice: it works and is useful on `main` without the next one. A
  work package is never split by layer.
- **Pre-build spec:** what one item will build, written before any code and approved by the operator. Kept with the item,
  never on `main`. Never call it "the spec" without the qualifier where source-of-truth docs could be meant.
- **Source-of-truth docs:** the lasting description of the approved product and how each part of it works, in git under `docsRoot`. An approved change is written into them first, and the code is then changed to match.
- **Item record:** the item's working file (`specs/<id>-<name>/item.md`): its Purpose, `paths` and evidence.
- **Purpose:** the one outcome a worker exists to deliver, in one or two sentences.
- **Permanent name:** a name that cannot easily be changed later without a lot of work. Listed in the pre-build spec
  and approved with it.
- **Vertical slice:** a step that a user can see or use (one or more `Shows:` lines) and that covers each of the repo's layers, or says
  why one is not needed.

## The workflow

- **Category:** one of four, the only fixed part: Proposed, In Progress, Completed, Removed.
- **State:** a repo's own column, under one category.
- **Policy:** what must be true for an item to leave its state.
- **Gate:** a policy that needs the operator's approval in his own words, or an automatic approval `auto-approve.ps1` recorded because nothing in it needs him.
- **WIP limit:** the most items a state may hold at once.
- **Expedite:** the tag that lets an item into a full state.

## Who does what

- **Operator (the operator):** decides, approves, and runs the commands reserved for him (`operatorOnly`).
- **MANAGER (`MANAGER-<repo>`):** runs one repo's board and owns its system: it pulls items, starts and checks on workers, and keeps the repo's own workflow, hooks and rule text. It never does an item's work. A change to the shared workflow (nkda-speckit) goes through `MANAGER-PROCESS-SPECKIT`, the manager of nkda-speckit.
- **WKR (worker):** one chat that delivers one or more work packages, in its own worktree and branch.
- **Blind reviewer:** a reviewer that sees only the product, the item and the rules, never the worker's reasoning.
