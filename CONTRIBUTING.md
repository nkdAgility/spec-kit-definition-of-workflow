# Contributing

Thank you for taking an interest.

## Discussions, not issues

Bring questions, ideas and bug reports to [Discussions](https://github.com/nkdAgility/spec-kit-definition-of-workflow/discussions). Issues are for collaborators only: a maintainer turns a discussion into an issue when there is work to do. An issue opened by anyone else is closed with a pointer to Discussions.

A security problem goes to [private vulnerability reporting](https://github.com/nkdAgility/spec-kit-definition-of-workflow/security/advisories/new), never to a public discussion. See [SECURITY.md](SECURITY.md).

## How changes are made

This project runs on its own Definition of Workflow. Rule text (commands, policies, the default workflow, the guard) changes only after a maintainer has approved its exact wording.

Turn on the pre-push hook once per clone, so nothing is pushed that has not passed here: `git config core.hooksPath .githooks`.

Before you propose a change:

```powershell
./build.ps1 -Stage Test     # Pester unit tests and the manifest lint
./build.ps1 -Stage Upgrade  # install into a fresh Spec Kit project and check the guard blocks
```

- Every manifest carries `version: "0.0.0"` in source. GitVersion decides the version, and `build.ps1` stamps it.
- Everything here must work for every adopting repo. A repo-specific shape is a setting in that repo's `.specify/memory/workflow.json`, never a default here.
- Keep a change to one concern, and describe the evidence for it.

By contributing you agree your contribution is licensed under the [MIT licence](LICENSE).

## Releasing

How to release a new version and update the Spec Kit catalogs: [docs/releasing.md](docs/releasing.md).

