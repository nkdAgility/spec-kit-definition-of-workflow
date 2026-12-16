# Agreed Spec and Definition of Done

A preset that wraps two stock Spec Kit commands. It never replaces them.

- `speckit.specify` gains the **Agreed gate**: a spec isn't built until the approver has agreed it in their own words, with no open questions.
- `speckit.implement` gains the **Definition of Done**: build and tests pass, docs reconciled, a clean blind review, and proof.

## Install

```powershell
specify preset add definition-of-done --from https://github.com/nkdAgility/spec-kit-definition-of-workflow/releases/download/vX.Y.Z/definition-of-done-X.Y.Z.zip
```

Priority 10, strategy `wrap`. It works best with the agent-evidence and workflow-gates extensions: see the [governed-delivery bundle](../../bundles/governed-delivery/README.md).

Requires Spec Kit 1.5.x.

## Licence

MIT
