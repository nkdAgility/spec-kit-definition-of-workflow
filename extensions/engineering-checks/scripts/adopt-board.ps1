# Adoption step 1: sets the workflow up on the repo's board. Safe to run again.
# Writes .specify/memory/workflow.json from the default if the repo has none, creates the state labels and tags,
# and reports any missing work item types (creating types needs an org admin, so it is reported, not done).
param([string]$Repo)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\workflow\Workflow.psm1') -Force
$cfgPath = '.specify/memory/workflow.json'
if (-not (Test-Path $cfgPath)) {
    New-Item -ItemType Directory -Force (Split-Path $cfgPath) | Out-Null
    $c = Get-Content (Join-Path $PSScriptRoot '..\workflow\workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
    if ($Repo) { $c.board.repo = $Repo }
    $c | ConvertTo-Json -Depth 10 | Set-Content $cfgPath -Encoding utf8
    "wrote $cfgPath (check the order, Package and WIP limits)"
}
$cfg = Get-WorkflowConfig
$r = if ($cfg.board['repo']) { @('-R', $cfg.board.repo) } else { @() }
foreach ($s in $cfg.states) { gh label create "$($cfg.board.stateLabelPrefix)$($s.name)" @r --force --description "$($s.category): $($s.kind)" | Out-Null }
foreach ($t in @($cfg.tags.expedite, $cfg.tags.blocked, 'class-c-approved', 'evidence-waived')) { gh label create $t @r --force | Out-Null }
"labels set: $($cfg.states.Count) states, 4 tags"
$nwo = if ($cfg.board['repo']) { $cfg.board.repo } else { (gh repo view --json nameWithOwner | ConvertFrom-Json).nameWithOwner }
$owner, $name = $nwo -split '/'
$have = @(gh api graphql -f query="{repository(owner:`"$owner`",name:`"$name`"){issueTypes(first:50){nodes{name}}}}" --jq '.data.repository.issueTypes.nodes[].name' 2>$null)
$want = @('Product Backlog Item', 'Bug', 'Feedback') + $(if ($cfg.usesPackage) { 'Package' } else { @() })
$missing = @($want | Where-Object { $_ -notin $have })
New-Item -ItemType Directory -Force .specify/adopt | Out-Null
@{ missingTypes = $missing; otherTypes = @($have | Where-Object { $_ -notin $want }) } | ConvertTo-Json | Set-Content .specify/adopt/board.json -Encoding utf8
if ($missing) { "missing work item types (an org admin must add them): $($missing -join ', ')" }
exit 0