BeforeAll {
    $repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $script:scripts = Join-Path $repo 'extensions/workflow-gates/scripts'
    $script:defaultCfg = Join-Path $repo 'extensions/workflow-gates/workflow/workflow.default.json'
    function New-Repo([object[]]$Items) {
        $root = Join-Path ([IO.Path]::GetTempPath()) "wr-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        git init -q -b main $root
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/memory') | Out-Null
        $cfg = Get-Content $script:defaultCfg -Raw | ConvertFrom-Json -AsHashtable
        $cfg.board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }
        $cfg | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $root '.specify/memory/workflow.json')
        @{ items = @($Items) } | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $root 'board.json')
        git -C $root -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
        $root
    }
    function Item($id, $state) { @{ id = $id; title = "item $id"; type = 'Bug'; state = $state; tags = @(); createdAt = '2026-11-01T00:00:00Z'; body = ''; comments = @(); pr = $null } }
    function Set-Record($root, $id, $text) { $d = Join-Path $root "specs/$id-x"; New-Item -ItemType Directory -Force $d | Out-Null; Set-Content (Join-Path $d 'item.md') $text }
    function Invoke-Script($root, $name, [string[]]$ScriptArgs) { Push-Location $root; try { $o = & pwsh -NoProfile -File (Join-Path $script:scripts $name) @ScriptArgs 2>&1; @{ out = ($o -join "`n"); code = $LASTEXITCODE } } finally { Pop-Location } }
    function Set-Said([string]$Words) {
        $d = Join-Path ([IO.Path]::GetTempPath()) "tr-$([guid]::NewGuid().ToString('N').Substring(0,8))"; New-Item -ItemType Directory $d | Out-Null
        (@{ type = 'user'; timestamp = (Get-Date).ToUniversalTime().ToString('o'); message = @{ role = 'user'; content = $Words } } | ConvertTo-Json -Compress -Depth 6) | Set-Content (Join-Path $d 's.jsonl')
        $env:NKDA_TRANSCRIPT_DIR = $d
    }
}

Describe 'wf-present.ps1 and wf-record.ps1 bind a gate verdict to what was shown' {
    AfterEach { Remove-Item env:NKDA_TRANSCRIPT_DIR -ErrorAction SilentlyContinue }
    It 'records a verdict on the names that were presented' {
        $r = New-Repo @((Item 5 'Building'))
        Set-Record $r 5 "# WKR-5`n`n## Permanent names`n`n- ExportNameLimit`n"
        (Invoke-Script $r 'wf-present.ps1' @('-Id', '5', '-What', 'names')).code | Should -Be 0
        Set-Said 'approve #5'
        $o = Invoke-Script $r 'wf-record.ps1' @('-Id', '5', '-Gate', 'names', '-Verdict', 'approve')
        $o.code | Should -Be 0
        $o.out | Should -Match 'names approve, bound to sha256'
    }
    It 'refuses a verdict when the shown file changed after it was presented' {
        $r = New-Repo @((Item 6 'Building'))
        Set-Record $r 6 "# WKR-6`n`n## Permanent names`n`n- A`n"
        (Invoke-Script $r 'wf-present.ps1' @('-Id', '6', '-What', 'names')).code | Should -Be 0
        Add-Content (Join-Path $r '.specify/gates/6-names.md') '- B'
        $o = Invoke-Script $r 'wf-record.ps1' @('-Id', '6', '-Gate', 'names', '-Verdict', 'approve')
        $o.code | Should -Not -Be 0
        $o.out | Should -Match 'changed after it was presented'
    }
    It 'refuses a verdict the operator did not give in his own words' {
        $r = New-Repo @((Item 13 'Building'))
        Set-Record $r 13 "# WKR-13`n`n## Permanent names`n`n- A`n"
        (Invoke-Script $r 'wf-present.ps1' @('-Id', '13', '-What', 'names')).code | Should -Be 0
        Set-Said 'something else'
        $o = Invoke-Script $r 'wf-record.ps1' @('-Id', '13', '-Gate', 'names', '-Verdict', 'approve')
        $o.code | Should -Not -Be 0
        $o.out | Should -Match "has not said 'approve #13'"
    }
    It 'refuses a verdict when the item record changed after it was presented' {
        $r = New-Repo @((Item 14 'Building'))
        Set-Record $r 14 "# WKR-14`n`n## Permanent names`n`n- A`n"
        (Invoke-Script $r 'wf-present.ps1' @('-Id', '14', '-What', 'names')).code | Should -Be 0
        Add-Content (Join-Path $r 'specs/14-x/item.md') '- C'
        Set-Said 'approve #14'
        (Invoke-Script $r 'wf-record.ps1' @('-Id', '14', '-Gate', 'names', '-Verdict', 'approve')).out | Should -Match 'item record changed'
    }
    It 'refuses a verdict when nothing was presented' {
        $r = New-Repo @((Item 7 'Building'))
        $o = Invoke-Script $r 'wf-record.ps1' @('-Id', '7', '-Gate', 'accept', '-Verdict', 'accept')
        $o.code | Should -Not -Be 0
        $o.out | Should -Match 'no presented result'
    }
}

Describe 'a gate verdict counts as the operator approval only while bound to what was shown' {
    It 'counts an accepted result, and stops counting once the shown file changes' {
        $r = New-Repo @((Item 12 'Accepting'))
        Set-Record $r 12 "# WKR-12`n`nCause: c`nFix: f`n"
        Push-Location $r
        try {
            & pwsh -NoProfile -File (Join-Path $script:scripts 'wf-present.ps1') -Id 12 -What result -PullRequest '#1 test' 2>&1 | Out-Null
            Set-Said 'accept #12'
            & pwsh -NoProfile -File (Join-Path $script:scripts 'wf-record.ps1') -Id 12 -Gate accept -Verdict accept 2>&1 | Out-Null
            Import-Module (Join-Path $script:scripts '../workflow/Workflow.psm1') -Force
            Test-GateVerdict $r 12 'Result' | Should -BeTrue
            Add-Content (Join-Path $r '.specify/gates/12-result.md') 'changed'
            Test-GateVerdict $r 12 'Result' | Should -BeFalse
        } finally { Pop-Location }
    }
}

Describe 'wf-check.ps1 reports checks as JSON for the workflow engine' {
    It 'lists missing record sections and exits 0 without -Strict' {
        $r = New-Repo @((Item 8 'Building'))
        Set-Record $r 8 "# WKR-8`n"
        $o = Invoke-Script $r 'wf-check.ps1' @('-Id', '8', '-Check', 'repro')
        $o.code | Should -Be 0
        $j = ($o.out -split "`n" | Where-Object { $_ -match '^\{' } | Select-Object -Last 1) | ConvertFrom-Json
        $j.ok | Should -BeFalse
        $j.failures | Should -Match "no 'Cause:' line"
    }
    It 'exits 1 on a failure with -Strict' {
        $r = New-Repo @((Item 9 'Building'))
        Set-Record $r 9 "# WKR-9`n"
        (Invoke-Script $r 'wf-check.ps1' @('-Id', '9', '-Check', 'repro', '-Strict')).code | Should -Be 1
    }
    It 'reads the permanent names, and None as no names' {
        $r = New-Repo @((Item 10 'Building'))
        Set-Record $r 10 "# WKR-10`n`n## Permanent names`n`n- None`n"
        $j = ((Invoke-Script $r 'wf-check.ps1' @('-Id', '10', '-Check', 'repro')).out -split "`n" | Where-Object { $_ -match '^\{' } | Select-Object -Last 1) | ConvertFrom-Json
        @($j.permanentNames).Count | Should -Be 0
    }
}

Describe 'wait.ps1 records the worker''s own run and survives an unreadable board' {
    BeforeEach { Remove-Item env:NKDA_TRANSCRIPT_DIR -ErrorAction SilentlyContinue }
    It 'records a wait on self (#200)' {
        $r = New-Repo @((Item 15 'Building'))
        $o = Invoke-Script $r 'wait.ps1' @('-Id', '15', '-On', 'self', '-What', 'bugfix run')
        $o.code | Should -Be 0
        $o.out | Should -Match 'waiting on its own run: bugfix run'
    }
    It 'records against the last recorded state when the board cannot be read (#252)' {
        $r = New-Repo @((Item 16 'Building'))
        (Invoke-Script $r 'wait.ps1' @('-Id', '16', '-On', 'ci', '-What', 'checks')).code | Should -Be 0
        Set-Content (Join-Path $r 'board.json') '{ not json'
        $o = Invoke-Script $r 'wait.ps1' @('-Id', '16', '-On', 'self', '-What', 'tests')
        $o.code | Should -Be 0
        $o.out | Should -Match 'last recorded state, Building'
    }
}

Describe 'advance.ps1 -From treats a move already made as done (#230)' {
    It 'exits 0 when the item is already past the step''s state, and refuses one behind it' {
        $r = New-Repo @((Item 17 'Building'))
        New-Item -ItemType Directory -Force (Join-Path $r '.specify/items') | Out-Null
        '{"number":17}' | Set-Content (Join-Path $r '.specify/items/current.json')
        $o = Invoke-Script $r 'advance.ps1' @('-From', 'Specifying', '-Reason', 'x')
        $o.code | Should -Be 0
        $o.out | Should -Match 'already past Specifying'
        (Invoke-Script $r 'advance.ps1' @('-From', 'In review', '-Reason', 'x')).code | Should -Be 1
    }
}

Describe 'the end-to-end proof is bound to the head commit (#266)' {
    It 'records a proof on a clean tree, and refuses once the head moves on' {
        $r = New-Repo @((Item 18 'Building'))
        $o = Invoke-Script $r 'record-proof.ps1' @('-Id', '18', '-Summary', 'wicore passed')
        $o.code | Should -Be 0
        Import-Module (Join-Path $script:scripts '../workflow/Workflow.psm1') -Force
        $cfg = @{ e2eProof = 'pwsh -File .specify/memory/proof.ps1' }
        $head = "$(git -C $r rev-parse HEAD)".Trim()
        & (Get-Module Workflow) { param($x) $script:StoreRoot = $x } $r
        Get-E2EProofProblem $cfg 18 $head | Should -BeNullOrEmpty
        Set-Content (Join-Path $r 'notes.md') 'a doc change'; git -C $r add notes.md; git -C $r -c user.name=t -c user.email=t@t commit -q -m docs
        Get-E2EProofProblem $cfg 18 "$(git -C $r rev-parse HEAD)".Trim() $r | Should -BeNullOrEmpty
        New-Item -ItemType Directory -Force (Join-Path $r 'src') | Out-Null; Set-Content (Join-Path $r 'src/a.cs') 'class A {}'; git -C $r add src; git -C $r -c user.name=t -c user.email=t@t commit -q -m code
        Get-E2EProofProblem $cfg 18 "$(git -C $r rev-parse HEAD)".Trim() $r | Should -Match 'code has changed since'
        Get-E2EProofProblem @{} 18 'x' | Should -BeNullOrEmpty
    }
    It 'never records a targeted run as the proof' {
        $r = New-Repo @((Item 20 'Building'))
        $env:NKDA_PROOF_TARGETED = '1'
        try { $o = Invoke-Script $r 'record-proof.ps1' @('-Id', '20', '-Summary', 'one test') } finally { Remove-Item Env:NKDA_PROOF_TARGETED }
        $o.code | Should -Be 0
        Import-Module (Join-Path $script:scripts '../workflow/Workflow.psm1') -Force
        & (Get-Module Workflow) { param($x) $script:StoreRoot = $x } $r
        Get-E2EProofProblem @{ e2eProof = 'x' } 20 "$(git -C $r rev-parse HEAD)".Trim() $r | Should -Match 'no end-to-end proof is recorded'
    }
    It 'refuses to record a proof with uncommitted changes' {
        $r = New-Repo @((Item 19 'Building'))
        git -C $r add -A; git -C $r -c user.name=t -c user.email=t@t commit -q -m files
        Set-Content (Join-Path $r 'board.json') ((Get-Content (Join-Path $r 'board.json') -Raw) + ' ')
        (Invoke-Script $r 'record-proof.ps1' @('-Id', '19', '-Summary', 'x')).code | Should -Be 1
    }
}

Describe 'wf-start.ps1 makes the item current and moves it' {
    It 'writes current.json' {
        $r = New-Repo @((Item 11 'Approved'))
        Invoke-Script $r 'wf-start.ps1' @('-Id', '11', '-To', 'Building') | Out-Null
        (Get-Content (Join-Path $r '.specify/items/current.json') -Raw | ConvertFrom-Json).number | Should -Be 11
    }
}
