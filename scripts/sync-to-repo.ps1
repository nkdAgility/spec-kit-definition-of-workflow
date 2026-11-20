# Copies the shared extensions into a target repo and regenerates the agent skills Spec Kit made from their
# commands, then reports any shared file that still differs. Commits nothing.
#   pwsh scripts/sync-to-repo.ps1 -Target <path to the repo>
param([Parameter(Mandatory)][string]$Target)
$ErrorActionPreference = 'Stop'
$src = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Import-Module (Join-Path $src 'extensions/engineering-checks/workflow/Workflow.psm1') -Force
$Target = (Resolve-Path $Target).Path
if (-not (Test-Path (Join-Path $Target '.specify/extensions'))) { Write-Error "$Target has no .specify/extensions: Spec Kit is not set up there."; exit 1 }
Copy-Item (Join-Path $src 'extensions/*') (Join-Path $Target '.specify/extensions') -Recurse -Force
foreach ($e in Get-ChildItem (Join-Path $src 'extensions') -Directory) {
    foreach ($c in Get-ChildItem (Join-Path $e.FullName 'commands') -Filter *.md -ErrorAction SilentlyContinue) {
        $n = "speckit-$($e.Name)-$($c.BaseName)"; $text = Get-SkillText $e.Name $c.FullName
        foreach ($p in Get-SkillCopies $Target $e.Name $n) { [IO.File]::WriteAllText($p, $text) }
    }
}
$drift = Get-SharedDrift $src $Target
if ($drift.Count) { $drift | ForEach-Object { Write-Error "still differs: $_" -ErrorAction Continue }; exit 1 }
"shared files in step with $src"
exit 0
