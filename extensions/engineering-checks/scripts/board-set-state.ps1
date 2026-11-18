# Sets an absolute board state. Idempotent: checks the current state first, so a repeat on resume changes nothing.
# GitHub adapter: one state label "state:<name>". States: New, Ready, In progress, In review, Done.
param([string]$Item, [Parameter(Mandatory)][ValidateSet('New','Ready','In progress','In review','Done')][string]$State)
$ErrorActionPreference = 'Stop'
if (-not $Item) { $Item = (Get-Content .specify/items/current.json -Raw | ConvertFrom-Json).number }
$want = "state:$($State.ToLower().Replace(' ','-'))"
$labels = (gh issue view $Item --json labels | ConvertFrom-Json).labels.name
if ($labels -contains $want -and @($labels | Where-Object { $_ -like 'state:*' }).Count -eq 1) { "already $want"; exit 0 }
$remove = @($labels | Where-Object { $_ -like 'state:*' -and $_ -ne $want })
gh label create $want --force | Out-Null
$args = @('issue','edit',$Item,'--add-label',$want)
foreach ($r in $remove) { $args += @('--remove-label',$r) }
gh @args | Out-Null
if ($LASTEXITCODE -ne 0) { exit 1 }
if ($State -eq 'Done') { gh issue close $Item --reason completed | Out-Null }
"set $want"
exit 0