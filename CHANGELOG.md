# Changelog

All notable changes are listed here. Versions come from GitVersion; see the [releases](https://github.com/nkdAgility/spec-kit-definition-of-workflow/releases) for every build.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## Unreleased

### Changed
- Renamed for outside users. The repository is now spec-kit-definition-of-workflow. The extension `engineering-checks` is now `workflow-gates` and `common` is now `agent-evidence`. The preset `engineering` is now `definition-of-done`, and the bundle `engineering` is now `governed-delivery`.
- Renamed commands: `wkr` is now `worker`, `ask-operator` is now `ask-approver`, and `chat-name` is now `name-session`.
- Renamed workflows and overlays: `nkda-adopt` is now `adopt-workflow-gates`, `nkda-refine` is now `refine-item`, and `engineering-*` overlays are now `workflow-gates-*`.
- The sync refuses a repo whose own files still name the old ids.
- The workflows now require Spec Kit `>=1.5,<1.6`, the same range as the workflow-gates extension they depend on. They previously declared `>=1.4,<2.0`. Their versions are now adopt-workflow-gates 0.1.1, refine-item 0.1.1, nkda-bug 0.2.1 and nkda-bug-rework 0.1.1.
- Spec Kit requirement narrowed to 1.5.x. `git` and `gh` are declared as required tools.
- CI runs on Linux only.

### Added
- LICENSE (MIT), CONTRIBUTING, SECURITY, CODE_OF_CONDUCT and this changelog.
- A README for each component.
- `build.ps1` (test, lint, build, package) and the release workflow: one zip per component, SHA256SUMS and installable catalogs on each GitHub release.

## 1.0.0

- First tagged version.
