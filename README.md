# nkda-speckit

The shared Spec Kit pieces for nkdAgility engineering and content work. The spec is in `spec/`, and its layout is in `spec/layout.md`.

Spec Kit is pinned in `tests/upgrade/speckit-version.txt` (now v1.4.1).

## What is built

| Piece | Path | State |
|---|---|---|
| `common` extension | `extensions/common/` | Built. Blind review, claims check, cold read, completion report, approval preview/apply/bind/check. |
| `engineering-checks` extension | `extensions/engineering-checks/` | Built. Challenge, architecture check, guard, intake, done checks, outcome checks, PR and merge-queue scripts. |
| Workflow as code | `extensions/engineering-checks/workflow/` | Built. The approved Definition of Workflow as data (`workflow.default.json`); `move-state.ps1` is the only way state changes and checks the policy first; `manager.ps1` pulls within WIP limits, moves work forward, finds hung work and writes what waits on Martin. Board adapters: GitHub (state labels) and a file board for tests. WIP limits and hang times are placeholders until Martin sets them. |
| Adoption | `workflows/adopt/`, `scripts/adopt-*.ps1` | Built. The `nkda-adopt` workflow: board set-up, docs conversion plan (approved by Martin) applied with `git mv`, reconcile dry run (approved by Martin) applied through recorded moves, carry-over from the old system, and a final check. |
| Refining | `workflows/refine/` | Built. The `nkda-refine` workflow. |
| `engineering` preset | `presets/engineering/` | Built. Wraps stock `specify` (Definition of Ready) and `implement` (Definition of Done). |
| Engineering overlays | `workflows/overlays/` | Built for `speckit`, `bugfix` and `assess`. |
| `engineering` bundle | `bundles/engineering/` | Manifest written. Installing it needs the catalogues, which need a release. |
| Upgrade test | `tests/upgrade/run.ps1`, `.github/workflows/upgrade-test.yml` | Built. Passes on v1.4.1. |
| `architecture`, `testing`, `docs` extensions | | Not built yet. |
| `content` extension, preset, `content-item` workflow and bundle | | Not built yet. |
| Catalogues | `catalogs/` | Not built yet. They need a first release to point at. |

## Install into a project (until the catalogues exist)

```powershell
specify workflow add bugfix
specify workflow add assess
specify extension add <this repo>/extensions/common --dev
specify extension add <this repo>/extensions/engineering-checks --dev
specify preset add --dev <this repo>/presets/engineering
specify workflow overlay add <this repo>/workflows/overlays/engineering-speckit.yml
specify workflow overlay add <this repo>/workflows/overlays/engineering-bugfix.yml
specify workflow overlay add <this repo>/workflows/overlays/engineering-assess.yml
```

The project must also have `.specify/memory/done-checks.json`, which names its build, test and real-system proof commands.

## Adopt a repo

See `spec/adopting-a-repo.md`. It covers installing Spec Kit and these pieces into the repo (step 0), then `specify workflow run nkda-adopt`.

## Run the tests

```powershell
Invoke-Pester tests/unit                   # workflow, manager and guard
```

## Run the upgrade test

```powershell
pwsh tests/upgrade/run.ps1                 # pinned version
pwsh tests/upgrade/run.ps1 -SpecKit v1.5.0 # a candidate version
```

## What building it established (Spec Kit v1.4.1, code and probe)

- **A non-zero `shell` exit fails the step and stops the run.** Confirmed in code and by probe, so D3 holds.
- **Guards block only on exit 2.** On a timeout or a dispatcher error, the dispatcher returns 2 and blocks. A handler's own exit code is passed through, so a guard must exit 2 to block. If the guard's command can't be found, it lets the call through. The upgrade test checks the guard really blocks.
- **A guard's `scripts:` path is relative to the extension**, for example `ps: scripts/guard.ps1`. Spec Kit adds `pwsh` itself. Written any other way, the guard silently allows everything.
- **Overlay anchors must be stock step ids.** An overlay can't anchor on a step it adds itself. Steps inserted at the same anchor keep the order they appear in the file.
- **The bundle schema is `1.0`**, not 1.1 as the design says. It has no `provides.bundles`.
- **The stock `bugfix` and `assess` workflows are not installed by `init`.** Each needs `specify workflow add`.
- **Not built yet: the design's do-while loop round `implement`.** For now, a failed done check stops the run, and you resume it after the fix. The next thing to try is an overlay that replaces `implement` with a loop.
