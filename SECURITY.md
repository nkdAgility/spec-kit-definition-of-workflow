# Security

The guard (`extensions/workflow-gates/scripts/guard.ps1`) is a security control: it stops an agent pushing to main, editing outside its scope, or changing its own run state. A way round it is a security problem.

## Reporting

Report privately through [GitHub private vulnerability reporting](https://github.com/nkdAgility/spec-kit-definition-of-workflow/security/advisories/new). Don't open a public discussion. Include the Spec Kit version, the agent CLI, and the steps or tool call that got past the guard.

## Supported versions

Only the latest release is supported.

## What the guard does not do

It runs inside the agent's own harness, as a `pre_tool_use` hook. It does not replace branch protection, repository permissions or a review of what is merged. A hook the harness doesn't run cannot block anything.
