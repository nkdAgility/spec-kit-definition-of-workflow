# Opens a PR naming the item, attaches the completion report, queues it, and sets the board to In review.
$ErrorActionPreference = 'Stop'
$item = Get-Content .specify/items/current.json -Raw | ConvertFrom-Json
$body = "Closes #$($item.number)`n`n"
if (Test-Path .specify/reviews/completion-report.md) { $body += Get-Content .specify/reviews/completion-report.md -Raw }
$existing = gh pr view --json number 2>$null | ConvertFrom-Json
if (-not $existing) { gh pr create --title $item.title --body $body; if ($LASTEXITCODE -ne 0) { exit 1 } }
& (Join-Path $PSScriptRoot 'board-set-state.ps1') -State 'In review'
exit $LASTEXITCODE