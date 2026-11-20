# Copies the shared extensions into a target repo and regenerates the agent skills Spec Kit made from their
# commands (creating any that are missing), then reports any shared file that still differs. Commits nothing.
# If the target's branch has a pull request ready for review, it is marked draft first: the sync changes it.
#   pwsh scripts/sync-to-repo.ps1 -Target <path to the repo>
param([Parameter(Mandatory)][string]$Target)
$ErrorActionPreference = 'Stop'
$src = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Import-Module (Join-Path $src 'extensions/engineering-checks/workflow/Workflow.psm1') -Force
$Target = (Resolve-Path $Target).Path
if (-not (Test-Path (Join-Path $Target '.specify/extensions'))) { Write-Error "$Target has no .specify/extensions: Spec Kit is not set up there."; exit 1 }

# Draft until ready: the target's pull request is marked draft before anything in it changes.
Push-Location $Target
try {
    $out = gh pr view --json number,isDraft,state 2>&1
    if ($LASTEXITCODE -eq 0) {
        $pr = "$out" | ConvertFrom-Json
        if ($pr.state -eq 'OPEN' -and -not $pr.isDraft) {
            gh pr ready $pr.number --undo | Out-Null
            if ($LASTEXITCODE -ne 0) { Write-Error "PR #$($pr.number) is ready for review and could not be marked draft; nothing was synced."; exit 1 }
            "PR #$($pr.number) marked draft before the sync"
        }
    } elseif ("$out" -notmatch '(?i)no (open )?pull requests? found|no git remotes|none of the git remotes|not a git repository') {
        Write-Error "could not check the target branch's pull request ($out); nothing was synced."; exit 1
    }
} finally { Pop-Location }

Copy-Item (Join-Path $src 'extensions/*') (Join-Path $Target '.specify/extensions') -Recurse -Force
foreach ($e in Get-ChildItem (Join-Path $src 'extensions') -Directory) {
    # The skills folders that hold this extension's skills: the extension's own .specify-dev/agent-commands/<agent>/
    # and each agent's skills folder (a dot folder at the repo root).
    $folders = @(Get-ChildItem (Join-Path $Target ".specify/extensions/$($e.Name)/.specify-dev/agent-commands") -Directory -ErrorAction SilentlyContinue | ForEach-Object FullName) +
        @(Get-ChildItem $Target -Directory -Force -Filter '.*' -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'skills' } | Where-Object { Test-Path $_ })
    $folders = @($folders | Where-Object { Get-ChildItem $_ -Directory -Filter "speckit-$($e.Name)-*" -ErrorAction SilentlyContinue })
    foreach ($c in Get-ChildItem (Join-Path $e.FullName 'commands') -Filter *.md -ErrorAction SilentlyContinue) {
        $n = "speckit-$($e.Name)-$($c.BaseName)"; $text = Get-SkillText $e.Name $c.FullName
        foreach ($p in Get-SkillCopies $Target $e.Name $n) { [IO.File]::WriteAllText($p, $text) }
        foreach ($dir in $folders) {
            $p = Join-Path $dir "$n/SKILL.md"
            if (-not (Test-Path $p)) { New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null; [IO.File]::WriteAllText($p, $text); "created $($p.Substring($Target.Length + 1))" }
        }
    }
}
$drift = Get-SharedDrift $src $Target
if ($drift.Count) { $drift | ForEach-Object { Write-Error "still differs: $_" -ErrorAction Continue }; exit 1 }
"shared files in step with $src"
exit 0
