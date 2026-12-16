BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    $script:ext = (Resolve-Path (Join-Path $PSScriptRoot '../../extensions/workflow-gates')).Path
    # The scripts run from a copy of the extension in the repo, with a stand-in pr-ready.ps1 that passes or fails.
    # The Output Done confidence is in board state only: no reviews file is left (it is removed before ready).
    function New-MergeRepo([hashtable]$Cfg, [bool]$Resolved, [bool]$BotReview = $true, $Confidence = 90, [bool]$ReadyPasses = $true) {
        $r = Join-Path ([IO.Path]::GetTempPath()) "mg-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        $sd = "$r/.specify/extensions/workflow-gates"
        New-Item -ItemType Directory -Force "$r/.specify/memory", "$r/.specify/items", "$r/.specify/manager", "$r/bin", "$sd/scripts", "$sd/workflow" | Out-Null
        Copy-Item "$ext/scripts/merge.ps1" "$sd/scripts/"; Copy-Item "$ext/workflow/Workflow.psm1" "$sd/workflow/"
        "Add-Content (Join-Path '$r' 'bin/calls.txt') 'pr-ready'; exit $(if ($ReadyPasses) { 0 } else { 1 })" | Set-Content "$sd/scripts/pr-ready.ps1"
        $Cfg | ConvertTo-Json | Set-Content "$r/.specify/memory/workflow.json"
        '{ "number": 7 }' | Set-Content "$r/.specify/items/current.json"
        $bs = if ($null -ne $Confidence) { @{ '7' = @{ moves = @(); wkr = 'WKR-7'; confidence = @{ output = @{ value = $Confidence; at = 'x' } } } } } else { @{} }
        $bs | ConvertTo-Json -Depth 6 | Set-Content "$r/.specify/manager/board-state.json"
        $pushed = [datetime]::UtcNow.AddMinutes(-2).ToString('o'); $rev = [datetime]::UtcNow.AddMinutes(-1).ToString('o')
        $reviews = if ($BotReview) { "[{`"author`":{`"login`":`"reviewer[bot]`"},`"submittedAt`":`"$rev`"}]" } else { '[]' }
        $res = if ($Resolved) { 'true' } else { 'false' }
        @"
`$log = Join-Path `$PSScriptRoot 'calls.txt'; Add-Content `$log (`$args -join ' ')
`$j = `$args -join ' '
if (`$j -match 'pr view (\S+ )?--json number') { '{"number":7,"url":"u","commits":[{"committedDate":"$pushed"}]}'; exit 0 }
if (`$j -match 'pr view (\S+ )?--json reviews') { '{"reviews":$reviews}'; exit 0 }
if (`$j -match 'repo view') { 'o/n'; exit 0 }
if (`$j -match 'api graphql') { '{"data":{"repository":{"pullRequest":{"reviewThreads":{"nodes":[{"isResolved":$res,"path":"src/a.cs"}]}}}}}'; exit 0 }
exit 0
"@ | Set-Content "$r/bin/ghstub.ps1"
        New-GhShim "$r/bin"
        $r
    }
    function Invoke-Merge($r, [int]$Wait = 10) {
        $old = $env:PATH; $env:PATH = Join-BinPath "$r/bin"
        try { Push-Location $r; pwsh -NoProfile -File "$r/.specify/extensions/workflow-gates/scripts/merge.ps1" -ReviewWaitMinutes $Wait -PollSeconds 1 2>&1 | Out-String -Width 4096 | ForEach-Object { $_ -replace '\r?\n\s*\|\s*', ' ' }; $LASTEXITCODE } finally { Pop-Location; $env:PATH = $old }
    }
}

Describe 'merge.ps1: waits for the reviewers, every finding fixed, the repo''s merge method' {
    It 'refuses while a review thread is still open' {
        $r = New-MergeRepo @{} $false
        $out = Invoke-Merge $r
        $out[-1] | Should -Be 1
        ($out -join "`n") | Should -Match 'review thread\(s\) still open'
        (Get-Content "$r/bin/calls.txt") | Should -Not -Contain 'pr merge topic/7 --auto --squash'
    }
    It 'merges with squash by default once every thread is resolved' {
        $r = New-MergeRepo @{} $true
        (Invoke-Merge $r)[-1] | Should -Be 0
        (Get-Content "$r/bin/calls.txt") | Should -Contain 'pr merge topic/7 --auto --squash'
    }
    It 'uses the repo''s mergeMethod' {
        $r = New-MergeRepo @{ mergeMethod = 'merge' } $true
        (Invoke-Merge $r)[-1] | Should -Be 0
        (Get-Content "$r/bin/calls.txt") | Should -Contain 'pr merge topic/7 --auto --merge'
    }
    It 'stops waiting for a review once the wait has passed since the last push' {
        $r = New-MergeRepo @{} $true $false
        (Invoke-Merge $r 1)[-1] | Should -Be 0
        (Get-Content "$r/bin/calls.txt") | Should -Contain 'pr merge topic/7 --auto --squash'
    }
}

Describe 'merge.ps1: the worker marks its pull request ready and merges it' {
    It 'refuses, and merges nothing, when pr-ready refuses' {
        $r = New-MergeRepo @{} $true -ReadyPasses $false
        $out = Invoke-Merge $r
        $out[-1] | Should -Be 1
        ($out -join "`n") | Should -Match 'pr-ready\.ps1 refused'
        (Get-Content "$r/bin/calls.txt") | Should -Not -Contain 'pr merge topic/7 --auto --squash'
    }
    It 'runs pr-ready first, and merges with the confidence in board state and no reviews file' {
        $r = New-MergeRepo @{} $true
        Test-Path "$r/.specify/reviews/output-confidence.md" | Should -BeFalse
        (Invoke-Merge $r)[-1] | Should -Be 0
        $calls = @(Get-Content "$r/bin/calls.txt")
        $calls[0] | Should -Be 'pr-ready'
        $calls | Should -Contain 'pr merge topic/7 --auto --squash'
    }
    It 'refuses below the repo''s merge bar, and turns auto-merge off' {
        $r = New-MergeRepo @{ mergeMinConfidence = 95 } $true -Confidence 90
        $out = Invoke-Merge $r
        $out[-1] | Should -Be 1
        ($out -join "`n") | Should -Match 'below this repo''s merge threshold of 95%'
        $calls = @(Get-Content "$r/bin/calls.txt")
        $calls | Should -Contain 'pr merge topic/7 --disable-auto'
        $calls | Should -Not -Contain 'pr merge topic/7 --auto --squash'
    }
    It 'refuses when no confidence is recorded in board state' {
        $r = New-MergeRepo @{} $true -Confidence $null
        $out = Invoke-Merge $r
        $out[-1] | Should -Be 1
        ($out -join "`n") | Should -Match 'no Output Done confidence is recorded in board state'
    }
}
