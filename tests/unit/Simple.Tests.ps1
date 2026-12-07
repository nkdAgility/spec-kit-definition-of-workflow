BeforeAll {
    $repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
    Import-Module (Join-Path $repo 'extensions\engineering-checks\workflow\Workflow.psm1') -Force
    $script:scripts = Join-Path $repo 'extensions\engineering-checks\scripts'

    function New-SimpleBoard([object[]]$Items, [hashtable]$Extra = @{}) {
        $root = Join-Path ([IO.Path]::GetTempPath()) "sw-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/memory') | Out-Null
        $cfg = @{ workflow = 'simple'; board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }; minConfidence = 90 }
        foreach ($k in $Extra.Keys) { $cfg[$k] = $Extra[$k] }
        $cfg | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $root '.specify/memory/workflow.json')
        @{ items = @($Items) } | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $root 'board.json')
        $root
    }
    function Item($id, $state, $type = 'Product Backlog Item', $body = '', $parent = $null, $pr = $null) {
        $i = @{ id = $id; title = "item $id"; type = $type; state = $state; tags = @(); createdAt = '2026-11-01T00:00:00Z'; body = $body; comments = @(); pr = $pr }
        if ($parent) { $i.parent = $parent }
        $i
    }
    function Ctx($root) { $c = Get-WorkflowConfig -Root $root; @{ cfg = $c; ad = (Get-BoardAdapter $c $root); root = $root } }
    function Try-Move($x, $id, $to, $why = 'test', [string]$Words) {
        $it = & $x.ad.GetItem $id
        Test-Move -Config $x.cfg -Item $it -To $to -Adapter $x.ad -Root $x.root -AllItems @(& $x.ad.GetItems) -SkipScripts -Reason $why -OperatorWords $Words
    }
    function Approve($root, $id, $name) {
        & (Get-Module Workflow) { param($r, $i, $n) $script:StoreRoot = $r; Set-StoredApproval $i $n 'yes, the operator' } $root $id $name
    }
    function Record($root, $id, [string]$text) {
        $d = Join-Path $root "specs/$id-thing"; New-Item -ItemType Directory -Force $d | Out-Null
        Set-Content (Join-Path $d 'item.md') $text
    }
}

Describe 'Selecting the simple workflow' {
    It 'loads workflow.simple.json for a repo whose workflow.json says "workflow": "simple", keeping the repo''s own keys' {
        $x = Ctx (New-SimpleBoard @())
        @($x.cfg.order) | Should -Be @('Proposed', 'Approved', 'Specifying', 'Specified', 'Building', 'Validating', 'Accepting', 'Closed')
        $x.cfg.minConfidence | Should -Be 90
        $x.cfg.board.adapter | Should -Be 'file'
        @(Get-WorkflowConfigProblem $x.cfg).Count | Should -Be 0
    }
    It 'keeps the repo''s own WIP limits and merge bar' {
        $x = Ctx (New-SimpleBoard @() @{ wipLimits = @{ Building = 4; Accepting = 9 }; mergeMinConfidence = 93 })
        (Get-StateDef $x.cfg 'Building').wipLimit | Should -Be 4
        (Get-StateDef $x.cfg 'Accepting').wipLimit | Should -BeNullOrEmpty
        @($x.cfg.shifts['Validating>Accepting'].checks | Where-Object { $_.type -eq 'confidence' })[0].min | Should -Be 93
    }
    It 'leaves a repo without it on its own workflow' {
        $root = New-SimpleBoard @(); $c = Get-Content "$root/.specify/memory/workflow.json" -Raw | ConvertFrom-Json -AsHashtable
        $d = Get-Content (Join-Path $repo 'extensions\engineering-checks\workflow\workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
        $d.board = $c.board; $d | ConvertTo-Json -Depth 10 | Set-Content "$root/.specify/memory/workflow.json"
        @((Get-WorkflowConfig -Root $root).order) | Should -Contain 'Refining'
    }
    It 'Specified and Accepting hold no WIP slot; Specifying, Building and Validating do' {
        $x = Ctx (New-SimpleBoard @())
        foreach ($s in 'Specified', 'Accepting', 'Approved', 'Proposed') { (Get-StateDef $x.cfg $s).wipLimit | Should -BeNullOrEmpty }
        foreach ($s in 'Specifying', 'Building', 'Validating') { (Get-StateDef $x.cfg $s).wipLimit | Should -BeGreaterThan 0 }
    }
    It 'gives the short role files only when the simple workflow is selected' {
        $x = Ctx (New-SimpleBoard @())
        Get-RoleFile $x.cfg 'wkr' | Should -Be 'wkr-simple.md'
        Get-RoleFile $x.cfg 'manager' | Should -Be 'manager-simple.md'
        Get-RoleFile (Get-Content (Join-Path $repo 'extensions\engineering-checks\workflow\workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable) 'wkr' | Should -Be 'wkr.md'
        pwsh -NoProfile -File (Join-Path $scripts 'role-file.ps1') -Role manager -Root $x.root | Should -Be 'manager-simple.md'
    }
    It 'the short role files exist, stay short and hold the safety essentials' {
        foreach ($r in 'wkr', 'manager') {
            $p = Join-Path $repo "extensions\engineering-checks\commands\$r-simple.md"
            $t = Get-Content $p -Raw
            @(Get-Content $p).Count | Should -BeLessOrEqual 60
            $t | Should -Match 'Never answer a gate for the operator'
            $t | Should -Match 'Never push to `main`'
            $t | Should -Match 'merge bar'
            Get-Content (Join-Path $repo "extensions\engineering-checks\commands\$r.md") -Raw | Should -Match "role-file\.ps1 -Role $r"
        }
    }
}

Describe 'The simple policies' {
    It 'Proposed -> Approved needs the operator''s recorded item approval' {
        $x = Ctx (New-SimpleBoard @(Item 1 'Proposed'))
        (Try-Move $x 1 'Approved').ok | Should -BeFalse
        Approve $x.root 1 'Item'
        (Try-Move $x 1 'Approved').ok | Should -BeTrue
    }
    It 'Proposed -> Closed needs Done by and his words' {
        $x = Ctx (New-SimpleBoard @(Item 1 'Proposed'))
        ((Try-Move $x 1 'Closed' 'Done by: #12').failures -join "`n") | Should -Match 'already done'
        Approve $x.root 1 'Done'
        (Try-Move $x 1 'Closed' 'Done by: #12').ok | Should -BeTrue
        (Try-Move $x 1 'Closed' 'it is done').ok | Should -BeFalse
    }
    It 'Proposed or Approved -> Removed needs his words and the reason' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Approved')))
        (Try-Move $x 1 'Removed' 'Removed because: dup').ok | Should -BeFalse
        Approve $x.root 1 'Removed'
        (Try-Move $x 1 'Removed' 'no reason line').ok | Should -BeFalse
        $t = Try-Move $x 1 'Removed' 'Removed because: dup'
        $t.ok | Should -BeTrue
        @($t.skipped).Count | Should -Be 0
    }
    It 'In Progress -> Removed also runs the nothing-left check' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Building')))
        Approve $x.root 1 'Removed'
        $t = Try-Move $x 1 'Removed' 'Removed because: dup'
        $t.failures.Count | Should -Be 0
        ($t.skipped -join "`n") | Should -Match 'branch, pull request or worktree'
    }
    It 'Approved -> Specifying needs only a free slot' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Approved'), (Item 2 'Specifying'), (Item 3 'Specifying')))
        ((Try-Move $x 1 'Specifying').failures -join "`n") | Should -Match 'Specifying is full'
        $x = Ctx (New-SimpleBoard @((Item 1 'Approved')))
        (Try-Move $x 1 'Specifying').ok | Should -BeTrue
    }
    It 'Specifying -> Specified needs vertical slices, permanent names and the spec findings check' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Specifying')))
        Record $x.root 1 "# item`n"
        $t = Try-Move $x 1 'Specified'
        ($t.failures -join "`n") | Should -Match 'Permanent names'
        ($t.failures -join "`n") | Should -Match 'Vertical slice'
        ($t.skipped -join "`n") | Should -Match 'architecture reviewer'
    }
    It 'Specified -> Building needs the operator''s acceptance of the spec' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Specified')))
        Record $x.root 1 "Permanent names: None`n"
        ((Try-Move $x 1 'Building').failures -join "`n") | Should -Match 'acceptance of this spec'
    }
    It 'a permanent name needs the operator''s recorded approval' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Approved' 'Bug')))
        Record $x.root 1 "Cause: x`nFix: y`nPermanent names: FooBar`n"
        ((Try-Move $x 1 'Building').failures -join "`n") | Should -Match 'permanent name'
        Approve $x.root 1 'Names'
        (Try-Move $x 1 'Building').failures.Count | Should -Be 0
    }
    It 'Approved -> Building (Bug) needs cause, fix and the repro on main' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Approved' 'Bug')))
        Record $x.root 1 "# bug`n"
        $t = Try-Move $x 1 'Building'
        ($t.failures -join "`n") | Should -Match "'Cause:'"
        ($t.failures -join "`n") | Should -Match "'Fix:'"
        ($t.skipped -join "`n") | Should -Match 'Repro test'
    }
    It 'an item of a parent goes Approved -> Building with its parent, with no bug checks' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Building'), (Item 2 'Approved' 'Bug' '' 1)))
        $t = Try-Move $x 2 'Building'
        $t.failures.Count | Should -Be 0
        @($t.skipped).Count | Should -Be 0
    }
    It 'Building -> Validating needs paths, done checks, the PR check and the diff findings' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Building')))
        Record $x.root 1 "# item`n"
        $t = Try-Move $x 1 'Validating'
        ($t.failures -join "`n") | Should -Match 'paths'
        @($t.skipped).Count | Should -Be 4
    }
    It 'Validating -> Accepting needs the e2e proof, the merge bar and the merge' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Validating' 'Product Backlog Item' "## E2E proof`nConfidence: 80 %`nReasons:`n- ran it`n" $null @{ state = 'OPEN' })))
        $t = Try-Move $x 1 'Accepting'
        ($t.failures -join "`n") | Should -Match 'merge bar'
        ($t.failures -join "`n") | Should -Match 'not merged'
        $x = Ctx (New-SimpleBoard @((Item 1 'Validating' 'Product Backlog Item' "## E2E proof`nConfidence: 95 %`nReasons:`n- ran it`n" $null @{ state = 'MERGED' })))
        (Try-Move $x 1 'Accepting').ok | Should -BeTrue
    }
    It 'Accepting -> Closed needs the operator''s acceptance and the outcome' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Accepting' 'Product Backlog Item' "Outcome: met")))
        ((Try-Move $x 1 'Closed').failures -join "`n") | Should -Match 'acceptance of the result'
    }
    It 'Accepting -> Building needs his reason for rejecting it' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Accepting')))
        (Try-Move $x 1 'Building' 'no').ok | Should -BeFalse
        (Try-Move $x 1 'Building' 'Rejected because: the totals are wrong').ok | Should -BeTrue
    }
    It 'Building or Validating goes back one state with why; never out of Approved or Accepting' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Building'), (Item 2 'Validating'), (Item 4 'Specifying')))
        (Try-Move $x 1 'Specified' 'Back because: spec gap').ok | Should -BeTrue
        (Try-Move $x 1 'Specified' 'gap').ok | Should -BeFalse
        (Try-Move $x 1 'Approved' 'Back because: x').ok | Should -BeFalse
                (Try-Move $x 2 'Building' 'Back because: e2e fails').ok | Should -BeTrue
        (Try-Move $x 4 'Approved' 'Back because: x').ok | Should -BeFalse
        $y = Ctx (New-SimpleBoard @((Item 3 'Building' 'Bug')))
        (Try-Move $y 3 'Approved' 'Back because: x').ok | Should -BeTrue
    }
    It 'Feedback goes Approved -> Closed on the assessment and his decision' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Approved' 'Feedback')))
        Record $x.root 1 "Assessment: worth a PBI`n"
        (Try-Move $x 1 'Closed').ok | Should -BeFalse
        Approve $x.root 1 'Result'
        (Try-Move $x 1 'Closed').ok | Should -BeTrue
        $x = Ctx (New-SimpleBoard @((Item 1 'Approved')))
        (Try-Move $x 1 'Closed').ok | Should -BeFalse
    }
    It 'a parent closes when every child is Closed or Removed' {
        $p = Item 1 'Building'; $p.children = @(2, 3)
        $x = Ctx (New-SimpleBoard @($p, (Item 2 'Closed' 'Product Backlog Item' '' 1), (Item 3 'Building' 'Product Backlog Item' '' 1)))
        (Try-Move $x 1 'Closed').ok | Should -BeFalse
    }
}

Describe 'The simple policy scripts' {
    It 'findings-check passes only for the current spec hash with no open finding' {
        $root = New-SimpleBoard @(); Record $root 7 "spec text"
        $f = Join-Path $root '.specify/reviews/7-spec-findings.md'; New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null
        $h = Get-TextHash (Join-Path $root 'specs/7-thing/item.md')
        "Hash: $h`nOpen findings: 1" | Set-Content $f
        pwsh -NoProfile -File (Join-Path $scripts 'findings-check.ps1') -Id 7 -Kind spec -Root $root | Out-Null; $LASTEXITCODE | Should -Be 1
        "Hash: $h`nOpen findings: 0" | Set-Content $f
        pwsh -NoProfile -File (Join-Path $scripts 'findings-check.ps1') -Id 7 -Kind spec -Root $root | Out-Null; $LASTEXITCODE | Should -Be 0
        Add-Content (Join-Path $root 'specs/7-thing/item.md') 'changed'
        pwsh -NoProfile -File (Join-Path $scripts 'findings-check.ps1') -Id 7 -Kind spec -Root $root | Out-Null; $LASTEXITCODE | Should -Be 1
    }
    It 'pr-check passes only for an open pull request with every check passed' {
        $ok = '[{"number":5,"headRefName":"topic/7-x","statusCheckRollup":[{"conclusion":"SUCCESS"}],"reviewDecision":""}]'
        $bad = '[{"number":5,"headRefName":"topic/7-x","statusCheckRollup":[{"conclusion":"FAILURE"}],"reviewDecision":""}]'
        $rev = '[{"number":5,"headRefName":"topic/7-x","statusCheckRollup":[],"reviewDecision":"CHANGES_REQUESTED"}]'
        pwsh -NoProfile -File (Join-Path $scripts 'pr-check.ps1') -Id 7 -PrJson $ok | Out-Null; $LASTEXITCODE | Should -Be 0
        pwsh -NoProfile -File (Join-Path $scripts 'pr-check.ps1') -Id 7 -PrJson $bad | Out-Null; $LASTEXITCODE | Should -Be 1
        pwsh -NoProfile -File (Join-Path $scripts 'pr-check.ps1') -Id 7 -PrJson $rev | Out-Null; $LASTEXITCODE | Should -Be 1
        pwsh -NoProfile -File (Join-Path $scripts 'pr-check.ps1') -Id 8 -PrJson $ok | Out-Null; $LASTEXITCODE | Should -Be 1
    }
}

Describe 'Migration to the simple workflow' {
    It 'maps each state per the migration table and carries approvals' {
        $wp = @{ WP = @{ words = 'yes' } }
        (Get-SimpleMigration (Item 1 'Refining') $wp $false).to | Should -Be 'Approved'
        (Get-SimpleMigration (Item 1 'Refining') $wp $false).carry.Keys | Should -Contain 'Item'
        (Get-SimpleMigration (Item 1 'Refined') @{} $true).to | Should -Be 'Specifying'
        (Get-SimpleMigration (Item 1 'Refined' 'Bug') @{} $true).to | Should -Be 'Approved'
        Get-SimpleMigration (Item 1 'Specified') @{} | Should -BeNullOrEmpty
        $b = Get-SimpleMigration (Item 1 'Specified' 'Bug') @{ Spec = @{ words = 'agreed' } }
        $b.to | Should -Be 'Building'; $b.carry['Item'].words | Should -Be 'agreed'
        (Get-SimpleMigration (Item 1 'In review') @{}).to | Should -Be 'Validating'
        (Get-SimpleMigration (Item 1 'Validating') @{} $false $true).to | Should -Be 'Accepting'
        Get-SimpleMigration (Item 1 'Validating') @{} $false $false | Should -BeNullOrEmpty
        Get-SimpleMigration (Item 1 'Building') @{} | Should -BeNullOrEmpty
    }
    It 'is a dry run by default, and -Apply moves the items and writes the carried approvals' {
        $root = Join-Path ([IO.Path]::GetTempPath()) "mg-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$root/.specify/memory" | Out-Null
        $d = Get-Content (Join-Path $repo 'extensions\engineering-checks\workflow\workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
        $d.board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }
        $d | ConvertTo-Json -Depth 10 | Set-Content "$root/.specify/memory/workflow.json"
        @{ items = @((Item 1 'In review'), (Item 2 'Refined'), (Item 3 'Closed')) } | ConvertTo-Json -Depth 10 | Set-Content "$root/board.json"
        & (Get-Module Workflow) { param($r) $script:StoreRoot = $r; Set-StoredApproval 2 'WP' 'go' } $root
        $out = pwsh -NoProfile -File (Join-Path $scripts 'migrate-to-simple.ps1') -Root $root
        $out | Should -Contain '#1: In review -> Validating'
        $out | Should -Contain '#2: Refined -> Approved (carries Item approval)'
        (Get-Content "$root/board.json" -Raw | ConvertFrom-Json).items[0].state | Should -Be 'In review'
        pwsh -NoProfile -File (Join-Path $scripts 'migrate-to-simple.ps1') -Root $root -Apply | Out-Null
        $b = Get-Content "$root/board.json" -Raw | ConvertFrom-Json
        $b.items[0].state | Should -Be 'Validating'; $b.items[2].state | Should -Be 'Closed'
        & (Get-Module Workflow) { param($r) $script:StoreRoot = $r; (Get-StoredApproval 2 'Item').words } $root | Should -Be 'go'
    }
}

Describe '#196: Removed -> Approved on the operator''s confirmed words' {
    BeforeAll {
        $script:tx = Join-Path ([IO.Path]::GetTempPath()) "tx-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force $tx | Out-Null
        '{"type":"user","message":{"role":"user","content":"bring 4 back, it was removed by mistake"},"timestamp":"2026-12-07T10:00:00Z"}' | Set-Content "$tx/s.jsonl"
        $script:oldTx = $env:NKDA_TRANSCRIPT_DIR; $env:NKDA_TRANSCRIPT_DIR = $tx
    }
    AfterAll { $env:NKDA_TRANSCRIPT_DIR = $oldTx }
    It 'is refused without a reason or without his words' {
        $x = Ctx (New-SimpleBoard @((Item 4 'Removed')))
        ((Try-Move $x 4 'Approved' '' 'bring 4 back').failures -join "`n") | Should -Match 'no reason'
        ((Try-Move $x 4 'Approved' 'mistake').failures -join "`n") | Should -Match 'no operator words'
    }
    It 'is refused on words he did not say' {
        $x = Ctx (New-SimpleBoard @((Item 4 'Removed')))
        ((Try-Move $x 4 'Approved' 'mistake' 'restore everything').failures -join "`n") | Should -Match 'is not in anything the operator typed'
    }
    It 'moves on his words and records them in board state' {
        $x = Ctx (New-SimpleBoard @((Item 4 'Removed')))
        $r = Move-WorkItem -Config $x.cfg -Id 4 -To 'Approved' -Reason 'removed by mistake' -OperatorWords 'bring 4 back' -Adapter $x.ad -Root $x.root
        $r.ok | Should -BeTrue
        (& $x.ad.GetItem 4).state | Should -Be 'Approved'
        $m = & (Get-Module Workflow) { param($r) $script:StoreRoot = $r; @((Read-BoardState)['4'].moves)[-1] } $x.root
        $m.shift | Should -Be 'Restored'; $m.operatorWords | Should -Be 'bring 4 back'
    }
    It 'still never moves Removed anywhere else' {
        $x = Ctx (New-SimpleBoard @((Item 4 'Removed')))
        ((Try-Move $x 4 'Building' 'x' 'bring 4 back').failures -join "`n") | Should -Match 'finished'
    }
}

Describe '#197: a WIP slot is taken by the worker''s move, not the hand-out' {
    It 'a hand-out holds no slot; the worker''s move into a full state is refused' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Approved'), (Item 2 'Approved'), (Item 3 'Approved')))
        $r = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root
        @($r.pulls).Count | Should -Be 2
        (& $x.ad.GetItem 1).state | Should -Be 'Approved'
        $r2 = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root
        @($r2.pulls).Count | Should -Be 1
        $all = @(& $x.ad.GetItems)
        & $x.ad.SetState (& $x.ad.GetItem 1) 'Specifying'; & $x.ad.SetState (& $x.ad.GetItem 2) 'Specifying'
        ((Try-Move $x 3 'Specifying').failures -join "`n") | Should -Match 'Specifying is full'
    }
}

Describe 'next.ps1 and staffing in the simple workflow' {
    It 'Specified waits on the operator until his acceptance is recorded' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Specified')))
        (Get-NextStep $x.cfg (& $x.ad.GetItem 1) $x.ad $x.root).text | Should -Match 'waits on the operator'
        Approve $x.root 1 'Names'
        (Get-NextStep $x.cfg (& $x.ad.GetItem 1) $x.ad $x.root).text | Should -Match 'still needs'
    }
    It 'Accepting moves on once his acceptance and the outcome are recorded' {
        $x = Ctx (New-SimpleBoard @((Item 1 'Accepting' 'Product Backlog Item' 'Outcome: met')))
        Approve $x.root 1 'Result'
        (Get-NextStep $x.cfg (& $x.ad.GetItem 1) $x.ad $x.root).text | Should -Match 'retrospective|move on'
    }
}
