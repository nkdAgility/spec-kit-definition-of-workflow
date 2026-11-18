# Resolves the item reference (#123) from the run's text, writes the item file and sets the board state.
param([Parameter(Mandatory)][string]$Text)
$ErrorActionPreference = 'Stop'
if ($Text -notmatch '#(\d+)') { Write-Error 'No item reference (#123) in the request. Create the issue first.'; exit 1 }
$id = $Matches[1]
New-Item -ItemType Directory -Force .specify/items | Out-Null
$item = gh issue view $id --json number,title,body,url,labels | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { exit 1 }
$item | ConvertTo-Json -Depth 5 | Set-Content ".specify/items/current.json" -Encoding utf8
& (Join-Path $PSScriptRoot 'board-set-state.ps1') -Item $id -State 'New'
exit $LASTEXITCODE