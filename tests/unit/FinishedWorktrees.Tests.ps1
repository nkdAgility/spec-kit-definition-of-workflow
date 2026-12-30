# A finished item's worktree and local branch are deleted, no worker starts while one exists, and none is used again.
BeforeAll {
    $repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    Import-Module (Join-Path $repo 'extensions/workflow-gates/workflow/Workflow.psm1') -Force
    $script:scripts = Join-Path $repo 'extensions/workflow-gates/scripts'
    $script:oldPath = $env:PATH; $bin = Join-Path $TestDrive 'bin'; New-GhShim $bin; "'[]'" | Set-Content "$bin/ghstub.ps1"; $env:PATH = Join-BinPath $bin
    function Item($id, $state) { @{ id = $id; title = "item $id"; type = 'Product Backlog Item'; state = $state; tags = @(); createdAt = '2026-11-01T00:00:00Z'; body = ''; comments = @(); pr = $null } }
    function Invoke-Git { git -c user.name=t -c user.email=t@t @args 2>$null }
    # The main checkout, and one worktree per item, each with the item's untracked records.
    function New-Trees([object[]]$Items) {
        $base = Join-Path ([IO.Path]::GetTempPath()) "fw-$([guid]::NewGuid().ToString('N').Substring(0, 8))"; $m = "$base/main"
        git init -q --bare -b main "$base/origin.git"; git init -q -b main $m; git -C $m remote add origin "$base/origin.git"
        New-Item -ItemType Directory -Force "$m/.specify/memory", "$m/.specify/adopt", "$m/docs/specs" | Out-Null
        $cfg = Get-Content (Join-Path $repo 'extensions/workflow-gates/workflow/workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
        $cfg.board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }; $cfg | ConvertTo-Json -Depth 10 | Set-Content "$m/.specify/memory/workflow.json"
        @{ items = @($Items) } | ConvertTo-Json -Depth 10 | Set-Content "$m/board.json"
        'x' | Set-Content "$m/.specify/adopt/docs-plan.md"; 'x' | Set-Content "$m/docs/specs/systems.md"; 'one' | Set-Content "$m/a.cs"
        Invoke-Git -C $m add -A; Invoke-Git -C $m commit -q -m init; git -C $m push -q origin main 2>$null; git -C $m fetch -q origin
        foreach ($i in $Items) {
            $w = "$base/w$($i.id)"; git -C $m worktree add -q -b "topic/$($i.id)-x" $w 2>$null
            New-Item -ItemType Directory -Force "$w/.specify/items", "$w/specs/$($i.id)-x" | Out-Null
            "{""number"":$($i.id)}" | Set-Content "$w/.specify/items/current.json"; 'spec' | Set-Content "$w/specs/$($i.id)-x/spec.md"
        }
        $m
    }
    function Get-Ctx($m) { $c = Get-WorkflowConfig -Root $m; @{ c = $c; a = (Get-BoardAdapter $c $m) } }
    function Invoke-Guard($call) { $o = $call | ConvertTo-Json -Compress -Depth 5 | pwsh -NoProfile -File "$script:scripts/guard.ps1" 2>&1; @{ code = $LASTEXITCODE; out = ($o -join ' ') -replace '\s+', ' ' } }
}
AfterAll { $env:PATH = $script:oldPath }

Describe 'a finished item''s worktree and local branch are deleted' {
    It 'deletes those of a Closed and a Removed item, keeps their records, and leaves an open item''s alone' {
        $m = New-Trees @((Item 1 'Closed'), (Item 2 'Removed'), (Item 3 'Building')); $b = Split-Path $m; $x = Get-Ctx $m
        $r = Remove-FinishedWorktrees $x.c $x.a $m
        @($r.held).Count | Should -Be 0 -Because ($r | ConvertTo-Json -Depth 4); @($r.deleted).Count | Should -Be 2
        "$b/w1", "$b/w2", "$b/w1-finished" | ForEach-Object { Test-Path $_ | Should -BeFalse }; Test-Path "$b/w3" | Should -BeTrue
        @(git -C $m branch --format='%(refname:short)') | Should -Be @('main', 'topic/3-x')
        Get-Content "$m/.specify/manager/finished/1/specs/1-x/spec.md" | Should -Be 'spec'
    }
    It 'keeps one that holds code not on main, and says what: <what>' -ForEach @(
        @{ what = 'a new file'; do = { param($w) 'n' | Set-Content "$w/new.cs" }; why = 'uncommitted changes: new\.cs' }
        @{ what = 'a changed file'; do = { param($w) 'n' | Set-Content "$w/a.cs" }; why = 'uncommitted changes: a\.cs' }
        @{ what = 'a commit'; do = { param($w) 'n' | Set-Content "$w/a.cs"; Invoke-Git -C $w commit -qam n }; why = '1 commit\(s\) not on main' }
    ) {
        $m = New-Trees @(Item 1 'Closed'); $b = Split-Path $m; & $do "$b/w1"; $x = Get-Ctx $m
        $r = Remove-FinishedWorktrees $x.c $x.a $m
        @($r.held).Count | Should -Be 1; $r.held[0].why | Should -Match $why; $r.held[0].ask | Should -BeTrue; Test-Path "$b/w1/.specify/items/current.json" | Should -BeTrue
    }
    It 'deletes one whose commits were squashed into main' {
        $m = New-Trees @(Item 1 'Closed'); $b = Split-Path $m
        'two' | Set-Content "$b/w1/a.cs"; Invoke-Git -C "$b/w1" commit -qam n; 'two' | Set-Content "$m/a.cs"; Invoke-Git -C $m commit -qam squash; git -C $m push -q origin main 2>$null
        $x = Get-Ctx $m; @((Remove-FinishedWorktrees $x.c $x.a $m).deleted).Count | Should -Be 1; Test-Path "$b/w1" | Should -BeFalse
    }
    It 'leaves one whole while something still runs in it' -Skip:(-not $IsWindows) {
        $m = New-Trees @(Item 1 'Closed'); $b = Split-Path $m; $p = Start-Process pwsh -ArgumentList '-NoProfile', '-Command', 'Start-Sleep 60' -WorkingDirectory "$b/w1" -PassThru -WindowStyle Hidden
        try { Start-Sleep 2; $x = Get-Ctx $m; $r = Remove-FinishedWorktrees $x.c $x.a $m; $r.held[0].why | Should -Match 'still in use'; $r.held[0].ask | Should -BeFalse; Test-Path "$b/w1/specs/1-x/spec.md" | Should -BeTrue }
        finally { Stop-Process -Id $p.Id -Force }
    }
    It 'keeps the worktree of a finished item while board state gives it to an open one too' {
        $m = New-Trees @((Item 1 'Closed'), (Item 3 'Building')); $b = Split-Path $m
        InModuleScope Workflow -Parameters @{ m = $m; w = "$b/w1" } { param($m, $w) Set-StoredItemValue $m 3 'worktree' $w }
        $x = Get-Ctx $m; @(Get-FinishedWorktrees $x.c $x.a $m).Count | Should -Be 0
    }
}
Describe 'no worker starts while a finished item''s worktree exists' {
    It 'the pass lists no start while one is held, tells the operator, and lists it once it is gone' {
        $m = New-Trees @((Item 1 'Closed'), (Item 3 'Refining')); $b = Split-Path $m; git -C $m worktree remove --force "$b/w3"; 'n' | Set-Content "$b/w1/new.cs"
        $o = pwsh -NoProfile -File "$script:scripts/manager.ps1" -Root $m 2>$null | Out-String | ConvertFrom-Json
        @($o.actions | Where-Object action -eq 'start-wkr').Count | Should -Be 0; Get-Content "$m/.specify/manager/attention.md" -Raw | Should -Match '#1 is finished and its worktree holds code that is not on main'
        Remove-Item "$b/w1/new.cs"
        $o = pwsh -NoProfile -File "$script:scripts/manager.ps1" -Root $m 2>$null | Out-String | ConvertFrom-Json
        @($o.finishedWorktrees.deleted).Count | Should -Be 1; @($o.actions | Where-Object action -eq 'start-wkr').id | Should -Be 3
    }
    It 'the guard refuses to start one, and lets any other chat start' {
        $m = New-Trees @((Item 1 'Closed')); $c = @{ tool_name = 'mcp__ccd_session__start_session'; cwd = $m; tool_input = @{ prompt = 'wkr #3 (WKR-3)' } }
        $o = Invoke-Guard $c; $o.code | Should -Be 2; $o.out | Should -Match 'no worker starts while a finished item''s worktree still exists: .*w1 \(#1, Closed\)'
        (Invoke-Guard @{ tool_name = 'mcp__ccd_session__start_session'; cwd = $m; tool_input = @{ prompt = 'look at the logs' } }).code | Should -Be 0
        git -C $m worktree remove --force "$(Split-Path $m)/w1"; (Invoke-Guard $c).code | Should -Be 0
    }
}
Describe 'a worktree is never used for another item' {
    BeforeAll { function Edit-In($w, $sid) { @{ tool_name = 'Write'; cwd = $w; session_id = $sid; tool_input = @{ file_path = "$w/specs/note.md"; content = 'x' } } } }
    It 'refuses a new worker''s edits, commits and pushes in a finished item''s worktree, not a read' {
        $m = New-Trees @((Item 1 'Closed'), (Item 3 'Building')); $w = "$(Split-Path $m)/w1"
        $o = Invoke-Guard (Edit-In $w 'new'); $o.code | Should -Be 2; $o.out | Should -Match 'never used for another item, and this one was used for #1 \(Closed\)'
        (Invoke-Guard @{ tool_name = 'PowerShell'; cwd = $w; session_id = 'new'; tool_input = @{ command = 'git commit -m x' } }).out | Should -Match 'never used for another item'
        (Invoke-Guard @{ tool_name = 'PowerShell'; cwd = $w; session_id = 'new'; tool_input = @{ command = 'git status' } }).code | Should -Be 0
        # Taking the worktree over by naming the new item does not hide the old one's records.
        '{"number":3}' | Set-Content "$w/.specify/items/current.json"; (Invoke-Guard (Edit-In $w 'new')).out | Should -Match 'used for #1 \(Closed\)'
    }
    It 'lets an item''s own worker work, and the chat that finished it' {
        $m = New-Trees @((Item 1 'Closed'), (Item 3 'Building')); $b = Split-Path $m
        (Invoke-Guard (Edit-In "$b/w3" 'a')).out | Should -Not -Match 'never used for another item'
        '{"number":1,"session":"mine"}' | Set-Content "$b/w1/.specify/items/worker.json"; (Invoke-Guard (Edit-In "$b/w1" 'mine')).out | Should -Not -Match 'never used for another item'
    }
}

Describe 'the states of many items are read at once' {
    BeforeAll {
        $script:ad = New-GitHubBoardAdapter -Repo 'o/r' -States @('Building', 'Closed') -StateField 'S' -DoneState 'Closed' -EntryState 'Proposed'
        # gh answers with this, notes that it was asked, and fails, as it does when one number has no item.
        function Set-Answer([string]$Json) { "Add-Content '$TestDrive/asked' 1`n'$Json'`nexit 1" | Set-Content "$bin/ghstub.ps1"; Remove-Item "$TestDrive/asked" -ErrorAction Ignore }
    }
    AfterAll { "'[]'" | Set-Content "$bin/ghstub.ps1" }
    It 'in one request, with each parent, whether or not a number has an item' {
        Set-Answer '{"data":{"repository":{"i1":{"number":1,"title":"a","state":"OPEN","parent":{"number":7},"status":null,"issueFieldValues":{"nodes":[{},{"name":"Building","field":{"name":"S"}}]}},"i2":{"number":2,"title":"b","state":"CLOSED","parent":null,"status":null,"issueFieldValues":{"nodes":[]}},"i3":{},"i4":null}},"errors":[{"type":"NOT_FOUND","message":"none"}]}'
        $s = & $ad.GetStates @('1', '2', '3', '4', '0')
        @(Get-Content "$TestDrive/asked").Count | Should -Be 1; $s.Count | Should -Be 2; $s['1'].state | Should -Be 'Building'; $s['1'].parent | Should -Be 7; $s['2'].state | Should -Be 'Closed'
    }
    It 'and an answer that cannot be read is never taken for no items' -ForEach @(@{ a = ''; why = 'could not be read' }, @{ a = '{"data":{"repository":{"i1":null}},"errors":[{"type":"RATE_LIMITED","message":"slow down"}]}'; why = 'slow down' }) {
        Set-Answer $a; { & $ad.GetStates @('1') } | Should -Throw "*board read failed*$why*"
    }
}
