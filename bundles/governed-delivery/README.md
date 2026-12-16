# Governed Delivery

One install: the agent-evidence and workflow-gates extensions and the definition-of-done preset, at one version.

```powershell
specify extension catalog add https://github.com/nkdAgility/spec-kit-definition-of-workflow/releases/download/vX.Y.Z/catalog.json
specify bundle add governed-delivery
```

Then add the overlays from `workflows/overlays/` and run `specify workflow run adopt-workflow-gates`. See the [root README](../../README.md).

Spec Kit 1.5.x and PowerShell 7.4 or later (Windows, Linux or macOS; CI tests on Linux). Also git and the GitHub CLI.

## Licence

MIT
