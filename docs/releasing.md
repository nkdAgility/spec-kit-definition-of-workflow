# Releasing a new version

This page covers how a version is released here, and how the Spec Kit community catalogs are told about it.

## 1. Release here

The version comes from GitVersion and nowhere else ([GitVersion.yml](../GitVersion.yml)). Every manifest in source says `0.0.0`, and `build.ps1` stamps the real number into the built copies. A push to main publishes a preview (`vX.Y.Z-preview.N`); a `v*` tag publishes a production release.

1. Get the change onto main. The pre-push hook runs the tests first, and CI must then pass (`Build and release`, plus `upgrade-test` when the change touches code).
2. Read the preview tag that main's build put on that commit:
   ```powershell
   git fetch --tags; git tag --points-at origin/main
   ```
3. Tag the same commit with that number minus the suffix. For example, `v1.2.11-preview.1` becomes `v1.2.11`:
   ```powershell
   git tag -a v1.2.11 -m "v1.2.11" <commit>; git push origin v1.2.11
   ```
   **Never pick a lower number.** GitVersion takes the highest tag on the commit, and the release job refuses a tag that disagrees with it. That is why `v1.2.1` failed on a commit already tagged `v1.2.7-preview.2`. If a tag fails, delete it (`git push origin :refs/tags/<tag>`) and tag again with the right number.
4. Check the release: it must be marked Latest, not a pre-release. It carries each component's zip, `catalog.json`, `catalog.presets.json`, `catalog.bundles.json`, the workflows zip and `SHA256SUMS`.

Bump the minor or major version with `+semver: minor` or `+semver: major` in a commit message. Bump a workflow's own `workflow.version` and add a [CHANGELOG.md](../CHANGELOG.md) line whenever that workflow's file changes.

## 2. Tell the Spec Kit catalogs

Spec Kit's own publishing guides (`docs/*/publishing.md` in github/spec-kit) are the authority; check them before each update, because the process changes. As of v1.5.1:

### Extensions, the preset and the bundle: issue forms

Never open a pull request against these catalogs: the Spec Kit maintainers close them. For a new version, file a **new** issue with the same form, and say in it that it updates the existing entry. Their automation then opens the catalog pull request.

| Component | Form | First submission |
|---|---|---|
| `agent-evidence` | [Extension Submission](https://github.com/github/spec-kit/issues/new?template=extension_submission.yml) | github/spec-kit#5885 |
| `workflow-gates` | Extension Submission | github/spec-kit#5886 |
| `definition-of-done` | [Preset Submission](https://github.com/github/spec-kit/issues/new?template=preset_submission.yml) | github/spec-kit#5887 |
| `governed-delivery` | [Bundle Submission](https://github.com/github/spec-kit/issues/new?template=bundle_submission.yml) | not submitted yet: it goes in once the other three are listed |

Take the version, download URL and catalog entry from the release's `catalog*.json`. The Spec Kit range is each component's `requires.speckit_version`.

### Workflows: a pull request from the fork

Workflows have no issue form: they are a pull request editing `workflows/catalog.community.json`. The fork is `MrHinsh/spec-kit`, and the first submission was github/spec-kit#5893. **Push commits to the fork's branch; never tag the fork.** The tags belong to this repository.

For each changed workflow, update its entry:

| Field | Value |
|---|---|
| `version` | the workflow's `workflow.version` |
| `url` | `https://raw.githubusercontent.com/nkdAgility/spec-kit-definition-of-workflow/<tag>/workflows/<name>/workflow.yml` |
| `sha256` | the SHA-256 of exactly that file |
| `requires.speckit_version` | the workflow's own range, the same as workflow-gates (`>=1.5,<1.6`) |
| `documentation`, `changelog` | `blob/<tag>/workflows/README.md` and `blob/<tag>/CHANGELOG.md`: pinned to the tag, never `main` |
| `updated_at` | today; keep `created_at` |

Get the hash from the published file:

```powershell
$u = 'https://raw.githubusercontent.com/nkdAgility/spec-kit-definition-of-workflow/v1.2.11/workflows/refine/workflow.yml'
$b = (Invoke-WebRequest $u -UseBasicParsing).RawContentStream.ToArray()
[BitConverter]::ToString([Security.Cryptography.SHA256]::HashData($b)).Replace('-','').ToLower()
```

Before pushing, install from the URL into a fresh Spec Kit project (`specify workflow add <id> --from <url>`).

Reviews on these pull requests come from Spec Kit's maintainers and from Copilot. Answer each finding on its thread once it is fixed.

## 3. Keep the pin current

Check the latest Spec Kit release against the pin in `tests/upgrade/speckit-version.txt`. The nightly drift check fails when they differ. To move the pin:

1. Change it in `speckit-version.txt`, `extensions/workflow-gates/scripts/wf-run.ps1`, `extensions/workflow-gates/commands/worker.md` and the README.
2. Run `./build.ps1 -Stage Test,Upgrade`.
3. Release as in step 1.

A new minor version of Spec Kit (1.6) also means widening every `speckit_version` range, and telling the catalogs as in step 2.
