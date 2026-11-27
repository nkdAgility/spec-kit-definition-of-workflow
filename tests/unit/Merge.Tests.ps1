BeforeAll {
    $script:merge = (Resolve-Path (Join-Path $PSScriptRoot '..\..\extensions\engineering-checks\scripts\merge.ps1')).Path
    function New-MergeRepo([hashtable]$Cfg, [bool]$Resolved, [bool]$BotReview = $true) {
        $r = Join-Path ([IO.Path]::GetTempPath()) "mg-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$r/.specify/memory", "$r/.specify/reviews", "$r/bin" | Out-Null
        $Cfg | ConvertTo-Json | Set-Content "$r/.specify/memory/workflow.json"
        "Confidence: 90%" | Set-Content "$r/.specify/reviews/output-confidence.md"
        $pushed = [datetime]::UtcNow.AddMinutes(-2).ToString('o'); $rev = [datetime]::UtcNow.AddMinutes(-1).ToString('o')
        $reviews = if ($BotReview) { "[{`"author`":{`"login`":`"reviewer[bot]`"},`"submittedAt`":`"$rev`"}]" } else { '[]' }
        $res = if ($Resolved) { 'true' } else { 'false' }
        @"
`$log = Join-Path `$PSScriptRoot 'calls.txt'; Add-Content `$log (`$args -join ' ')
`$j = `$args -join ' '
if (`$j -match 'pr view --json number') { '{"number":7,"url":"u","commits":[{"committedDate":"$pushed"}]}'; exit 0 }
if (`$j -match 'pr view --json reviews') { '{"reviews":$reviews}'; exit 0 }
if (`$j -match 'repo view') { 'o/n'; exit 0 }
if (`$j -match 'api graphql') { '{"data":{"repository":{"pullRequest":{"reviewThreads":{"nodes":[{"isResolved":$res,"path":"src/a.cs"}]}}}}}'; exit 0 }
exit 0
"@ | Set-Content "$r/bin/ghstub.ps1"
        "@pwsh -NoProfile -File `"%~dp0ghstub.ps1`" %*" | Set-Content "$r/bin/gh.cmd"
        $r
    }
    function Invoke-Merge($r, [int]$Wait = 10) {
        $old = $env:PATH; $env:PATH = "$r\bin;$env:PATH"
        try { Push-Location $r; pwsh -NoProfile -File $merge -ReviewWaitMinutes $Wait -PollSeconds 1 2>&1 | Out-String; $LASTEXITCODE } finally { Pop-Location; $env:PATH = $old }
    }
}

Describe 'merge.ps1: waits for the reviewers, every finding fixed, the repo''s merge method' {
    It 'refuses while a review thread is still open' {
        $r = New-MergeRepo @{} $false
        $out = Invoke-Merge $r
        $out[-1] | Should -Be 1
        ($out -join "`n") | Should -Match 'review thread\(s\) still open'
        (Get-Content "$r/bin/calls.txt") | Should -Not -Contain 'pr merge --auto --squash'
    }
    It 'merges with squash by default once every thread is resolved' {
        $r = New-MergeRepo @{} $true
        (Invoke-Merge $r)[-1] | Should -Be 0
        (Get-Content "$r/bin/calls.txt") | Should -Contain 'pr merge --auto --squash'
    }
    It 'uses the repo''s mergeMethod' {
        $r = New-MergeRepo @{ mergeMethod = 'merge' } $true
        (Invoke-Merge $r)[-1] | Should -Be 0
        (Get-Content "$r/bin/calls.txt") | Should -Contain 'pr merge --auto --merge'
    }
    It 'stops waiting for a review once the wait has passed since the last push' {
        $r = New-MergeRepo @{} $true $false
        (Invoke-Merge $r 1)[-1] | Should -Be 0
        (Get-Content "$r/bin/calls.txt") | Should -Contain 'pr merge --auto --squash'
    }
}
