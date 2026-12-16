# Engineering on Spec Kit: design

| | |
|---|---|
| Status | **Approved by the operator, 2026-11-18**, as a starting point: approve first, adapt as each repo is adopted (`policies/workflow-change.md`). |
| Base | GitHub Spec Kit v1.4.1, used as shipped. Nothing in its core is changed. |
| Sources of intent | How code work is run today in NKDAContent-Hub, azure-devops-migration-tools and azure-devops-migration-platform (read for intent only; see Appendix A). |
| Checked against | The Spec Kit documentation at `https://github.github.com/spec-kit/` (review of 2026-11-18; see Appendix B). |
| Rule | Meet the intent of today's process. Do not copy its implementation. |

Evidence labels: **docs** = stated in the Spec Kit documentation; **code** = read in Spec Kit v1.4.1 source or tested on a probe project; **inference** = our reasoning, to be proven by the upgrade test or a probe.

## 1. Problem

All three repositories run the same engineering intent, but each has built it differently. The machinery includes a plugin, a stage-gate tool, JSON workflow files, hook scripts, skills and custom Spec Kit hooks. Because each repository carries its own copy:

- the copies drift apart (the platform's workflow is still a proposal; the tools' CONTRIBUTING still says "master");
- most of the Definition of Done is instruction only, so an agent can claim Done without proof;
- Spec Kit is used only for the inner loop (specify → implement) in one repository, with everything else beside it.

## 2. Goal

One engineering process, expressed in Spec Kit's own terms, installed the same way in every code repository, where:

1. the Definition of Workflow is the stock Spec Kit workflows plus our overlays;
2. Ready and Done are gates that block, not text that advises;
3. the board (GitHub, later Azure DevOps) holds the item and shows where it is;
4. The operator's approvals are the only way through a human gate;
5. each repository adds only what is its own (connectors, test orgs, architecture rules).

**Non-goals:** content work (it has its own design), changing Spec Kit core, and rebuilding today's plugin under a new name.

## 3. The intent being met

**Approved by the operator, 2026-11-18, as worded below.**

These are what the three repositories share. Each line is the intent and the problem it prevents.

| # | Intent | Prevents |
|---|---|---|
| I1 | Work starts only from an item the operator chose to have worked on. | Building what nobody asked for. |
| I2 | Before building, the item is clear, testable, scoped, sized and agreed (Ready). | Scope creep; ambiguous or oversized work. |
| I3 | Before building, someone other than the author attacks the spec (red team, rubber duck). | Blind spots and wrong assumptions. |
| I4 | Tests come first, and the full suite run fresh is the only proof of green. | Green claims built on subsets. |
| I5 | Changes are proven in the real system, before and after, failure paths included. | "Exit code 0" or unit tests passing for a broken outcome. |
| I6 | Changes meet the repository's architecture rules, checked at plan and at diff. | Erosion of boundaries. |
| I7 | Done is checked by something other than the author (blind review, independent verifier). | Authors grading their own work. |
| I8 | Done covers the system outcome, docs, cleanup and a report of what was not done. | Parts landing while the outcome stays broken. |
| I9 | Board state changes only through the process, with a reason. | Board drift (a PR open while the item says "reported"). |
| I10 | One item, one worktree, one branch, one PR; WIP limited; pull order fixed. | Collisions and too much in flight. |
| I11 | the operator approves the item, the spec, the outcome, rule wording, pushes and releases, in his own words. | Relayed, stale or invented approvals. |
| I12 | Auto-merge only at high confidence from an independent check. | Unattended low-confidence merges. |
| I13 | The process itself changes only through approved wording. | Rules drifting unnoticed. |

## 4. Architecture

Everything sits in Spec Kit's extension points. We own no copy of any Spec Kit stage: the stock workflows stay stock, and our gates and checks are inserted into them by overlays.

```
  board (GitHub Issues/Projects; Azure Boards later)
      ▲  state written by overlay steps only (idempotent)
      │
  stock workflows (unchanged, upgraded with Spec Kit): speckit · bugfix · assess
      │  + three overlays, one per workflow (each has one `extends`)
  ┌───┴───────────── resulting run (the Definition of Workflow) ──────────────────────┐
  │ [intake] [ready-gate] specify clarify/checklist/analyze [challenge] plan           │
  │ [arch-check] [spec-gate] tasks implement [done-checks loop] [blind-review]         │
  │ [pr] [done-gate] [outcome-gate]          [ ] = inserted by our overlay             │
  └───┬───────────────────────────────────────────────────────────────────────────────┘
      │ uses
  preset: engineering   ext: common          ext: workflow-gates   runtime events
  (wrap/append on       (blind review,       (challenge, arch-check,   (guards on the six
   stock prompts)        claims, report…)     board adapters)           canonical events)
      │
  constitution (per repo: architecture rules, test ladder, real-system proof)
```

| Layer | Spec Kit mechanism | Holds |
|---|---|---|
| Practice | Constitution | How the product is built: architecture, test ladder, how real-system proof is run. Per repo. |
| Policies | The repo's workflow (`.specify/memory/workflow.json`) and its policy files | How work flows: states, moves and the policies on them, WIP limits, and the general policies. nkda-speckit supplies the shared ones; each repo adds its own. Per repo. |
| Process | Stock `speckit` workflow and stock `bugfix` and `assess` bundles, each with its own overlay: `workflow-gates-speckit`, `workflow-gates-bugfix`, `workflow-gates-assess` | Stock supplies the stages; each overlay inserts intake, gates, check steps, the done-checks loop and board writes. Where a stock workflow declares a slot, the overlay fills the slot (`replace` on the slot id) instead of inserting beside it. Together they are the Definition of Workflow. |
| Prompts | Preset `engineering` | `wrap`/`append`/`prepend` on the stock specify, plan, tasks and implement prompts to carry the DoR/DoD text. Strategy and priority declared for every entry. |
| Shared skills | Extension `common` (shared with content) | Independent review of a candidate against its brief (blind review), claims labelling (verified, documented, inference, unknown), cold read, the completion report, the preview → gate → apply helper, and hash binding of evidence to an exact candidate. |
| Checks | Extension `workflow-gates` | Engineering-only commands: challenge, arch-check, board adapters. Calls `common` for review, report and approval. |
| Packaging | Bundle `engineering` (schema 1.1) | Lists `common`, `workflow-gates` and the preset; pulls in the stock `bugfix` and `assess` bundles through `provides.bundles`; declares `requires.speckit_version`, `requires.tools` (`gh`, `az`) and `requires.mcp` where a board needs one. Overlays are not a bundle component kind (docs), so they are installed by a separate step (§7a). |
| Guards | Extension runtime events on the canonical events `session_start`, `pre_tool_use`, `post_tool_use`, `user_prompt_submit`, `stop`, `session_end` | Blocks: no edits outside the item's worktree, no push without approval, no state change except through the workflow. |

**How the item reaches a run.** An overlay cannot add a workflow input (docs). So the item reference travels in the stock workflow's existing request input (for example `#123` at the start of the feature description), and the inserted intake step resolves it from the board and writes the item file. The stock input's exact name must be checked (§11).

## 5. The workflow (Definition of Workflow)

Specify, clarify, checklist, analyze, plan, tasks and implement are stock steps, untouched. Every other row is a step an overlay inserts next to a stock step id.

| Stage | Step type | Enters when | Leaves when (enforced by) |
|---|---|---|---|
| Intake | `shell` | Run started with an item reference. | Item resolved from the board; item file written; board set to *Proposed*. |
| Ready gate | `gate` | Item has outcome, testable checks, size, out-of-scope, paths. | **the operator approves** (I1, I2). Board → *Ready*. |
| Specify, clarify, checklist, analyze | stock | Ready approved. | Stock behaviour: spec written, ambiguities resolved, consistency checked. |
| Challenge | `command` | Stock checks done. | Adversarial red-team findings file; open findings block (I3). Only what the stock clarify, checklist and analyze do not cover: attacking the idea itself (wrong assumptions, missing failure modes, unstated risks). |
| Plan + arch-check | stock + `command` | Challenge findings answered. | Plan written; arch-check reports no open finding (I6). |
| Spec gate | `gate` | Plan passes arch-check. | **the operator approves spec and plan** (I11). Board → *Building*. |
| Tasks, implement | stock, inside `do-while` | Spec gate passed. | Loops until the done-checks pass (I4). |
| Done checks | `shell` | Implementation claims complete. | Fresh full build and full suite; repo's real-system proof script (I4, I5, I8). Fails the step on a non-zero exit (to be confirmed by probe, §9). |
| Blind review | `command` | Done checks green. | Reviewer given diff, item and constitution only; no open defect (I7). |
| PR | `shell` | Review clean. | PR opened naming the item; report attached; board → *In review*. |
| Done gate | `gate` | CI green on the PR. | **the operator approves**, or auto-merge if the verifier scored ≥ 90 % (I12). |
| Outcome gate | `gate` | Merged and deployed. | **the operator has seen the outcome** (I8). Board → *Closed*. |

Rework: any failed check returns to the stage that owns it, and the run state records why.

**Routes:**

- **Features** use the stock `speckit` workflow with the `workflow-gates-speckit` overlay.
- **Bugs** use the stock `bugfix` bundle with the `workflow-gates-bugfix` overlay. Reproduction stays in the stock bug-assess and bug-test steps. The overlay adds only intake, gates, the real-system proof, blind review and board writes.
- **Ideas** use the stock `assess` bundle with the `workflow-gates-assess` overlay, which adds intake, the challenge and the board writes.

The three overlays share the same inserted step definitions. Each is one small file because each overlay has exactly one `extends` (docs).

## 6. Board integration

- Each stage change writes the board state through `gh` (GitHub) or `az boards` (Azure DevOps) in a `shell` step. One small adapter per board, chosen by config.
- **Board writes are idempotent.** The docs say an interrupted side effect "may still repeat" on resume, so every write sets an absolute state ("set Status = In review"), never a relative one, and checks the current state first.
- The board is the display; the run state in `.specify/workflows/runs/` is the record. Only the workflow writes the board (I9).
- Starting or resuming a run from a board move (a card dragged to *Ready*) needs a GitHub Action or ADO service hook calling `specify workflow resume`. Phase 2. The maintainers' own practice (agentic SDLC guide) triggers agents from labels in ordinary GitHub Actions, which supports this.

## 7. What gets built

| Component | Size | Notes |
|---|---|---|
| Three workflow overlays | medium | `workflow-gates-speckit`, `workflow-gates-bugfix`, `workflow-gates-assess`, sharing one set of inserted step definitions. No stock step is copied. |
| Upgrade test | small | CI job in the catalogue repo; see §7b. |
| `engineering` preset | small | DoR/DoD wording wrapped round stock prompts; strategy and priority declared. |
| `common` extension | medium | Shared with content: blind review, claims, cold read, report, preview → gate → apply, hash binding. Built once. |
| `workflow-gates` extension | small | Challenge (adversarial only), arch-check, board adapters. |
| `engineering` bundle | small | Manifest (schema 1.1): `common`, `workflow-gates`, preset, stock `bugfix` and `assess` bundles, requirements. |
| Guard events | small | Three guards on canonical events (worktree, push, state). |
| Per-repo constitution | small each | Architecture rules, test ladder, real-system proof command. |

Not built, because Spec Kit already has it:

| Would have been | Spec Kit provides |
|---|---|
| Overlay anchor check | `specify workflow resolve <id>` (a missing anchor is a validation error, docs) |
| Bug reproduction step | stock `bug-assess` and `bug-test` |
| Spec consistency review | stock clarify, checklist, analyze, converge |
| Release integrity hashing | catalogue SHA-256 digests on `--version` installs |

## 7a. Seams: harness plugin versus Spec Kit

The rule is the minimum: put everything into Spec Kit that Spec Kit can carry, and put into a harness plugin only what Spec Kit cannot reach.

**What Spec Kit already delivers into the harness:**

- **Commands** (docs, code): the integration writes each extension command into the harness's command or skills folder.
- **Guards** (docs): extension runtime events are mapped to native harness hooks, in each harness's own hook configuration (for Codex, `.codex/config.toml`). The docs say an integration "may support only a subset" of events. Fail-closed behaviour (a timeout or error blocks) is **code**, not docs; the upgrade test asserts it per integration.
- **Independent reviewers** (code; docs say only that steps run the agent CLI): each step is its own `subprocess.run`, so a reviewer never sees the author's reasoning.
- **Distribution** (docs): catalogues plus `specify bundle install`, `extension add`, `preset add`, `workflow overlay add`, each with `--version`.

**The seam:**

| Concern | Side | Why |
|---|---|---|
| Stages | Stock Spec Kit workflows | Upstream owns them; we upgrade, not maintain. |
| Gates, loops, checks, board writes | Spec Kit workflow overlays | Engine-enforced; inserted, not copied. |
| DoR/DoD wording on stock prompts | Spec Kit preset | Prompt text only. |
| Skills shared with content | Spec Kit extension `common` | One copy for both processes; rendered into every harness Spec Kit supports. |
| Engineering-only commands | Spec Kit extension `workflow-gates` | As above. |
| A skill only one repo needs | That repo's own extension, kept in that repo | Not shared, so not in the catalogue. |
| Worktree, push and state guards | Spec Kit extension runtime events | Spec Kit writes the harness hooks itself. |
| Per-repo rules and proof command | Constitution | Policy, per repo. |
| Need for an MCP server (if a board uses one) | Spec Kit bundle `requires.mcp` | The requirement is declared in Spec Kit (docs). |
| The MCP server itself | **Harness plugin** | Spec Kit declares the need; the plugin supplies it. |
| Work outside any run: a view across items and repos, "who is waiting on the operator" | **Harness plugin** | A Spec Kit run is one item in one project. |
| Rules for every session in every repo (attribution, no memory, approval words) | **Harness plugin** (or user-level settings) | Spec Kit installs per project; it has no user scope. |

**What the plugin must not hold:** workflow states, gates, checks or the DoR/DoD.

**The interface across the seam:** files only. The plugin reads `.specify/workflows/runs/*/state.json` and the item files; it never writes run state or the board (I9).

**Catalogue and delivery** (docs: a catalogue is "not one shared registry"):

- The catalogue repo publishes one catalogue file per component type: extensions, presets, bundles and workflows.
- Each project's catalogue config lists **our catalogues and the official ones**. Adding a first project catalogue "removes the built-in sources", which would hide the stock `bugfix` and `assess` bundles.
- Our extension and preset catalogues are added with `--install-allowed`; without it they are discovery-only.

| Piece | How it ships | Versioned by |
|---|---|---|
| `common`, `workflow-gates`, preset, stock bundles | `specify bundle add governed-delivery --version X.Y.Z` | Catalogue version (docs: pins to a catalogue-advertised version, not a git tag) |
| Three overlays | `specify workflow overlay add <path>` per project, after the bundle | Same catalogue release |
| Constitution | Committed in each repo | That repo |
| Harness plugin | Plugin marketplace, user scope | Plugin version |

The bundle's `integration.id` must match the project's active integration (docs).

## 7b. Keeping it current

Two things change over time: Spec Kit itself, and our process.

**Upstream Spec Kit changes come through by default.**

- Stock workflows are never copied; overlays insert beside stock step ids or fill declared slots.
- The preset uses only `wrap`, `append` and `prepend`. **Inference, not docs:** the docs describe the four strategies without recommending one, and `replace` is the default. Composition resolves against the lower layer, so stock improvements should still reach us; the upgrade test proves it each release.
- Our commands live in our own extension namespace.
- `requires.speckit_version` is `>=1.4,<2.0`: the docs say project files are "designed to be compatible within the same major version".

**Every upgrade is proven before it is used.** The catalogue repo pins one Spec Kit version. A CI job (the upgrade test), using only documented commands:

1. `specify self upgrade --tag vX.Y.Z` to the candidate release, in a clean probe project;
2. `specify integration status --json` (documented as meant for CI), then `specify integration upgrade <key>` if needed;
3. install our bundle at the current catalogue version and add the three overlays;
4. `specify workflow resolve` on each stock workflow: a missing anchor fails here (docs);
5. run one item through each route with `SPECKIT_INTEGRATION_<KEY>_EXECUTABLE` (documented) pointing at a scripted fake agent, answering each gate with `specify workflow resume`;
6. assert: the expected steps ran in the expected order; a non-zero `shell` exit failed its step; each guard blocked its scripted violation **on each integration we use** (fail-closed is code behaviour, not documented); board writes repeated on resume left the stub board unchanged;
7. on green, open a PR that moves the pin; on red, report which anchor, hook or step broke.

It runs on a schedule, on every new Spec Kit release, and on every change to our own pieces.

**Our own changes ship like any release.** A change to an overlay, the preset or an extension is one approved change in the catalogue repo (I13). It passes the upgrade test against the pinned version and is published as a new catalogue version. Each project moves with `specify bundle update` and re-adds the overlays. The docs say updates are remove-then-add and **not atomic**, so a project updates between runs, never during one, and a failed update is retried from a clean checkout.

**What this cannot catch:** model behaviour inside prompt steps (the fake agent proves wiring, not quality). The pilot and the gates themselves check that.

**Docs warning:** a failed integration refresh "can leave a stale native hook active". After any update, step 2 runs in the project too.

## 8. Decisions

| # | Decision | Why |
|---|---|---|
| D1 | Stock workflows plus our overlays are the Definition of Workflow; there is no second state machine and no copy of a stock stage. | One source of truth (I9, I13); upstream changes arrive by upgrade. Overlays are the documented way to customise an installed workflow. |
| D2 | Independence comes from a separate process per review step. | Code: each step is its own `subprocess.run`. |
| D3 | Only `shell` steps, `gate` steps and guards count as enforcement. Prompt text is guidance. | Instruction-only DoD is today's main gap. Depends on a non-zero `shell` exit failing the step; not stated in the docs, to be confirmed by probe before building. |
| D4 | Three overlay files, one per stock workflow, sharing one set of inserted step definitions. | Each overlay has one `extends` (docs). |
| D5 | Repo differences live in two places: the constitution (how the product is built) and the repo's workflow with its policies (how work flows). Nothing else is copied and changed per repo. | Stops the copies drifting. |
| D6 | The harness plugin holds only what crosses runs or repos, and MCP servers a bundle declares; it reads run state and never writes it. | Minimum plugin; one writer. |
| D7 | No Spec Kit version or catalogue change reaches a project without passing the upgrade test. | Constant updates without breaking running work. |
| D8 | Presets never use `replace`. | Inference, proven by the upgrade test each release. |
| D9 | Skills used by both processes live once, in `common`; each bundle lists it at the same version. | Extensions cannot declare other extensions (docs: `requires` holds only `speckit_version` and `tools`). Bundles share a component when version, source, priority and strategy agree (docs). |
| D10 | Reuse stock steps for reproduction and consistency checks; our challenge does only adversarial review. | Do not rebuild what Spec Kit provides. |
| D11 | Board writes are absolute and idempotent. | Resume may repeat a side effect (docs). |

## 9. Risks

| Risk | Mitigation |
|---|---|
| A non-zero `shell` exit might not fail the step (undocumented). | Probe before building; D3 is void until it passes. |
| Fail-closed guards are code behaviour, not a documented promise, and support differs per integration. | The upgrade test asserts it per integration on every release. |
| Stock step ids are not documented as stable. | Pinned version; `workflow resolve` fails on a missing anchor before any project moves. |
| Overlays cannot anchor on fan-out templates or on steps other overlays add. | Anchor only on stock top-level step ids. |
| Updates are not atomic. | Update between runs; retry from a clean checkout. |
| A verdict `gate` cannot sit inside a `fan-out`. | One run per item (matches I10). |
| No session carries between steps. | Every step reads from files. |
| Gates on a non-TTY pause the run. | Report "waiting on the operator" from run state; phase 2 board trigger. |

## 10. Rollout

1. Probe the two undocumented behaviours: `shell` exit failing a step, and guards failing closed on each integration we use.
2. Build the overlays, preset, extensions, bundle and upgrade test in the catalogue repo; get the upgrade test green on the pinned version.
3. Pilot on azure-devops-migration-tools (simplest board model: GitHub issues, one state label).
4. Add the Azure Boards adapter.
5. Move azure-devops-migration-platform, then the Hub's code work, then the other code repos.
6. Retire each repository's own machinery once its pilot meets every intent in §3 (§12).

## 11. Open questions for the operator

1. ~~Is §3 the right list of intents?~~ Approved, 2026-11-18.
2. ~~Ready per item or per slice?~~ Default approved: one Ready gate per item; slices to be added if adoption shows the need.
3. ~~Pilot repository?~~ Default approved: azure-devops-migration-tools, as in §10 (simplest board). The operator chose it, 2026-11-19.
4. ~~90 % auto-merge rule?~~ Default approved: kept, through the GitHub merge queue.
5. ~~Catalogue repo name?~~ Default approved: `nkda-speckit`.
6. To check, not to decide: the name of the stock `speckit` workflow's request input, which carries the item reference.

## 12. Target repositories (end state)

This is the set of repositories once both processes (engineering and content) have moved. It applies to both designs.

### 12.1 The catalogue repo (new repo, decided by the operator 2026-11-18; working name `nkda-speckit`, name to confirm)

The only place anything shared is built. Released as one catalogue version.

| Path | Holds |
|---|---|
| `extensions/agent-evidence/` | Blind review, claims labelling, cold read, completion report, preview → gate → apply helper, hash binding. Used by both processes. |
| `extensions/workflow-gates/` | Challenge (adversarial), arch-check, board adapters (`gh`, `az boards`). |
| `extensions/content/` | Panel lens commands, settings, thesis, derive, syndicate, bundle-commit check, store/apply guard. |
| `presets/definition-of-done/` | DoR and DoD wording, wrapped round stock prompts. |
| `presets/content/` | Voice, registers, rulings, panel definitions (moved unchanged from today's content knowledge). |
| `workflows/overlays/workflow-gates-speckit.yml`, `workflow-gates-bugfix.yml`, `workflow-gates-assess.yml` | The three overlays, plus their shared inserted step definitions. |
| `workflows/content-item/` | The content workflow, its six routes. |
| `bundles/governed-delivery/`, `bundles/content/` | One install each; both list `common` at the same version. |
| `catalogs/extensions.json`, `presets.json`, `bundles.json`, `workflows.json` | One catalogue file per component type (docs). |
| `tests/upgrade/` + `.github/workflows/upgrade-test.yml` | The upgrade test, its probe project and scripted fake agent. Runs both processes. |
| `docs/` | How to install, how to change the process (I13), release notes. |

### 12.2 The harness plugin repo (NKDAEngineering-Delivery, reduced)

Keeps its role as the plugin marketplace (it already holds `marketplace.json`), but shrinks to one thin plugin.

| Kept | Moves out | Retired |
|---|---|---|
| Marketplace manifest; one thin plugin: the view across runs and repos ("who is waiting on the operator"), user-wide rules (no attribution, no memory, approval words), any MCP server a bundle declares | The engineering practice skills (architecture checks, tests-first, review) → `workflow-gates` and `common`; the delivery workflow and stage gates → the overlays | The `nkda-engineering-delivery` and `nkda-engineering-practice` plugins as they stand today |

It does not become the catalogue repo (the operator, 2026-11-18): the catalogue is a new repo.

### 12.3 Working repositories (one shape for all)

NKDAContent-Hub, azure-devops-migration-tools, azure-devops-migration-platform, and the other code repos (azure-devops-automation-tools, azure-devops-governance-as-code and any later one).

| Each holds | Owned by |
|---|---|
| Its product code, tests, docs | That repo |
| `.specify/memory/constitution.md`: architecture rules, test ladder, real-system proof command | That repo (committed) |
| Its own extension, only for skills no other repo needs | That repo (committed) |
| Project catalogue config listing our catalogues and the official ones | That repo (committed) |
| Files installed by `specify bundle install` and `workflow overlay add` | The catalogue release (installed, not edited by hand) |
| Run state under `.specify/workflows/runs/` | Not committed |

What leaves each working repo:

| Repo | Leaves |
|---|---|
| NKDAContent-Hub | `platform/capabilities/` (skills, agents, hooks, prompts, rules, workflows) and the harness-folder symlinks into it; `platform/development/definition-of-workflow.*`, `options.md`, `work-packages/` (replaced by the board and run state). The decision log and executive plan stay as records. |
| azure-devops-migration-tools | `platform/development/definition-of-workflow.*`; workflow rules in `.github/instructions/` that the overlays now enforce. `tools/e2e/` stays: it is the repo's real-system proof command. |
| azure-devops-migration-platform | `.agents/` skills, agents, commands and workflows that the catalogue now provides; its hand-built `.specify/extensions/` and presets; `platform/development/definition-of-workflow.*`. Its constitution moves to the standard place and keeps its own rules. |

The Hub additionally keeps its content bundles (`content/`), which the content workflow reads and writes.

### 12.4 Retired

| Repo | Why |
|---|---|
| NKDAContent-Creation | Its runtime is replaced by the content workflow; its knowledge text moves unchanged into `presets/content/`; its skills into `extensions/content/` and `common`. Archived once the content pilot meets every content intent. |
| speckit-cleanroom | Design only. Archived once the designs are approved and the catalogue repo exists. |

### 12.5 Summary

| Repo | End state |
|---|---|
| `nkda-speckit` (new) | Catalogue: everything shared |
| NKDAEngineering-Delivery | Thin harness plugin and marketplace |
| NKDAContent-Hub, migration-tools, migration-platform, other code repos | Product + constitution + own extension only |
| NKDAContent-Creation | Archived |
| speckit-cleanroom | Archived |

## Appendix A. Where each intent was found

| Intent | Hub | Migration tools | Migration platform |
|---|---|---|---|
| I1 chosen item | `platform/development/definition-of-workflow.md` (approved state) | `platform/development/definition-of-workflow.md` (Reported → Fixing) | `.agents/20-guardrails/workflow/backlog-item-workflow.md` |
| I2 Ready | definition-of-ready skill | Reported state | Pre-start assessment in the same file |
| I3 challenge | rubber-duck and red-team agents | not present | red-team hook in `.specify/extensions.yml` |
| I4 tests first | DoD skill | `CONTRIBUTING.md` | `testing-rules.md`, constitution |
| I5 real system | DoD "end-to-end system outcome" | `.github/copilot-instructions.md` (Validating Changes End to End) | `completion-protocol.md` |
| I6 architecture | archcheck skills | copilot-instructions (Architecture Patterns) | `AGENTS.md` constitution, change classes |
| I7 independent check | blind-reviewer agent | not present | independent verifier |
| I8 full Done | definition-of-done skill | seven-point DoD in the repo's agent rules | `definition-of-done.md`, `backlog-item-dod.md` |
| I9 board state by process | `move-work-to-next-state` | stage-gate tool and hooks | stage-gate tool |
| I10 one item one PR, WIP | `parallel-workers.md` | definition-of-workflow (WIP 3) | WIP 1, worktree hook |
| I11 the operator's approvals | agent rules (Agree before acting) | definition-of-workflow (Who does what) | `consent-policy.yaml` |
| I12 auto-merge ≥ 90 % | external reviewers first | definition-of-workflow | independent verifier |
| I13 approved rule wording | control-change | martin-notes | rule changes approved |

All rows are documented (read from the files named), not verified by running anything.

## Appendix B. Spec Kit documentation relied on

All under `https://github.github.com/spec-kit/`, read 2026-11-18 through a summarising fetcher.

| Claim | Page |
|---|---|
| Overlays customise an installed workflow without editing it; one `extends`; cannot add inputs; missing anchor is a validation error; cannot anchor on fan-out templates or other overlays' steps | `workflows/overlays.html` |
| Spec Kit is not limited to software | `index.html`, `how-to/customization.html` |
| Bundle component kinds; shared components must agree on version, source, priority, strategy; `provides.bundles`; `requires.mcp`; `integration.id` | `bundles/cli.html`, `bundles/api.html` |
| Extension `requires` holds only `speckit_version` and `tools`; six canonical runtime events; integrations may support a subset; stale hook after failed refresh | `extensions/api.html`, `extensions/overview.html` |
| Runtime event mapping per harness | the per-integration pages under `integrations/` (agent harness and Codex) |
| Preset strategies; `replace` default; update is remove-then-add | `presets/overview.html`, `presets/cli.html` |
| Semver; compatible within a major; `self upgrade --tag`; `integration status --json`; `--version` pinning; `SPECKIT_INTEGRATION_<KEY>_EXECUTABLE` | `upgrade.html`, `integrations/cli.html` |
| One catalogue per component type; discovery-only without `--install-allowed`; first project catalogue removes built-in sources | `overview/catalogs.html` |
| Resume may repeat a side effect | `workflows/overview.html` |
| Stock bug and agentic SDD steps; maintainers' label-triggered practice | `guides/bugfix.html`, `reference/agentic-sdd.html`, `guides/agentic-sdlc.html` |
