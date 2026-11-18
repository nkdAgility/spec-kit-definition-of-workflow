# Definition of Workflow: engineering

| | |
|---|---|
| Status | **Approved by Martin, 2026-11-18**, as a starting point: approve first, adapt later through `policies/workflow-change.md`. |
| Scope | How feedback, bugs and features (with riders) move from Martin saying something to the work being done. |
| Part of | The nkda-speckit spec. The mechanics (overlays, gates, checks) are in the engineering design, `speckit-cleanroom/design-engineering.md`, until it moves here. |

## Starting any item

You tell the AI in plain words. It writes the issue, shows it to you, and creates it when you say yes. After that, nothing happens to the issue until you tell the AI to work on it.

## 1) Feedback

1. You tell the AI the feedback and who it came from.
2. The AI writes a Feedback issue, shows you, and creates it when you say yes.
3. Later you say "look at this feedback".
4. The AI investigates and tells you what it found: whether it's real, what's behind it, and what already exists.
5. You decide what it becomes:
   - a bug,
   - a feature,
   - a docs fix,
   - a rider on an existing feature ("rider on #125"),
   - or nothing.
6. The AI does what you chose:
   - for a bug or feature, it creates the new issue;
   - for a rider, it adds the feedback, quoted and linked, to the feature's Riders list;
   - for nothing, it records the reason.

   It then closes the feedback issue with your decision and a link.

No code is written for feedback. It only ever becomes a bug, a feature, a rider, or a closed issue.

## 2) Bug

1. You tell the AI what's broken.
2. The AI writes a Bug issue, shows you, and creates it when you say yes.
3. Later you say "fix this bug".
4. The AI reproduces the bug on main and tells you the cause and the fix it proposes.
5. You approve, or you say no. If you say it's really a missing feature, it goes back as a feature issue.
6. The AI fixes it and proves the fix with tests and a real run.
7. A second AI reviews the change without seeing how the first one reasoned.
8. The AI opens a PR. It merges through the merge queue.
9. You check it's fixed. The issue closes.

## 3) Feature

1. You tell the AI what you want.
2. The AI writes a Feature issue, shows you, and creates it when you say yes.
3. Later you say "build this".
4. The AI sharpens it into a clear outcome with testable checks, and you approve.
5. The AI writes the spec and the plan, and another AI attacks them.
6. You approve the spec and the plan.
7. The AI builds it, then tests it, updates the docs and proves it in a real run.
8. A second AI reviews the change without seeing how the first one reasoned.
9. The AI opens a PR. It merges through the merge queue.
10. You check it works. The issue closes.

## 4) Feature with riders

A new feature, with feedback on other things going along with it.

1. You tell the AI what you want, and add "and take these with it" with the feedback, or give the feedback issue numbers.
2. The AI writes the Feature issue with a **Riders** list: each piece of feedback, quoted, with its link. It shows you, and creates the issue when you say yes.
3. Later you say "build this".
4. The AI sharpens the feature **and each rider** into clear outcomes with testable checks. You approve all of them together, so the riders are in scope from the start, not added halfway through.
5. The AI writes the spec and the plan. Each rider gets its own section, so nothing is lost inside the main feature. Another AI attacks the spec and the plan.
6. You approve the spec and the plan.
7. The AI builds everything, then tests it, updates the docs and proves it in a real run. Each rider's checks must pass, as well as the feature's.
8. A second AI reviews the change, rider by rider as well as the whole.
9. The AI opens one PR, which lists the feature and every rider. It merges through the merge queue.
10. You check the feature and each rider work. The feature issue closes, and so does every rider's source issue, each with a link to the PR.

**Rules for riders**

- A rider is agreed at step 4 or not at all. Anything new that turns up later becomes its own issue, not a late rider.
- If a rider turns out too big while it's being built, the AI stops and asks you. You either move it to its own issue or accept the larger scope.

## What you do in each

| Workflow | Your decisions |
|---|---|
| Feedback | Create the issue; decide what it becomes |
| Bug | Create the issue; approve the fix; confirm it's fixed |
| Feature | Create the issue; approve the outcome; approve the spec and plan; confirm it works |
| Feature with riders | As a feature, with the riders approved alongside the outcome and confirmed alongside the feature |

## Defaults chosen for approval

Martin approved these as best-effort defaults on 2026-11-18. Each can be changed later through the workflow-change policy.

- **Feedback is its own issue type**, next to Bug, Feature and Decision.
- **Board states:** New, Ready, In progress, In review, Done. A closed Feedback issue goes straight from New to Done.
- **Creating an issue works outside a Spec Kit project.** It needs only the board's command-line tool (`gh` or `az boards`), not a Spec Kit install.
- **Merges go through the GitHub merge queue.** The AI doesn't order merges itself.