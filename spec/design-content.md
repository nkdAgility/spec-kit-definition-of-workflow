# Content creation on Spec Kit: design

| | |
|---|---|
| Status | **Approved by the operator, 2026-11-18**, as a starting point: approve first, adapt as each repo is adopted (`policies/workflow-change.md`). |
| Base | GitHub Spec Kit v1.4.1, used as shipped. Nothing in its core is changed. |
| Source of intent | NKDAContent-Creation, used from NKDAContent-Hub (read for intent only; see Appendix A). |
| Checked against | The Spec Kit documentation at `https://github.github.com/spec-kit/` (review of 2026-11-18; see engineering design Appendix B). |
| Rule | Do the minimum to meet the intent. Do not copy the implementation. |
| Repositories | The end-state repositories for both processes are in the engineering design, §12. |

Evidence labels: **docs** = stated in the Spec Kit documentation; **code** = read in Spec Kit v1.4.1 source or tested on a probe project; **inference** = our reasoning, to be proven by the upgrade test or a probe.

## 1. Problem

The content system turns the operator's ideas into pieces that sound like him, have a clear point, deal honestly with evidence and survive challenge before they ship. Today it runs on its own runtime: a PowerShell workflow tool, JSON workflow files, schemas, a hook, and a plugin carrying skills and reviewer agents. Its own notes record two gaps:

- one host (Codex) has no hook, so the store/apply consent rule is instruction only there;
- direct file writes are caught afterwards by validation, not prevented.

## 2. Goal

The same content process, on the Spec Kit engine shared with engineering, with:

1. the item's stages as a Spec Kit workflow;
2. The operator's approvals (settings, thesis, store, apply, per-item approvals) as blocking gates;
3. stale approvals detected by hash in `shell` steps, not by judgement;
4. reviewers that cannot rewrite and cannot see the author's reasoning;
5. the smallest possible harness plugin.

**Non-goals:** changing the voice, registers, rulings or panel (they are content, carried over as data); engineering work (its own design).

## 3. The intent being met

**Approved by the operator, 2026-11-18, as worded below.**

| # | Intent | Prevents |
|---|---|---|
| C1 | Settings are chosen explicitly and approved, bound by hash. | Defaults standing in for the operator's choices. |
| C2 | No draft until the thesis is approved against the current settings. | Drafting against an intent that has moved. |
| C3 | Writes to context need "store"; writes to the content need "apply"; each as a word in the operator's latest message. | Edits without consent; vague agreement taken as consent. |
| C4 | Reviewers diagnose only, each lens separately, none averaged. | The piece silently rewritten into someone else's argument. |
| C5 | A cold read by a reader that did not write the text. | Authors supplying context the reader lacks. |
| C6 | Every claim is labelled verified, documented, inference, opinion, experience or unknown; references only from the evidence ledger. | Inference read as fact. |
| C7 | Reviews are bound to the exact candidate and go stale when it changes. | Stale reviews certifying a new candidate. |
| C8 | Revisions only from explicit findings or the operator's decision, every disposition logged. | Drift away from the thesis. |
| C9 | Publication-ready is an assessment of a frozen candidate, never permission to publish. | Checks read as approval. |
| C10 | Derivatives add no substantive claim. | Copy that outruns its source. |
| C11 | Links, references and images approved one by one. | Decoration and borrowed arguments. |
| C12 | The bundle is committed whole. | Half-committed items. |
| C13 | One system for every host. | Each host growing its own idea of the operator's voice. |

## 4. Architecture

Content has its own workflow, because Spec Kit has no stock content workflow to overlay (§10a). It uses only stock step types and installs alongside engineering from the same catalogue.

```
  Hub content bundle (manifest.yaml, context/, body)   ← the Spec Kit project is the Hub
      ▲  written only by workflow steps, after a gate (preview → gate → apply)
      │
  ┌───┴──────────────── workflow: content-item ─────────────────────────────┐
  │ settings → settings-gate → thesis loop (research, challenge) →          │
  │ thesis-gate → draft → supporting work (per-item gates) →                │
  │ panel (fan-out, one process per lens) → revise loop →                   │
  │ freeze → publication-ready checks → verdict → commit → derive (route)   │
  └───┬─────────────────────────────────────────────────────────────────────┘
      │ uses
  ext: common            ext: content            preset: content     runtime events
  (claims, cold read,    (lenses, settings,      (voice, registers,  (store/apply guard
   hash binding,          thesis, derive,         rulings, panel)     for interactive
   preview→gate→apply)    syndicate)                                  sessions)
```

| Layer | Spec Kit mechanism | Holds |
|---|---|---|
| Process | Workflow `content-item` with `switch` routes (new item, adopt, revise existing, new edition, derive, syndicate) | Stages, gates, loops. |
| Knowledge | Preset `content` | Registers, rulings, voice, panel lens definitions, as prompt text appended to the content extension's commands. Strategy and priority declared for every entry. Kept as a preset (not inside the extension) so it can be versioned and changed apart from the commands; this costs one layer of indirection, which the docs allow. |
| Shared skills | Extension `common` (shared with engineering) | Independent review of a candidate against its brief, claims labelling, cold read, the completion report, the preview → gate → apply helper, and hash binding of reviews and approvals to an exact candidate. |
| Checks | Extension `content` | Content-only commands: one per panel lens, settings, thesis, derive, syndicate, and the bundle-commit check. Calls `common` for claims, cold read, hash binding and approval. |
| Packaging | Bundle `content` (schema 1.1) | Lists `common` (same version as the engineering bundle), `content`, the preset and the `content-item` workflow (workflows are a bundle component kind, docs). |
| Guards | Runtime events on the canonical `user_prompt_submit` and `pre_tool_use` | `user_prompt_submit` records whether the operator's latest message contains "store" or "apply"; `pre_tool_use` refuses writes to `context/` or the body without the matching word. Only matters in interactive sessions (§10a). |
| Per item | Files in the bundle | Settings, thesis, research, reviews, revision log, as today. |

**Store and apply inside a run.** Every workflow step is headless, so there is no message from the operator for the guard to read. Inside a run, store and apply are gates: each write step is a preview `shell` step, then a `gate` naming what will be written and where, then an apply `shell` step (the `common` helper). This is the pattern the community `ado-lifecycle` workflow uses for every board write.

## 5. The workflow

| Stage | Step type | Leaves when (enforced by) |
|---|---|---|
| Settings | `command` | Settings proposed in `context/notes.md`. |
| Settings gate | `gate` | **the operator approves**; `shell` writes the settings hash (C1). |
| Thesis loop | `do-while` of research, challenge | Thesis and research written (each write through preview → gate → apply). |
| Thesis gate | `gate` + `shell` | **the operator approves**; hash of settings at approval recorded (C2). |
| Draft | `command`, then preview → gate → apply | `shell` confirms settings and thesis hashes still match; body written only after the apply gate (C2, C3). |
| Supporting work | `command` per kind, then one batched `gate` | Each link, reference, image listed with accept/reject per item (C11). |
| Panel | `fan-out` of lens commands, then `fan-in` | Each lens a separate process given only the candidate and its brief; findings file per lens, never merged (C4, C5, C6). |
| Revise | `do-while` | Only findings the operator accepted; revision log entry with before/after hash (C8). |
| Freeze | `shell` | Candidate hash recorded; any review not bound to it marked stale (C7). |
| Publication checks | `shell` + `command` | Mechanical checks by exit code; voice, claims, links by separate-process review. |
| Verdict | `gate` | **the operator decides**. The workflow never publishes (C9). |
| Commit | `shell` | Whole bundle staged and committed, or the step fails (C12). |
| Derive / syndicate | `switch` route | Claim set of derivative ⊆ source, checked by a claims review (C10). |

Known limits:

- A `gate` that takes a verdict cannot sit inside a `fan-out`, so per-item approvals (C11) are one batched gate, not parallel gates.
- "Fails the step" for `shell` checks depends on a non-zero exit failing the step. The docs do not state this; it is probed before building (engineering design §9).
- Resume may repeat a side effect (docs), so every apply step writes the whole file to a known state and is safe to repeat.

## 6. Seams: harness plugin versus Spec Kit

Minimum rule: Spec Kit carries everything it can; a plugin carries only what Spec Kit cannot reach.

| Concern | Side | Why |
|---|---|---|
| Stages, gates, loops, hashes, commit | Spec Kit workflow `content-item` | Engine-enforced; same on every host (C13). |
| Claims, cold read, hash binding, approval helper, report | Spec Kit extension `common` | One copy shared with engineering. |
| Lens commands, settings, thesis, derive | Spec Kit extension `content` | Rendered into every harness Spec Kit integrates with. A separate process per step gives independence without host agent files (code). |
| Voice, registers, rulings, panel definitions | Spec Kit preset `content` | Text; versioned once. |
| store/apply guard in interactive sessions | Spec Kit extension runtime events | Spec Kit writes the host hooks itself (docs). The docs map runtime events for Codex (`.codex/config.toml`) as well as the agent harness, which closes today's Codex gap in principle. Fail-closed behaviour is code, not docs; the upgrade test asserts it on each host. |
| Ideation in a free chat, outside any run | **Harness plugin** (thin), or an extension command | the operator's scratchpad is deliberately ungated. Plugin only if it must work outside a Spec Kit project. |
| Cross-item status ("which items wait on me") | **Harness plugin** | Reads run state across items; never writes. |
| User-scope rules (no attribution, approval words) | **Harness plugin** or user settings | Spec Kit has no user scope. |

**The plugin must not hold** the stages, gates, lenses or voice. **Interface across the seam:** files only (run state and bundle `context/`); the plugin reads, the workflow writes.

**Delivery:** the `content` bundle ships from the same catalogue repo as engineering (engineering design §7a, §12), installed into the Hub with `specify bundle install content --version X.Y.Z`. A project running both processes installs both bundles and gets one copy of `common`, because both list it at the same version and source (docs). The Hub's catalogue config lists our catalogues and the official ones, with `--install-allowed`. The thin plugin ships through the marketplace at user scope.

## 7. What gets built

| Component | Size |
|---|---|
| `content-item` workflow | large (six routes) |
| `content` preset | medium (moving existing knowledge text, unchanged) |
| `common` extension | shared with engineering; built once |
| `content` extension | medium (lens, settings, thesis, derive, syndicate commands) |
| `content` bundle | small (manifest) |
| store/apply runtime events | small |
| Content routes in the upgrade test | small |
| thin plugin | small, possibly none |

## 8. Decisions

| # | Decision | Why |
|---|---|---|
| E1 | One workflow with routes, not one per skill. | One definition (C13). |
| E2 | Hashes are checked by `shell` steps. | Today's validator detects after the fact; a step blocks before. Depends on the `shell` exit probe. |
| E3 | Each lens is its own process. | Independence is structural, not instructed (C4, C5). Code: each step is its own `subprocess.run`. |
| E4 | Knowledge moves into a preset unchanged. | It is content, not machinery. |
| E5 | The workflow never publishes. | C9. |
| E6 | Content runs on the Spec Kit engine, shared with engineering (the operator, 2026-11-18). | One engine, one upgrade test, one way to ship. |
| E7 | Own workflow, own commands; no stock stage replaced. | No stock content stage exists; replacing software stages would break upgrades. The docs endorse processes "beyond software development". |
| E8 | Skills shared with engineering live once, in `common`; the `content` bundle lists it at the same version as the engineering bundle. | Extensions cannot declare each other (docs); bundles share a component when version, source, priority and strategy agree (docs). |
| E9 | Inside a run, store and apply are preview → gate → apply; the runtime-event guard covers interactive sessions only. | Headless steps have no message from the operator to read. |
| E10 | Apply steps are idempotent. | Resume may repeat a side effect (docs). |

## 9. Risks

| Risk | Mitigation |
|---|---|
| A non-zero `shell` exit might not fail the step (undocumented). | Probe before building; E2 is void until it passes. |
| Runtime events supported only in part, or not fail-closed, on some hosts. | The docs say an integration may support a subset; the upgrade test asserts the guard on each host we use. Inside runs, gates carry store/apply regardless. |
| Batched per-item approvals hide a single bad item. | Each item listed with its own accept/reject input in the one gate. |
| Large preset prompts on every step. | Load only the lens or register a step needs. |
| No published precedent for a content process on the engine. | Pilot one article beside the current system before moving any route. |
| Updates are not atomic (docs). | Update between runs; retry from a clean checkout. |

## 10. Rollout

1. Shares step 1 of the engineering rollout: probe `shell` exit behaviour and guard fail-closed behaviour.
2. Build the workflow, preset, `content` extension and bundle in the catalogue repo; add the content routes to the upgrade test.
3. Run one new article end to end beside the current system, against a copy of one Hub bundle.
4. Add adopt and revise-existing routes; then derive and syndicate.
5. Retire NKDAContent-Creation once every intent in §3 is met (engineering design §12.4).

## 10a. Decision evidence: keep the custom build or use the Spec Kit engine

**Viability.** The Spec Kit engine fits the content intents: gates, loops, fan-out, `shell` checks, a separate process per step, presets, extensions and guards. Its stock stages do not. The stock specify, plan, tasks and implement prompts are written for software, and making them carry a thesis, an argument and a draft would need `replace`, which breaks the never-replace rule (engineering design, D8). So the overlay approach chosen for engineering does not carry over here: content needs its own workflow, and the upgrade test protects only the engine (step types, hooks, install), with no upstream stages arriving for free. The docs endorse this in principle ("processes beyond software development"; "never locked to SDD, or even to software") but give no how-to or example.

**Community catalogue check (2026-11-18, Spec Kit catalogue at commit `4b570b6e`).** Every entry is unverified and none has any stars. I read 4 bundles, 3 workflows, 43 presets and 201 extensions, and cloned two packages to read them in full.

| Package | What it is | How it uses Spec Kit | Evidence |
|---|---|---|---|
| `fiction-book-writing` v1.9 (34 commands, 26 templates) | Novel from idea to submission | Preset that **replaces** the stock spec, plan, tasks, checklist and constitution templates; its commands override specify, plan, implement and analyze. No workflow file, no `gate` steps; its gates are prompt text. | Cloned and read |
| `screenwriting` v1.0, `game-narrative-writing` v1.1 | Film, TV, stage; branching narrative | Same author, same pattern | Catalogue entry only |
| `ado` bundle + `ado-lifecycle` workflow | Azure DevOps story to PR | A 484-line engine workflow. Every board or PR write is a preview `shell` step, then a `gate`, then an apply `shell` step. `do-while` loops handle question rounds. Ships CI files and smoke tests. | Cloned and read |
| `jira-lifecycle` | Jira story to PR | Same author and shape | Catalogue entry only |
| `product-forge`, `openup`, `fleet`, `pipeline` | Software lifecycles | Prompt-orchestrated or thin phase chains | Catalogue entry only |

**What this shows**

1. Nobody has built a content process on the engine. Every writing package treats Spec Kit as named slots to fill, which gives up upstream updates and leaves its gates unenforced.
2. The engine has carried a process as long and as gated as ours. `ado-lifecycle`'s preview, approve, apply pattern is the closest match to store/apply, and this design uses it (E9).
3. Either way, the content process is ours to build. No package can be adopted.

**The trade**

| | Keep the custom build | Move to the Spec Kit engine |
|---|---|---|
| Build cost | None now | Rebuild six routes, the content commands and the checks |
| Upstream benefit | None | Engine only; no content stages |
| Shared with engineering | No; two runtimes | One engine, one upgrade test, one way to ship |
| Enforcement | Stage order and hashes enforced by our own tool; stray writes caught only after the fact | `gate` and `shell` steps block before a write |
| Host coverage | Hook on one host only; none on Codex | Spec Kit maps runtime events for Codex and the agent harness (docs); fail-closed asserted by the upgrade test |
| Independent reviewers | Through agent definitions | A separate process per lens, as a property of the engine |
| Ongoing cost | We maintain a runtime | We track Spec Kit's engine schema |

**Decision (the operator, 2026-11-18): one engine is better.** Content moves to the Spec Kit engine, shared with engineering. Consequences:

- Content has its own `content-item` workflow, because no stock Spec Kit workflow exists to overlay. It uses only stock step types.
- The upgrade test (engineering design §7b) also installs the content bundle and runs each content route with the scripted fake agent. No Spec Kit version moves for either process until both pass.
- Content ships from the same catalogue repo and the same catalogue version as engineering.
- The preset never uses `replace`. Content commands are our own, in the extension, so no stock prompt is overridden.

## 11. Open questions for the operator

1. ~~Is §3 the right list of intents?~~ Approved, 2026-11-18.
2. ~~Ideation?~~ Default approved: stays outside the workflow.
3. ~~Batched gate?~~ Default approved: one batch, with each item able to be rejected on its own.
4. ~~Channel pages?~~ Default approved: a second workflow, written later.

## Appendix A. Where each intent was found (documented, not run)

Paths relative to NKDAContent-Creation.

| Intent | Source |
|---|---|
| C1, C2 | `docs/settings.md`; ruling `article-depth-before-thesis-approval` |
| C3 | `docs/runtime.md` (Content edit approval); the content plugin's hook folder under `platforms/` |
| C4 | `src/knowledge/review-instruments/panel.md`; `src/knowledge/panelists/` |
| C5, C6 | `src/knowledge/review-instruments/claims.md`; ruling `evidence-required` |
| C7 | review status blocks; `docs/item-status.md` |
| C8 | `content-revise` skill; revision log |
| C9 | `publication-ready` skill |
| C10 | `content-derive` skill |
| C11 | rulings `links-are-unnecessary`, `references-from-evidence` |
| C12 | ruling `commit-whole-content-item` |
| C13 | `README.md`; `docs/runtime.md` |
