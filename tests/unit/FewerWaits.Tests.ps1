# The operator is asked less often, work carries on while they decide, and what waits on them is listed.
BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    $repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $script:scripts = Join-Path $repo 'extensions/workflow-gates/scripts'
    Import-Module (Join-Path $repo 'extensions/workflow-gates/workflow/Workflow.psm1') -Force
    $script:made = [Collections.Generic.List[string]]::new()
    # Item 7 in Building with an approved spec, in a git repo with a file board and the module the guard reads.
    function New-WaitRepo {
        $r = Join-Path ([IO.Path]::GetTempPath()) "fw-$([guid]::NewGuid().ToString('N').Substring(0,8))"; $script:made.Add($r)
        git init -q -b main $r; git -C $r config user.email t@t; git -C $r config user.name t
        New-Item -ItemType Directory -Force "$r/.specify/memory", "$r/.specify/items", "$r/.specify/reviews", "$r/.specify/extensions/workflow-gates/workflow", "$r/specs/7-x", "$r/.t", "$r/src" | Out-Null
        Copy-Item (Join-Path $repo 'extensions/workflow-gates/workflow/*') "$r/.specify/extensions/workflow-gates/workflow/"
        $cfg = Get-Content (Join-Path $repo 'extensions/workflow-gates/workflow/workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
        $cfg.board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }; $cfg.productPaths = @('src/')
        $cfg | ConvertTo-Json -Depth 20 | Set-Content "$r/.specify/memory/workflow.json"
        @{ items = @(@{ id = 7; title = 'x'; type = 'Product Backlog Item'; state = 'Building'; tags = @(); createdAt = '2026-11-01T00:00:00Z'; body = ''; comments = @(); pr = $null }) } | ConvertTo-Json -Depth 9 | Set-Content "$r/board.json"
        '{"number":7}' | Set-Content "$r/.specify/items/current.json"
        "# #7 x`n`n## Permanent names`n`nNone`n`n## Vertical slice`n`n### Step 1: can do x`n- Shows: page x`n- Screen: page x`n- API: GET /x`n- MCP: list_x`n- Data: not needed: reads only`n" | Set-Content "$r/specs/7-x/item.md"
        $script:spec = "---`npaths: src/a/**`n---`n# x`n`n$((1..20 | ForEach-Object { "Line $_ of the spec." }) -join "`n")`n`n## Permanent names`n`nNone`n`n## Assumptions`n`nNone`n"
        $script:spec | Set-Content "$r/specs/7-x/spec.md"
        git -C $r add -A; git -C $r commit -q -m approved
        $h = Get-TextHash "$r/specs/7-x/spec.md"
        Set-StoredSpecPresented $r 7 'specs/7-x/spec.md' $h
        Set-StoredSpecApproval $r 7 'build it as shown' 'specs/7-x/spec.md' $h
        $r
    }
    function Invoke-In($r, $name, [string[]]$ScriptArgs) {
        $env:NKDA_TRANSCRIPT_DIR = "$r/.t"; Push-Location $r
        try { $o = & pwsh -NoProfile -File (Join-Path $script:scripts $name) @ScriptArgs 2>&1; @{ out = (($o -join "`n") -replace '\s+', ' '); code = $LASTEXITCODE } } finally { Pop-Location; Remove-Item env:NKDA_TRANSCRIPT_DIR }
    }
    function Say($r, [string]$Text) { @{ type = 'user'; message = @{ role = 'user'; content = $Text } } | ConvertTo-Json -Compress | Add-Content "$r/.t/s.jsonl" }
    function Edit-Spec($r, $From, $To) { $f = "$r/specs/7-x/spec.md"; (Get-Content $f -Raw).Replace($From, $To) | Set-Content $f -NoNewline }
    function Review($r, $Verdict) { "Spec sha256: $(Get-TextHash "$r/specs/7-x/spec.md")`nVerdict: $Verdict`n" | Set-Content "$r/.specify/reviews/spec-change.md" }
    function Problem($r) { Get-SpecApprovalProblem ((Get-Content "$r/specs/7-x/item.md" -Raw) -replace "`r`n", "`n") $r 7 }
    function Invoke-Edit($r, $file) { $o = @{ tool_name = 'Edit'; tool_input = @{ file_path = (Join-Path $r $file) } } | ConvertTo-Json -Compress | pwsh -NoProfile -File (Join-Path $script:scripts 'guard.ps1') 2>&1; @{ code = $LASTEXITCODE; out = "$o" } }
}
AfterAll { foreach ($d in $script:made) { Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue } }

Describe 'a spec change that alters nothing for people needs no approval' {
    It 'records a large change, and a change of paths, only once a reviewer has read that version' {
        $r = New-WaitRepo
        Edit-Spec $r 'src/a/**' 'src/a/**, src/b/**'
        foreach ($i in 1..15) { Edit-Spec $r "Line $i of" "Rewritten line $i of" }
        (Invoke-In $r 'spec-fix.ps1' @('-Reason', 'paths settled')).out | Should -Match 'not a small fix'
        (Invoke-In $r 'spec-fix.ps1' @('-Reason', 'paths settled', '-Reviewed')).out | Should -Match 'no review of the change'
        Review $r 'ask the operator'
        (Invoke-In $r 'spec-fix.ps1' @('-Reason', 'paths settled', '-Reviewed')).out | Should -Match 'ask the operator'
        Review $r 'nothing for people'
        $o = Invoke-In $r 'spec-fix.ps1' @('-Reason', 'paths settled', '-Reviewed'); $o.code | Should -Be 0 -Because $o.out
        Problem $r | Should -BeNullOrEmpty
        Edit-Spec $r 'Rewritten line 2' 'Changed line 2'
        (Invoke-In $r 'spec-fix.ps1' @('-Reason', 'paths settled', '-Reviewed')).out | Should -Match 'another version'
        Problem $r | Should -Match 'changed after'
    }
    It 'never records a changed permanent name that way' {
        $r = New-WaitRepo
        Edit-Spec $r "## Permanent names`n`nNone" "## Permanent names`n`n- NewName"
        Review $r 'nothing for people'
        $o = Invoke-In $r 'spec-fix.ps1' @('-Reason', 'a new name', '-Reviewed'); $o.code | Should -Be 1; $o.out | Should -Match 'permanent names'
    }
}

Describe 'an answer is the approval of the change it leads to' {
    It 'binds his answer to the reviewed version, and refuses without the review' {
        $r = New-WaitRepo; Say $r 'Hosts count towards the limit like everyone else'
        Edit-Spec $r 'Line 3 of the spec.' 'A host counts towards the limit.'
        $a = @('-Answer', '-Words', 'Hosts count towards the limit like everyone else')
        (Invoke-In $r 'spec-agreed.ps1' $a).out | Should -Match 'no review of the change'
        Review $r 'nothing for people'
        (Invoke-In $r 'spec-agreed.ps1' $a).code | Should -Be 1
        Review $r 'only what was answered'
        $o = Invoke-In $r 'spec-agreed.ps1' $a; $o.code | Should -Be 0 -Because $o.out
        Problem $r | Should -BeNullOrEmpty
        (Get-StoredSpec $r 7).approval['words'] | Should -Be 'Hosts count towards the limit like everyone else'
    }
    It 'refuses words he never typed, a bare yes from earlier, and a spec he has not approved once' {
        $r = New-WaitRepo; Say $r 'yes'; Say $r 'what is left to do'
        Edit-Spec $r 'Line 3 of' 'Changed line 3 of'; Review $r 'only what was answered'
        (Invoke-In $r 'spec-agreed.ps1' @('-Answer', '-Words', 'reserves come first')).code | Should -Be 1
        (Invoke-In $r 'spec-agreed.ps1' @('-Answer', '-Words', 'yes')).code | Should -Be 1
        Set-StoredItemValue $r 7 'approvals' $null
        (Invoke-In $r 'spec-agreed.ps1' @('-Answer', '-Words', 'what is left to do')).out | Should -Match 'no approved spec'
    }
}

Describe 'work carries on while a spec revision waits' {
    It 'holds only the product code named, for the tag and for the wait on the operator' {
        $r = New-WaitRepo
        (Invoke-In $r 'set-blocked.ps1' @('-Id', '7', '-Why', 'spec-reconcile-required', '-Holds', 'src/Seating/**,src/one.cs')).out | Should -Match 'the rest of the work carries on'
        $o = Invoke-Edit $r 'src/Seating/deep/x.cs'; $o.code | Should -Be 2; $o.out | Should -Match 'spec-reconcile-required'
        (Invoke-Edit $r 'src/one.cs').code | Should -Be 2
        (Invoke-Edit $r 'src/Other/x.cs').code | Should -Be 0
        (Invoke-In $r 'wait.ps1' @('-Id', '7', '-On', 'operator', '-What', 'the revised spec')).code | Should -Be 0
        (Invoke-Edit $r 'src/Other/x.cs').code | Should -Be 0
        (Invoke-In $r 'set-blocked.ps1' @('-Id', '7', '-Why', 'spec-reconcile-required', '-Clear')).code | Should -Be 0
        @((Get-StoredItem $r 7)['holds'] | Where-Object { $_ }).Count | Should -Be 0
    }
    It 'holds all product code when none is named' {
        $r = New-WaitRepo
        Invoke-In $r 'set-blocked.ps1' @('-Id', '7', '-Why', 'spec-reconcile-required', '-Holds', 'src/one.cs') | Out-Null
        Invoke-In $r 'set-blocked.ps1' @('-Id', '7', '-Why', 'spec-reconcile-required') | Out-Null
        (Invoke-Edit $r 'src/Other/x.cs').code | Should -Be 2
    }
}

Describe 'what waits on the operator, and what they have approved, can be read from any session' {
    BeforeAll {
        $script:q = New-WaitRepo
        Invoke-In $script:q 'wait.ps1' @('-Id', '7', '-On', 'operator', '-What', 'the revised spec') | Out-Null
        & (Get-Module Workflow) { param($r) $script:StoreRoot = $r; $s = Read-BoardState
            $s['designs'] = @{ '3' = @{ item = '7'; what = 'the reserves row'; state = 'In review'; moves = @(@{ to = 'In review'; at = '2026-12-01T00:00:00Z' }) }
                '4' = @{ item = '7'; what = 'the club link'; state = 'Handed off'; moves = @(@{ to = 'Handed off'; at = '2026-12-01T00:00:00Z' }); approval = @{ words = 'I like that one'; at = '2026-12-02T00:00:00Z' } } }
            Write-BoardState $s } $script:q
    }
    It 'lists each wait, longest first, in the manager''s attention list' {
        $c = Get-WorkflowConfig -Root $script:q
        $w = @(Get-OperatorWaits $c (Get-BoardAdapter $c $script:q) $script:q)
        $w.Count | Should -Be 2; $w[0].from | Should -Be 'designer'; $w[1].what | Should -Be 'the revised spec'; $w[1].holds | Should -Be '#7'
        Format-AttentionList @{ at = 'now'; attention = @(); waitingOnOperator = $w } | Should -Match 'designer: approval of design request 3: the reserves row \(holds #7\)'
        Format-AttentionList @{ at = 'now'; attention = @(); waitingOnOperator = @() } | Should -Match 'Nothing is waiting on you'
    }
    It 'approvals.ps1 finds an approval by item and by text' {
        $o = (Invoke-In $script:q 'approvals.ps1' @('-Item', '7')).out
        $o | Should -Match "Spec \(specs/7-x/spec\.md\) - 'build it as shown'"; $o | Should -Match "design request 4, now Handed off: the club link - 'I like that one'"
        (Invoke-In $script:q 'approvals.ps1' @('-Find', 'CLUB LINK')).out | Should -Not -Match 'build it as shown'
        (Invoke-In $script:q 'approvals.ps1' @('-Find', 'reserves row')).out | Should -Be 'no recorded approval matches'
    }
}

Describe 'a requirement that uses say, pick or answer is not a choice put to the operator' {
    It 'passes: <t>' -ForEach @(@{ t = 'Before the list it MUST say how to change your own: on BoardGameGeek; someone with no name is told to add it, and someone with no account to create one or sign in.' }, @{ t = 'A member can pick one game or two.' }) {
        Get-GateTextProblem $t | Should -BeNullOrEmpty
    }
    It 'refuses: <t>' -ForEach @(@{ t = 'To go on, say yes or no.' }, @{ t = 'Choose the sheet or the list.' }, @{ t = '- Pick the first or the second.' }, @{ t = 'Please answer with the first or the second.' }) {
        Get-GateTextProblem $t | Should -Match 'list of choices'
    }
}
