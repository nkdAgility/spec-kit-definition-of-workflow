BeforeAll {
    $repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $script:scripts = Join-Path $repo 'extensions/workflow-gates/scripts'
    Import-Module (Join-Path $repo 'extensions/workflow-gates/workflow/Workflow.psm1') -Force
    $script:defaultCfg = Join-Path $repo 'extensions/workflow-gates/workflow/workflow.default.json'
    function Item($id, $state, $created = '2026-11-01T00:00:00Z') { @{ id = $id; title = "item $id"; type = 'Product Backlog Item'; state = $state; tags = @(); createdAt = $created; body = ''; comments = @(); pr = $null } }
    # A git repo holding a file board and the workflow config, so scripts and hooks find the main checkout.
    function New-Repo([object[]]$Items) {
        $root = Join-Path ([IO.Path]::GetTempPath()) "sf-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        git init -q -b main $root
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/memory') | Out-Null
        $cfg = Get-Content $script:defaultCfg -Raw | ConvertFrom-Json -AsHashtable
        $cfg.board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }
        $cfg | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $root '.specify/memory/workflow.json')
        @{ items = @($Items) } | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $root 'board.json')
        git -C $root -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
        $root
    }
    function Ctx($root) { $c = Get-WorkflowConfig -Root $root; @{ cfg = $c; ad = (Get-BoardAdapter $c $root); root = $root } }
    function InModule([scriptblock]$Block, $root, [object[]]$More = @()) {
        $m = Get-Module Workflow
        & $m { param($r) $script:StoreRoot = $r } $root
        & ($m.NewBoundScriptBlock($Block)) @More
    }
    function Invoke-Script($root, $name, [string[]]$ScriptArgs) { Push-Location $root; try { $o = & pwsh -NoProfile -File (Join-Path $script:scripts $name) @ScriptArgs 2>&1; @{ out = ($o -join "`n"); code = $LASTEXITCODE } } finally { Pop-Location } }
    function Invoke-Stop($cwd, $title, $sid = 's1', [switch]$Active) {
        $tr = Join-Path ([IO.Path]::GetTempPath()) "tr-$([guid]::NewGuid().ToString('N').Substring(0,8)).jsonl"
        if ($title) { (@{ type = 'custom-title'; customTitle = $title } | ConvertTo-Json -Compress) | Set-Content $tr } else { '' | Set-Content $tr }
        $j = @{ cwd = $cwd; transcript_path = $tr; session_id = $sid; stop_hook_active = [bool]$Active } | ConvertTo-Json -Compress
        $err = $j | pwsh -NoProfile -File (Join-Path $script:scripts 'chat-name.ps1') 2>&1
        @{ code = $LASTEXITCODE; err = ($err -join "`n") }
    }
}

Describe 'wait.ps1 records why an item waits (system-fixes A)' {
    It 'records a wait, prints the line to end with, and clears it' {
        $r = New-Repo @((Item 1 'Refining'))
        $o = Invoke-Script $r 'wait.ps1' @('-Id', '1', '-On', 'operator', '-What', 'WP approval')
        $o.code | Should -Be 0
        $o.out | Should -Match 'waiting on the operator: WP approval'
        (InModule { Get-StoredWait 1 } $r)['on'] | Should -Be 'operator'
        (Invoke-Script $r 'wait.ps1' @('-Id', '1', '-Clear')).code | Should -Be 0
        InModule { Get-StoredWait 1 } $r | Should -BeNullOrEmpty
    }
    It 'refuses a wait with no reason or an unknown kind' {
        $r = New-Repo @((Item 1 'Refining'))
        (Invoke-Script $r 'wait.ps1' @('-Id', '1', '-On', 'operator', '-What', ' ')).code | Should -Be 1
        (Invoke-Script $r 'wait.ps1' @('-Id', '1', '-On', 'someone', '-What', 'x')).code | Should -Be 1
    }
    It 'clears itself once the item has moved on' {
        $x = Ctx (New-Repo @((Item 1 'Refining')))
        InModule { Set-StoredWait 1 'manager' 'a reply' 'Approved' } $x.root
        $w = InModule { param($c, $a, $r) Get-ItemWait $c (& $a.GetItem 1) $a $r } $x.root @($x.cfg, $x.ad, $x.root)
        $w | Should -BeNullOrEmpty
        InModule { Get-StoredWait 1 } $x.root | Should -BeNullOrEmpty
    }
    It 'clears a slot wait once the next state has a free slot, and keeps it while full' {
        $x = Ctx (New-Repo @((Item 1 'Approved'), (Item 2 'Refining'), (Item 3 'Refining')))
        InModule { Set-StoredWait 1 'slot' 'Refining full' 'Approved' } $x.root
        InModule { param($c, $a, $r) Get-ItemWait $c (& $a.GetItem 1) $a $r } $x.root @($x.cfg, $x.ad, $x.root) | Should -Not -BeNullOrEmpty
        & $x.ad.SetState (& $x.ad.GetItem 3) 'Refined'
        InModule { param($c, $a, $r) Get-ItemWait $c (& $a.GetItem 1) $a $r } $x.root @($x.cfg, $x.ad, $x.root) | Should -BeNullOrEmpty
    }
    It 'stops the manager re-reporting a handed-out item with a recorded wait (#273)' {
        $x = Ctx (New-Repo @((Item 1 'Approved')))
        (Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root).pulls.id | Should -Be 1
        @((Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root).actions | Where-Object id -eq 1).Count | Should -Be 1
        InModule { Set-StoredWait 1 'operator' 'WP approval' 'Approved' } $x.root
        @((Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root).actions | Where-Object id -eq 1).Count | Should -Be 0
    }
    It 'clears a wait on another item once that item is closed' {
        $x = Ctx (New-Repo @((Item 1 'Refining'), (Item 2 'Building')))
        InModule { Set-StoredWait 1 'item #2' 'its fix' 'Refining' } $x.root
        InModule { param($c, $a, $r) Get-ItemWait $c (& $a.GetItem 1) $a $r } $x.root @($x.cfg, $x.ad, $x.root) | Should -Not -BeNullOrEmpty
        & $x.ad.SetState (& $x.ad.GetItem 2) 'Closed'
        InModule { param($c, $a, $r) Get-ItemWait $c (& $a.GetItem 1) $a $r } $x.root @($x.cfg, $x.ad, $x.root) | Should -BeNullOrEmpty
    }
}

Describe 'next.ps1 prints the one next step for every state (system-fixes C)' {
    It '<state> gives a <kind>' -ForEach @(
        @{ state = 'Approved'; kind = 'step'; text = 'advance\.ps1.*full.*wait\.ps1 .*-On slot' },
        @{ state = 'Refined'; kind = 'step'; text = 'wait\.ps1 .*-On operator' },
        @{ state = 'Specified'; kind = 'step'; text = 'wait\.ps1 .*-On operator' },
        @{ state = 'Refining'; kind = 'step'; text = 'still needs' },
        @{ state = 'Closed'; kind = 'none'; text = 'nothing to do' }) {
        $r = New-Repo @((Item 1 $state))
        $o = Invoke-Script $r 'next.ps1' @('-Id', '1', '-Json')
        $o.code | Should -Be 0
        $j = $o.out | ConvertFrom-Json
        $j.kind | Should -Be $kind
        $j.text | Should -Match $text
    }
    It 'prints a recorded wait instead of a step, and changes nothing' {
        $r = New-Repo @((Item 1 'Refining'))
        Invoke-Script $r 'wait.ps1' @('-Id', '1', '-On', 'ci', '-What', 'checks on #9') | Out-Null
        $before = Get-Content (Join-Path $r '.specify/manager/board-state.json') -Raw
        $j = (Invoke-Script $r 'next.ps1' @('-Id', '1', '-Json')).out | ConvertFrom-Json
        $j.kind | Should -Be 'wait'
        $j.text | Should -Be 'waiting on ci: checks on #9'
        Get-Content (Join-Path $r '.specify/manager/board-state.json') -Raw | Should -Be $before
    }
}

Describe 'A full state is a wait, never a silent stop (#187)' {
    It 'move-state.ps1 names the wait to record when the next state is full' {
        $r = New-Repo @((Item 1 'Approved'), (Item 2 'Refining'), (Item 3 'Refining'))
        $o = Invoke-Script $r 'move-state.ps1' @('-Id', '1', '-To', 'Refining', '-Reason', 'pulled')
        $o.code | Should -Be 1
        $o.out | Should -Match 'is full'
        $o.out | Should -Match 'wait\.ps1 -Id 1 -On slot -What "Refining full"'
    }
}

Describe 'Questions go through the check before the operator (system-fixes E)' {
    BeforeAll { $q = "## Questions`n`n- Q-1 Which category? open`n" }
    It 'a question on a new item without its Reviewed line goes back to the worker, not the operator' {
        $i = Item 1 'Refining' '2026-12-09T00:00:00Z'
        @(Get-OpenQuestions $q $i | Where-Object { $_.kind -eq 'unreviewed' }).Count | Should -Be 1
        @(Get-OperatorQuestions $q $i).Count | Should -Be 0
    }
    It 'a reviewed question on a new item waits on the operator' {
        $i = Item 1 'Refining' '2026-12-09T00:00:00Z'
        $rq = "## Questions`n`n- Q-1 Which category? open`n  Reviewed: architecture reviewer, 2026-12-09`n"
        @(Get-OpenQuestions $rq $i | Where-Object { $_.kind -eq 'unreviewed' }).Count | Should -Be 0
        @(Get-OperatorQuestions $rq $i).id | Should -Be 'Q-1'
    }
    It 'a question on an item filed before this release counts as reviewed' {
        @(Get-OperatorQuestions $q (Item 1 'Refining' '2026-11-01T00:00:00Z')).id | Should -Be 'Q-1'
    }
    It 'the noOpenQuestions check still fails on an unreviewed question, naming why' {
        $i = Item 1 'Refining' '2026-12-09T00:00:00Z'
        $f = Test-Check -Check @{ type = 'noOpenQuestions'; message = 'open questions' } -Item $i -Evidence $q
        $f.message | Should -Match 'Reviewed:'
    }
}

Describe 'Staffing sees a restarted worker in its new worktree (#188)' {
    It 'finds the worktree whose current.json names the item' {
        $r = New-Repo @((Item 1 'Refining'))
        $wt = Join-Path ([IO.Path]::GetTempPath()) "sfw-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        git -C $r worktree add -q -b agent/x $wt 2>$null
        New-Item -ItemType Directory -Force (Join-Path $wt '.specify/items') | Out-Null
        '{"number":"1"}' | Set-Content (Join-Path $wt '.specify/items/current.json')
        $m = Get-ItemWorktrees $r
        $m['1'] | Should -Be ([IO.Path]::GetFullPath($wt))
        InModule { Set-StoredWkr 1 'WKR-1'; Set-StoredWorktree 1 'C:/gone/old-worktree' } $r
        $row = @(Get-StaffingRows (Get-WorkflowConfig -Root $r) $r @((Item 1 'Refining'))) | Select-Object -First 1
        $row.worktree | Should -Be ([IO.Path]::GetFullPath($wt))
        $row.why | Should -Not -Match 'is gone'
    }
    It 'leaves an item with a recorded wait out of the staffing actions' {
        $x = Ctx (New-Repo @((Item 1 'Refining')))
        @(Get-StaffingActions $x.cfg $x.root $x.ad).Count | Should -Be 1
        InModule { Set-StoredWait 1 'operator' 'WP approval' 'Refining' } $x.root
        @(Get-StaffingActions $x.cfg $x.root $x.ad).Count | Should -Be 0
    }
}

Describe 'The stop hook sends an agent back once, never loops (system-fixes D)' {
    BeforeAll {
        function New-WorkerCheckout {
            $r = New-Repo @((Item 1 'Refining'))
            New-Item -ItemType Directory -Force (Join-Path $r '.specify/items') | Out-Null
            '{"number":"1"}' | Set-Content (Join-Path $r '.specify/items/current.json')
            $r
        }
        $script:good = '[PBI#1][Refining] - sys - topic'
    }
    It 'sends a worker with a next step back once, and lets the same step stop the second time' {
        $r = New-WorkerCheckout
        $a = Invoke-Stop $r $good 'w1'
        $a.code | Should -Be 2
        $a.err | Should -Match 'Your item has a next step and no recorded wait: .*Do it, or record why with wait\.ps1\.'
        (Invoke-Stop $r $good 'w1').code | Should -Be 0
    }
    It 'never sends back a worker whose wait is recorded' {
        $r = New-WorkerCheckout
        Invoke-Script $r 'wait.ps1' @('-Id', '1', '-On', 'operator', '-What', 'WP approval') | Out-Null
        (Invoke-Stop $r $good 'w2').code | Should -Be 0
    }
    It 'lets the stop stand when another stop hook already sent the agent back' {
        $r = New-WorkerCheckout
        (Invoke-Stop $r $good 'w3' -Active).code | Should -Be 0
    }
    It 'still asks for the right chat name first' {
        $r = New-WorkerCheckout
        $a = Invoke-Stop $r '[PBI#1][Approved] - sys - topic' 'w4'
        $a.code | Should -Be 2
        $a.err | Should -Match 'Rename this chat'
    }
    It 'ignores a worker number left by another session in a reused worktree (#3472)' {
        $r = New-Repo @((Item 1 'Refining'), (Item 2 'Closed'))
        New-Item -ItemType Directory -Force (Join-Path $r '.specify/items') | Out-Null
        '{"number":"1"}' | Set-Content (Join-Path $r '.specify/items/current.json')
        '{"number":"2","session":"old"}' | Set-Content (Join-Path $r '.specify/items/worker.json')
        (Invoke-Stop $r $good 'new').err | Should -Not -Match 'Rename this chat'
        (Get-Content (Join-Path $r '.specify/items/worker.json') -Raw | ConvertFrom-Json).number | Should -Be '1'
    }
    It 'never checks a MANAGER session as a worker, even in a worker''s checkout (#194)' {
        $r = New-WorkerCheckout
        $a = Invoke-Stop $r 'MANAGER-ADMP' 'm0'
        $a.err | Should -Not -Match 'Rename this chat'
    }
    It 'sends a manager back once while a WIP slot has no worker, and not for a recorded wait' {
        $r = New-Repo @((Item 1 'Refining'))
        $a = Invoke-Stop $r 'MANAGER-X' 'm1'
        $a.code | Should -Be 2
        $a.err | Should -Match 'start-wkr #1'
        (Invoke-Stop $r 'MANAGER-X' 'm1').code | Should -Be 0
        Invoke-Script $r 'wait.ps1' @('-Id', '1', '-On', 'operator', '-What', 'held') | Out-Null
        (Invoke-Stop $r 'MANAGER-X' 'm2').code | Should -Be 0
    }
    It 'does not run the manager check outside the main checkout' {
        $r = New-Repo @((Item 1 'Refining'))
        $wt = Join-Path ([IO.Path]::GetTempPath()) "sfm-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        git -C $r worktree add -q -b agent/y $wt 2>$null
        (Invoke-Stop $wt 'MANAGER-X' 'm3').code | Should -Be 0
    }
}

Describe 'Rework run for a Bug sent back to Building (#240)' {
    It 'refuses to start a rework run for an item not in Building' {
        $root = New-Repo @((Item 9 'Refining'))
        $r = Invoke-Script $root 'wf-check.ps1' @('-Id', '9', '-Check', 'building', '-Strict')
        $r.code | Should -Be 1
        $r.out | Should -Match 'is in Refining, not Building'
    }
    It 'runs Building to Closed with the same steps as nkda-bug' {
        $wf = Join-Path $PSScriptRoot '../../workflows'
        $tail = { param($p) $t = (Get-Content $p -Raw) -replace "`r`n", "`n"; $t.Substring($t.IndexOf('  # Building: fix until')) -replace '\{\{ inputs\.findings \}\} ', '' }
        (& $tail (Join-Path $wf 'bug-rework/workflow.yml')) | Should -BeExactly (& $tail (Join-Path $wf 'bug/workflow.yml'))
    }
}

Describe 'A spec is presented only once his approval of it can be recorded (#3388)' {
    It 'refuses a Bug spec with no Assumptions and an open question, and passes it once both are closed' {
        $i = Item 9 'Specifying'; $i.type = 'Bug'
        $root = New-Repo @($i)
        $rec = Get-ItemRecordPath $root 9
        New-Item -ItemType Directory -Force (Split-Path $rec) | Out-Null
        $base = "## Vertical slice`n### Step 1: a customer migrates only the listed items`n- Shows: the run log`n`n## Permanent names`nNone`n`n## Cause`nCause: never wired`n`n## Proposed fix`nFix: filter by the IDs`n`n## End-to-end scenarios`nNone: unit-level change`n"
        ($base + "`n## Questions`n- Q-1 which way (for the operator) open`n") | Set-Content $rec
        $r = Invoke-Script $root 'wf-check.ps1' @('-Id', '9', '-Check', 'spec', '-Strict')
        $r.code | Should -Be 1
        $r.out | Should -Match 'no Assumptions section'
        $r.out | Should -Match 'open questions: Q-1'
        ($base + "`n## Assumptions`n- The option is read nowhere. Validated: grep of src`n") | Set-Content $rec
        (Invoke-Script $root 'wf-check.ps1' @('-Id', '9', '-Check', 'spec', '-Strict')).code | Should -Be 0
    }
    It 'checks the spec in nkda-bug before it is presented' {
        $t = (Get-Content (Join-Path $PSScriptRoot '../../workflows/bug/workflow.yml') -Raw) -replace "`r`n", "`n"  # CRLF on a Windows checkout
        $t.IndexOf('-Check spec -Strict') | Should -BeGreaterThan 0
        $t.IndexOf('-Check spec -Strict') | Should -BeLessThan $t.IndexOf('id: present-spec')
    }
}

Describe 'nkda-bug Building works on the approved spec and an actual change (#3388 run 1aa5247b)' {
    It 'puts the assessment where speckit.bug.fix reads it, with clarifications closed, and keeps an earlier fix report' {
        $i = Item 9 'Building'; $i.type = 'Bug'
        $root = New-Repo @($i)
        $rec = Get-ItemRecordPath $root 9
        New-Item -ItemType Directory -Force (Split-Path $rec) | Out-Null
        '# item' | Set-Content $rec
        "## Root Cause Hypothesis`nx [NEEDS CLARIFICATION: which way]" | Set-Content (Join-Path (Split-Path $rec) 'assessment.md')
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/bugs/bug-9') | Out-Null
        'old' | Set-Content (Join-Path $root '.specify/bugs/bug-9/fix.md')
        (Invoke-Script $root 'bug-workspace.ps1' @('-Id', '9', '-For', 'fix')).code | Should -Be 0
        $a = Get-Content (Join-Path $root '.specify/bugs/bug-9/assessment.md') -Raw
        $a | Should -Not -Match 'NEEDS CLARIFICATION'
        Test-Path (Join-Path $root '.specify/bugs/bug-9/fix.md') | Should -BeFalse
        Test-Path (Join-Path $root '.specify/bugs/bug-9/fix-1.md') | Should -BeTrue
    }
    It 'fails the Definition of Done on an empty change' {
        $i = Item 9 'Building'; $i.type = 'Bug'
        $root = New-Repo @($i)
        '{ "build": "pwsh -c exit 0", "test": "pwsh -c exit 0" }' | Set-Content (Join-Path $root '.specify/memory/done-checks.json')
        git -C $root add -A; git -C $root -c user.name=t -c user.email=t@t commit -q -m base
        $r = Invoke-Script $root 'wf-check.ps1' @('-Id', '9', '-Check', 'done', '-Base', 'HEAD')
        ($r.out | ConvertFrom-Json).failures | Should -Match 'no change'
    }
    It 'commits the work but not the workflow''s own files' {
        $root = New-Repo @((Item 9 'Building'))
        New-Item -ItemType Directory -Force (Join-Path $root 'src'), (Join-Path $root '.specify/reviews') | Out-Null
        'code' | Set-Content (Join-Path $root 'src/a.cs'); 'r' | Set-Content (Join-Path $root '.specify/reviews/blind-review.md')
        Push-Location $root; git config user.email t@t; git config user.name t; git add board.json; git commit -q -m base; Pop-Location
        (Invoke-Script $root 'commit-work.ps1' @('-Id', '9', '-What', 'fix')).code | Should -Be 0
        @(git -C $root show --name-only --format= HEAD) | Should -Be @('src/a.cs')
    }
    It 'reads the open findings count when a sentence follows it' {
        $f = Join-Path ([IO.Path]::GetTempPath()) "bf-$([guid]::NewGuid().ToString('N').Substring(0,8)).md"
        "- gap | x | y`n`nOpen findings: 2`n`nThe change is not done." | Set-Content $f
        $r = Invoke-Script ([IO.Path]::GetTempPath()) 'open-findings.ps1' @('-File', $f)
        $r.out | Should -Match 'has 2 open findings'
        "Open findings: 0`n`nAll clear." | Set-Content $f
        (Invoke-Script ([IO.Path]::GetTempPath()) 'open-findings.ps1' @('-File', $f)).code | Should -Be 0
    }
    It 'commits and reviews in the right order in nkda-bug' {
        $t = (Get-Content (Join-Path $PSScriptRoot '../../workflows/bug/workflow.yml') -Raw) -replace "`r`n", "`n"  # CRLF on a Windows checkout
        foreach ($p in @(@('id: fix-workspace', "id: fix`n"), @('id: done', 'id: commit-fix'), @('id: commit-test', 'id: blind-review'), @('id: completion-report', 'id: open-pr'))) { $t.IndexOf($p[0]) | Should -BeLessThan $t.IndexOf($p[1]) }
        $t | Should -Match 'confidence\.md exactly\. Arguments: gate=output'
    }
}

Describe 'Items of a parent move with the parent (childShifts)' {
    It 'refines and specifies a child by inheritance from its parent, and builds it once the parent is in Building' {
        $p = Item 1 'Refining'; $c = Item 2 'Approved'; $c.parent = 1
        $root = New-Repo @($p, $c); $x = Ctx $root
        $x.cfg.childSkips = @('Refining', 'Specifying')
        $r = Test-Move $x.cfg $c 'Refined' $x.ad $root -SkipScripts
        $r.ok | Should -BeFalse
        ($r.failures -join ';') | Should -Match 'not yet Refined'
        & $x.ad.SetState $p 'Refined'
        (Test-Move $x.cfg $c 'Refined' $x.ad $root -SkipScripts).ok | Should -BeTrue
        $c.state = 'Refined'; (Test-Move $x.cfg $c 'Specified' $x.ad $root -SkipScripts).ok | Should -BeFalse
        & $x.ad.SetState $p 'Specified'
        (Test-Move $x.cfg $c 'Specified' $x.ad $root -SkipScripts).ok | Should -BeTrue
        $c.state = 'Specified'; (Test-Move $x.cfg $c 'Building' $x.ad $root -SkipScripts).ok | Should -BeFalse
        & $x.ad.SetState $p 'Building'
        (Test-Move $x.cfg $c 'Building' $x.ad $root -SkipScripts).ok | Should -BeTrue
        # Each child then goes on alone: a sibling's state, or the parent's, does not hold it once it is building.
        $c.state = 'Building'; (Test-Move $x.cfg $c 'In review' $x.ad $root -SkipScripts).failures -join ';' | Should -Not -Match 'parent'
    }
}

Describe 'A parent''s Refined and Specified are inherited by its items' {
    It 'moves every item behind the parent up to its state, and reports what moved' {
        $p = Item 1 'Specifying'; $p.children = @(2, 3)
        $a = Item 2 'Approved'; $a.parent = 1
        $b = Item 3 'Building'; $b.parent = 1
        $root = New-Repo @($p, $a, $b); $x = Ctx $root
        $x.cfg.childSkips = @('Refining', 'Specifying')
        $x.cfg.shifts['Specifying>Specified'] = @{ name = 'T'; checks = @() }
        $r = InModule { param($c, $ad, $rt) Move-WorkItem -Config $c -Id 1 -To 'Specified' -Reason 'spec agreed' -Adapter $ad -Root $rt } $root @($x.cfg, $x.ad, $root)
        $r.ok | Should -BeTrue
        (& $x.ad.GetItem 2).state | Should -Be 'Specified'
        (& $x.ad.GetItem 3).state | Should -Be 'Building'
        @($r.children.moved) | Should -Be @('#2 -> Refined', '#2 -> Specified')
    }
}

Describe 'A nkda-bug run can start where the Bug is' {
    It 'refuses a start state the item is not in, and accepts the one it is in' {
        $root = New-Repo @((Item 7 'Specifying'))
        $r = Invoke-Script $root 'wf-start.ps1' @('-Id', '7', '-From', 'Approved')
        $r.code | Should -Be 1
        $r.out | Should -Match 'is in Specifying, not Approved'
        $r = Invoke-Script $root 'wf-start.ps1' @('-Id', '7', '-From', 'Specifying')
        $r.code | Should -Be 0
        (Get-Content (Join-Path $root '.specify/items/current.json') -Raw | ConvertFrom-Json).number | Should -Be 7
    }
}

Describe 'A question waits only while it is open; an answer is reconciled into the spec (#279)' {
    It 'counts only a question still marked open, whatever an earlier answer line says' {
        @(Get-OpenQuestions "## Questions`n`n- Q-1 Which workspace? answered: use the existing one (Martin, 2026-12-01): keep its id.`n").Count | Should -Be 0
        @(Get-OpenQuestions "## Questions`n`n- Q-1 Which workspace? (for the operator)`n").Count | Should -Be 0
        @(Get-OpenQuestions "## Questions`n`n- Q-1 Which workspace? (for the operator) open`n").Count | Should -Be 1
    }
}

Describe 'A spec is checked before it is presented, for workers too (#3427)' {
    It 'accepts "Validated by <how>:" as a checked assumption' {
        Get-AssumptionProblem "## Assumptions`n- the IDs are ints. Validated by code: Options.cs line 12`n" | Should -BeNullOrEmpty
        Get-AssumptionProblem "## Assumptions`n- the IDs are ints, probably`n" | Should -Not -BeNullOrEmpty
    }
}

Describe 'refine-item moves the item into Refining when it starts (ADMT #3472)' {
    It 'advances from Approved before the refine step' {
        $t = (Get-Content (Join-Path $PSScriptRoot '../../workflows/refine/workflow.yml') -Raw) -replace "`r`n", "`n"
        $t.IndexOf('-From Approved') | Should -BeGreaterThan 0
        $t.IndexOf('-From Approved') | Should -BeLessThan $t.IndexOf('id: refine' + "`n")
    }
}

Describe 'A run may edit the item''s approved paths, and a fix that changes nothing fails (#3388 run b7359d0b)' {
    It 'allows edits to the paths in the item''s record, and only those beyond specs/ and .specify/' {
        $root = New-Repo @((Item 9 'Building'))
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/items') | Out-Null
        '{"number":9}' | Set-Content (Join-Path $root '.specify/items/current.json')
        $rec = Get-ItemRecordPath $root 9; New-Item -ItemType Directory -Force (Split-Path $rec) | Out-Null
        "---`npurpose: fix it`npaths:`n  - src/Proc*.cs`n  - docs/content/**`n---`n# item" | Set-Content $rec
        $r = Invoke-Script $root 'wf-run.ps1' @('-ListAllowed')
        $r.out | Should -Match 'Edit\(src/Proc\*\.cs\)'
        $r.out | Should -Not -Match 'Write\('
        $r.out | Should -Not -Match 'Edit\(src/\*\*\)'
    }
    It 'fails the fix step when nothing changed' {
        $root = New-Repo @((Item 9 'Building'))
        git -C $root add -A; git -C $root -c user.name=t -c user.email=t@t commit -q -m base
        (Invoke-Script $root 'wf-check.ps1' @('-Id', '9', '-Check', 'changed', '-Base', 'HEAD', '-Strict')).code | Should -Be 1
        New-Item -ItemType Directory -Force (Join-Path $root 'src') | Out-Null; 'x' | Set-Content (Join-Path $root 'src/a.cs')
        (Invoke-Script $root 'wf-check.ps1' @('-Id', '9', '-Check', 'changed', '-Base', 'HEAD', '-Strict')).code | Should -Be 0
    }
}
