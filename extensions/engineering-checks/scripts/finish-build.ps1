# After the done checks and blind review: records Output Done, moves on, and where this repo validates
# before merge, runs Outcome Done and moves to In review.
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\workflow\Workflow.psm1') -Force
$cfg = Get-WorkflowConfig
$s = $PSScriptRoot
& "$s/record.ps1" -Section 'Output done evidence' -Body "Done checks passed; blind review has no open findings ($(Get-Date -Format o))."
& "$s/advance.ps1" -Reason 'Output Done: build, tests, proof and blind review passed'; if ($LASTEXITCODE) { exit 1 }
if ($cfg.validatingBeforeMerge) {
    & "$s/outcome-checks.ps1"; if ($LASTEXITCODE) { exit 1 }
    & "$s/advance.ps1" -Reason 'Outcome Done: every outcome check passed against the real system'; if ($LASTEXITCODE) { exit 1 }
}
exit 0