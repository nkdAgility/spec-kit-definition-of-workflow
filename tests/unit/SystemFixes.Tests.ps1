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
    It 'records a dated wait, refuses a bad or past day, and frees the item on its day' {
        $x = Ctx (New-Repo @((Item 1 'Approved')))
        $day = (Get-Date).AddDays(3).ToString('yyyy-MM-dd')
        $o = Invoke-Script $x.root 'wait.ps1' @('-Id', '1', '-On', 'date', '-Until', $day, '-What', 'second count')
        $o.code | Should -Be 0
        $o.out | Should -Match "waiting until ${day}: second count"
        (Invoke-Script $x.root 'wait.ps1' @('-Id', '1', '-On', 'date', '-What', 'x')).code | Should -Be 1
        (Invoke-Script $x.root 'wait.ps1' @('-Id', '1', '-On', 'date', '-Until', (Get-Date).ToString('yyyy-MM-dd'), '-What', 'x')).code | Should -Be 1
        (Invoke-Script $x.root 'wait.ps1' @('-Id', '1', '-On', 'operator', '-Until', $day, '-What', 'x')).code | Should -Be 1
        InModule { param($c, $a, $r) Get-ItemWait $c (& $a.GetItem 1) $a $r } $x.root @($x.cfg, $x.ad, $x.root) | Should -Not -BeNullOrEmpty
        InModule { Set-StoredWait 1 'date' 'second count' 'Approved' ((Get-Date).ToString('yyyy-MM-dd')) } $x.root
        InModule { param($c, $a, $r) Get-ItemWait $c (& $a.GetItem 1) $a $r } $x.root @($x.cfg, $x.ad, $x.root) | Should -BeNullOrEmpty
        InModule { Get-StoredWait 1 } $x.root | Should -BeNullOrEmpty
    }
    It 'Get-BuildTermsChange names a change to paths, permanent names or the slice, and passes a wording fix (Hub #563)' {
        $base = "---`npurpose: x`npaths:`n  - src/a/**`n---`n`n## Permanent names`nNone`n`n## Vertical slice`n### Step 1: a`n- Shows: page`n`n## Notes`nteh text`n"
        InModule { param($o, $n) Get-BuildTermsChange $o $n } $null @($base, $base.Replace('teh', 'the')) | Should -BeNullOrEmpty
        InModule { param($o, $n) Get-BuildTermsChange $o $n } $null @($base, $base.Replace("  - src/a/**", "  - src/a/**`n  - src/b/**")) | Should -Be 'paths'
        InModule { param($o, $n) Get-BuildTermsChange $o $n } $null @($base, $base.Replace("names`nNone", "names`n- tbl_x: a table")) | Should -Be 'permanent names'
        InModule { param($o, $n) Get-BuildTermsChange $o $n } $null @($base, $base.Replace('- Shows: page', "- Shows: page`nSlice reached: Step 1")) | Should -Be 'vertical slice'
    }
    It 'Get-ApprovalLineProblem finds approval lines and passes plain decisions (Hub #563)' {
        InModule { param($t) Get-ApprovalLineProblem $t } $null @("Q-2 answered by Martin, 2026-12-08: use A") | Should -Match 'approval line'
        InModule { param($t) Get-ApprovalLineProblem $t } $null @("- New names (build; Martin, 2026-12-09: ""Approve all"")") | Should -Match 'approval line'
        InModule { param($t) Get-ApprovalLineProblem $t } $null @("- D-6: the block uses the engagement's timezone.`nSee 2026-12-08 notes.") | Should -BeNullOrEmpty
    }
    It 'Test-OnlyApprovalWordingRemoved passes a fix that only strips approval wording, and nothing else' {
        $old = "## Decisions`n- D-1: use the suffix (Martin, 2026-12-08: ""Add the suffix"").`n- Approved by Martin on 2026-12-09.`n- D-2: blocks show as busy.`n"
        $new = "## Decisions`n- D-1: use the suffix`n- D-2: blocks show as busy.`n"
        InModule { param($o, $n) Test-OnlyApprovalWordingRemoved $o $n } $null @($old, $new) | Should -BeTrue
        InModule { param($o, $n) Test-OnlyApprovalWordingRemoved $o $n } $null @($old, $new.Replace('busy', 'free')) | Should -BeFalse
        InModule { param($o, $n) Test-OnlyApprovalWordingRemoved $o $n } $null @($old, $new.Replace("- D-2: blocks show as busy.`n", '')) | Should -BeFalse
        $o2 = "- out: no rule for class data (Martin, 2026-12-17: ""1A"").`n"
        InModule { param($o, $n) Test-OnlyApprovalWordingRemoved $o $n } $null @($o2, "- out: no rule for class data.`n") | Should -BeTrue
        InModule { param($o, $n) Test-OnlyApprovalWordingRemoved $o $n } $null @("- Approved: use blue, not red.`n", "- use red.`n") | Should -BeFalse
        InModule { param($o, $n) Test-OnlyApprovalWordingRemoved $o $n } $null @("- Size: 6 PRs. Martin: ""14 PRs is not approved"" (2026-12-08). Proposed, not yet approved.`n", "- Size: 6 PRs. One PR per step is not the plan (2026-12-08).`n") | Should -BeFalse
    }
    It 'maps the repo''s own item types through itemTypes' {
        $r = New-Repo @(@{ id = 1; title = 'a'; type = 'Feature'; state = 'Refining'; tags = @(); createdAt = '2026-11-01T00:00:00Z'; body = ''; comments = @(); pr = $null })
        $p = Join-Path $r '.specify/memory/workflow.json'; $j = Get-Content $p -Raw | ConvertFrom-Json -AsHashtable
        $j.itemTypes = @{ Feature = 'Product Backlog Item' }; $j | ConvertTo-Json -Depth 20 | Set-Content $p
        $c = Get-WorkflowConfig -Root $r; $a = Get-BoardAdapter $c $r
        (& $a.GetItem 1).type | Should -Be 'Product Backlog Item'
        @(& $a.GetItems)[0].type | Should -Be 'Product Backlog Item'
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
        New-Item -ItemType Directory -Force (Join-Path $root 'src'), (Join-Path $root '.specify/reviews'), (Join-Path $root '.agents/skills/speckit-bug-fix') | Out-Null
        'code' | Set-Content (Join-Path $root 'src/a.cs'); 'r' | Set-Content (Join-Path $root '.specify/reviews/blind-review.md')
        's' | Set-Content (Join-Path $root '.agents/skills/speckit-bug-fix/SKILL.md')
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

Describe 'repro-check.ps1 records the reproduction in the item''s own worktree (#37, #238)' {
    It 'records command, main commit, exit, output and 0 ahead, and writes the commit into the Reproduction section' {
        $root = New-Repo @((Item 31 'Refining'))
        git -C $root update-ref refs/remotes/origin/main HEAD
        $rec = Join-Path $root 'specs/31-x/item.md'; New-Item -ItemType Directory -Force (Split-Path $rec) | Out-Null
        "# WKR-31`n`nRepro test: exit 3`n`n## Reproduction`n`nRuns the failing call.`n`n## Cause`n`nx`n" | Set-Content $rec
        $o = Invoke-Script $root 'repro-check.ps1' @('-Id', '31')
        $o.code | Should -Be 0
        $sha = "$(git -C $root rev-parse HEAD)".Trim()
        $r = InModule { Get-StoredRepro 31 } $root
        $r.sha | Should -Be $sha; $r.exit | Should -Be 3; $r.ahead | Should -Be 0; $r.command | Should -Be 'exit 3'
        $t = Get-Content $rec -Raw
        $t | Should -Match "(?m)^Commit: $sha"
        $t | Should -Match 'Runs the failing call\.'
        $x = Ctx $root
        $c = @($x.cfg.shifts['Refining>Refined'].checks | Where-Object { $_.type -eq 'reproRun' })[0]
        $null -eq $r.output | Should -BeFalse
    }
    It 'refuses once the branch has commits ahead of origin/main, and when the test passes' {
        $root = New-Repo @((Item 32 'Refining'))
        git -C $root update-ref refs/remotes/origin/main HEAD
        $rec = Join-Path $root 'specs/32-x/item.md'; New-Item -ItemType Directory -Force (Split-Path $rec) | Out-Null
        "# WKR-32`n`nRepro test: exit 0`n" | Set-Content $rec
        $o = Invoke-Script $root 'repro-check.ps1' @('-Id', '32')
        $o.code | Should -Be 1; $o.out | Should -Match 'does not show the bug'
        git -C $root -c user.name=t -c user.email=t@t commit -q --allow-empty -m ahead
        $o = Invoke-Script $root 'repro-check.ps1' @('-Id', '32')
        $o.code | Should -Be 1; $o.out | Should -Match '1 commit\(s\) ahead'
    }
}

Describe 'the speckit overlay builds and tests after implement (#138)' {
    It 'fails on no change, then loops build and tests back to implement, naming the item from nkdatype' {
        $y = Get-Content (Join-Path $PSScriptRoot '../../workflows/overlays/workflow-gates-speckit.yml') -Raw
        $y | Should -Match 'wf-check\.ps1 -Id \{\{ steps\.nkdatype\.output\.data\.id \}\} -Check changed -Strict'
        $y | Should -Match 'type: do-while'
        $y | Should -Match 'wf-check\.ps1 -Id \{\{ steps\.nkdatype\.output\.data\.id \}\} -Check done -Strict'
        $y.IndexOf('nkda-implement-changed') | Should -BeLessThan $y.IndexOf('nkda-docs-check')
    }
    It 'item-type.ps1 prints the item number' {
        $root = New-Repo @((Item 33 'Specifying'))
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/items') | Out-Null
        '{"number":33}' | Set-Content (Join-Path $root '.specify/items/current.json')
        ((Invoke-Script $root 'item-type.ps1' @()).out | ConvertFrom-Json).id | Should -Be '33'
    }
    It 'wf-run.ps1 allows dotnet build and test' {
        $root = New-Repo @((Item 34 'Building'))
        $o = (Invoke-Script $root 'wf-run.ps1' @('-ListAllowed')).out
        foreach ($a in 'PowerShell(dotnet build *)', 'PowerShell(dotnet build)', 'PowerShell(dotnet test *)', 'PowerShell(dotnet test)') { $o | Should -Match ([regex]::Escape($a)) }
    }
}

Describe 'review-done.ps1 refuses a blind review that does not list what it read (#284)' {
    BeforeAll {
        function New-ReviewRepo([switch]$Plan) {
            $root = New-Repo @((Item 41 'Building'))
            New-Item -ItemType Directory -Force (Join-Path $root '.specify/items'), (Join-Path $root '.specify/reviews'), (Join-Path $root 'specs/41-x') | Out-Null
            '{"number":41}' | Set-Content (Join-Path $root '.specify/items/current.json')
            'spec' | Set-Content (Join-Path $root 'specs/41-x/spec.md')
            if ($Plan) { 'plan' | Set-Content (Join-Path $root 'specs/41-x/plan.md') }
            $root
        }
    }
    It 'records a review whose Read: section names every input the item has' {
        $root = New-ReviewRepo
        "- none`n`nOpen blockers: 0`nMinor findings: 0`n`nRead:`n- the issue: https://github.com/o/r/issues/41`n- the spec: specs/41-x/spec.md`n- the repo's rules: AGENTS.md`n- the diff: git diff main...HEAD`n" | Set-Content (Join-Path $root '.specify/reviews/blind-review.md')
        $o = Invoke-Script $root 'review-done.ps1' @('-Record')
        $o.code | Should -Be 0
        $o.out | Should -Match 'recorded'
    }
    It 'refuses and does not record a review that misses the plan the item has, or has no Read: section' {
        $root = New-ReviewRepo -Plan
        "Open blockers: 0`nMinor findings: 0`n`nRead:`n- issue #41`n- specs/41-x/spec.md`n- rules: AGENTS.md`n- the diff`n" | Set-Content (Join-Path $root '.specify/reviews/blind-review.md')
        $o = Invoke-Script $root 'review-done.ps1' @('-Record')
        $o.code | Should -Be 1
        $o.out | Should -Match 'the blind review does not list the plan\. If the reviewer read it, add these lines'
        $o.out | Should -Match ([regex]::Escape('- the plan: specs/41-x/plan.md'))
        (InModule { $s = Read-BoardState; (Get-ItemRecord $s 41)['blindReview'] } $root) | Should -BeNullOrEmpty
        Add-Content (Join-Path $root '.specify/reviews/blind-review.md') '- the plan: specs/41-x/plan.md'
        (Invoke-Script $root 'review-done.ps1' @('-Record')).out | Should -Match 'recorded'
    }
    It 'gives every line to add when the Read: section is missing' {
        $root = New-ReviewRepo
        "Open blockers: 0`nMinor findings: 0`n" | Set-Content (Join-Path $root '.specify/reviews/blind-review.md')
        $o = Invoke-Script $root 'review-done.ps1' @('-Record')
        $o.code | Should -Be 1
        $o.out | Should -Match 'does not list the Read: section'
        $o.out | Should -Match ([regex]::Escape('- the spec: specs/41-x/spec.md'))
    }
    It 'refuses a review with no Open blockers line, and a recorded one without it counts as no review' {
        $root = New-ReviewRepo
        $f = Join-Path $root '.specify/reviews/blind-review.md'
        $body = "- a finding`n`nRead:`n- the issue: https://github.com/o/r/issues/41`n- the spec: specs/41-x/spec.md`n- the repo's rules: AGENTS.md`n- the diff: git diff main...HEAD`n"
        $body | Set-Content $f
        $o = Invoke-Script $root 'review-done.ps1' @('-Record')
        $o.code | Should -Be 1
        $o.out | Should -Match "no 'Open blockers: N' line"
        (InModule { $s = Read-BoardState; (Get-ItemRecord $s 41)['blindReview'] } $root) | Should -BeNullOrEmpty
        # One recorded before the check (as #56's was) is cleared, and a new review of the same commit records.
        $h = (Get-FileHash $f -Algorithm SHA256).Hash
        InModule { param($x) $s = Read-BoardState; (Get-ItemRecord $s 41)['blindReview'] = @{ hash = $x; head = 'abc' }; Write-BoardState $s } $root @($h)
        (Invoke-Script $root 'review-done.ps1' @('-Record')).code | Should -Be 1
        (InModule { $s = Read-BoardState; (Get-ItemRecord $s 41)['blindReview'] } $root) | Should -BeNullOrEmpty
        ($body + "`nOpen blockers: 0`nMinor findings: 0`n") | Set-Content $f
        (Invoke-Script $root 'review-done.ps1' @('-Record')).out | Should -Match 'recorded'
    }
    It '-Brief asks for the two counts' {
        $root = New-ReviewRepo
        Invoke-Script $root 'review-done.ps1' @('-Brief') | Out-Null
        Get-Content (Join-Path $root '.specify/reviews/review-inputs.md') -Raw | Should -Match 'the lines Open blockers: N and Minor findings: N'
    }
    It '-Brief writes the item''s inputs for the reviewer' {
        $root = New-ReviewRepo -Plan
        $o = Invoke-Script $root 'review-done.ps1' @('-Brief')
        $o.code | Should -Be 0
        $t = Get-Content (Join-Path $root '.specify/reviews/review-inputs.md') -Raw
        foreach ($l in '- the issue: #41', '- the spec: specs/41-x/spec.md', '- the plan: specs/41-x/plan.md', '- the diff:') { $t | Should -Match ([regex]::Escape($l)) }
    }
}

Describe 'GetItems says when the parents could not be read (#G)' {
    It 'keeps the items, leaves parents unset and gives the warning status.ps1 prints' {
        # A stand-in gh on PATH: the issue list and status reads answer, the parent read fails.
        $bin = Join-Path ([IO.Path]::GetTempPath()) "gh-$([guid]::NewGuid().ToString('N').Substring(0,8))"; New-Item -ItemType Directory $bin | Out-Null
        @(
            '$a = $args -join " "'
            'if ($a -match "^issue list") { ''[{"number":1,"title":"a","labels":[],"body":"","createdAt":"2026-01-01T00:00:00Z","comments":[],"state":"OPEN","issueType":null}]''; exit 0 }'
            'if ($a -match "parent\{number\}") { "HTTP 502: bad gateway"; exit 1 }'
            '''{"data":{"repository":{"i1":{"number":1,"status":null,"issueFieldValues":{"nodes":[]}}}}}''; exit 0'
        ) | Set-Content (Join-Path $bin 'gh.ps1')
        $oldPath = $env:PATH; $env:PATH = "$bin$([IO.Path]::PathSeparator)$env:PATH"
        try {
            $ad = New-GitHubBoardAdapter -Repo 'o/r' -States @('Proposed')
            $items = @(& $ad.GetItems)
            $items.Count | Should -Be 1
            $items[0].parent | Should -BeNullOrEmpty
            & $ad.ParentsWarning | Should -Be 'parents could not be read: HTTP 502: bad gateway; WIP counts every item'
        } finally { $env:PATH = $oldPath; Remove-Item $bin -Recurse -Force }
    }
}

Describe 'the turn-start hook runs next.ps1 in a worker''s checkout (#37)' {
    It 'adds the next step to the turn, and says nothing outside a worker''s checkout' {
        $root = New-Repo @((Item 51 'Building'))
        $hook = Join-Path $script:scripts 'next-hook.ps1'
        $p = @{ cwd = $root } | ConvertTo-Json -Compress
        ($p | pwsh -NoProfile -File $hook 2>&1 | Out-String).Trim() | Should -BeNullOrEmpty
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/items') | Out-Null
        '{"number":51}' | Set-Content (Join-Path $root '.specify/items/current.json')
        $out = ($p | pwsh -NoProfile -File $hook 2>&1 | Out-String).Trim()
        $LASTEXITCODE | Should -Be 0
        $out | Should -Match '^next\.ps1 \(turn start\)'
    }
}

Describe 'hooks start without the user''s PowerShell profile' {
    It 'names hook.py, never a ps script, for each hook' {
        foreach ($c in 'guard', 'auto-advance', 'name-session', 'next-step') {
            $t = Get-Content (Join-Path $script:scripts "../commands/$c.md") -Raw
            $t | Should -Match '(?m)^  py: scripts/hook\.py [\w-]+\.ps1 \d+\s*$' -Because $c; $t | Should -Not -Match '(?m)^  ps:' -Because $c
        }
    }
    It 'passes the input, output and exit code on, and stops at its time limit: the guard blocks, any other lets go' {
        $d = Join-Path $TestDrive 'hook'; New-Item -ItemType Directory $d | Out-Null; Copy-Item (Join-Path $script:scripts 'hook.py') $d
        '$i = [Console]::In.ReadToEnd().Trim(); "got $i $([Environment]::GetCommandLineArgs() -contains ''-NoProfile'')"; [Console]::Error.WriteLine(''why''); exit 2' | Set-Content "$d/echo.ps1"
        $o = 'caf' + [char]0xe9 | python3 "$d/hook.py" echo.ps1 20 2>"$d/err"; $LASTEXITCODE | Should -Be 2; "$o" | Should -Match '^got caf.+ True$'; Get-Content "$d/err" -Raw | Should -Match 'why'
        'Start-Sleep 60' | Set-Content "$d/guard.ps1"; Copy-Item "$d/guard.ps1" "$d/next-hook.ps1"
        $sw = [Diagnostics.Stopwatch]::StartNew()
        '{}' | python3 "$d/hook.py" guard.ps1 2 2>$null; $LASTEXITCODE | Should -Be 2
        '{}' | python3 "$d/hook.py" next-hook.ps1 2 2>$null; $LASTEXITCODE | Should -Be 0
        $sw.Elapsed.TotalSeconds | Should -BeLessThan 25
    }
}
Describe 'gate text is never a question or a list of choices (#397)' {
    It 'Get-GateTextProblem passes a statement with the closing line, code, links and answered clarifications' {
        $ok = "# Spec`nThe export writes one file per run.`n- Q: which folder → A: out/`nSee https://x.test/a?b=1 and ``Get-Thing -Path a?``.`n``````n if (x?) {}`n```````nAccept as written, or tell me what to adjust."
        Get-GateTextProblem $ok | Should -BeNullOrEmpty
    }
    It 'Get-GateTextProblem names a question and a list of choices' {
        Get-GateTextProblem "Should the export write one file per run?" | Should -Match 'asks a question'
        Get-GateTextProblem "Option A: one file`nOption B: many files" | Should -Match 'list of choices'
        Get-GateTextProblem "Reply yes to ship it or no to hold it." | Should -Match 'list of choices'
        Get-GateTextProblem "Do it now: 1) ship it 2) hold it" | Should -Match 'list of choices'
    }
    It 'Update-RunOldPaths repoints a paused run to the renamed extension folders' {
        $root = Join-Path $TestDrive 'runpaths'
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/workflows/runs/155a') | Out-Null
        $wf = Join-Path $root '.specify/workflows/runs/155a/workflow.yml'
        Set-Content $wf "run: pwsh .specify/extensions/engineering-checks/scripts/record-proof.ps1`nskill: speckit-engineering-checks-wkr"
        @(Update-RunOldPaths $root '155a').Count | Should -Be 1
        $t = Get-Content $wf -Raw
        $t | Should -Match 'extensions/workflow-gates/scripts/record-proof\.ps1'
        $t | Should -Match 'speckit-workflow-gates-worker'
        @(Update-RunOldPaths $root '155a').Count | Should -Be 0
    }
    It 'Get-GateTextProblem passes a list of things that are all so, and still names one that is a choice' {
        Get-GateTextProblem 'The defect is narrower: it is (a) old nights, (b) the live fallback, and any future gap, and (c) proposals that change.' | Should -BeNullOrEmpty
        Get-GateTextProblem '- **FR-004**: An idempotent step MUST fill, for every night: (a) a null strategy with the club''s; (b) a missing list with its series'' (else the club''s). A night with a strategy or its own list MUST NOT change: (a) is a GameNights step; (b) is a Seating step.' | Should -BeNullOrEmpty
        foreach ($t in 'It MUST do one of: (a) cache it; (b) read it.', 'It MUST (a) cache it or (b) read it.', 'It MUST either (a) cache it; (b) read it.', 'It MUST be fast. We can (a) cache it; (b) read it.', 'It must be fast: (a) cache it; (b) read it.', 'The step MUST run. Choose: (a) now; (b) later') { Get-GateTextProblem $t | Should -Match 'list of choices' -Because $t }
        foreach ($t in 'We can (a) cache it, (b) read it or (c) drop it.', '(a) cache it, and log it (b) read it', 'It is (a) fast and (b) small, or (c) neither.', '(a) x and (b) y, so either cache it or read it.') { Get-GateTextProblem $t | Should -Match 'list of choices' -Because $t }
    }
    It 'Get-GateTextProblem passes a numbered list of scenarios on separate lines' {
        Get-GateTextProblem "1. Given a member, when they sign in, then they see the night`n2. Given a guest, when they open it, then they are sent to sign in" | Should -BeNullOrEmpty
    }
    It 'present-spec.ps1 refuses a spec that asks a question, and records nothing' {
        $root = New-Repo @((Item 61 'Specifying'))
        New-Item -ItemType Directory -Force (Join-Path $root 'specs/61-x') | Out-Null
        "# Spec`nShould it write one file?" | Set-Content (Join-Path $root 'specs/61-x/spec.md')
        $o = Invoke-Script $root 'present-spec.ps1' @('-Path', 'specs/61-x/spec.md', '-Id', '61')
        $o.code | Should -Be 1
        $o.out | Should -Match 'asks a question'
        InModule { Get-StoredSpec $args[0] 61 } $root @($root) | Should -BeNullOrEmpty
    }
    It 'wait.ps1 -On operator refuses a question at a gate, and records a plain gate line or a DECISION' {
        $root = New-Repo @((Item 62 'Refining'))
        (Invoke-Script $root 'wait.ps1' @('-Id', '62', '-On', 'operator', '-What', 'pick A or B?')).code | Should -Be 0
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/workflows/runs/r1') | Out-Null
        @{ run_id = 'r1'; status = 'paused'; current_step_id = 'approve-wp' } | ConvertTo-Json | Set-Content (Join-Path $root '.specify/workflows/runs/r1/state.json')
        $o = Invoke-Script $root 'wait.ps1' @('-Id', '62', '-On', 'operator', '-What', 'is the WP ok?')
        $o.code | Should -Be 1
        $o.out | Should -Match 'asks a question'
        (Invoke-Script $root 'wait.ps1' @('-Id', '62', '-On', 'operator', '-What', 'WP gate shown: Accept as written, or tell me what to adjust.')).code | Should -Be 0
    }
}

Describe 'publish-item-docs.ps1 refuses approval wording in an item document (#397)' {
    It 'refuses a record that says who approved it, naming the file and line' {
        $root = New-Repo @((Item 63 'Building'))
        git -C $root config user.name 'Pat Operator'
        $cfg = Get-Content (Join-Path $root '.specify/memory/workflow.json') -Raw | ConvertFrom-Json -AsHashtable; $cfg.itemDocs = 'artifacts'
        $cfg | ConvertTo-Json -Depth 20 | Set-Content (Join-Path $root '.specify/memory/workflow.json')
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/items'), (Join-Path $root 'specs/63-x') | Out-Null
        '{"number":63}' | Set-Content (Join-Path $root '.specify/items/current.json')
        "# Item`nPurpose: export`nPat approved the WP on Monday." | Set-Content (Join-Path $root 'specs/63-x/item.md')
        $o = Invoke-Script $root 'publish-item-docs.ps1' @()
        $o.code | Should -Be 1
        $o.out | Should -Match 'item\.md line 3: Pat approved the WP'
    }
    It 'finds nothing in a record that keeps to its own content' {
        $root = New-Repo @((Item 64 'Building'))
        git -C $root config user.name 'Pat Operator'
        New-Item -ItemType Directory -Force (Join-Path $root 'specs/64-x') | Out-Null
        "# Item`nPurpose: export`nThe gate line ``Accept as written`` is product text here." | Set-Content (Join-Path $root 'specs/64-x/item.md')
        Push-Location $root; try { @(Get-ApprovalWordingProblems '.' 64).Count | Should -Be 0 } finally { Pop-Location }
        "Approved by Pat." | Add-Content (Join-Path $root 'specs/64-x/item.md')
        Push-Location $root; try { @(Get-ApprovalWordingProblems '.' 64).Count | Should -Be 1 } finally { Pop-Location }
    }
    It 'tells a rule in a spec apart from a record of an approval: only the past tense is a record' {
        $root = New-Repo @((Item 65 'Building'))
        git -C $root config user.name 'Pat Operator'
        New-Item -ItemType Directory -Force (Join-Path $root 'specs/65-x') | Out-Null
        "# Spec`nThe spec is revised and Pat approves that revision before the code changes.`nPaths are added with this plan for Pat's approval." | Set-Content (Join-Path $root 'specs/65-x/spec.md')
        Push-Location $root; try { @(Get-ApprovalWordingProblems '.' 65).Count | Should -Be 0 } finally { Pop-Location }
        "Pat approved this revision." | Add-Content (Join-Path $root 'specs/65-x/spec.md')
        Push-Location $root; try { @(Get-ApprovalWordingProblems '.' 65) | Should -Match 'spec\.md line 4: Pat approved' } finally { Pop-Location }
    }
}

Describe 'review-done.ps1 records one review per head commit (#284)' {
    It 'refuses a second, different review of the same commit, and re-records the same one' {
        $root = New-Repo @((Item 65 'Building'))
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/items'), (Join-Path $root '.specify/reviews') | Out-Null
        '{"number":65}' | Set-Content (Join-Path $root '.specify/items/current.json')
        $review = Join-Path $root '.specify/reviews/blind-review.md'
        "Open blockers: 0`n`nRead:`n- issue #65`n- the repo's rules: AGENTS.md`n- the diff`n" | Set-Content $review
        (Invoke-Script $root 'review-done.ps1' @('-Record')).code | Should -Be 0
        (Invoke-Script $root 'review-done.ps1' @('-Record')).code | Should -Be 0
        "Open blockers: 0`n`nA second look.`n`nRead:`n- issue #65`n- the repo's rules: AGENTS.md`n- the diff`n" | Set-Content $review
        $o = Invoke-Script $root 'review-done.ps1' @('-Record')
        $o.code | Should -Be 1
        ($o.out -replace '\s+', ' ') | Should -Match 'already recorded, and there is one review per head commit'
        git -C $root -c user.name=t -c user.email=t@t commit -q --allow-empty -m fixes
        (Invoke-Script $root 'review-done.ps1' @('-Record')).code | Should -Be 0
    }
}

Describe 'an item keeps the workflow.json it entered Refining with (#93)' {
    It 'checks a move against the recorded config, and against the current one when none is recorded' {
        $x = Ctx (New-Repo @((Item 66 'Refining')))
        InModule { Set-StoredItemConfig 66 $args[0] } $x.root @($x.root) | Should -Match '^[0-9a-f]{64}$'
        $p = Join-Path $x.root '.specify/memory/workflow.json'
        $cfg = Get-Content $p -Raw | ConvertFrom-Json -AsHashtable
        $cfg.shifts['Refining>Refined'].checks += @{ type = 'section'; name = 'Zebra'; message = 'ZEBRA missing' }
        $cfg | ConvertTo-Json -Depth 20 | Set-Content $p
        $now = Get-WorkflowConfig -Root $x.root
        $r = InModule { param($c, $r) Move-WorkItem -Config $c -Id 66 -To 'Refined' -Reason 't' -Root $r -WhatIf } $x.root @($now, $x.root)
        @($r.failures) | Should -Not -Contain 'ZEBRA missing'
        InModule { $s = Read-BoardState; $s['66'].Remove('configHash'); Write-BoardState $s } $x.root
        $r = InModule { param($c, $r) Move-WorkItem -Config $c -Id 66 -To 'Refined' -Reason 't' -Root $r -WhatIf } $x.root @($now, $x.root)
        @($r.failures) | Should -Contain 'ZEBRA missing'
    }
}

Describe 'wf-run.ps1 -Resume runs the guard''s approval check at a gate (#235)' {
    BeforeAll {
        function New-ResumeRepo {
            $root = New-Repo @((Item 67 'Refining'))
            New-Item -ItemType Directory -Force (Join-Path $root '.specify/items'), (Join-Path $root '.specify/workflows/runs/r9') | Out-Null
            '{"number":67}' | Set-Content (Join-Path $root '.specify/items/current.json')
            @{ run_id = 'r9'; status = 'paused'; current_step_id = 'approve-wp' } | ConvertTo-Json | Set-Content (Join-Path $root '.specify/workflows/runs/r9/state.json')
            $root
        }
        $script:uvBin = Join-Path ([IO.Path]::GetTempPath()) "uvx-$([guid]::NewGuid().ToString('N').Substring(0,8))"; New-Item -ItemType Directory $uvBin | Out-Null
        'Write-Output "uvx ran"; exit 0' | Set-Content (Join-Path $uvBin 'uvx.ps1')
    }
    AfterAll { Remove-Item $uvBin -Recurse -Force -ErrorAction SilentlyContinue }
    It 'refuses to resume past the WP gate with no recorded approval' {
        $root = New-ResumeRepo
        $o = Invoke-Script $root 'wf-run.ps1' @('-Resume', 'r9')
        $o.code | Should -Be 1
        $o.out | Should -Match 'paused at approve-wp, and the operator''s WP approval of #67 is not recorded'
    }
    It 'resumes once the approval is recorded' {
        $root = New-ResumeRepo
        InModule { Set-StoredApproval 67 'WP' 'yes (Pat)' } $root
        $old = $env:PATH; $env:PATH = "$uvBin$([IO.Path]::PathSeparator)$env:PATH"
        try { $o = Invoke-Script $root 'wf-run.ps1' @('-Resume', 'r9') } finally { $env:PATH = $old }
        $o.code | Should -Be 0
        $o.out | Should -Match 'uvx ran'
    }
}

Describe 'sync-to-repo leaves nothing untracked in a worker''s worktree (#93)' {
    BeforeAll {
        $script:syncSrc = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
        function New-SyncMain {
            $m = Join-Path ([IO.Path]::GetTempPath()) "st-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            New-Item -ItemType Directory -Force "$m/.specify/extensions" | Out-Null
            'x' | Set-Content "$m/.specify/extensions/keep.txt"
            git init -q -b main $m; git -C $m add -A; git -C $m -c user.name=t -c user.email=t@t commit -q -m init
            $m
        }
    }
    It 'removes what it would leave untracked in a linked worktree, and fails with the list' {
        $m = New-SyncMain; $w = "$m-wt"
        git -C $m worktree add -q -b topic/1-x $w 2>$null
        New-Item -ItemType Directory -Force "$w/.specify/items" | Out-Null; '{}' | Set-Content "$w/.specify/items/worker.json"
        $out = pwsh -NoProfile -File (Join-Path $syncSrc 'scripts/sync-to-repo.ps1') -Target $w -AllowUncommitted 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 1
        $out | Should -Match 'would leave untracked files in this worker''s worktree'
        @(git -C $w status --porcelain --untracked-files=all | Where-Object { $_ -like '?? *' -and $_ -notmatch 'worker\.json' }).Count | Should -Be 0
        git -C $m worktree remove --force $w; Remove-Item $m -Recurse -Force
    }
    It 'syncs a linked worktree that is not a worker''s (a sync branch)' {
        $m = New-SyncMain; $w = "$m-wt"
        git -C $m worktree add -q -b chore/sync $w 2>$null
        $out = pwsh -NoProfile -File (Join-Path $syncSrc 'scripts/sync-to-repo.ps1') -Target $w -AllowUncommitted 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 0 -Because $out
        git -C $m worktree remove --force $w; Remove-Item $m -Recurse -Force
    }
    It 'reports the untracked files it leaves in the main checkout, to commit' {
        $m = New-SyncMain
        $out = pwsh -NoProfile -File (Join-Path $syncSrc 'scripts/sync-to-repo.ps1') -Target $m -AllowUncommitted 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 0 -Because $out
        $out | Should -Match 'untracked after the sync, commit it: \.specify/extensions/workflow-gates/'
        Remove-Item $m -Recurse -Force
    }
}

Describe 'step-setup.ps1 runs a Spec Kit step''s setup script and saves its JSON (#138)' {
    BeforeAll {
        function New-SetupRepo([string]$Body) {
            $root = Join-Path ([IO.Path]::GetTempPath()) "ss-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            New-Item -ItemType Directory -Force "$root/.specify/scripts/powershell" | Out-Null
            foreach ($n in 'create-new-feature.ps1', 'setup-plan.ps1', 'check-prerequisites.ps1') { $Body | Set-Content "$root/.specify/scripts/powershell/$n" }
            $root
        }
    }
    It 'saves the script''s JSON for each step, with the arguments that step needs' {
        $root = New-SetupRepo 'Write-Output "Copied plan template"; Write-Output (@{ ARGS = ($args -join " ") } | ConvertTo-Json -Compress)'
        $o = Invoke-Script $root 'step-setup.ps1' @('-Step', 'implement')
        $o.code | Should -Be 0
        (Get-Content "$root/.specify/step-setup.json" -Raw | ConvertFrom-Json).ARGS | Should -Be '-Json -RequireTasks -IncludeTasks'
        (Invoke-Script $root 'step-setup.ps1' @('-Step', 'specify', '-Text', '#5 export the board')).code | Should -Be 0
        (Get-Content "$root/.specify/step-setup.json" -Raw | ConvertFrom-Json).ARGS | Should -Be '-Json #5 export the board'
        Remove-Item $root -Recurse -Force
    }
    It 'fails, saying why, when the setup script fails' {
        $root = New-SetupRepo 'Write-Output "no feature folder"; exit 1'
        $o = Invoke-Script $root 'step-setup.ps1' @('-Step', 'plan')
        $o.code | Should -Be 1
        $o.out | Should -Match 'setup-plan\.ps1 failed for the plan step'
        Test-Path "$root/.specify/step-setup.json" | Should -BeFalse
        Remove-Item $root -Recurse -Force
    }
}

Describe 'items never move back to Building, between work packages or on anyone''s words (#55, #113)' {
    BeforeAll {
        function New-WpRepo([int]$Current) {
            $root = New-Repo @((Item 7 'In review'))
            New-Item -ItemType Directory -Force (Join-Path $root 'specs/7-x') | Out-Null
            "# #7 x`n`n## Vertical slice`n`n### Step 1 (WP1)`n### Step 2 (WP2)`n### Step 3 (WP3)`n" | Set-Content (Join-Path $root 'specs/7-x/item.md')
            "# Feature Specification: #7 WP$Current - x" | Set-Content (Join-Path $root 'specs/7-x/spec.md')
            $root
        }
    }
    It 'counts the packages and the one being built' {
        $root = New-WpRepo 1
        $p = Get-ItemPackages $root 7
        $p.total | Should -Be 3; $p.current | Should -Be 1; $p.left | Should -BeTrue
        (Get-ItemPackages (New-WpRepo 3) 7).left | Should -BeFalse
    }
    It 'checks a package built in In review in full, and one that met the policy already only once' {
        $root = New-WpRepo 2
        Test-LaterPackage $root 7 | Should -BeTrue
        InModule { param($r) Set-StoredItemValue $r 7 'readyPackage' 2 } $root @($root)
        Test-LaterPackage $root 7 | Should -BeFalse
        InModule { param($r) Set-StoredItemValue $r 7 'readyPackage' 1 } $root @($root)
        Test-LaterPackage $root 7 | Should -BeTrue
        Test-LaterPackage (New-Repo @((Item 8 'In review'))) 8 | Should -BeFalse
    }
    It 'refuses the merge move with packages left, and keeps the item in In review for the next' {
        $root = New-WpRepo 1; $x = Ctx $root
        $it = & $x.ad.GetItem 7
        $t = InModule { param($c, $i, $a, $r) Test-Move -Config $c -Item $i -To 'Validating' -Adapter $a -Root $r -SkipScripts } $root @($x.cfg, $it, $x.ad, $root)
        ($t.failures -join ' ') | Should -Match 'WP1 of 3 is merged: the item stays in In review\. Build WP2 there\.'
        $b = InModule { param($c, $i, $a, $r) Test-Move -Config $c -Item $i -To 'Building' -Adapter $a -Root $r -SkipScripts } $root @($x.cfg, $it, $x.ad, $root)
        $b.ok | Should -BeFalse
        $b.failures | Should -Be @('items never move back. Fix it in place, in the state it is in.')
    }
    It 'refuses the move back to Building, even with words said to be the operator''s, from the manager''s move and from Test-Move' {
        $root = New-Repo @((Item 8 'Validating')); $x = Ctx $root
        $it = & $x.ad.GetItem 8
        $t = InModule { param($c, $i, $a, $r) Test-Move -Config $c -Item $i -To 'Building' -Adapter $a -Root $r -Reason 'moved on by mistake' -OperatorWords 'words he never typed' -SkipScripts } $root @($x.cfg, $it, $x.ad, $root)
        $t.ok | Should -BeFalse
        $t.failures | Should -Be @('items never move back. Fix it in place, in the state it is in.')
        $o = Invoke-Script $root 'move-state.ps1' @('-Id', '8', '-To', 'Building', '-Reason', 'x', '-OperatorWords', 'send it back')
        $o.code | Should -Be 1
        $o.out | Should -Match 'items never move back\. Fix it in place'
    }
}

Describe 'a worktree holding another item''s leftovers is refused (#3385, #3505)' {
    It 'names a finished item''s current.json and untracked specs folder' {
        $root = New-Repo @((Item 5 'Closed'), (Item 6 'Building')); $x = Ctx $root
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/items'), (Join-Path $root 'specs/5-old') | Out-Null
        '{"number":5}' | Set-Content (Join-Path $root '.specify/items/current.json')
        'x' | Set-Content (Join-Path $root 'specs/5-old/spec.md')
        @(Get-WorktreeLeftovers $root 6 $x.cfg $x.ad) | Should -Be @('#5 (Closed)')
        @(Get-WorktreeLeftovers $root 5 $x.cfg $x.ad).Count | Should -Be 0
        $o = Invoke-Script $root 'wf-start.ps1' @('-Id', '6')
        $o.code | Should -Be 1
        $o.out | Should -Match "holds another item's leftovers \(#5 \(Closed\)\)"
    }
}

Describe 'the design workflow: each move is checked by design.ps1' {
    BeforeAll {
        function New-DesignRepo {
            $root = New-Repo @((Item 9 'Specified'))
            $wf = Join-Path $root '.specify/memory/workflow.json'
            $c = Get-Content $wf -Raw | ConvertFrom-Json -AsHashtable; $c.designCanvas = 'docs/design'; $c.designPages = 'docs/design/pages.md'
            $c | ConvertTo-Json -Depth 10 | Set-Content $wf
            New-Item -ItemType Directory -Force (Join-Path $root 'docs/design'), (Join-Path $root '.specify/reviews') | Out-Null
            "- Home`n- Night" | Set-Content (Join-Path $root 'docs/design/pages.md')
            $root
        }
    }
    It 'runs a request through Drawing and Checking, refusing a gate that is not met' {
        $root = New-DesignRepo
        (Invoke-Script $root 'design.ps1' @('-Request', '-Item', '9', '-What', 'seat list')).out | Should -Match 'design 1 is now Requested'
        (Invoke-Script $root 'design.ps1' @('-Impact', '-Id', '1', '-Pages', 'Home,Settings', '-Boards', 'home')).out | Should -Match 'not in the page list: Settings'
        (Invoke-Script $root 'design.ps1' @('-Impact', '-Id', '1', '-Pages', 'Home,Night', '-Boards', 'home,night')).out | Should -Match 'now Drawing'
        (Invoke-Script $root 'design.ps1' @('-Drawn', '-Id', '1', '-Board', 'home', '-Artifact', 'home-v1')).out | Should -Match 'Still to draw: night'
        (Invoke-Script $root 'design.ps1' @('-Drawn', '-Id', '1', '-Board', 'night', '-Artifact', 'night-v1')).out | Should -Match 'now Checking'
        (Invoke-Script $root 'design.ps1' @('-Checked', '-Id', '1')).out | Should -Match 'no check report'
        "- duplicate seat list`n`nOpen findings: 1" | Set-Content (Join-Path $root '.specify/reviews/design-check-1.md')
        (Invoke-Script $root 'design.ps1' @('-Checked', '-Id', '1')).out | Should -Match 'no usability report'
        "- Home, first-time participant, phone: no next step`n`nOpen findings: 1" | Set-Content (Join-Path $root '.specify/reviews/design-usability-1.md')
        (Invoke-Script $root 'design.ps1' @('-Checked', '-Id', '1')).out | Should -Match 'now Drawing'
    }
    It 'sends a request back to Drawing when only the usability check has open findings' {
        $root = New-DesignRepo
        Invoke-Script $root 'design.ps1' @('-Request', '-Item', '9', '-What', 'seat list') | Out-Null
        Invoke-Script $root 'design.ps1' @('-Impact', '-Id', '1', '-Pages', 'Home', '-Boards', 'home') | Out-Null
        Invoke-Script $root 'design.ps1' @('-Drawn', '-Id', '1', '-Board', 'home', '-Artifact', 'home-v1') | Out-Null
        "Open findings: 0" | Set-Content (Join-Path $root '.specify/reviews/design-check-1.md')
        "- Home, operator, desktop: no confirmation`n`nOpen findings: 1" | Set-Content (Join-Path $root '.specify/reviews/design-usability-1.md')
        (Invoke-Script $root 'design.ps1' @('-Checked', '-Id', '1')).out | Should -Match 'design-usability-1.md has 1 open findings[\s\S]*now Drawing'
        Invoke-Script $root 'design.ps1' @('-Drawn', '-Id', '1', '-Board', 'home', '-Artifact', 'home-v2') | Out-Null
        "Open findings: 0" | Set-Content (Join-Path $root '.specify/reviews/design-usability-1.md')
        (Invoke-Script $root 'design.ps1' @('-Checked', '-Id', '1')).out | Should -Match 'now In review'
    }
    It 'holds the item out of Ready while its design request is open' {
        $root = New-DesignRepo; $x = Ctx $root
        Invoke-Script $root 'design.ps1' @('-Request', '-Item', '9', '-What', 'seat list') | Out-Null
        $it = & $x.ad.GetItem 9
        $t = InModule { param($c, $i, $a, $r) Test-Move -Config $c -Item $i -To 'Building' -Adapter $a -Root $r -SkipScripts } $root @($x.cfg, $it, $x.ad, $root)
        ($t.failures -join ' ') | Should -Match 'design 1 for this item is in Requested'
    }
    It 'settles a request only with the operator''s words, and a settled request no longer holds the item' {
        $root = New-DesignRepo; $x = Ctx $root
        Invoke-Script $root 'design.ps1' @('-Request', '-Item', '9', '-What', 'seat list') | Out-Null
        (Invoke-Script $root 'design.ps1' @('-Settled', '-Id', '1')).out | Should -Match 'words settling this request'
        (Invoke-Script $root 'design.ps1' @('-Settled', '-Id', '1', '-Words', 'never typed this')).out | Should -Match 'is not in anything the operator typed'
        (Invoke-Script $root 'design.ps1' @('-Item', '9')).out | Should -Match 'design 1 for #9: Requested'
        InModule { $s = Read-BoardState; $s['designs']['1']['state'] = 'Settled'; Write-BoardState $s } $root
        $it = & $x.ad.GetItem 9
        $t = InModule { param($c, $i, $a, $r) Test-Move -Config $c -Item $i -To 'Building' -Adapter $a -Root $r -SkipScripts } $root @($x.cfg, $it, $x.ad, $root)
        ($t.failures -join ' ') | Should -Not -Match 'design 1 for this item'
    }
    It 'settles a request in Checking or In review with the operator''s words, and refuses one he has approved' {
        $root = New-DesignRepo
        $tr = Join-Path ([IO.Path]::GetTempPath()) "tr-$([guid]::NewGuid().ToString('N').Substring(0,8))"; New-Item -ItemType Directory $tr | Out-Null
        @{ type = 'user'; message = @{ role = 'user'; content = 'close design request 1' } } | ConvertTo-Json -Compress -Depth 6 | Set-Content (Join-Path $tr 's.jsonl')
        $env:NKDA_TRANSCRIPT_DIR = $tr
        try {
            Invoke-Script $root 'design.ps1' @('-Request', '-Item', '9', '-What', 'seat list') | Out-Null
            foreach ($c in @{ s = 'Checking'; ok = $true }, @{ s = 'In review'; ok = $true }, @{ s = 'Integrating'; ok = $false }, @{ s = 'Handed off'; ok = $false }) {
                InModule { param($to) $s = Read-BoardState; $s['designs']['1']['state'] = $to; Write-BoardState $s } $root @($c.s)
                $o = Invoke-Script $root 'design.ps1' @('-Settled', '-Id', '1', '-Words', 'close design request 1')
                if ($c.ok) { $o.out | Should -Match 'design 1 is now Settled' } else { $o.code | Should -Be 1; $o.out | Should -Match "design 1 is in $($c.s)" }
            }
        } finally { Remove-Item env:NKDA_TRANSCRIPT_DIR; Remove-Item $tr -Recurse -Force }
    }
    It 'withdraws a request raised by mistake only before any drawing, and a withdrawn request no longer holds the item' {
        $root = New-DesignRepo; $x = Ctx $root
        Invoke-Script $root 'design.ps1' @('-Request', '-Item', '9', '-What', 'seat list') | Out-Null
        Invoke-Script $root 'design.ps1' @('-Request', '-Item', '9', '-What', 'night list') | Out-Null
        Invoke-Script $root 'design.ps1' @('-Impact', '-Id', '2', '-Pages', 'Night', '-Boards', 'night') | Out-Null
        (Invoke-Script $root 'design.ps1' @('-Withdrawn', '-Id', '2', '-Reason', 'raised in error')).out | Should -Match 'only a request in Requested or Impact'
        (Invoke-Script $root 'design.ps1' @('-Withdrawn', '-Id', '1')).out | Should -Match 'say why'
        (Invoke-Script $root 'design.ps1' @('-Withdrawn', '-Id', '1', '-Reason', 'raised in error')).out | Should -Match 'design 1 is now Withdrawn'
        $it = & $x.ad.GetItem 9
        $t = InModule { param($c, $i, $a, $r) Test-Move -Config $c -Item $i -To 'Building' -Adapter $a -Root $r -SkipScripts } $root @($x.cfg, $it, $x.ad, $root)
        ($t.failures -join ' ') | Should -Not -Match 'design 1 for this item'
        ($t.failures -join ' ') | Should -Match 'design 2 for this item is in Drawing'
    }
    It 'lets only the chat named DESIGNER, in the main checkout, edit the design folder' {
        $root = New-DesignRepo
        $guardAs = {
            param($title)
            $tr = Join-Path ([IO.Path]::GetTempPath()) "tr-$([guid]::NewGuid().ToString('N').Substring(0,8)).jsonl"
            (@{ type = 'custom-title'; customTitle = $title } | ConvertTo-Json -Compress) | Set-Content $tr
            $j = @{ tool_name = 'Edit'; cwd = $root; transcript_path = $tr; tool_input = @{ file_path = (Join-Path $root 'docs/design/home.md') } } | ConvertTo-Json -Compress
            $o = $j | pwsh -NoProfile -File (Join-Path $script:scripts 'guard.ps1') 2>&1
            @{ code = $LASTEXITCODE; out = ($o -join ' ') }
        }
        $w = & $guardAs 'MANAGER - repo'
        $w.code | Should -Be 2
        $w.out | Should -Match 'only the UX designer changes'
        (& $guardAs 'DESIGNER - repo').out | Should -Not -Match 'only the UX designer changes'
    }
    It 'turns the UX designer off with "designer": false, and defaults its folder to docs/design-canvas' {
        $root = New-Repo @((Item 9 'Specified'))
        $j = @{ tool_name = 'Edit'; cwd = $root; tool_input = @{ file_path = (Join-Path $root 'docs/design-canvas/home.md') } } | ConvertTo-Json -Compress
        ($j | pwsh -NoProfile -File (Join-Path $script:scripts 'guard.ps1') 2>&1) -join ' ' | Should -Match 'only the UX designer changes'
        $wf = Join-Path $root '.specify/memory/workflow.json'
        $c = Get-Content $wf -Raw | ConvertFrom-Json -AsHashtable; $c.designer = $false; $c | ConvertTo-Json -Depth 10 | Set-Content $wf
        ($j | pwsh -NoProfile -File (Join-Path $script:scripts 'guard.ps1') 2>&1) -join ' ' | Should -Not -Match 'only the UX designer changes'
        $o = Invoke-Script $root 'design.ps1' @('-Request', '-Item', '9', '-What', 'x')
        $o.code | Should -Be 1
        $o.out | Should -Match 'no UX designer'
    }
    It 'lets a design: commit go to main only when it touches the design folder, specs and READMEs' {
        $root = New-DesignRepo
        $bare = Join-Path ([IO.Path]::GetTempPath()) "bare-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        git init -q --bare $bare; git -C $root remote add origin $bare
        git -C $root -c user.name=t -c user.email=t@t add -A; git -C $root -c user.name=t -c user.email=t@t commit -q -m 'chore: setup'; git -C $root push -q origin main 2>$null
        $push = { $j = @{ tool_name = 'PowerShell'; cwd = $root; tool_input = @{ command = 'git push' } } | ConvertTo-Json -Compress; $o = $j | pwsh -NoProfile -File (Join-Path $script:scripts 'guard.ps1') 2>&1; @{ code = $LASTEXITCODE; out = ($o -join ' ') } }
        'home' | Set-Content (Join-Path $root 'docs/design/home.md')
        git -C $root add -A; git -C $root -c user.name=t -c user.email=t@t commit -q -m 'design: home board'
        (& $push).code | Should -Not -Be 2
        'x' | Set-Content (Join-Path $root 'src.cs')
        git -C $root add -A; git -C $root -c user.name=t -c user.email=t@t commit -q -m 'design: and some code'
        $r = & $push
        $r.code | Should -Be 2
        $r.out | Should -Match 'touches src\.cs, outside the design folder'
    }
}

Describe 'the architecture workflow: each move is checked by arch.ps1' {
    BeforeAll {
        function New-ArchRepo {
            $root = New-Repo @((Item 9 'Specified'))
            New-Item -ItemType Directory -Force (Join-Path $root 'docs/specs/seating'), (Join-Path $root '.specify/reviews') | Out-Null
            'Seat: a place at a table.' | Set-Content (Join-Path $root 'docs/specs/lexicon.md')
            $root
        }
        # The record the architecture gate leaves for a report it wrote (arch_gate.py); ArchGate.Tests.ps1 runs the two together.
        function Set-GateRecord($root, $name, $move, $minutes = 0, $head = "$(git -C $root rev-parse HEAD)".Trim()) {
            New-Item -ItemType Directory -Force (Join-Path $root '.specify/manager/arch-gate') | Out-Null
            @{ move = $move; hash = (Get-FileHash (Join-Path $root ".specify/reviews/$name.md")).Hash; head = $head; at = (Get-Date).ToUniversalTime().AddMinutes($minutes).ToString('o') } | ConvertTo-Json | Set-Content (Join-Path $root ".specify/manager/arch-gate/$name.pass")
        }
        function Invoke-GuardEdit($root, $title, $file) {
            $tr = Join-Path ([IO.Path]::GetTempPath()) "tr-$([guid]::NewGuid().ToString('N').Substring(0,8)).jsonl"
            (@{ type = 'custom-title'; customTitle = $title } | ConvertTo-Json -Compress) | Set-Content $tr
            $j = @{ tool_name = 'Edit'; cwd = $root; transcript_path = $tr; tool_input = @{ file_path = (Join-Path $root $file) } } | ConvertTo-Json -Compress
            $o = $j | pwsh -NoProfile -File (Join-Path $script:scripts 'guard.ps1') 2>&1
            @{ code = $LASTEXITCODE; out = ($o -join ' ') }
        }
    }
    It 'runs a request from Requested to Handed off, refusing a gate that is not met' {
        $root = New-ArchRepo
        git -C $root add -A; git -C $root -c user.name=t -c user.email=t@t commit -q -m 'chore: setup'
        (Invoke-Script $root 'arch.ps1' @('-Request', '-Item', '9', '-What', 'seat contract')).out | Should -Match 'architecture request 1 is now Requested'
        (Invoke-Script $root 'arch.ps1' @('-Impact', '-Id', '1', '-Parts', 'seating module')).out | Should -Match 'list the code'
        (Invoke-Script $root 'arch.ps1' @('-Impact', '-Id', '1', '-Parts', 'seating module,seat contract', '-Code', 'src/Seating')).out | Should -Match 'now Drafting'
        (Invoke-Script $root 'arch.ps1' @('-Drafted', '-Id', '1', '-Artifact', 'seat-v1')).out | Should -Match 'now Checking'
        (Invoke-Script $root 'arch.ps1' @('-Checked', '-Id', '1')).out | Should -Match 'no check report'
        "- seat named twice`n`nOpen findings: 1" | Set-Content (Join-Path $root '.specify/reviews/arch-check-1.md')
        Set-GateRecord $root 'arch-check-1' 'checked'
        (Invoke-Script $root 'arch.ps1' @('-Checked', '-Id', '1')).out | Should -Match 'now Drafting'
        Invoke-Script $root 'arch.ps1' @('-Drafted', '-Id', '1', '-Artifact', 'seat-v2') | Out-Null
        "Open findings: 0" | Set-Content (Join-Path $root '.specify/reviews/arch-check-1.md')
        # A clean report is not taken without the gate's record of it: none, one for another move, an old one, another text.
        $clean = @('-Checked', '-Id', '1'); $not = 'not written by the architecture gate'
        (Invoke-Script $root 'arch.ps1' $clean).out | Should -Match $not
        Set-GateRecord $root 'arch-check-1' 'integrated'; (Invoke-Script $root 'arch.ps1' $clean).out | Should -Match $not
        Set-GateRecord $root 'arch-check-1' 'checked' -5; (Invoke-Script $root 'arch.ps1' $clean).out | Should -Match $not
        Set-GateRecord $root 'arch-check-1' 'checked'; "By hand`nOpen findings: 0" | Set-Content (Join-Path $root '.specify/reviews/arch-check-1.md')
        (Invoke-Script $root 'arch.ps1' $clean).out | Should -Match $not
        (Invoke-Script $root 'arch.ps1' @()).out | Should -Match 'request 1 for #9: Checking'
        Set-GateRecord $root 'arch-check-1' 'checked'
        (Invoke-Script $root 'arch.ps1' $clean).out | Should -Match 'now In review'
        # The approval is checked against what the operator typed; set it directly for the rest of the run.
        $x = InModule { param($r) $script:StoreRoot = $r; $s = Read-BoardState; $a = $s['archs']['1']; $a['state'] = 'Integrating'; $a['approval'] = @{ words = 'ok'; at = (Get-Date).ToUniversalTime().AddMinutes(-1).ToString('o'); head = "$(git -C $r rev-parse HEAD)".Trim() }; Write-BoardState $s } $root @($root)
        (Invoke-Script $root 'arch.ps1' @('-Integrated', '-Id', '1')).out | Should -Match 'no architecture doc'
        'The seating module owns seats. It was previously part of nights.' | Set-Content (Join-Path $root 'docs/specs/seating/architecture.md')
        git -C $root add -A; git -C $root -c user.name=t -c user.email=t@t commit -q -m 'architecture: seating'
        "Open findings: 0" | Set-Content (Join-Path $root '.specify/reviews/arch-check-1.md')
        (Invoke-Script $root 'arch.ps1' @('-Integrated', '-Id', '1')).out | Should -Match $not
        Set-GateRecord $root 'arch-check-1' 'integrated'
        (Invoke-Script $root 'arch.ps1' @('-Integrated', '-Id', '1')).out | Should -Match 'describes the change as a change'
        'The seating module owns seats.' | Set-Content (Join-Path $root 'docs/specs/seating/architecture.md')
        git -C $root add -A; git -C $root -c user.name=t -c user.email=t@t commit -q -m 'architecture: seating'
        Set-GateRecord $root 'arch-check-1' 'integrated'
        (Invoke-Script $root 'arch.ps1' @('-Integrated', '-Id', '1')).out | Should -Match 'now Handed off'
        (Invoke-Script $root 'arch.ps1' @('-HandedOff', '-Id', '1', '-Told', 'WKR-9')).out | Should -Match '-Items none'
        (Invoke-Script $root 'arch.ps1' @('-HandedOff', '-Id', '1', '-Told', 'WKR-9', '-Items', '12')).out | Should -Match 'items for the code: 12'
    }
    It 'holds the item out of Ready while its architecture request is open' {
        $root = New-ArchRepo; $x = Ctx $root
        Invoke-Script $root 'arch.ps1' @('-Request', '-Item', '9', '-What', 'seat contract') | Out-Null
        $it = & $x.ad.GetItem 9
        $t = InModule { param($c, $i, $a, $r) Test-Move -Config $c -Item $i -To 'Building' -Adapter $a -Root $r -SkipScripts } $root @($x.cfg, $it, $x.ad, $root)
        ($t.failures -join ' ') | Should -Match 'architecture request 1 for this item is in Requested'
    }
    It 'closes a request replaced by a later one handed off for the same item, and only then lets the item go' {
        $root = New-ArchRepo; $x = Ctx $root
        InModule { param($r) $script:StoreRoot = $r; $s = Read-BoardState
            $n = { param($item, $state, $raised, $approved) $h = @{ item = $item; what = 'w'; state = $state; moves = @(@{ to = 'Requested'; at = $raised }) }; if ($approved) { $h.approval = @{ at = $approved } }; $h }
            $s['archs'] = @{ '1' = (& $n '9' 'Integrating' '2026-12-01T10:00:00Z'); '2' = (& $n '9' 'Handed off' '2026-12-02T10:00:00Z' '2026-12-03T10:00:00Z')
                '3' = (& $n '8' 'Handed off' '2026-12-02T10:00:00Z' '2026-12-03T10:00:00Z'); '4' = (& $n '9' 'In review' '2026-12-04T10:00:00Z'); '5' = (& $n '9' 'Integrating' '2026-12-05T10:00:00Z' '2026-12-06T10:00:00Z') }
            Write-BoardState $s } $root @($root)
        $by = { param($id, $new) (Invoke-Script $root 'arch.ps1' @('-Replaced', '-Id', $id, '-By', $new)).out }
        & $by 1 3 | Should -Match 'is for #8, not #9'
        & $by 1 5 | Should -Match 'is in Integrating, not Handed off'
        & $by 4 2 | Should -Match 'was not approved after request 4 was raised'
        & $by 2 2 | Should -Match 'only an open request'
        & $by 1 7 | Should -Match 'name the request'
        & $by 1 2 | Should -Match 'request 1 is now Replaced'
        (Invoke-Script $root 'arch.ps1' @()).out | Should -Match 'request 1 for #9: Replaced by 2'
        $it = & $x.ad.GetItem 9
        $t = InModule { param($c, $i, $a, $r) Test-Move -Config $c -Item $i -To 'Building' -Adapter $a -Root $r -SkipScripts } $root @($x.cfg, $it, $x.ad, $root)
        ($t.failures -join ' ') | Should -Not -Match 'architecture request 1 '
        ($t.failures -join ' ') | Should -Match 'architecture request 4 '
    }
    It 'lets only the chat named ARCHITECT, in the main checkout, edit the architecture docs, and "architect": false turns it off' {
        $root = New-ArchRepo
        $w = Invoke-GuardEdit $root 'MANAGER - repo' 'docs/specs/seating/contracts.md'
        $w.code | Should -Be 2
        $w.out | Should -Match 'only the architect changes'
        foreach ($f in 'docs/specs/seating/README.md', 'docs/guides/members.md', 'docs/extension-points.md', 'docs/archive/a.md') { (Invoke-GuardEdit $root 'MANAGER - repo' $f).out | Should -Match 'only the architect changes' }
        (Invoke-GuardEdit $root 'ARCHITECT - repo' 'docs/specs/lexicon.md').out | Should -Not -Match 'only the architect changes'
        $wf = Join-Path $root '.specify/memory/workflow.json'
        $c = Get-Content $wf -Raw | ConvertFrom-Json -AsHashtable; $c.architect = $false; $c | ConvertTo-Json -Depth 10 | Set-Content $wf
        (Invoke-GuardEdit $root 'MANAGER - repo' 'docs/specs/lexicon.md').out | Should -Not -Match 'only the architect changes'
        (Invoke-Script $root 'arch.ps1' @('-Request', '-Item', '9', '-What', 'x')).out | Should -Match 'no architect'
    }
    It 'lets an architecture: commit go to main only when it touches the architecture docs, specs and READMEs' {
        $root = New-ArchRepo
        $bare = Join-Path ([IO.Path]::GetTempPath()) "bare-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        git init -q --bare $bare; git -C $root remote add origin $bare
        git -C $root add -A; git -C $root -c user.name=t -c user.email=t@t commit -q -m 'chore: setup'; git -C $root push -q origin main 2>$null
        $push = { $j = @{ tool_name = 'PowerShell'; cwd = $root; tool_input = @{ command = 'git push' } } | ConvertTo-Json -Compress; $o = $j | pwsh -NoProfile -File (Join-Path $script:scripts 'guard.ps1') 2>&1; @{ code = $LASTEXITCODE; out = ($o -join ' ') } }
        'Seats.' | Set-Content (Join-Path $root 'docs/specs/seating/contracts.md')
        git -C $root add -A; git -C $root -c user.name=t -c user.email=t@t commit -q -m 'architecture: seat contract'
        (& $push).code | Should -Not -Be 2
        'x' | Set-Content (Join-Path $root 'src.cs')
        git -C $root add -A; git -C $root -c user.name=t -c user.email=t@t commit -q -m 'architecture: and some code'
        $r = & $push
        $r.code | Should -Be 2
        $r.out | Should -Match 'touches src\.cs, outside the docs'
    }
    It 'checks the architecture review at Done: recorded, unedited, of the current commit, no open blockers' {
        $root = New-ArchRepo
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/items') | Out-Null
        '{"number":9}' | Set-Content (Join-Path $root '.specify/items/current.json')
        git -C $root add -A; git -C $root -c user.name=t -c user.email=t@t commit -q -m 'chore: setup'
        $done = { $o = & pwsh -NoProfile -File (Join-Path $script:scripts 'arch-review-done.ps1') -Root $root 2>&1; @{ code = $LASTEXITCODE; out = ($o -join ' ') } }
        (& $done).out | Should -Match 'no architecture review'
        "- **blocker** names a table 'data'`n`nOpen blockers: 1" | Set-Content (Join-Path $root '.specify/reviews/arch-review-9.md')
        (& $done).out | Should -Match 'never recorded'
        (Invoke-Script $root 'arch.ps1' @('-Reviewed')).out | Should -Match 'not written by the architecture gate'; (& $done).out | Should -Match 'never recorded'
        Set-GateRecord $root 'arch-review-9' 'reviewed' 0 'another commit'; (Invoke-Script $root 'arch.ps1' @('-Reviewed')).out | Should -Match 'not written by the architecture gate'
        Set-GateRecord $root 'arch-review-9' 'reviewed'
        (Invoke-Script $root 'arch.ps1' @('-Reviewed')).code | Should -Be 1
        (& $done).out | Should -Match 'open blockers'
        "Open blockers: 0" | Set-Content (Join-Path $root '.specify/reviews/arch-review-9.md')
        (& $done).out | Should -Match 'edited afterwards'
        Set-GateRecord $root 'arch-review-9' 'reviewed'
        Invoke-Script $root 'arch.ps1' @('-Reviewed') | Out-Null
        (& $done).code | Should -Be 0
    }
}

Describe 'wf-check -Check changed counts only what the step changed (GameKnights #113)' {
    It 'fails when the only change was there before the step started, and passes once the step edits a file' {
        $root = Join-Path ([IO.Path]::GetTempPath()) "sfc-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        git init -q -b main $root; Push-Location $root
        try {
            'a' | Set-Content a.txt; git add a.txt; git -c user.name=t -c user.email=t@t commit -q -m init
            'stray' | Set-Content stray.txt
            New-Item -ItemType Directory -Force .specify | Out-Null
            $files = @{ 'stray.txt' = "$(git hash-object stray.txt)".Trim() }
            @{ head = "$(git rev-parse HEAD)".Trim(); files = $files } | ConvertTo-Json | Set-Content .specify/step-baseline.json
            $out = pwsh -NoProfile -File (Join-Path $script:scripts 'wf-check.ps1') -Id 1 -Check changed -Base HEAD | ConvertFrom-Json
            $out.ok | Should -BeFalse
            'b' | Set-Content a.txt
            $out = pwsh -NoProfile -File (Join-Path $script:scripts 'wf-check.ps1') -Id 1 -Check changed -Base HEAD | ConvertFrom-Json
            $out.ok | Should -BeTrue
        } finally { Pop-Location; Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue }
    }
}
