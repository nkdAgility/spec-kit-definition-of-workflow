BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    $repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    Import-Module (Join-Path $repo 'extensions/workflow-gates/workflow/Workflow.psm1') -Force
    $script:guard = Join-Path $repo 'extensions/workflow-gates/scripts/guard.ps1'

    function New-Board([object[]]$Items) {
        $root = Join-Path ([IO.Path]::GetTempPath()) "wf-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/memory') | Out-Null
        $cfg = Get-Content (Join-Path $repo 'extensions/workflow-gates/workflow/workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
        $cfg.board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }
        $cfg | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $root '.specify/memory/workflow.json')
        @{ items = @($Items) } | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $root 'board.json')
        "Outcome: the test product outcome
Words: the test words" | Set-Content (Join-Path $root '.specify/memory/product-outcome.md')
        $root
    }
    function Item($id, $state, $body = '', $type = 'Product Backlog Item', $tags = @(), $created = '2026-11-01T00:00:00Z') {
        @{ id = $id; title = "item $id"; type = $type; state = $state; tags = @($tags); createdAt = $created; body = $body; comments = @(); pr = $null }
    }
    function Ctx($root) { $c = Get-WorkflowConfig -Root $root; @{ cfg = $c; ad = (Get-BoardAdapter $c $root); root = $root } }
    function Step-Item($x, $id, $to, $why = 'test') { Move-WorkItem -Config $x.cfg -Id $id -To $to -Reason $why -Adapter $x.ad -Root $x.root }
    function StateOf($x, $id) { (& $x.ad.GetItem $id).state }
    # Board state, not evidence lines, holds an item's WKR and Martin's approvals.
    function Set-BoardRecord($root, $id, [string]$Wkr, [switch]$WpApproved, [string]$Worktree, [switch]$Expedite) {
        & (Get-Module Workflow) {
            param($r, $i, $w, $a, $wt, $e)
            $old = $script:StoreRoot; $script:StoreRoot = $r
            try { if ($w) { Set-StoredWkr $i $w }; if ($a) { Set-StoredApproval $i 'WP' 'yes (Martin)' }; if ($wt) { Set-StoredWorktree $i $wt }; if ($e) { Set-StoredApproval $i 'Expedite' 'expedite it, the client is down (Martin)' } } finally { $script:StoreRoot = $old }
        } $root $id $Wkr $WpApproved.IsPresent $Worktree $Expedite.IsPresent
    }
}

Describe 'Item document text drops control characters (#393)' {
    It 'removes BEL and keeps tabs and newlines' {
        & (Get-Module Workflow) { ConvertTo-DocText "a`ab`tc`r`nd`n" } | Should -Be "ab`tc`nd"
    }
}
Describe 'Item documents: files (the default) or issue artifacts, the repo''s choice' {
    BeforeAll {
        $script:ar = Join-Path ([IO.Path]::GetTempPath()) "ar-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$ar/bin" | Out-Null
        # A stand-in gh that keeps issue artifacts, with their versions, in a JSON file.
        @'
$store = Join-Path $PSScriptRoot 'artifacts.json'
$db = if (Test-Path $store) { Get-Content $store -Raw | ConvertFrom-Json -AsHashtable } else { @{} }
$a = @($args | Where-Object { $_ -notin '-R' -and $_ -notmatch '^[\w.-]+/[\w.-]+$' })
function Opt($n) { $i = [array]::IndexOf($a, $n); if ($i -ge 0) { $a[$i + 1] } }
if ($a[0] -ne 'issue' -or $a[1] -ne 'artifact') { exit 1 }
$issue = "$($a[3])"; if (-not $db.ContainsKey($issue)) { $db[$issue] = @() }
$list = @($db[$issue])
switch ($a[2]) {
  'list'   { $list | ForEach-Object { @{ number = $_.number; name = $_.name } } | ConvertTo-Json -AsArray -Compress }
  'create' { $n = $list.Count + 1; $db[$issue] = @($list + @{ number = $n; name = (Opt '--name'); versions = @(@{ version = 1; body = [IO.File]::ReadAllText((Opt '-F')) }) }) }
  'edit'   { $x = $list | Where-Object { "$($_.number)" -eq "$($a[4])" }; $x.versions = @(@($x.versions) + @{ version = @($x.versions).Count + 1; body = [IO.File]::ReadAllText((Opt '-F')) }) }
  'view'   { $x = $list | Where-Object { "$($_.number)" -eq "$($a[4])" }; $v = Opt '--version'
             if ((Opt '--json') -eq 'versions') { @{ versions = @(@($x.versions) | Sort-Object { -[int]$_.version }) } | ConvertTo-Json -Depth 5 -Compress }
             else { $b = if ($v) { (@($x.versions) | Where-Object { "$($_.version)" -eq $v }).body } else { @($x.versions)[-1].body }; @{ body = $b } | ConvertTo-Json -Compress } }
}
$db | ConvertTo-Json -Depth 8 | Set-Content $store
exit 0
'@ | Set-Content "$ar/bin/ghstub.ps1"
        New-GhShim "$ar/bin"
        function New-DocsRepo($mode) {
            $r = Join-Path $ar "repo-$([guid]::NewGuid().ToString('N').Substring(0,6))"
            New-Item -ItemType Directory -Force "$r/.specify/memory", "$r/specs/7-thing/checklists" | Out-Null
            $c = @{ states = @() }; if ($mode) { $c.itemDocs = $mode }
            $c | ConvertTo-Json | Set-Content "$r/.specify/memory/workflow.json"
            "# #7 thing`n`nSpec agreed: yes" | Set-Content "$r/specs/7-thing/item.md"
            "# Spec`n`nversion one" | Set-Content "$r/specs/7-thing/spec.md"
            "- [x] ok" | Set-Content "$r/specs/7-thing/checklists/requirements.md"
            $r
        }
        $script:oldPath = $env:PATH; $env:PATH = Join-BinPath "$ar/bin"
    }
    AfterAll { $env:PATH = $oldPath; Remove-Item -Recurse -Force $ar -ErrorAction SilentlyContinue }
    BeforeEach { Remove-Item "$ar/bin/artifacts.json" -ErrorAction SilentlyContinue }
    It 'keeps files in git by default, and publishes nothing' {
        $r = New-DocsRepo $null
        Get-ItemDocsMode $r | Should -Be 'files'
        @(Publish-ItemDocs $r 7).Count | Should -Be 0
        Test-Path "$ar/bin/artifacts.json" | Should -BeFalse
    }
    It 'publishes each file as an artifact, and edits one only when its text changed' {
        $r = New-DocsRepo 'artifacts'
        $first = @(Publish-ItemDocs $r 7)
        $first | Should -Contain 'created item.md'; $first | Should -Contain 'created spec.md'; $first | Should -Contain 'created checklists_requirements.md'
        @(Publish-ItemDocs $r 7).Count | Should -Be 0
        "# Spec`n`nversion two" | Set-Content "$r/specs/7-thing/spec.md"
        @(Get-ItemDocsDrift $r 7) | Should -Be @('spec.md')
        @(Publish-ItemDocs $r 7) | Should -Be @('updated spec.md')
        @(Get-ItemDocsDrift $r 7).Count | Should -Be 0
        $vs = @(Get-ItemArtifactVersions $r 7 'spec.md')
        $vs.Count | Should -Be 2
        $vs[0] | Should -Match 'version one'; $vs[1] | Should -Match 'version two'
        Get-ItemArtifactText $r 7 'spec.md' -Version 1 | Should -Match 'version one'
    }
    It 'updates the first of two same-named artifacts, then refuses and names the duplicates' {
        $r = New-DocsRepo 'artifacts'
        Publish-ItemDocs $r 7 | Out-Null
        Mock Get-ItemArtifacts -ModuleName Workflow { @(Invoke-Expression 'gh issue artifact list 7 --limit 1000 --json number,name' | ConvertFrom-Json) + @([pscustomobject]@{ number = 99; name = 'spec.md' }) }
        "# Spec`n`nversion three" | Set-Content "$r/specs/7-thing/spec.md"
        { Publish-ItemDocs $r 7 } | Should -Throw '*duplicate artifacts: spec.md (*99)*'
    }
    It 'publishes nothing while a file holds <what>, and names the file and line but never the text' -ForEach @(
        @{ what = 'a Windows home path'; text = 'see C:\Users\PatOperator\repo\x.md' }
        @{ what = 'an escaped Windows home path'; text = '"cwd":"C:\\Users\\PatOperator\\repo"' }
        @{ what = 'a macOS home path'; text = 'see /Users/PatOperator/repo/x.md' }
        @{ what = 'a Linux home path'; text = 'see /home/PatOperator/repo/x.md' }
        @{ what = 'a Git Bash home path'; text = 'see /c/Users/PatOperator/repo' }
        @{ what = 'an encoded project folder'; text = 'projects/C--Users-PatOperator-repo/a.jsonl' }
        @{ what = 'the git user''s full name'; text = 'asked by pat  operator today' }
    ) {
        $r = New-DocsRepo 'artifacts'
        git -C $r init -q; git -C $r config user.name 'Pat Operator'
        "# Spec`n`n$text" | Set-Content "$r/specs/7-thing/spec.md"
        $e = { Publish-ItemDocs $r 7 } | Should -Throw '*nothing was published*spec.md line 3*' -PassThru
        "$e" | Should -Not -Match 'PatOperator|pat  operator'
        Test-Path "$ar/bin/artifacts.json" | Should -BeFalse
    }
    It 'publishes placeholders, build-agent paths, web routes and a first name' {
        $r = New-DocsRepo 'artifacts'
        git -C $r init -q; git -C $r config user.name 'Pat Operator'
        "# Spec`nC:\Users\<name>\x C:\Users\%USERNAME%\x /home/runner/work/x https://x.test/home/night/1 /api/users/12/ Pat asked" | Set-Content "$r/specs/7-thing/spec.md"
        @(Publish-ItemDocs $r 7) | Should -Contain 'created spec.md'
    }
    It 'reads the record from the issue when there is no working copy' {
        $r = New-DocsRepo 'artifacts'
        Publish-ItemDocs $r 7 | Out-Null
        Remove-Item -Recurse -Force "$r/specs"
        Get-ItemEvidence @{ id = 7; body = ''; comments = @() } $r | Should -Match 'Spec agreed: yes'
    }
    It 'publish-item-docs.ps1 publishes the current item, and does nothing with files' {
        $s = Join-Path $repo 'extensions/workflow-gates/scripts/publish-item-docs.ps1'
        foreach ($mode in 'artifacts', $null) {
            $r = New-DocsRepo $mode
            New-Item -ItemType Directory -Force "$r/.specify/items" | Out-Null
            '{ "number": 7 }' | Set-Content "$r/.specify/items/current.json"
            Push-Location $r
            try { $out = pwsh -NoProfile -File $s 2>&1 | Out-String; $LASTEXITCODE | Should -Be 0 } finally { Pop-Location }
            if ($mode) { $out | Should -Match 'published to #7'; @(Get-ItemDocsDrift $r 7).Count | Should -Be 0 }
            else { $out | Should -Match 'nothing to publish' }
        }
    }
    Context 'the issue''s copy changed since this one was taken' {
        BeforeEach {
            $script:r = New-DocsRepo 'artifacts'; git -C $r init -q
            $script:spec = "$r/specs/7-thing/spec.md"
            "# Spec`n`nline a`n`nline b" | Set-Content $spec
            Publish-ItemDocs $r 7 | Out-Null
            # Someone else changes line b on the issue.
            function Set-OnIssue([string]$Text) { $Text | Set-Content "$ar/new.md"; $n = @(Get-ItemArtifacts $r 7 | Where-Object name -eq 'spec.md')[0].number; gh issue artifact edit 7 $n -F "$ar/new.md" | Out-Null }
            Set-OnIssue "# Spec`n`nline a`n`nline b checked"
        }
        It 'is never overwritten by a copy nobody changed: the local copy is updated' {
            @(Publish-ItemDocs $r 7 3>$null).Count | Should -Be 0
            Get-ItemArtifactText $r 7 'spec.md' | Should -Match 'line b checked'; Get-Content $spec -Raw | Should -Match 'line b checked'
            "# Spec`n`nline a2`n`nline b checked" | Set-Content $spec
            @(Publish-ItemDocs $r 7) | Should -Be @('updated spec.md')
        }
        It 'refuses a copy changed here too, publishes the others, and takes it once it holds both changes' {
            "# Spec`n`nline a2`n`nline b" | Set-Content $spec; '- [ ] new' | Set-Content "$r/specs/7-thing/checklists/requirements.md"
            foreach ($i in 1, 2) { { Publish-ItemDocs $r 7 } | Should -Throw "#7's spec.md was changed on the issue since this copy was taken, and here too. It was not published.*" }
            Get-ItemArtifactText $r 7 'spec.md' | Should -Match 'line b checked'; Get-ItemArtifactText $r 7 'checklists/requirements.md' | Should -Match 'new'
            # Another edit that still leaves out the issue's change does not get through.
            "# Spec`n`nline a3`n`nline b" | Set-Content $spec; { Publish-ItemDocs $r 7 } | Should -Throw '*was not published*'
            "# Spec`n`nline a3`n`nline b checked" | Set-Content $spec
            @(Publish-ItemDocs $r 7) | Should -Be @('updated spec.md'); @(Publish-ItemDocs $r 7).Count | Should -Be 0
        }
        It 'takes a copy from before this was remembered as out of date when it matches an older version, else publishes it' {
            Remove-Item "$r/.git/item-docs-7.json"
            @(Publish-ItemDocs $r 7 3>$null).Count | Should -Be 0; Get-Content $spec -Raw | Should -Match 'line b checked'
            Remove-Item "$r/.git/item-docs-7.json"; 'my own' | Set-Content $spec
            @(Publish-ItemDocs $r 7) | Should -Be @('updated spec.md')
        }
        It 'is restored over a copy nobody changed, and remembered, so a later change here is published' {
            (Restore-ItemDocs $r 7 'thing').restored | Should -Be @('spec.md')
            "# Spec`n`nmine" | Set-Content $spec; (Restore-ItemDocs $r 7 'thing').kept | Should -Contain 'spec.md'
            @(Publish-ItemDocs $r 7) | Should -Be @('updated spec.md')
        }
    }
    It 'names artifacts without the characters GitHub refuses' {
        Get-ArtifactName 'reviews/plan (1)!.md' | Should -Be 'reviews_plan -1--.md'
    }
}

Describe 'States are the repo''s own; only the four categories are core' {
    BeforeAll {
        # A made-up repo with four states of its own and no Spec Kit stages.
        function New-SmallBoard($states, $order, [object[]]$Items) {
            $root = Join-Path ([IO.Path]::GetTempPath()) "sm-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            New-Item -ItemType Directory -Force (Join-Path $root '.specify/memory') | Out-Null
            $cfg = Get-Content (Join-Path $repo 'extensions/workflow-gates/workflow/workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
            $cfg.board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }
            $cfg.states = $states; $cfg.orderBeforeMerge = $order; $cfg.orderAfterMerge = $order; $cfg.Remove('parentOrder')
            $cfg.shifts = @{ 'Proposed>Doing' = @{ name = 'Start'; checks = @() }; 'Doing>Done' = @{ name = 'Finish'; checks = @() }; '*>Removed' = @{ name = 'Remove'; checks = @() } }
            $cfg | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $root '.specify/memory/workflow.json')
            @{ items = @($Items) } | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $root 'board.json')
            $root
        }
        $script:four = @(
            @{ name = 'Proposed'; category = 'Proposed'; kind = 'wait'; wipLimit = $null },
            @{ name = 'Doing'; category = 'In Progress'; kind = 'work'; wipLimit = 1; editsCode = $true },
            @{ name = 'Done'; category = 'Completed'; kind = 'end'; wipLimit = $null },
            @{ name = 'Dropped'; category = 'Removed'; kind = 'end'; wipLimit = $null })
    }
    It 'runs a repo with only four states of its own' {
        $x = Ctx (New-SmallBoard $four @('Proposed', 'Doing', 'Done') @((Item 1 'Proposed'), (Item 2 'Proposed')))
        (Step-Item $x 1 'Doing').ok | Should -BeTrue
        (Step-Item $x 2 'Doing').ok | Should -BeFalse     # Doing is full (1 of 1)
        (Step-Item $x 1 'Done').ok | Should -BeTrue
        (Step-Item $x 2 'Dropped').ok | Should -BeTrue    # the Removed category's state, whatever it is called
        Get-EntryState $x.cfg | Should -Be 'Proposed'
        Get-CategoryState $x.cfg 'Completed' | Should -Be 'Done'
        @(Get-ItemMoves (& $x.ad.GetItem 1))[-1].records | Should -Be 'finished'
    }
    It 'refuses a workflow <name>' -ForEach @(
        @{ name = 'missing a category'; drop = 'Doing'; msg = 'no state is in the In Progress category' },
        @{ name = 'with two Completed states'; extra = @{ name = 'Shipped'; category = 'Completed'; kind = 'end' }; msg = 'Completed category has 2 states' },
        @{ name = 'with a state of no category'; extra = @{ name = 'Odd'; category = 'Later'; kind = 'wait' }; msg = "state 'Odd' has no category" }
    ) {
        $s = @($four | Where-Object { $_.name -ne $drop }); if ($extra) { $s += $extra }
        $order = @($s | Where-Object { $_.kind -ne 'end' -or $_.category -eq 'Completed' } | ForEach-Object { $_.name })
        $root = New-SmallBoard $s $order @()
        { Get-WorkflowConfig -Root $root } | Should -Throw "*$msg*"
    }
    It 'keeps the template working as before: the first work state gives out the worker' {
        $c = Get-WorkflowConfig -Root (New-Board @())
        Get-EntryState $c | Should -Be 'Proposed'
        Get-CategoryState $c 'Completed' | Should -Be 'Closed'
        Get-CategoryState $c 'Removed' | Should -Be 'Removed'
        @('Building', 'Validating', 'In review' | Where-Object { Test-StateFlag $c $_ 'editsCode' }).Count | Should -Be 2
        Test-StateFlag $c 'Specified' 'editsCode' | Should -BeFalse
    }
}

Describe 'Move-WorkItem: the policy decides' {
    It 'moves Proposed -> Approved with no approval line, and writes nothing on the item' {
        $x = Ctx (New-Board @(Item 1 'Proposed'))
        (Step-Item $x 1 'Approved' 'Martin: approve it').ok | Should -BeTrue
        StateOf $x 1 | Should -Be 'Approved'
        @((& $x.ad.GetItem 1).comments).Count | Should -Be 0
        @(Get-ItemMoves (& $x.ad.GetItem 1))[-1].to | Should -Be 'Approved'
    }
    It 'moves when the policy passes, and records the move and its reason on the item' {
        $x = Ctx (New-Board @(Item 1 'Proposed' "Approved: yes, refine it (Martin)"))
        (Step-Item $x 1 'Approved' 'Martin approved refining').ok | Should -BeTrue
        StateOf $x 1 | Should -Be 'Approved'
        $moves = @(Get-ItemMoves (& $x.ad.GetItem 1))
        $moves[-1].to | Should -Be 'Approved'
        $moves[-1].shift | Should -Be 'Decided'
        $moves[-1].reason | Should -Be 'Martin approved refining'
    }
    It 'refuses skipping a state' {
        $x = Ctx (New-Board @(Item 1 'Proposed' "Approved: yes"))
        $r = Step-Item $x 1 'Refining'
        $r.ok | Should -BeFalse
        ($r.failures -join ' ') | Should -Match 'next state is Approved'
    }
    It 'refuses entering a full state' {
        $x = Ctx (New-Board @((Item 1 'Refining'), (Item 2 'Refining'), (Item 3 'Approved')))
        $r = Step-Item $x 3 'Refining'
        $r.ok | Should -BeFalse
        ($r.failures -join ' ') | Should -Match 'Refining is full \(2 of 2\)'
    }
    It 'lets an Expedite item with the operator''s recorded approval enter a full state' {
        $x = Ctx (New-Board @((Item 1 'Refining'), (Item 2 'Refining'), (Item 3 'Approved' '' -tags @('Expedite'))))
        Set-BoardRecord $x.root 3 -Expedite
        $r = Step-Item $x 3 'Refining'
        ($r.failures -join ' ') | Should -Not -Match 'is full'
    }
    It 'holds an item tagged Expedite without the recorded approval at the WIP limit (#147)' {
        $x = Ctx (New-Board @((Item 1 'Refining'), (Item 2 'Refining'), (Item 3 'Approved' '' -tags @('Expedite'))))
        $r = Step-Item $x 3 'Refining'
        ($r.failures -join ' ') | Should -Match 'Refining is full \(2 of 2\)'
    }
    It 'applies type-specific checks only to that type' {
        $body = "## Scope`n`nsrc/a`n`n## Sources read`n`ndocs/a.md`n`n## Rubber duck`n`nexplained`n`n## Architecture check`n`nOpen findings: 0`n`n## Intent and outcome`n`ncan do x`n`n## Feature changed`n`nfeature y`n`n## Permanent names`n`nNone`n`n## Systems touched`n`nworkflow engine`n`n## Vertical slice`n`n### Step 1: can do x`n- Shows: page x`n- Screen: page x`n- API: GET /x`n- MCP: list_x`n- Data: not needed: reads only`n"
        $x = Ctx (New-Board @((Item 1 'Refining' $body 'Bug'), (Item 2 'Refining' $body 'Feedback')))
        Set-BoardRecord $x.root 2 -WpApproved
        (Step-Item $x 1 'Refined').failures | Should -Contain "a Bug needs a 'Reproduction' section from repro-check.ps1: the command run, the main commit it ran on and the failing output, run in the item's own worktree before it had commits ahead of origin/main"
        (Step-Item $x 2 'Refined').ok | Should -BeTrue
    }
    It 'counts only board state: a WKR: line does not assign a worker, and a WP approved: line does not approve' {
        $x = Ctx (New-Board @((Item 1 'Approved' "WKR: WKR-1"), (Item 2 'Refining' "WP approved: yes (Martin)" 'Feedback')))
        $t1 = Test-Move -Config $x.cfg -Item (& $x.ad.GetItem 1) -To 'Refining' -Adapter $x.ad -Root $x.root -SkipScripts
        $t1.failures | Should -Contain 'no WKR is assigned to manage it'
        $t2 = Test-Move -Config $x.cfg -Item (& $x.ad.GetItem 2) -To 'Refined' -Adapter $x.ad -Root $x.root -SkipScripts
        ($t2.failures -join ' ') | Should -Match 'approval of the WP as written is not recorded'
        Set-BoardRecord $x.root 1 'WKR-1'; Set-BoardRecord $x.root 2 -WpApproved
        (Test-Move -Config $x.cfg -Item (& $x.ad.GetItem 1) -To 'Refining' -Adapter $x.ad -Root $x.root -SkipScripts).failures | Should -Not -Contain 'no WKR is assigned to manage it'
        ((Test-Move -Config $x.cfg -Item (& $x.ad.GetItem 2) -To 'Refined' -Adapter $x.ad -Root $x.root -SkipScripts).failures -join ' ') | Should -Not -Match 'approval of the WP'
    }
    It 'treats a section marked open as missing' {
        $x = Ctx (New-Board @(Item 1 'Refining' "## Scope`n`nopen`n`n## Sources read`n`ndocs/a.md" 'Feedback'))
        (Step-Item $x 1 'Refined').failures | Should -Contain "no 'Scope' section (paths and what is out of scope)"
    }
    It 'records started on entering In Progress, and finished on Removed' {
        $x = Ctx (New-Board @(Item 1 'Refined'))
        (Step-Item $x 1 'Specifying').records | Should -Be 'started'
        (Step-Item $x 1 'Removed').ok | Should -BeFalse
        & $x.ad.AddComment (& $x.ad.GetItem 1) 'Removed because: duplicate of #2'
        (Step-Item $x 1 'Removed').records | Should -Be 'finished'
        (Step-Item $x 1 'Specifying').failures | Should -Contain 'Removed is finished; it cannot move'
    }
    It 'blocks the Agreed gate while a question is open' {
        $body = "Spec agreed: yes (Martin)`n`n## Questions`n`n- Q-1 which org? open`n"
        $x = Ctx (New-Board @(Item 1 'Specified' $body))
        (Step-Item $x 1 'Building').failures | Should -Contain "an open question (Q-n) is still waiting for an answer. 'None' or 'Open questions: none' means there are none"
    }
    It 'never moves an item back: Validating cannot return to Building' {
        $x = Ctx (New-Board @(Item 1 'Validating'))
        (Step-Item $x 1 'Building' 'outcome check 2 failed').ok | Should -BeFalse
        StateOf $x 1 | Should -Be 'Validating'
    }
    It 'follows the per-repo order: Validating after merge when the repo says so' {
        $root = New-Board @(Item 1 'Building' "## Output done evidence`n`nok")
        $p = Join-Path $root '.specify/memory/workflow.json'
        $c = Get-Content $p -Raw | ConvertFrom-Json -AsHashtable; $c.validatingBeforeMerge = $false; $c | ConvertTo-Json -Depth 10 | Set-Content $p
        $x = Ctx $root
        $t = Test-Move -Config $x.cfg -Item (& $x.ad.GetItem 1) -To 'Validating' -Adapter $x.ad -Root $root -SkipScripts
        ($t.failures -join ' ') | Should -Match 'next state is In review'
    }
}

Describe 'Invoke-WorkflowManager' {
    It 'pulls oldest first into free slots, Expedite first, and starts a WKR' {
        $x = Ctx (New-Board @(
            (Item 1 'Approved' '' 'Bug' @() '2026-11-01T00:00:00Z'),
            (Item 2 'Approved' '' 'Bug' @() '2026-10-01T00:00:00Z'),
            (Item 3 'Approved' '' 'Bug' @('Expedite') '2026-11-10T00:00:00Z'),
            (Item 4 'Refining')))
        Set-BoardRecord $x.root 3 -Expedite
        $r = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root
        $r.pulls.Count | Should -Be 1
        $r.pulls[0].id | Should -Be 3
        StateOf $x 3 | Should -Be 'Approved'
        StateOf $x 2 | Should -Be 'Approved'
        ($r.actions | Where-Object { $_.action -eq 'start-wkr' }).id | Should -Be 3
    }
    It 'pulls an item tagged Expedite without the recorded approval in the usual order, and lists it under attention (#147)' {
        $x = Ctx (New-Board @(
            (Item 1 'Approved' '' 'Bug' @() '2026-11-01T00:00:00Z'),
            (Item 2 'Approved' '' 'Bug' @() '2026-10-01T00:00:00Z'),
            (Item 3 'Approved' '' 'Bug' @('Expedite') '2026-11-10T00:00:00Z'),
            (Item 4 'Refining')))
        $r = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root
        @($r.pulls.id) | Should -Be @(2)
        @($r.attention | Where-Object { $_.kind -eq 'expedite-unapproved' }).id | Should -Be 3
        Format-AttentionList $r | Should -Match '#3 is tagged Expedite without the operator''s recorded approval; it is pulled in the usual order'
    }
    It 'reports a handed-out item''s start-wkr again while it waits, and keeps its slot counted (#144)' {
        $x = Ctx (New-Board @((Item 1 'Approved' '' 'Bug'), (Item 2 'Approved' '' 'Bug' @() '2026-11-02T00:00:00Z')))
        $cfgPath = Join-Path $x.root '.specify/memory/workflow.json'
        $c = Get-Content $cfgPath -Raw | ConvertFrom-Json -AsHashtable
        ($c.states | Where-Object name -eq 'Refining').wipLimit = 1; $c | ConvertTo-Json -Depth 10 | Set-Content $cfgPath
        $x = Ctx $x.root
        $r1 = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root
        $r1.pulls.id | Should -Be 1
        $r2 = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root
        $r2.pulls | Should -BeNullOrEmpty
        $a = @($r2.actions | Where-Object id -eq 1)
        $a.Count | Should -Be 1
        $a[0].action | Should -Be 'start-wkr'
        $a[0].wkr | Should -Be 'WKR-1'
        @($r2.actions | Where-Object id -eq 2).Count | Should -Be 0
    }
    It 'puts back a built-in Status that no longer matches the state, and leaves matching ones' {
        $x = Ctx (New-Board @((Item 1 'In review'), (Item 2 'Approved')))
        $set = [Collections.Generic.List[object]]::new()
        $inner = $x.ad
        $ad = @{} + $inner
        $ad.GetItems = { @(& $inner.GetItems) | ForEach-Object { $_.stateSet = $true; $_.status = if ($_.id -eq 1) { 'In progress' } else { 'Todo' }; $_ } }.GetNewClosure()
        $ad.StatusFor = { param($s) @{ 'In review' = 'In review'; 'Approved' = 'Todo' }[$s] }
        $ad.SetState = { param($i, $s) $set.Add(@($i.id, $s)); & $inner.SetState $i $s }.GetNewClosure()
        $r = Invoke-WorkflowManager -Config $x.cfg -Adapter $ad -Root $x.root
        @($r.statusFixed).Count | Should -Be 1
        $r.statusFixed[0].id | Should -Be 1
        $r.statusFixed[0].now | Should -Be 'In review'
        ($set | Where-Object { $_[0] -eq 1 -and $_[1] -eq 'In review' }) | Should -Not -BeNullOrEmpty
    }
    It 'never pulls past the WIP limit' {
        $x = Ctx (New-Board @((Item 1 'Refined'), (Item 2 'Refined'), (Item 3 'Refined')))
        $r = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root
        $r.pulls.Count | Should -Be 2
        @((& $x.ad.GetItems) | Where-Object state -eq 'Specifying').Count | Should -Be 0
        # The slots handed out still count: a second pass hands out nothing more.
        (Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root).pulls.Count | Should -Be 0
    }
    It 'reports work whose policy passes as ready for its worker, and never moves it' {
        $ok = "## Scope`n`na`n`n## Sources read`n`nb`n`n## Rubber duck`n`nexplained`n`n## Architecture check`n`nOpen findings: 0`n`n## Intent and outcome`n`ncan do x`n`n## Feature changed`n`nfeature y`n`n## Permanent names`n`nNone`n`n## Systems touched`n`nworkflow engine`n`n## Vertical slice`n`n### Step 1: can do x`n- Shows: page x`n- Screen: page x`n- API: GET /x`n- MCP: list_x`n- Data: not needed: reads only"
        $x = Ctx (New-Board @((Item 1 'Refining' $ok 'Feedback'), (Item 2 'Refining' '' 'Feedback')))
        Set-BoardRecord $x.root 1 -WpApproved
        $r = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root
        StateOf $x 1 | Should -Be 'Refining'
        StateOf $x 2 | Should -Be 'Refining'; @($r.ready | Where-Object id -eq 2).Count | Should -Be 0
        ($r.ready | Where-Object id -eq 1).to | Should -Be 'Refined'
    }
    It 'lists decisions, blocked items and open questions for Martin' {
        $x = Ctx (New-Board @(
            (Item 1 'Proposed'),
            (Item 2 'Specified' "## Questions`n`n- Q-3 which version? open"),
            (Item 3 'Building' '' 'Bug' @('blocked'))))
        $r = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root
        ($r.attention | Where-Object kind -eq 'decision').id | Should -Contain 1
        ($r.attention | Where-Object kind -eq 'question').question | Should -Be 'Q-3'
        ($r.attention | Where-Object kind -eq 'blocked').id | Should -Be 3
        Format-AttentionList $r | Should -Match 'open question \*\*Q-3\*\*'
    }
    It 'flags hung work for one restart, then for Martin' {
        $x = Ctx (New-Board @(Item 1 'Building' '' 'Bug' @() '2026-01-01T00:00:00Z'))
        $r = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root -Now ([datetime]'2027-06-01T00:00:00Z')
        $r.stuck[0].id | Should -Be 1
        ($r.actions | Where-Object action -eq 'restart-step').id | Should -Be 1
        # After a restart the worker gets a full hang window again; only past that is it hung again.
        $r2 = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root -Now ([datetime]'2027-06-01T00:00:00Z').AddDays(2)
        ($r2.attention | Where-Object kind -eq 'hung').id | Should -Be 1
    }
}

Describe 'Passing Output Done and Outcome Done' {
    BeforeAll {
        function Ev($conf, $reasons = "Reasons:`n- blind review clean, one doubt on naming") { "Slice reached: Screen page.razor, API x.cs, MCP tools.cs, Data not needed: reads only`n`n## Output done evidence`n`nConfidence: $conf%`nRaised by: nothing worth the cost`n$reasons`n" }
        function Check($x, $id) { Test-Move -Config $x.cfg -Item (& $x.ad.GetItem $id) -To 'In review' -Adapter $x.ad -Root $x.root -SkipScripts }
    }
    It 'passes manual validation at 85% with reasons' {
        $x = Ctx (New-Board @(Item 1 'Building' (Ev 85)))
        (Check $x 1).failures | Should -Not -Contain 'Output Done manual validation is below the minimum confidence'
    }
    It 'refuses Output Done with no Slice reached line' {
        $x = Ctx (New-Board @(Item 1 'Building' ((Ev 85) -replace '(?m)^Slice reached:[^\n]*\n', '')))
        ((Check $x 1).failures -join ' ') | Should -Match 'Slice reached'
    }
    It 'refuses below 85%' {
        $x = Ctx (New-Board @(Item 1 'Building' (Ev 84)))
        (Check $x 1).failures | Should -Contain 'Output Done manual validation is below the minimum confidence'
    }
    It 'refuses a figure with no reasons' {
        $x = Ctx (New-Board @(Item 1 'Building' (Ev 95 '')))
        (Check $x 1).failures | Should -Contain 'Output Done manual validation is below the minimum confidence'
    }
    It 'runs the build and tests once, as a check on the move to In review' {
        $x = Ctx (New-Board @(Item 1 'Building' (Ev 99)))
        $t = Check $x 1
        $t.skipped | Should -Contain 'the build or the tests do not pass'
        ($t.failures -join ' ') | Should -Not -Match 'real-system checks'
    }
    It 'does not move an item whose build or tests fail to In review' {
        $it = Item 1 'Building' (Ev 99); $it.pr = @{ state = 'OPEN'; isDraft = $true; body = 'Closes #1' }
        $root = New-Board @($it)
        $sd = Join-Path $root '.specify/extensions/workflow-gates/scripts'; New-Item -ItemType Directory -Force $sd, (Join-Path $root 'src') | Out-Null
        Copy-Item (Join-Path $repo 'extensions/workflow-gates/scripts/done-checks.ps1') $sd
        "exit 0" | Set-Content (Join-Path $sd 'docs-check.ps1')
        '{ "build": "exit 7", "test": "exit 0" }' | Set-Content (Join-Path $root '.specify/memory/done-checks.json')
        Push-Location $root
        try { git init -q -b main; git config user.email t@t; git config user.name t; git add -A; git commit -q -m base; git update-ref refs/remotes/origin/main HEAD; 'x' | Set-Content src/a.cs } finally { Pop-Location }
        $x = Ctx $root
        $r = Move-WorkItem -Config $x.cfg -Id 1 -To 'In review' -Reason 'test' -Adapter $x.ad -Root $root
        $r.ok | Should -BeFalse
        ($r.failures -join ' ') | Should -Match 'the build or the tests do not pass'
        ($r.failures -join ' ') | Should -Match 'build failed'
        StateOf $x 1 | Should -Be 'Building'
    }
    It 'a -WhatIf move never starts the policy''s scripts unless asked (#74)' {
        $it = Item 1 'Building' (Ev 99); $it.pr = @{ state = 'OPEN'; isDraft = $true; body = 'Closes #1' }
        $root = New-Board @($it)
        $sd = Join-Path $root '.specify/extensions/workflow-gates/scripts'; New-Item -ItemType Directory -Force $sd | Out-Null
        "'ran' | Set-Content (Join-Path '$root' 'ran.txt'); exit 0" | Set-Content (Join-Path $sd 'done-checks.ps1')
        "exit 0" | Set-Content (Join-Path $sd 'docs-check.ps1')
        "exit 0" | Set-Content (Join-Path $sd 'review-done.ps1')
        "exit 0" | Set-Content (Join-Path $sd 'arch-review-done.ps1')
        $x = Ctx $root
        $r = Move-WorkItem -Config $x.cfg -Id 1 -To 'In review' -Reason 't' -Adapter $x.ad -Root $root -WhatIf
        $r.ok | Should -BeTrue
        $r.skipped | Should -Contain 'the build or the tests do not pass'
        Test-Path (Join-Path $root 'ran.txt') | Should -BeFalse
        (Move-WorkItem -Config $x.cfg -Id 1 -To 'In review' -Reason 't' -Adapter $x.ad -Root $root -WhatIf -RunScripts).ok | Should -BeTrue
        Test-Path (Join-Path $root 'ran.txt') | Should -BeTrue
        StateOf $x 1 | Should -Be 'Building'
    }
}

Describe 'Sync-ItemWatch: questions and blocked' {
    It 'tags an item blocked while a question is open, records the answer, then clears blocked' {
        $root = New-Board @(Item 1 'Specified')
        $x = Ctx $root
        New-Item -ItemType Directory -Force (Join-Path $root '.specify/wkr') | Out-Null
        "# WKR-1`n`n## Questions`n`n- Q-1 which org? (for the reporter) open`n" | Set-Content (Join-Path $root '.specify/wkr/1.md')
        $r = Sync-ItemWatch -Config $x.cfg -Id 1 -Adapter $x.ad -Root $root
        $r.blocked | Should -BeTrue
        (& $x.ad.GetItem 1).tags | Should -Contain 'blocked'
        & $x.ad.AddComment (& $x.ad.GetItem 1) 'Q-1: the target org'
        $r2 = Sync-ItemWatch -Config $x.cfg -Id 1 -Adapter $x.ad -Root $root
        $r2.answered | Should -Contain 'Q-1'
        $r2.newComments | Should -Be 1
        (& $x.ad.GetItem 1).tags | Should -Not -Contain 'blocked'
        Get-Content (Join-Path $root '.specify/wkr/1.md') -Raw | Should -Match 'Q-1 which org\? \(for the reporter\) answered: "the target org"'
    }
    It 'does not count its own move records as new comments' {
        $root = New-Board @(Item 1 'Proposed' 'Approved: yes')
        $x = Ctx $root
        Sync-ItemWatch -Config $x.cfg -Id 1 -Adapter $x.ad -Root $root | Out-Null
        Step-Item $x 1 'Approved' | Out-Null
        (Sync-ItemWatch -Config $x.cfg -Id 1 -Adapter $x.ad -Root $root).newComments | Should -Be 0
    }
    It 'accepts -Once: each run of watch.ps1 is one look (#44)' {
        (Get-Command (Join-Path $repo 'extensions/workflow-gates/scripts/watch.ps1')).Parameters.Keys | Should -Contain 'Once'
    }}

Describe 'A parent: one spec, its items wait in Approved and move with their WP' {
    It 'specifies the parent while its items stay in Approved' {
        $p = Item 1 'Refined'; $p.children = @(2, 3)
        $c2 = Item 2 'Approved'; $c2.parent = 1
        $c3 = Item 3 'Approved'; $c3.parent = 1
        $x = Ctx (New-Board @($p, $c2, $c3))
        $r = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root
        @($r.pulls | ForEach-Object { $_.id }) | Should -Be @(1)
        ($r.pulls | Where-Object id -eq 1).to | Should -Be 'Specifying'
        StateOf $x 2 | Should -Be 'Approved'
        StateOf $x 3 | Should -Be 'Approved'
    }
    It 'moves an item from Approved to Building only while its parent is in Building' {
        $p = Item 1 'Specified'; $p.children = @(2)
        $c2 = Item 2 'Approved'; $c2.parent = 1
        $x = Ctx (New-Board @($p, $c2))
        (Step-Item $x 2 'Building').failures | Should -Contain "the item's parent is not in Building: an item of a parent enters Building only when its WP is started"
        $p2 = Item 1 'Building'; $p2.children = @(2)
        $x2 = Ctx (New-Board @($p2, $c2))
        (Step-Item $x2 2 'Building').ok | Should -BeTrue
    }
    It 'closes the parent from Building once every item is finished and its retrospective is written' {
        $p = Item 1 'Building'; $p.children = @(2, 3)
        $c2 = Item 2 'Closed'; $c2.parent = 1
        $c3 = Item 3 'In review'; $c3.parent = 1
        $x = Ctx (New-Board @($p, $c2, $c3))
        (Step-Item $x 1 'Closed').failures | Should -Contain 'not every item of the parent is Closed or Removed, with at least one Closed'
        $c3.state = 'Removed'
        # The retrospective note is the retro.md artifact on the issue.
        Mock Get-ItemArtifacts -ModuleName Workflow { @([pscustomobject]@{ number = 1; name = 'retro.md' }) }
        $x2 = Ctx (New-Board @($p, $c2, $c3))
        (Step-Item $x2 1 'Closed').ok | Should -BeTrue
    }
    It 'closes an item already done in code from Proposed, with a Done by line' {
        $x = Ctx (New-Board @(Item 1 'Proposed'))
        (Step-Item $x 1 'Closed').failures | Should -Contain "no 'Done by:' line naming the commit or pull request that already did it"
        $x2 = Ctx (New-Board @(Item 1 'Proposed' 'Done by: PR #42'))
        (Step-Item $x2 1 'Closed').ok | Should -BeTrue
    }
}

Describe 'Adoption: reconcile dry run and apply' {
    It 'maps old labels to new states, but only as far as the evidence supports' {
        $x = Ctx (New-Board @(
            (Item 1 'Proposed' '' 'Bug' @('triage')),
            (Item 2 'Proposed' "Approved: yes`n## Scope`n`na`n`n## Sources read`n`nb`n`n## Reproduction`n`nCommit: abcdef1, fails`n`n## Rubber duck`n`nexplained`n`n## Architecture check`n`nOpen findings: 0`n`n## Intent and outcome`n`ncan do x`n`n## Feature changed`n`nfeature y`n`n## Permanent names`n`nNone`n`n## Systems touched`n`nworkflow engine`n`n## Vertical slice`n`n### Step 1: can do x`n- Shows: page x`n- Screen: page x`n- API: GET /x`n- MCP: list_x`n- Data: not needed: reads only" 'Bug' @('state:fixing')),
            (Item 3 'Proposed' '' 'Bug' @('state:in-review'))))
        Set-BoardRecord $x.root 2 'WKR-2' -WpApproved
        & (Get-Module Workflow) { param($r) $script:StoreRoot = $r; Set-StoredRepro 2 'Invoke-Pester tests/x.Tests.ps1' 'abcdef1234567890abcdef1234567890abcdef12' 1 'Expected 1, got 2' 0 } $x.root
        $plan = Get-AdoptionPlan -Config $x.cfg -Adapter $x.ad -Root $x.root
        ($plan | Where-Object id -eq 1).new | Should -Be 'Proposed'
        $p2 = $plan | Where-Object id -eq 2
        $p2.mapped | Should -Be 'Building'
        $p2.new | Should -Be 'Specifying'
        ($p2.missing -join ' ') | Should -Match "End-to-end scenarios"
        ($plan | Where-Object id -eq 3).new | Should -Be 'Approved'   # it was in review: approved before; it waits for a WKR
        Format-AdoptionPlan $plan | Should -Match '\| #2 item 2 \| Bug \| state:fixing \| Building \| \*\*Specifying\*\* \|'
    }
    It 'applies the approved plan, records "adopted from", and removes the old labels' {
        $x = Ctx (New-Board @(Item 1 'Proposed' 'Approved: yes' 'Bug' @('ready')))
        $plan = @(Get-AdoptionPlan -Config $x.cfg -Adapter $x.ad -Root $x.root)
        Invoke-AdoptionApply -Config $x.cfg -Adapter $x.ad -Plan $plan -Root $x.root
        $i = & $x.ad.GetItem 1
        $i.state | Should -Be 'Approved'
        $i.tags | Should -Not -Contain 'ready'
        @(Get-ItemMoves $i)[-1].reason | Should -Be 'adopted from ready'
    }
    It 'sets the state of an item whose state field is empty, even when it already reads as the planned state' {
        # The Hub, 2026-11-30: 280 new issues read as Proposed from their Status, so their NKDA-STATE was never set.
        $x = Ctx (New-Board @(Item 1 'Proposed'))
        $ad = @{} + $x.ad
        $ad.GetItem = { param($id) $i = & $x.ad.GetItem $id; $i.stateSet = $false; $i }.GetNewClosure()
        Invoke-AdoptionApply -Config $x.cfg -Adapter $ad -Plan @(@{ id = 1; new = 'Proposed'; old = 'proposed'; removeTags = @() }) -Root $x.root
        @(Get-ItemMoves (& $x.ad.GetItem 1) | Where-Object { $_.shift -eq 'Adopted' }).Count | Should -Be 1
    }
}

Describe 'docs-check: the docs are reconciled into docs/specs/' {
    BeforeAll {
        $script:docsCheck = Join-Path $repo 'extensions/workflow-gates/scripts/docs-check.ps1'
        function New-Repo {
            $r = Join-Path ([IO.Path]::GetTempPath()) "dc-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            New-Item -ItemType Directory -Force "$r/src/conn", "$r/docs/specs/connectors", "$r/.specify/items", "$r/.specify/wkr" | Out-Null
            Push-Location $r
            git init -q -b main; git config user.email t@t; git config user.name t
            "- connectors: src/conn/" | Set-Content docs/specs/systems.md
            'a' | Set-Content src/conn/a.cs; 'doc' | Set-Content docs/specs/connectors/behaviour.md
            '{"number":1}' | Set-Content .specify/items/current.json; '# WKR-1' | Set-Content .specify/wkr/1.md
            git add -A; git commit -qm base; git checkout -qb wp
            Pop-Location; $r
        }
        function Run($r) { Push-Location $r; pwsh -NoProfile -File $docsCheck *> $null; $c = $LASTEXITCODE; Pop-Location; $c }
    }
    It 'fails when a system changed and its docs did not' {
        $r = New-Repo; 'b' | Set-Content "$r/src/conn/a.cs"; Run $r | Should -Be 1
    }
    It 'passes when the system''s docs changed too' {
        $r = New-Repo; 'b' | Set-Content "$r/src/conn/a.cs"; 'doc 2: the new connector option' | Set-Content "$r/docs/specs/connectors/behaviour.md"
        Add-Content "$r/.specify/wkr/1.md" "## Docs updated`n- connectors: ``docs/specs/connectors/behaviour.md``: the new connector option"; Run $r | Should -Be 0
    }
    It 'passes when the item says the docs are unchanged, with a reason' {
        $r = New-Repo; 'b' | Set-Content "$r/src/conn/a.cs"; Add-Content "$r/.specify/wkr/1.md" "Docs unchanged: connectors: internal rename only`nSpec agreed: yes do it"; Run $r | Should -Be 0
    }
    It 'matches a system by its folder, not by a shared name prefix' {
        $r = New-Repo; New-Item -ItemType Directory -Force "$r/src/conn.other" | Out-Null; 'x' | Set-Content "$r/src/conn.other/b.cs"; Run $r | Should -Be 0
    }
    It 'leaves the item''s spec folder for pr-ready: Output Done does not require it deleted' {
        $r = New-Repo; New-Item -ItemType Directory -Force "$r/specs/001-x" | Out-Null; 's' | Set-Content "$r/specs/001-x/spec.md"; Run $r | Should -Be 0
    }
}

Describe 'guard: board state changes only through the policy' {
    It 'blocks <name>' -ForEach @(
        @{ name = 'adding a state label by hand'; cmd = 'gh issue edit 12 --add-label "state:Building"' },
        @{ name = 'removing a state label by hand'; cmd = 'gh issue edit 12 --remove-label state:Proposed' },
        @{ name = 'editing a project field by hand'; cmd = 'gh project item-edit --id X --field-id Y --single-select-option-id Z' },
        @{ name = 'setting the built-in Status by hand'; cmd = 'gh api graphql -f query="mutation{setIssueStatus(input:{issueId:1,statusId:2}){clientMutationId}}"' }
    ) {
        @{ tool_name = 'Bash'; tool_input = @{ command = $cmd } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard 2>$null
        $LASTEXITCODE | Should -Be 2
    }
    It 'allows ordinary labels and move-state' {
        @{ tool_name = 'Bash'; tool_input = @{ command = 'gh issue edit 12 --add-label Expedite' } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard
        $LASTEXITCODE | Should -Be 0
        @{ tool_name = 'Bash'; tool_input = @{ command = 'pwsh move-state.ps1 -Id 12 -To Building -Reason x' } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard
        $LASTEXITCODE | Should -Be 0
    }
}

Describe 'Shared drift is checked against the commit the repo last synced' {
    BeforeAll {
        $script:sd = Join-Path ([IO.Path]::GetTempPath()) "sd-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$sd/src/extensions/x/scripts", "$sd/tgt/.specify/extensions/x/scripts" | Out-Null
        'v1' | Set-Content "$sd/src/extensions/x/scripts/a.ps1"
        git -C "$sd/src" init -q; git -C "$sd/src" add -A; git -C "$sd/src" -c user.email=t@t -c user.name=t commit -q -m one
        $script:c1 = (git -C "$sd/src" rev-parse HEAD).Trim()
        'v1' | Set-Content "$sd/tgt/.specify/extensions/x/scripts/a.ps1"
        'v2 in progress' | Set-Content "$sd/src/extensions/x/scripts/a.ps1"
    }
    AfterAll { Remove-Item $sd -Recurse -Force -ErrorAction SilentlyContinue }
    It 'passes against the synced commit while nkda-speckit has work in progress' { @(Get-SharedDriftAt "$sd/src" "$sd/tgt" $c1).Count | Should -Be 0 }
    It 'still finds the work in progress against the live checkout' { @(Get-SharedDriftAt "$sd/src" "$sd/tgt" '') | Should -Contain '.specify/extensions/x/scripts/a.ps1' }
    It 'still finds a copy edited by hand' {
        'edited' | Set-Content "$sd/tgt/.specify/extensions/x/scripts/a.ps1"
        try { @(Get-SharedDriftAt "$sd/src" "$sd/tgt" $c1) | Should -Contain '.specify/extensions/x/scripts/a.ps1' } finally { 'v1' | Set-Content "$sd/tgt/.specify/extensions/x/scripts/a.ps1" }
    }
    It 'refuses a sharedCommit that is not a commit' { { Get-SharedDriftAt "$sd/src" "$sd/tgt" 'deadbeef' } | Should -Throw '*not a commit*' }
}

Describe 'Synced nkda-speckit files are control paths in a subscriber repo (#77)' {
    BeforeAll {
        $script:sy = Join-Path ([IO.Path]::GetTempPath()) "sy-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$sy/src/extensions/workflow-gates/commands", "$sy/hub/.specify/memory" | Out-Null
        "---`ndescription: `"The retro`"`n---`nStep one.`n" | Set-Content "$sy/src/extensions/workflow-gates/commands/retro.md" -NoNewline
        git -C "$sy/src" init -q; git -C "$sy/src" add -A; git -C "$sy/src" -c user.email=t@t -c user.name=t commit -q -m one
        $script:sc = (git -C "$sy/src" rev-parse HEAD).Trim()
        $h = "$sy/hub"; git -C $h init -q
        "{ `"sharedCommit`": `"$sc`", `"sharedSource`": `"$($sy.Replace('\', '/'))/src`" }" | Set-Content "$h/.specify/memory/workflow.json"
        # As the sync writes them: the extension's copy and the skill generated from its command.
        New-Item -ItemType Directory -Force "$h/.specify/extensions/workflow-gates/commands", "$h/platform/skills/speckit-workflow-gates-retro" | Out-Null
        Copy-Item "$sy/src/extensions/workflow-gates/commands/retro.md" "$h/.specify/extensions/workflow-gates/commands/retro.md"
        [IO.File]::WriteAllText("$h/platform/skills/speckit-workflow-gates-retro/SKILL.md", (Get-SkillText 'workflow-gates' "$sy/src/extensions/workflow-gates/commands/retro.md"))
        git -C $h add -A; git -C $h -c user.email=t@t -c user.name=t commit -q -m 'sync: nkda-speckit'
        $script:syncCommit = (git -C $h rev-parse HEAD).Trim()
        "---`ndescription: `"The retro`"`n---`nStep one, edited by hand.`n" | Set-Content "$h/.specify/extensions/workflow-gates/commands/retro.md" -NoNewline
        git -C $h add -A; git -C $h -c user.email=t@t -c user.name=t commit -q -m 'chore: tweak retro'
        $script:handCommit = (git -C $h rev-parse HEAD).Trim()
    }
    AfterAll { Remove-Item $sy -Recurse -Force -ErrorAction SilentlyContinue }
    It 'knows the synced paths' {
        Test-IsSyncedPath '.specify/extensions/workflow-gates/commands/retro.md' | Should -BeTrue
        Test-IsSyncedPath 'platform/capabilities/skills/speckit-workflow-gates-retro/SKILL.md' | Should -BeTrue
        Test-IsSyncedPath '.specify/memory/workflow.json' | Should -BeFalse
        Test-IsSyncedPath 'system/app/a.cs' | Should -BeFalse
    }
    It 'passes the sync''s own commit and refuses a commit that edits a synced file by hand' {
        Get-SyncedChangeRefusal "$sy/hub" $syncCommit "$sy/src" | Should -BeNullOrEmpty
        Get-SyncedChangeRefusal "$sy/hub" $handCommit "$sy/src" | Should -Match 'only the nkda-speckit sync changes it'
    }
    It 'the guard refuses an edit to <f>' -ForEach @(
        @{ f = '.specify/extensions/workflow-gates/commands/retro.md' }, @{ f = 'platform/skills/speckit-workflow-gates-retro/SKILL.md' }
    ) {
        @{ tool_name = 'Edit'; tool_input = @{ file_path = (Join-Path "$sy/hub" $f) }; cwd = "$sy/hub" } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard 2>$null
        $LASTEXITCODE | Should -Be 2
    }
}

Describe 'outcomeSeen: Martin has seen each outcome working' {
    It 'keeps an item in Validating until a Seen: line, when the repo sets outcomeSeen' {
        $root = New-Board @(Item 1 'Validating')
        $p = Join-Path $root '.specify/memory/workflow.json'; $c = Get-Content $p -Raw | ConvertFrom-Json -AsHashtable; $c.outcomeSeen = $true; $c | ConvertTo-Json -Depth 10 | Set-Content $p
        $x = Ctx $root
        $t = Test-Move -Config $x.cfg -Item (& $x.ad.GetItem 1) -To 'Closed' -Adapter $x.ad -Root $root -SkipScripts
        $t.failures | Should -Contain "no 'Seen:' line: the operator has not yet seen each outcome working, in his words"
    }
    It 'asks for no Seen: line when the repo does not set outcomeSeen' {
        $x = Ctx (New-Board @(Item 1 'Validating'))
        $t = Test-Move -Config $x.cfg -Item (& $x.ad.GetItem 1) -To 'In review' -Adapter $x.ad -Root $x.root -SkipScripts
        $t.failures | Should -Not -Contain "no 'Seen:' line: the operator has not yet seen each outcome working, in his words"
    }
}

Describe 'Pull order: Expedite, then the current focus, then the oldest' {
    BeforeAll {
        function New-I($id, $at, $tags) { @{ id = $id; state = 'Refined'; createdAt = $at; tags = @($tags); comments = @(); body = '' } }
        $script:items = @(
            (New-I 1 '2026-11-01T00:00:00Z' @()),
            (New-I 2 '2026-11-05T00:00:00Z' @('focus-x')),
            (New-I 3 '2026-11-09T00:00:00Z' @('Expedite')))
        # Only item 3 has the operator's recorded Expedite approval, in this board state.
        $script:poRoot = Join-Path ([IO.Path]::GetTempPath()) "po-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force $poRoot | Out-Null
        function Get-OrderIds($cfg, $list) {
            & (Get-Module Workflow) { param($r, $c, $l) $old = $script:StoreRoot; $script:StoreRoot = $r; try { @(Get-PullOrder $c $l | ForEach-Object { $_.id }) } finally { $script:StoreRoot = $old } } $poRoot $cfg $list
        }
        & (Get-Module Workflow) { param($r) $old = $script:StoreRoot; $script:StoreRoot = $r; try { Set-StoredApproval 3 'Expedite' 'expedite it (Martin)' } finally { $script:StoreRoot = $old } } $poRoot
    }
    AfterAll { Remove-Item $poRoot -Recurse -Force -ErrorAction SilentlyContinue }
    It 'pulls Expedite, then focus, then oldest' {
        $cfg = @{ tags = @{ expedite = 'Expedite'; focus = 'focus-x' } }
        Get-OrderIds $cfg $items | Should -Be @(3, 2, 1)
    }
    It 'keeps Expedite then oldest when the repo sets no focus tag' {
        $cfg = @{ tags = @{ expedite = 'Expedite' } }
        Get-OrderIds $cfg $items | Should -Be @(3, 1, 2)
    }
    It 'ignores the Expedite tag without the operator''s recorded approval (#147)' {
        $cfg = @{ tags = @{ expedite = 'Expedite'; focus = 'focus-x' } }
        $other = @((New-I 1 '2026-11-01T00:00:00Z' @()), (New-I 2 '2026-11-05T00:00:00Z' @('focus-x')), (New-I 4 '2026-10-01T00:00:00Z' @('Expedite')))
        Get-OrderIds $cfg $other | Should -Be @(2, 4, 1)
    }
}

Describe 'Get-AssumptionProblem: every assumption listed and checked once (#148)' {
    It 'needs the section, and each line Validated or Not validated' {
        Get-AssumptionProblem "## Scope`n`nx" | Should -Be 'no Assumptions section'
        Get-AssumptionProblem "## Assumptions`n`nNone" | Should -BeNullOrEmpty
        Get-AssumptionProblem "## Assumptions`n`n- a. Validated: test T`n- b. Validated: ran it" | Should -BeNullOrEmpty
        Get-AssumptionProblem "## Assumptions`n`n- a. Validated: test T`n- b holds" | Should -Match 'neither'
        Get-AssumptionProblem "## Assumptions`n`n- a. Not validated: no access" | Should -Match 'is not validated'
        Get-AssumptionProblem "## Assumptions`n`n- a. Not validated: no access" -AllowNotValidated | Should -BeNullOrEmpty
    }
}

Describe 'Workflow steps name no state; state names match in any case' {
    It 'no workflow or overlay moves an item to a named state' {
        $hits = @(Get-ChildItem (Join-Path $repo 'workflows') -Recurse -Filter *.yml | Select-String -Pattern 'advance\.ps1[^"]*-To\s')
        $hits.Count | Should -Be 0
    }
    It 'finds a state whatever the case of its name' {
        Get-StateIndex @('Refined', 'Building', 'Closed') 'building' | Should -Be 1
        Get-StateIndex @('Refined', 'building') 'Refined' | Should -Be 0
        Get-StateIndex @('Refined') 'Validating' | Should -Be -1
    }
}

Describe 'operatorOnly: commands reserved for the operator' {
    BeforeAll {
        $script:op = Join-Path ([IO.Path]::GetTempPath()) "op-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        function New-OpRepo($list) {
            $r = Join-Path $op ([guid]::NewGuid().ToString('N').Substring(0,6))
            New-Item -ItemType Directory -Force "$r/.specify/memory" | Out-Null
            git init -q -b main $r 2>$null
            $cfg = @{ states = @() }; if ($null -ne $list) { $cfg.operatorOnly = $list }
            $cfg | ConvertTo-Json -Depth 5 | Set-Content "$r/.specify/memory/workflow.json"
            $r
        }
        function Invoke-Op($r, $cmd) {
            @{ tool_name = 'PowerShell'; cwd = $r; tool_input = @{ command = $cmd } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard 2>$null | Out-Null
            $LASTEXITCODE
        }
        $script:apply = @(@{ name = 'Apply'; match = @('*release.ps1* -Apply*'); why = 'writes to LIVE' })
    }
    AfterAll { Remove-Item -Recurse -Force $op -ErrorAction SilentlyContinue }
    It 'refuses a reserved command, also inside a chain and in any case' {
        $r = New-OpRepo $apply
        Invoke-Op $r 'pwsh ./scripts/release.ps1 -Apply' | Should -Be 2
        Invoke-Op $r 'cd x; pwsh ./scripts/RELEASE.ps1 -apply -Ring live' | Should -Be 2
    }
    It 'allows a command that is not reserved' {
        $r = New-OpRepo $apply
        Invoke-Op $r 'pwsh ./scripts/release.ps1 -WhatIf' | Should -Be 0
    }
    It 'reserves nothing by default' {
        $r = New-OpRepo $null
        Invoke-Op $r 'pwsh ./scripts/release.ps1 -Apply' | Should -Be 0
    }
    It 'allows a reserved resume with allowWhenApproved once the approval for the paused gate is recorded' {
        $resume = @(@{ name = 'Resume'; match = @('*specify workflow resume*'); allowWhenApproved = $true })
        $r = New-OpRepo $resume
        New-Item -ItemType Directory -Force "$r/.specify/items", "$r/.specify/workflows/runs/ab12cd34" | Out-Null
        '{"number":5}' | Set-Content "$r/.specify/items/current.json"
        @{ run_id = 'ab12cd34'; status = 'paused'; current_step_id = 'approve-wp' } | ConvertTo-Json | Set-Content "$r/.specify/workflows/runs/ab12cd34/state.json"
        Invoke-Op $r 'specify workflow resume ab12cd34' | Should -Be 2
        Set-BoardRecord $r 5 -WpApproved
        Invoke-Op $r 'specify workflow resume ab12cd34' | Should -Be 0
        # A spec review gate needs the Spec approval.
        @{ run_id = 'ab12cd34'; status = 'paused'; current_step_id = 'review-plan' } | ConvertTo-Json | Set-Content "$r/.specify/workflows/runs/ab12cd34/state.json"
        Invoke-Op $r 'specify workflow resume ab12cd34' | Should -Be 2
        Set-StoredSpecApproval $r 5 'yes build it' 'specs/5-x/spec.md' ('0' * 64)
        Invoke-Op $r 'specify workflow resume ab12cd34' | Should -Be 0
    }
    It 'refuses a reserved resume without allowWhenApproved, even with the approval recorded' {
        $r = New-OpRepo @(@{ name = 'Resume'; match = @('*specify workflow resume*') })
        New-Item -ItemType Directory -Force "$r/.specify/items", "$r/.specify/workflows/runs/ab12cd34" | Out-Null
        '{"number":5}' | Set-Content "$r/.specify/items/current.json"
        @{ run_id = 'ab12cd34'; status = 'paused'; current_step_id = 'approve-wp' } | ConvertTo-Json | Set-Content "$r/.specify/workflows/runs/ab12cd34/state.json"
        Set-BoardRecord $r 5 -WpApproved
        Invoke-Op $r 'specify workflow resume ab12cd34' | Should -Be 2
    }
    It 'refuses an allowWhenApproved that is not true or false' {
        $base = @{ states = @(@{ name = 'P'; category = 'Proposed' }, @{ name = 'I'; category = 'In Progress' }, @{ name = 'C'; category = 'Completed' }, @{ name = 'R'; category = 'Removed' }); order = @('P', 'I', 'C') }
        $base.operatorOnly = @(@{ name = 'Resume'; match = @('*resume*'); allowWhenApproved = 'yes' })
        (Get-WorkflowConfigProblem $base) | Should -Contain "the operatorOnly entry 'Resume' has an allowWhenApproved that is not true or false"
        $base.operatorOnly = @(@{ name = 'Resume'; match = @('*resume*'); allowWhenApproved = $true })
        @(Get-WorkflowConfigProblem $base).Count | Should -Be 0
    }
    It 'refuses a workflow whose entry has no name or no match' {
        $base = @{ states = @(@{ name = 'P'; category = 'Proposed' }, @{ name = 'I'; category = 'In Progress' }, @{ name = 'C'; category = 'Completed' }, @{ name = 'R'; category = 'Removed' }); order = @('P', 'I', 'C') }
        $c = $base.Clone(); $c.operatorOnly = @(@{ name = 'Apply'; match = @() })
        (Get-WorkflowConfigProblem $c) | Should -Contain "the operatorOnly entry 'Apply' has no match"
        $c.operatorOnly = @(@{ match = @('*x*') })
        (Get-WorkflowConfigProblem $c) | Should -Contain 'an operatorOnly entry has no name'
        $c.operatorOnly = $apply
        @(Get-WorkflowConfigProblem $c).Count | Should -Be 0
    }
}

Describe 'guard: direct pushes to main follow the repo''s directToMain setting' {
    BeforeAll {
        $script:dm = Join-Path ([IO.Path]::GetTempPath()) "dm-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        function New-DmRepo($name, $setting) {
            $o = "$dm/$name.git"; $r = "$dm/$name"
            git init -q --bare -b main $o 2>$null; git init -q -b main $r 2>$null
            git -C $r config user.email t@t; git -C $r config user.name t; git -C $r remote add origin $o
            New-Item -ItemType Directory -Force "$r/.specify/memory" | Out-Null
            $cfg = @{ states = @() }; if ($setting) { $cfg.directToMain = $setting }
            $cfg | ConvertTo-Json -Depth 5 | Set-Content "$r/.specify/memory/workflow.json"
            git -C $r add -A; git -C $r commit -q -m 'chore: start'; git -C $r push -q origin main 2>$null
            $r
        }
        function Add-Commit($r, $file, $msg) {
            New-Item -ItemType Directory -Force (Split-Path "$r/$file") | Out-Null
            "x$([guid]::NewGuid())" | Set-Content "$r/$file"; git -C $r add -A; git -C $r commit -q -m $msg
        }
        function Invoke-Push($r, $cmd = 'git push') {
            @{ tool_name = 'PowerShell'; cwd = $r; tool_input = @{ command = $cmd } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard 2>$null | Out-Null
            $LASTEXITCODE
        }
        $script:hubSetting = @{ allowed = $true; only = 'fix'; paths = @('system/**'); never = @('specs/**', 'platform/development/**', '.specify/**') }
    }
    AfterAll { Remove-Item -Recurse -Force $dm -ErrorAction SilentlyContinue }
    It 'still refuses migration-tools (no setting): a plain push and a named push to main' {
        $r = New-DmRepo 'admt' $null
        Add-Commit $r 'system/a.cs' 'fix(core): a bug'
        Invoke-Push $r 'git push' | Should -Be 2
        Invoke-Push $r 'git push origin main' | Should -Be 2
        Invoke-Push $r 'git push -u origin HEAD:refs/heads/topic/1-x' | Should -Be 0
    }
    It 'allows the Hub a product fix pushed as local main' {
        $r = New-DmRepo 'hub1' $hubSetting
        Add-Commit $r 'system/app/a.cs' 'fix(hub/app): a bug'
        Invoke-Push $r 'git push' | Should -Be 0
        Invoke-Push $r 'git push origin main' | Should -Be 0
    }
    It 'refuses the Hub <name>' -ForEach @(
        @{ name = 'a fix touching content outside the paths'; file = 'content/a.md'; msg = 'fix(hub/content): typo' },
        @{ name = 'a fix touching a spec'; file = 'specs/1-x/spec.md'; msg = 'fix(hub/app): spec' },
        @{ name = 'a docs commit'; file = 'system/a.md'; msg = 'docs: notes' }
    ) {
        $r = New-DmRepo "hub-$([guid]::NewGuid().ToString('N').Substring(0,6))" $hubSetting
        Add-Commit $r $file $msg
        Invoke-Push $r 'git push' | Should -Be 2
    }
    It 'refuses the Hub a refspec, --tags or a force push to main' {
        $r = New-DmRepo 'hub2' $hubSetting
        Add-Commit $r 'system/a.cs' 'fix(hub/app): a bug'
        Invoke-Push $r 'git push origin HEAD:main' | Should -Be 2
        Invoke-Push $r 'git push --tags' | Should -Be 2
        Invoke-Push $r 'git push --force' | Should -Be 2
    }
    Context 'several kinds, each with its own paths' {
        BeforeAll {
            $script:kindSetting = @{ allowed = $true; never = @('specs/**'); kinds = @(
                @{ name = 'fix'; prefix = 'fix'; paths = @('system/**') },
                @{ name = 'control'; prefix = 'control'; paths = @('.claude/**', 'platform/agents.md') },
                @{ name = 'content'; prefix = 'content'; paths = @('content/**', 'work/ideas/**') }) }
        }
        It 'allows <msg> on <file>' -ForEach @(
            @{ file = 'system/a.cs'; msg = 'fix(app): a bug' },
            @{ file = '.claude/hooks/x.ps1'; msg = 'control: hook' },
            @{ file = 'work/ideas/x/index.md'; msg = 'content: idea' }
        ) {
            $r = New-DmRepo "k-$([guid]::NewGuid().ToString('N').Substring(0,6))" $kindSetting
            Add-Commit $r $file $msg
            Invoke-Push $r 'git push' | Should -Be 0
        }
        It 'refuses <name>' -ForEach @(
            @{ name = 'a content commit on product code'; file = 'system/a.cs'; msg = 'content: sneaky' },
            @{ name = 'a fix on content'; file = 'content/a.md'; msg = 'fix: typo' },
            @{ name = 'an unlisted kind'; file = 'system/a.cs'; msg = 'feat: new' },
            @{ name = 'a listed kind on a never path'; file = 'specs/1-x/spec.md'; msg = 'control: spec' }
        ) {
            $r = New-DmRepo "k-$([guid]::NewGuid().ToString('N').Substring(0,6))" $kindSetting
            Add-Commit $r $file $msg
            Invoke-Push $r 'git push' | Should -Be 2
        }
    }
}

Describe 'guard: draft step follows where the write lands' {
    BeforeAll {
        $script:gd = Join-Path ([IO.Path]::GetTempPath()) "gd-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$gd/repo", "$gd/bin", "$gd/elsewhere" | Out-Null
        git -C "$gd/repo" init -q 2>$null; git -C "$gd/repo" remote add origin https://github.com/o/n.git
        $script:gdBranch = git -C "$gd/repo" symbolic-ref --short HEAD
        # A stand-in gh: says the branch has a ready pull request (REST), and logs every call.
        function Set-GdStub([switch]$Hint) {
            $pr = '[{"number":7,"draft":false,"state":"open","head":{"ref":"' + $gdBranch + '"}}]'
            $h = if ($Hint) { "if (`$args[0] -eq 'api') { [Console]::Error.WriteLine('hint: use gh event listen instead of polling') }" } else { '' }
            @"
Add-Content '$gd/gh.log' (`$args -join ' ')
if (`$args[0] -eq 'api') { '$pr' }
$h
exit 0
"@ | Set-Content "$gd/bin/ghstub.ps1"
        }
        Set-GdStub; New-GhShim "$gd/bin"
        function Invoke-G($cmd) {
            Remove-Item "$gd/gh.log", "$gd/repo/.git/nkda-guard-pr.json" -ErrorAction SilentlyContinue
            $old = $env:PATH; $env:PATH = Join-BinPath "$gd/bin" $old
            try { @{ tool_name = 'PowerShell'; cwd = "$gd/repo"; tool_input = @{ command = $cmd } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard 2>$null | Out-Null }
            finally { $env:PATH = $old }
            if (Test-Path "$gd/gh.log") { Get-Content "$gd/gh.log" -Raw } else { '' }
        }
    }
    AfterAll { Remove-Item $gd -Recurse -Force -ErrorAction SilentlyContinue }
    It 'leaves the pull request alone for a write outside the repo' {
        Invoke-G "Remove-Item '$gd/elsewhere\x.txt'" | Should -Not -Match 'ready 7 --undo'
    }
    It 'marks it draft for a write inside the repo, and for git' {
        Invoke-G "Set-Content '$gd/repo\a.txt' 'x'" | Should -Match 'ready 7 --undo'
        Invoke-G 'git commit -m x' | Should -Match 'ready 7 --undo'
    }
    It 'still reads the pull request when gh writes a hint to stderr (gh 2.106)' {
        try {
            Set-GdStub -Hint
            Invoke-G "Set-Content '$gd/repo\a.txt' 'x'" | Should -Match 'ready 7 --undo'
        } finally { Set-GdStub }
    }
    It 'leaves the pull request alone for a clean-up outside the repo followed by read-only git (#145)' {
        Invoke-G "Remove-Item -Recurse -Force '$gd/elsewhere\x'; git worktree list | Select-String 'x'; git status -s" | Should -Not -Match 'ready 7 --undo'
    }
    It 'still marks the pull request draft when the same command also commits' {
        Invoke-G "Remove-Item -Recurse -Force '$gd/elsewhere\x'; git commit -m x" | Should -Match 'ready 7 --undo'
    }
    It 'leaves the pull request alone for a write to $env:TEMP, quoted, from inside the repo (#3365)' {
        Invoke-G $(if ($IsWindows) { 'Remove-Item "$env:TEMP\amtproof-x" -Recurse -Force -ErrorAction SilentlyContinue' } else { 'Remove-Item "/tmp/amtproof-x" -Recurse -Force -ErrorAction SilentlyContinue' }) | Should -Not -Match 'ready 7 --undo'
        Invoke-G 'Remove-Item ~\scratch-x -Recurse' | Should -Not -Match 'ready 7 --undo'
    }
}

Describe 'guard: the pull request is read through REST, cached, and a rate limit stops only a push (#129)' {
    BeforeAll {
        $script:rl = Join-Path ([IO.Path]::GetTempPath()) "rl-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$rl/repo", "$rl/bin" | Out-Null
        git -C "$rl/repo" init -q 2>$null; git -C "$rl/repo" remote add origin https://github.com/o/n.git; git -C "$rl/repo" checkout -q -b topic/7-x 2>$null
        # A stand-in gh: what it answers is set by bin/mode.txt (ready, draft, ratelimit or error); it logs every call.
        @'
Add-Content (Join-Path $PSScriptRoot 'gh.log') ($args -join ' ')
$mode = (Get-Content (Join-Path $PSScriptRoot 'mode.txt') -Raw).Trim()
if ($args[0] -eq 'api') {
    if ($mode -eq 'ratelimit') { [Console]::Error.WriteLine('gh: API rate limit exceeded for user ID 1. (HTTP 403)'); exit 1 }
    if ($mode -eq 'error') { [Console]::Error.WriteLine('gh: Server Error (HTTP 500)'); exit 1 }
    $d = if ($mode -eq 'draft') { 'true' } else { 'false' }
    "[{`"number`":7,`"draft`":$d,`"state`":`"open`",`"head`":{`"ref`":`"topic/7-x`"}}]"; exit 0
}
exit 0
'@ | Set-Content "$rl/bin/ghstub.ps1"
        New-GhShim "$rl/bin"
        $script:cache = "$rl/repo/.git/nkda-guard-pr.json"
        function Set-Mode($m) { $m | Set-Content "$rl/bin/mode.txt" }
        function Reset-Rl { Remove-Item "$rl/bin/gh.log", $cache -ErrorAction SilentlyContinue }
        function Invoke-Rl($o) {
            $old = $env:PATH; $env:PATH = Join-BinPath "$rl/bin" $old
            try { $o | ConvertTo-Json -Compress -Depth 5 | pwsh -NoProfile -File $guard 2>$null | Out-Null; $LASTEXITCODE } finally { $env:PATH = $old }
        }
        function Edit-Rl { Invoke-Rl @{ tool_name = 'Write'; tool_input = @{ file_path = "$rl/repo\a.txt" }; cwd = "$rl/repo" } }
        function Push-Rl { Invoke-Rl @{ tool_name = 'PowerShell'; tool_input = @{ command = 'git push origin topic/7-x' }; cwd = "$rl/repo" } }
        function Get-Log { if (Test-Path "$rl/bin/gh.log") { Get-Content "$rl/bin/gh.log" -Raw } else { '' } }
        function Set-OldCache([bool]$Draft) { @{ 'topic/7-x' = @{ found = $true; number = 7; draft = $Draft; at = [datetime]::UtcNow.AddHours(-3).ToString('o') } } | ConvertTo-Json -Depth 4 | Set-Content $cache }
    }
    AfterAll { Remove-Item $rl -Recurse -Force -ErrorAction SilentlyContinue }
    It 'looks the pull request up through REST, not GraphQL, and marks a ready one draft' {
        Reset-Rl; Set-Mode 'ready'
        Edit-Rl | Should -Be 0
        $log = Get-Log
        $log | Should -Match 'api -X GET repos/\{owner\}/\{repo\}/pulls'
        $log | Should -Not -Match 'graphql|pr view'
        $log | Should -Match 'pr ready 7 --undo'
    }
    It 'keeps the answer for the branch for 5 minutes' {
        Reset-Rl; Set-Mode 'draft'
        Edit-Rl | Should -Be 0; Edit-Rl | Should -Be 0
        ([regex]::Matches((Get-Log), 'repos/\{owner\}')).Count | Should -Be 1
        Set-OldCache $true
        Edit-Rl | Should -Be 0
        ([regex]::Matches((Get-Log), 'repos/\{owner\}')).Count | Should -Be 2
    }
    It 'on a rate limit with nothing read, lets the edit through and blocks the push' {
        Reset-Rl; Set-Mode 'ratelimit'
        Edit-Rl | Should -Be 0
        Push-Rl | Should -Be 2
    }
    It 'on a rate limit, uses a draft answer whatever its age: the edit and the push go through' {
        Reset-Rl; Set-Mode 'ratelimit'; Set-OldCache $true
        Edit-Rl | Should -Be 0
        Push-Rl | Should -Be 0
    }
    It 'on a rate limit with a ready answer, blocks only the push until the state can be read, then marks it draft' {
        Reset-Rl; Set-Mode 'ratelimit'; Set-OldCache $false
        Edit-Rl | Should -Be 0
        Push-Rl | Should -Be 2
        Set-Mode 'ready'
        Push-Rl | Should -Be 0
        Get-Log | Should -Match 'pr ready 7 --undo'
        Push-Rl | Should -Be 0
    }
    It 'still blocks the edit on any other error' {
        Reset-Rl; Set-Mode 'error'
        Edit-Rl | Should -Be 2
    }
}

Describe 'Every module function a script calls is exported' {
    It 'leaves no script calling a module function it cannot see (restore-item-docs called Get-ItemDocsRepoArgs, 2026-11-30)' {
        $ext = Join-Path $repo 'extensions/workflow-gates'
        $exported = @((Get-Module Workflow).ExportedFunctions.Keys)
        $defined = @(Select-String -Path (Join-Path $ext 'workflow/Workflow.psm1') -Pattern '^function ([\w-]+)' | ForEach-Object { $_.Matches[0].Groups[1].Value })
        $missing = foreach ($s in Get-ChildItem (Join-Path $ext 'scripts') -Filter *.ps1) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($s.FullName, [ref]$null, [ref]$null)
            $calls = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | Where-Object {
                # A call inside "& (Get-Module Workflow) { ... }" runs in the module's own scope and sees every function.
                $p = $_.Parent; $inModule = $false
                while ($p) { if ($p -is [System.Management.Automation.Language.CommandAst] -and $p.Extent.Text -match '^&\s*\(Get-Module Workflow\)') { $inModule = $true; break }; $p = $p.Parent }
                -not $inModule
            } | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ -in $defined -and $_ -notin $exported } | Sort-Object -Unique
            foreach ($c in $calls) { "$($s.Name): $c" }
        }
        @($missing) | Should -BeNullOrEmpty
    }
}

Describe 'Resolve-SkillsFolder: a skills folder that is a link resolves against its own folder' {
    It 'returns a plain folder unchanged' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "sk-$([guid]::NewGuid().ToString('N').Substring(0,8))"; New-Item -ItemType Directory -Force "$d/.agent/skills" | Out-Null
        try { Resolve-SkillsFolder "$d/.agent/skills" | Should -Be "$d/.agent/skills" } finally { Remove-Item $d -Recurse -Force }
    }
    It 'follows a relative link from the link''s folder, not the current one' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "sk-$([guid]::NewGuid().ToString('N').Substring(0,8))"; New-Item -ItemType Directory -Force "$d/.agent", "$d/platform/skills" | Out-Null
        try {
            try { New-Item -ItemType SymbolicLink -Path "$d/.agent/skills" -Target '..\platform\skills' -ErrorAction Stop | Out-Null } catch { Set-ItResult -Skipped -Because 'symbolic links need Developer Mode here'; return }
            Resolve-SkillsFolder "$d/.agent/skills" | Should -Be ([IO.Path]::GetFullPath("$d/platform/skills"))
        } finally { Remove-Item $d -Recurse -Force }
    }
}

Describe 'Item documents kept as issue artifacts: a worktree without the local copy' {
    BeforeAll {
        $script:ga = Join-Path ([IO.Path]::GetTempPath()) "ga-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$ga/.specify/items", "$ga/.specify/memory" | Out-Null; git -C $ga init -q
        '{"number":9}' | Set-Content "$ga/.specify/items/current.json"
        '{"states":[],"itemDocs":"artifacts"}' | Set-Content "$ga/.specify/memory/workflow.json"
        function AskA($cmd) { $out = @{ tool_name = 'PowerShell'; tool_input = @{ command = $cmd }; cwd = $ga } | ConvertTo-Json -Compress -Depth 5 | pwsh -NoProfile -File $guard; if ($out) { ($out | ConvertFrom-Json).hookSpecificOutput.permissionDecisionReason } else { '' } }
    }
    AfterAll { Remove-Item $ga -Recurse -Force }
    It 'guard asks for a write in the repo, naming restore-item-docs.ps1' { AskA 'Set-Content docs/a.md x' | Should -Match 'restore-item-docs\.ps1' }
    It 'guard asks for a build or test run' { AskA 'Invoke-Pester tests/unit' | Should -Match 'restore-item-docs\.ps1' }
    It 'guard allows the workflow''s own files' { AskA 'Set-Content specs/9-x/notes.md x' | Should -BeNullOrEmpty }
    It 'guard has no opinion in "files" mode' {
        '{"states":[]}' | Set-Content "$ga/.specify/memory/workflow.json"
        try { AskA 'Set-Content docs/a.md x' | Should -BeNullOrEmpty } finally { '{"states":[],"itemDocs":"artifacts"}' | Set-Content "$ga/.specify/memory/workflow.json" }
    }
    It 'Restore-ItemDocs writes each artifact, replaces the placeholder record and keeps a local edit' {
        InModuleScope Workflow -Parameters @{ R = $ga } {
            param($R)
            Mock Get-ItemArtifacts { @([pscustomobject]@{ number = 1; name = 'item.md' }, [pscustomobject]@{ number = 2; name = 'spec.md' }) }
            Mock Get-ItemArtifactText { if ($Rel -eq 'item.md') { "---`npaths:`n  - src/**`n---" } else { 'spec v2' } }
            $first = Restore-ItemDocs $R 9 'Fix it'
            @($first.restored) | Sort-Object | Should -Be @('item.md', 'spec.md')
            Get-Content (Join-Path $R 'specs/9-fix-it/item.md') -Raw | Should -Match 'src/\*\*'
            'my edit' | Set-Content (Join-Path $R 'specs/9-fix-it/spec.md')
            $again = Restore-ItemDocs $R 9 'Fix it'
            @($again.kept) | Should -Be @('spec.md')
            @($again.restored).Count | Should -Be 0
            Get-Content (Join-Path $R 'specs/9-fix-it/spec.md') -Raw | Should -Match 'my edit'
        }
    }
}

Describe 'guard: pushes to main and force pushes' {
    It 'blocks <cmd>' -ForEach @(
        @{ cmd = 'git push origin main' }, @{ cmd = 'git -C . push origin main' }, @{ cmd = 'git push -f origin feature' },
        @{ cmd = 'git push --force-with-lease origin feature' }, @{ cmd = 'git push origin HEAD:main' }, @{ cmd = 'git add . && git push origin +feature' }
    ) {
        @{ tool_name = 'Bash'; tool_input = @{ command = $cmd } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard 2>$null
        $LASTEXITCODE | Should -Be 2
    }
    It 'allows <cmd>' -ForEach @(
        @{ cmd = 'git push origin feature/main-cleanup' }, @{ cmd = 'git -C . push -u origin topic/x' }, @{ cmd = 'git checkout main; git pull' }
    ) {
        @{ tool_name = 'Bash'; tool_input = @{ command = $cmd }; cwd = [IO.Path]::GetTempPath() } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard
        $LASTEXITCODE | Should -Be 0
    }
}

Describe 'guard: draft until ready' {
    It 'blocks <cmd>' -ForEach @(
        @{ cmd = 'gh pr ready 12' }, @{ cmd = 'git push; gh pr ready' }, @{ cmd = 'gh pr create --title x --body y' },
        @{ cmd = 'gh api graphql -f query="mutation { markPullRequestReadyForReview(input:{}) { clientMutationId } }"' },
        # One item, one PR (#26): a PR is opened only through open-pr.ps1, even as a draft.
        @{ cmd = 'gh pr create --draft --title x --body y' }, @{ cmd = 'git push -u origin topic/1-x && gh pr create -d -t x -b y' },
        @{ cmd = 'gh api -X POST repos/o/r/pulls -f head=x -f base=main' }
    ) {
        @{ tool_name = 'Bash'; tool_input = @{ command = $cmd }; cwd = [IO.Path]::GetTempPath() } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard 2>$null
        $LASTEXITCODE | Should -Be 2
    }
    It 'allows <cmd>' -ForEach @(
        @{ cmd = 'gh pr ready 12 --undo' }, @{ cmd = 'pwsh -File .specify/extensions/workflow-gates/scripts/open-pr.ps1' }, @{ cmd = 'pwsh -File pr-ready.ps1' },
        @{ cmd = 'gh api -X GET repos/o/r/pulls -f state=open' }
    ) {
        @{ tool_name = 'Bash'; tool_input = @{ command = $cmd }; cwd = [IO.Path]::GetTempPath() } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard
        $LASTEXITCODE | Should -Be 0
    }
    It 'open-pr finds the item''s open PR on another branch, except a WP''s own PR (#26)' {
        $pulls = @(
            [pscustomobject]@{ number = 1; head = @{ ref = 'topic/7-thing' }; body = 'Refs #7' },
            [pscustomobject]@{ number = 2; head = @{ ref = 'fix/brief-named' }; body = 'Closes #7' },
            [pscustomobject]@{ number = 3; head = @{ ref = 'topic/7-wp2-part' }; body = 'Part of #7, WP2. Refs #9' },
            [pscustomobject]@{ number = 4; head = @{ ref = 'topic/70-other' }; body = 'Refs #70' },
            [pscustomobject]@{ number = 5; head = @{ ref = 'topic/8-x' }; body = 'mentions #7 only' })
        @(Get-OtherItemPrs $pulls 7 'topic/7-thing').number | Should -Be @(2)
        @(Get-OtherItemPrs $pulls 7 'topic/7-wp1-first').number | Should -Be @(1, 2)
        @(Get-OtherItemPrs $pulls 70 'topic/70-other').Count | Should -Be 0
    }
    It 'allows an edit outside a git repo' {
        $f = Join-Path ([IO.Path]::GetTempPath()) "guard-$([guid]::NewGuid().ToString('N')).txt"
        @{ tool_name = 'Edit'; tool_input = @{ file_path = $f } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard
        $LASTEXITCODE | Should -Be 0
    }
    It 'allows an edit in a repo with no GitHub remote' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "guard-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory $d | Out-Null; git -C $d init -q
        @{ tool_name = 'Write'; tool_input = @{ file_path = (Join-Path $d 'a.txt') } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard
        $LASTEXITCODE | Should -Be 0
        Remove-Item $d -Recurse -Force
    }
}

Describe 'Evidence: the current section and question status' {
    It 'reads the last section with a name, so the WKR replaces older text' {
        Get-Section "## Outcome checks`nold`n`n## Outcome checks`nnew" 'Outcome checks' | Should -Be 'new'
    }
    It 'treats an answered question that contains the word open as answered' {
        $ev = "## Questions`n- Q-1 Should we open the endpoint? (for Martin) answered: ""yes"" (m, now)"
        @(Get-OpenQuestions $ev).Count | Should -Be 0
        Test-Check -Check @{ type = 'noOpenQuestions'; message = 'q' } -Item @{ type = 'Bug' } -Evidence $ev | Should -BeNullOrEmpty
        Test-Check -Check @{ type = 'noOpenQuestions'; message = 'q' } -Item @{ type = 'Bug' } -Evidence "## Questions`n- Q-2 Which one? (for Martin) open" | Should -Not -BeNullOrEmpty
    }
    It 'waits only on a question still open, and refuses a reused id (#36)' {
        $c = @{ type = 'noOpenQuestions'; message = 'q' }
        Test-Check -Check $c -Item @{ type = 'Bug' } -Evidence "## Questions`n- Q-1 Which org? answered" | Should -BeNullOrEmpty
        (Test-Check -Check $c -Item @{ type = 'Bug' } -Evidence "## Questions`n- Q-1 Which org? open").message | Should -Be 'q'
        $twice = "## Questions`n- Q-1 Which org? answered: ""a"" (m, now)`n- Q-1 Which repo? answered: ""b"" (m, now)"
        (Test-Check -Check $c -Item @{ type = 'Bug' } -Evidence $twice).message | Should -Match 'Q-1: id used 2 times'
    }
}

Describe 'Gate scripts read their markers strictly' {
    BeforeAll { $script:scripts = Join-Path $repo 'extensions/workflow-gates/scripts' }
    It 'open-findings reads only the final line' {
        $f = Join-Path ([IO.Path]::GetTempPath()) "of-$([guid]::NewGuid().ToString('N')).md"
        "Open findings: 0`n- F1 unresolved" | Set-Content $f
        pwsh -NoProfile -File (Join-Path $scripts 'open-findings.ps1') -File $f 2>$null | Out-Null
        $LASTEXITCODE | Should -Be 1
        "- F1 fixed`n`nOpen findings: 0`n" | Set-Content $f
        pwsh -NoProfile -File (Join-Path $scripts 'open-findings.ps1') -File $f | Out-Null
        $LASTEXITCODE | Should -Be 0
    }
    It 'spec-agreed needs words on the marker line' {
        $root = Join-Path ([IO.Path]::GetTempPath()) "sa-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$root/.specify/items", "$root/.specify/wkr" | Out-Null
        '{"number":5}' | Set-Content "$root/.specify/items/current.json"
        "Spec agreed:`n## Questions`n" | Set-Content "$root/.specify/wkr/5.md"
        Push-Location $root; try { pwsh -NoProfile -File (Join-Path $scripts 'spec-agreed.ps1') 2>$null | Out-Null; $LASTEXITCODE | Should -Be 1 } finally { Pop-Location }
    }
}

Describe 'Second review round' {
    It 'keeps sub-headings inside a section' {
        Get-Section "## Red team`n### F1`nfixed`n### F2`nOpen`n## Next`nx" 'Red team' | Should -Match 'F2'
    }
    It 'blocks a push to main on its own line' {
        @{ tool_name = 'Bash'; tool_input = @{ command = "echo hi`ngit push origin main`necho done" } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard 2>$null
        $LASTEXITCODE | Should -Be 2
    }
    It 'applies a single approved file' {
        $common = Join-Path $repo 'extensions/agent-evidence/scripts'
        $d = Join-Path ([IO.Path]::GetTempPath()) "ap-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$d/stage", "$d/out" | Out-Null
        'rule' | Set-Content "$d/stage/rules.md"
        pwsh -NoProfile -File "$common/approval-bind.ps1" -Path "$d/stage/rules.md" -Record "$d/rec.json" | Out-Null
        pwsh -NoProfile -File "$common/approval-apply.ps1" -Staged "$d/stage/rules.md" -Target "$d/out" -Record "$d/rec.json" | Out-Null
        $LASTEXITCODE | Should -Be 0
        Test-Path "$d/out/rules.md" | Should -BeTrue
    }
}

Describe 'Product outcome and worker outcome gates' {
    It 'refuses Refined -> Specifying without a product outcome, allows it with one' {
        $x = Ctx (New-Board @(Item 5 'Refined'))
        Remove-Item (Join-Path $x.root '.specify/memory/product-outcome.md')
        (Step-Item $x 5 'Specifying').failures | Should -Match 'no product outcome'
        "Outcome: engagements work end to end`nWords: The next focus is engagements" | Set-Content (Join-Path $x.root '.specify/memory/product-outcome.md')
        (Step-Item $x 5 'Specifying').ok | Should -BeTrue
    }
    It 'refuses Specified -> Building without purpose and paths in the WKR front matter' {
        $x = Ctx (New-Board @(Item 6 'Specified'))
        New-Item -ItemType Directory -Force (Join-Path $x.root '.specify/wkr') | Out-Null
        "# WKR-6`nSpec agreed: yes ship the spec as written" | Set-Content (Join-Path $x.root '.specify/wkr/6.md')
        $f = (Step-Item $x 6 'Building').failures
        $f | Should -Contain "no worker outcome: the item record's front matter needs 'purpose:' (the one outcome this worker delivers)"
        $f | Should -Contain "no paths: the item record's front matter needs 'paths:' (what this item may edit)"
        "---`npurpose: fix the field map crash`npaths:`n  - src/MigrationTools/**`n---`n# WKR-6`nSpec agreed: yes ship the spec as written" | Set-Content (Join-Path $x.root '.specify/wkr/6.md')
        $f = (Step-Item $x 6 'Building').failures
        $f | Should -Not -Match 'worker outcome|no paths'
    }
}

Describe 'guard: the Purpose decides scope' {
    BeforeAll {
        $script:sr = Join-Path ([IO.Path]::GetTempPath()) "scope-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force (Join-Path $sr '.specify/items'), (Join-Path $sr '.specify/wkr'), (Join-Path $sr 'src/A'), (Join-Path $sr 'docs') | Out-Null
        git -C $sr init -q
        '{"number":7}' | Set-Content (Join-Path $sr '.specify/items/current.json')
        "---`npurpose: tidy the docs`npaths:`n  - docs/**`n---`n# WKR-7" | Set-Content (Join-Path $sr '.specify/wkr/7.md')
        function Invoke-Guard($o) { $o | ConvertTo-Json -Compress -Depth 5 | pwsh -NoProfile -File $guard }
    }
    AfterAll { Remove-Item $sr -Recurse -Force }
    It 'asks before an edit outside the paths' {
        $out = Invoke-Guard @{ tool_name = 'Edit'; tool_input = @{ file_path = (Join-Path $sr 'src/A/x.cs') } }
        $LASTEXITCODE | Should -Be 0
        ($out | ConvertFrom-Json).hookSpecificOutput.permissionDecision | Should -Be 'ask'
    }
    It 'allows an edit inside the paths and to the workflow''s own files' {
        foreach ($p in 'docs/a.md', '.specify/wkr/7.md') {
            $out = Invoke-Guard @{ tool_name = 'Edit'; tool_input = @{ file_path = (Join-Path $sr $p) } }
            $LASTEXITCODE | Should -Be 0
            $out | Should -BeNullOrEmpty
        }
    }
    It 'asks before a build when the paths include no product code' {
        $out = Invoke-Guard @{ tool_name = 'PowerShell'; tool_input = @{ command = 'dotnet build X.sln' }; cwd = $sr }
        ($out | ConvertFrom-Json).hookSpecificOutput.permissionDecision | Should -Be 'ask'
    }
    It 'treats the repo''s own buildCommands as a build, and no other repo''s script names' {
        $wf = Join-Path $sr '.specify/memory/workflow.json'; New-Item -ItemType Directory -Force (Split-Path $wf) | Out-Null
        try {
            '{ "buildCommands": [] }' | Set-Content $wf
            Invoke-Guard @{ tool_name = 'PowerShell'; tool_input = @{ command = 'pwsh -File tools/proof.ps1' }; cwd = $sr } | Should -BeNullOrEmpty
            '{ "buildCommands": [ "\\bproof\\.ps1\\b" ] }' | Set-Content $wf
            $out = Invoke-Guard @{ tool_name = 'PowerShell'; tool_input = @{ command = 'pwsh -File tools/proof.ps1' }; cwd = $sr }
            ($out | ConvertFrom-Json).hookSpecificOutput.permissionDecision | Should -Be 'ask'
        } finally { Remove-Item $wf -ErrorAction SilentlyContinue }
    }
    It 'refuses to delete or move an untracked file the worker did not make (#93)' {
        'left by a sync' | Set-Content (Join-Path $sr 'docs/stray.md')
        foreach ($c in 'Remove-Item docs/stray.md', 'mv docs/stray.md docs/moved.md') {
            $err = Invoke-Guard @{ tool_name = 'PowerShell'; tool_input = @{ command = $c }; cwd = $sr } 2>&1 | Out-String
            $LASTEXITCODE | Should -Be 2
            $err | Should -Match 'docs/stray\.md was not made by #7''s worker'
        }
        Remove-Item (Join-Path $sr 'docs/stray.md')
    }
    It 'lets the worker delete a file it made' {
        $f = Join-Path $sr 'docs/mine.md'
        Invoke-Guard @{ tool_name = 'Write'; tool_input = @{ file_path = $f } } | Should -BeNullOrEmpty
        'mine' | Set-Content $f
        Invoke-Guard @{ tool_name = 'PowerShell'; tool_input = @{ command = 'Remove-Item docs/mine.md' }; cwd = $sr } | Should -BeNullOrEmpty
        $LASTEXITCODE | Should -Be 0
    }
    It 'keeps a file the worker made its own when renamed or moved: <cmd>' -ForEach @(
        @{ cmd = 'Rename-Item docs/own.md own.md.off'; to = 'docs/own.md.off' }, @{ cmd = 'Rename-Item -Path docs/own.md -NewName own.md.off'; to = 'docs/own.md.off' }
        @{ cmd = 'mv docs/own.md docs/other.md'; to = 'docs/other.md' }, @{ cmd = 'Move-Item docs/own.md -Destination src/A'; to = 'src/A/own.md' }
    ) {
        $f = Join-Path $sr 'docs/own.md'; $n = Join-Path $sr $to
        try {
            Invoke-Guard @{ tool_name = 'Write'; tool_input = @{ file_path = $f } } | Out-Null
            'mine' | Set-Content $f
            Invoke-Guard @{ tool_name = 'PowerShell'; tool_input = @{ command = $cmd }; cwd = $sr } | Out-Null; $LASTEXITCODE | Should -Be 0
            Move-Item $f $n
            Invoke-Guard @{ tool_name = 'PowerShell'; tool_input = @{ command = "Remove-Item $to" }; cwd = $sr } | Out-Null; $LASTEXITCODE | Should -Be 0
        } finally { Remove-Item $f, $n, (Join-Path $sr '.git/nkda-made.json') -ErrorAction SilentlyContinue }
    }
    It 'claims nothing by a refused move, or by a move onto a file that is there' {
        $mine = Join-Path $sr 'docs/own.md'; $theirs = Join-Path $sr 'docs/stray.md'
        try {
            Invoke-Guard @{ tool_name = 'Write'; tool_input = @{ file_path = $mine } } | Out-Null
            'mine' | Set-Content $mine; 'theirs' | Set-Content $theirs
            foreach ($c in 'Rename-Item docs/stray.md -NewName taken.md', 'Move-Item docs/stray.md -Destination docs/taken.md') { Invoke-Guard @{ tool_name = 'PowerShell'; tool_input = @{ command = $c }; cwd = $sr } 2>$null | Out-Null; $LASTEXITCODE | Should -Be 2 }
            Invoke-Guard @{ tool_name = 'PowerShell'; tool_input = @{ command = 'mv docs/own.md docs/stray.md' }; cwd = $sr } 2>$null | Out-Null
            Invoke-Guard @{ tool_name = 'PowerShell'; tool_input = @{ command = 'Remove-Item docs/stray.md' }; cwd = $sr } 2>$null | Out-Null; $LASTEXITCODE | Should -Be 2
            @(Get-Content (Join-Path $sr '.git/nkda-made.json') -Raw | ConvertFrom-Json) | Should -Not -Contain 'docs/taken.md'
        } finally { Remove-Item $mine, $theirs, (Join-Path $sr '.git/nkda-made.json') -ErrorAction SilentlyContinue }
    }
    It 'lets the worker delete the files a setup step writes' {
        $f = Join-Path $sr '.specify/step-setup.json'; '{}' | Set-Content $f
        try { Invoke-Guard @{ tool_name = 'PowerShell'; tool_input = @{ command = 'Remove-Item .specify/step-setup.json' }; cwd = $sr } | Out-Null; $LASTEXITCODE | Should -Be 0 } finally { Remove-Item $f }
    }
    It 'blocks when the call cannot be read' {
        'not json' | pwsh -NoProfile -File $guard 2>$null
        $LASTEXITCODE | Should -Be 2
    }
}

Describe 'Review fixes: Spec agreed and the Red team footer' {
    It 'Get-SpecAgreed uses the last line and accepts the words of a clicked answer' {
        Get-SpecAgreed "Spec agreed: Approved by Martin at the review gate" | Should -Be 'Approved by Martin at the review gate'
        Get-SpecAgreed "Spec agreed: yes build it`nSpec agreed: ok" | Should -BeNullOrEmpty
        Get-SpecAgreed "Spec agreed: x`nSpec agreed: yes build it as written" | Should -Be 'yes build it as written'
        Get-SpecAgreed "Spec agreed:`nnext line text" | Should -BeNullOrEmpty
    }
    It 'a section ending "Open findings: 0" is not open; "Open findings: 2" is' {
        $ok = Test-Check -Check @{ type = 'section'; name = 'Red team'; message = 'm' } -Item @{ id = 1 } -Evidence "## Red team`n### F1 thing`nSettled.`nOpen findings: 0"
        $ok | Should -BeNullOrEmpty
        $bad = Test-Check -Check @{ type = 'section'; name = 'Red team'; message = 'm' } -Item @{ id = 1 } -Evidence "## Red team`n### F1 thing`nOpen findings: 2"
        $bad.message | Should -Be 'm'
    }
    It 'a section ending in any "Open ...: 0" line is not open (#139)' {
        Test-Check -Check @{ type = 'section'; name = 'Personas'; message = 'm' } -Item @{ id = 1 } -Evidence "## Personas`n- admin`nOpen personas: 0" | Should -BeNullOrEmpty
        Test-Check -Check @{ type = 'section'; name = 'Personas'; message = 'm' } -Item @{ id = 1 } -Evidence "## Personas`n- admin`nOpen open questions: 0" | Should -BeNullOrEmpty
        (Test-Check -Check @{ type = 'section'; name = 'Personas'; message = 'm' } -Item @{ id = 1 } -Evidence "## Personas`n- admin`nOpen personas: 1").message | Should -Be 'm'
    }
    It 'Get-SkillText reproduces a generated skill and quotes only when needed' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "sk-$([guid]::NewGuid().ToString('N').Substring(0,8))"; New-Item -ItemType Directory $d | Out-Null
        "---`ndescription: ""Plain words""`n---`n`n# X`nbody`n" | Set-Content "$d/x.md" -NoNewline
        Get-SkillText 'ext' "$d/x.md" | Should -Match "(?m)^description: Plain words$"
        "---`ndescription: ""Adoption: it's""`n---`nbody" | Set-Content "$d/y.md" -NoNewline
        Get-SkillText 'ext' "$d/y.md" | Should -Match "(?m)^description: 'Adoption: it''s'$"
        Remove-Item $d -Recurse -Force
    }
}

Describe 'Get-SharedDrift: a missing generated skill' {
    It 'reports a skill missing from a folder that holds the extension''s other skills' {
        $src = Join-Path ([IO.Path]::GetTempPath()) "src-$([guid]::NewGuid().ToString('N').Substring(0,8))"; $tgt = "$src-t"
        New-Item -ItemType Directory -Force "$src/extensions/ext/commands", "$tgt/.specify/extensions/ext/commands", "$tgt/.specify/extensions/ext/.specify-dev/agent-commands/a/speckit-ext-one" | Out-Null
        foreach ($n in 'one', 'two') { "---`ndescription: d $n`n---`nbody" | Set-Content "$src/extensions/ext/commands/$n.md" -NoNewline; Copy-Item "$src/extensions/ext/commands/$n.md" "$tgt/.specify/extensions/ext/commands/" }
        [IO.File]::WriteAllText("$tgt/.specify/extensions/ext/.specify-dev/agent-commands/a/speckit-ext-one/SKILL.md", (Get-SkillText 'ext' "$src/extensions/ext/commands/one.md"))
        $d = Get-SharedDrift $src $tgt
        $d | Should -Contain '.specify/extensions/ext/.specify-dev/agent-commands/a/speckit-ext-two/SKILL.md (missing)'
        $d.Count | Should -Be 1
        Remove-Item $src, $tgt -Recurse -Force
    }
}

Describe 'done-checks.ps1 runs the product checks only for a product change' {
    BeforeAll {
        $script:dc = Join-Path $repo 'extensions/workflow-gates/scripts/done-checks.ps1'
        function New-DcRepo {
            $d = Join-Path ([IO.Path]::GetTempPath()) "dc-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            New-Item -ItemType Directory -Force "$d/.specify/memory", "$d/src", "$d/docs" | Out-Null
            '{ "build": "exit 7", "test": "exit 7", "proof": "exit 7" }' | Set-Content "$d/.specify/memory/done-checks.json"
            '{ "productPaths": ["src/"] }' | Set-Content "$d/.specify/memory/workflow.json"
            git -C $d init -q -b main; git -C $d add -A; git -C $d -c user.email=t@t -c user.name=t commit -q -m base
            $d
        }
        function Invoke-Dc($d) { Push-Location $d; try { pwsh -NoProfile -File $dc -Base main 2>$null | Out-Null; $LASTEXITCODE } finally { Pop-Location } }
    }
    It 'skips build, test and proof when only process or docs files changed' {
        $d = New-DcRepo; 'x' | Set-Content "$d/docs/a.md"; 'Write-Output 1' | Set-Content "$d/.specify/a.ps1"
        Invoke-Dc $d | Should -Be 0
        Remove-Item $d -Recurse -Force
    }
    It 'fails a process-only change whose script does not parse' {
        $d = New-DcRepo; 'function {' | Set-Content "$d/.specify/b.ps1"
        Invoke-Dc $d | Should -Be 1
        Remove-Item $d -Recurse -Force
    }
    It 'runs the product checks when product code changed' {
        $d = New-DcRepo; 'x' | Set-Content "$d/src/a.cs"
        Invoke-Dc $d | Should -Be 1   # the build command exits 7, so it was run
        Remove-Item $d -Recurse -Force
    }
}

Describe 'Review round: done-checks, guard scope, front matter, product outcome, drift' {
    BeforeAll {
        $script:dc2 = Join-Path $repo 'extensions/workflow-gates/scripts/done-checks.ps1'
        function New-Dc2 {
            $d = Join-Path ([IO.Path]::GetTempPath()) "dc2-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            New-Item -ItemType Directory -Force "$d/.specify/memory", "$d/src", "$d/platform" | Out-Null
            '{ "build": "exit 7", "test": "exit 7", "proof": "exit 7" }' | Set-Content "$d/.specify/memory/done-checks.json"
            '{ "productPaths": ["src/"] }' | Set-Content "$d/.specify/memory/workflow.json"
            'x' | Set-Content "$d/src/Example.cs"
            git -C $d init -q -b main; git -C $d add -A; git -C $d -c user.email=t@t -c user.name=t commit -q -m base
            $d
        }
        function Invoke-Dc2($d) { Push-Location $d; try { pwsh -NoProfile -File $dc2 -Base main 2>$null | Out-Null; $LASTEXITCODE } finally { Pop-Location } }
    }
    It 'done-checks counts a product file renamed out of a product path' {
        $d = New-Dc2; git -C $d checkout -q -b topic; git -C $d mv src/Example.cs platform/Example.cs; git -C $d -c user.email=t@t -c user.name=t commit -q -m mv
        Invoke-Dc2 $d | Should -Be 1   # the build ran (exit 7)
        Remove-Item $d -Recurse -Force
    }
    It 'done-checks counts a product file with a non-ASCII name' {
        $d = New-Dc2; 'x' | Set-Content "$d/src/Éxample.cs"
        Invoke-Dc2 $d | Should -Be 1
        Remove-Item $d -Recurse -Force
    }
    It 'the guard asks before a shell write outside the paths, and not inside them' {
        $sr = Join-Path ([IO.Path]::GetTempPath()) "sc2-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$sr/.specify/items", "$sr/.specify/wkr", "$sr/src", "$sr/docs" | Out-Null
        git -C $sr init -q
        '{"number":7}' | Set-Content "$sr/.specify/items/current.json"
        "---`npurpose: tidy the docs`npaths:`n  - docs/**`n---`n# WKR-7" | Set-Content "$sr/.specify/wkr/7.md"
        foreach ($case in @(@{ c = 'printf x > src/Example.cs'; ask = $true }, @{ c = 'Set-Content -Path src/A.cs -Value x'; ask = $true }, @{ c = 'Set-Content docs/a.md x'; ask = $false }, @{ c = 'echo hi > docs/a.md'; ask = $false })) {
            $out = @{ tool_name = 'Bash'; tool_input = @{ command = $case.c }; cwd = $sr } | ConvertTo-Json -Compress -Depth 5 | pwsh -NoProfile -File $guard
            $isAsk = ($out -and ($out | ConvertFrom-Json).hookSpecificOutput.permissionDecision -eq 'ask')
            $isAsk | Should -Be $case.ask -Because $case.c
        }
        Remove-Item $sr -Recurse -Force
    }
    It 'the guard treats **/*.cs as including product code, and docs/** as not' {
        $sr = Join-Path ([IO.Path]::GetTempPath()) "sc3-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$sr/.specify/items", "$sr/.specify/wkr" | Out-Null; git -C $sr init -q
        '{"number":8}' | Set-Content "$sr/.specify/items/current.json"
        "---`npurpose: fix a thing`npaths:`n  - **/*.cs`n---" | Set-Content "$sr/.specify/wkr/8.md"
        $out = @{ tool_name = 'PowerShell'; tool_input = @{ command = 'dotnet test X.sln' }; cwd = $sr } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard
        $out | Should -BeNullOrEmpty
        "---`npurpose: fix a thing`npaths:`n  - docs/**`n---" | Set-Content "$sr/.specify/wkr/8.md"
        $out = @{ tool_name = 'PowerShell'; tool_input = @{ command = 'dotnet test X.sln' }; cwd = $sr } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard
        ($out | ConvertFrom-Json).hookSpecificOutput.permissionDecision | Should -Be 'ask'
        Remove-Item $sr -Recurse -Force
    }
    It 'Ready needs a closed front-matter block' {
        Get-FrontMatter "---`npurpose: fix the crash`npaths:`n  - src/**`n# no closing line" | Should -BeNullOrEmpty
        $fm = Get-FrontMatter "---`npurpose: fix the crash`npaths:`n  - src/**`n---`nbody"
        $fm.purpose | Should -Be 'fix the crash'
        @($fm.paths) | Should -Be @('src/**')
    }
    It 'a blank Outcome: does not borrow the Words: line' {
        $root = Join-Path ([IO.Path]::GetTempPath()) "po-$([guid]::NewGuid().ToString('N').Substring(0,8))"; New-Item -ItemType Directory -Force "$root/.specify/memory" | Out-Null
        "Outcome:`nWords: Ship fewer errors" | Set-Content "$root/.specify/memory/product-outcome.md"
        Test-Check -Check @{ type = 'productOutcome'; message = 'm' } -Item @{ id = 1 } -Evidence '' -Root $root | Should -Not -BeNullOrEmpty
        "Outcome: fewer failed migrations`nWords: Ship fewer errors" | Set-Content "$root/.specify/memory/product-outcome.md"
        Test-Check -Check @{ type = 'productOutcome'; message = 'm' } -Item @{ id = 1 } -Evidence '' -Root $root | Should -BeNullOrEmpty
        Remove-Item $root -Recurse -Force
    }
    It 'shared drift notices a change of case' {
        $src = Join-Path ([IO.Path]::GetTempPath()) "cs-$([guid]::NewGuid().ToString('N').Substring(0,8))"; $tgt = "$src-t"
        New-Item -ItemType Directory -Force "$src/extensions/ext/scripts", "$tgt/.specify/extensions/ext/scripts" | Out-Null
        'Outcome checks started' | Set-Content "$src/extensions/ext/scripts/a.ps1"; 'outcome checks started' | Set-Content "$tgt/.specify/extensions/ext/scripts/a.ps1"
        $d = Get-SharedDrift $src $tgt
        $d | Should -Contain '.specify/extensions/ext/scripts/a.ps1'
        Remove-Item $src, $tgt -Recurse -Force
    }
}

Describe 'specAgreed reads board state first' {
    BeforeAll {
        function New-BsRoot {
            $root = Join-Path ([IO.Path]::GetTempPath()) "bs-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            New-Item -ItemType Directory -Force "$root/specs/001-x" | Out-Null
            'the spec as approved' | Set-Content "$root/specs/001-x/spec.md"
            $root
        }
    }
    It 'passes from the approval in board state, and fails once the spec changes after it' {
        $root = New-BsRoot; $h = Get-TextHash "$root/specs/001-x/spec.md"
        Set-StoredSpecPresented $root 4 'specs/001-x/spec.md' $h
        Get-SpecApprovalProblem '' $root 4 | Should -Match 'no Spec approval'
        Set-StoredSpecApproval $root 4 'yes build it as written' 'specs/001-x/spec.md' $h
        Get-SpecApprovalProblem '' $root 4 | Should -BeNullOrEmpty
        'the spec changed afterwards' | Set-Content "$root/specs/001-x/spec.md"
        Get-SpecApprovalProblem '' $root 4 | Should -Match 'changed after the operator approved it'
        Remove-Item $root -Recurse -Force
    }
    It 'ignores the legacy lines once board state holds a spec record' {
        $root = New-BsRoot; $h = Get-TextHash "$root/specs/001-x/spec.md"
        $legacy = "Spec presented: specs/001-x/spec.md sha256 $h`nSpec agreed: yes build it`nSpec version: specs/001-x/spec.md sha256 $h"
        Get-SpecApprovalProblem $legacy $root 4 | Should -BeNullOrEmpty   # no board record: the legacy lines stand
        Set-StoredSpecPresented $root 4 'specs/001-x/spec.md' $h
        Get-SpecApprovalProblem $legacy $root 4 | Should -Match 'no Spec approval'
        Remove-Item $root -Recurse -Force
    }
}

Describe 'Spec approval is bound to the spec Martin saw' {
    It 'passes for the approved spec, and refuses once the spec changes' {
        $root = Join-Path ([IO.Path]::GetTempPath()) "sa-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$root/specs/001-x" | Out-Null
        'the spec as approved' | Set-Content "$root/specs/001-x/spec.md"
        $h = (Get-TextHash "$root/specs/001-x/spec.md")
        $text = "Working spec: ``specs/001-x/spec.md```nSpec presented: specs/001-x/spec.md sha256 $h`nSpec agreed: yes build it as written`nSpec version: specs/001-x/spec.md sha256 $h"
        Get-SpecApprovalProblem $text $root | Should -BeNullOrEmpty
        'the spec changed afterwards' | Set-Content "$root/specs/001-x/spec.md"
        Get-SpecApprovalProblem $text $root | Should -Match 'changed after the operator approved it'
        Get-SpecApprovalProblem "Spec agreed: yes build it as written" $root | Should -Match 'not bound'
        Remove-Item $root -Recurse -Force
    }
    It 'still stands after a recorded small fix, and not after an unrecorded change' {
        $root = Join-Path ([IO.Path]::GetTempPath()) "sa-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$root/specs/001-x" | Out-Null
        'the spec as approved' | Set-Content "$root/specs/001-x/spec.md"
        $h = (Get-TextHash "$root/specs/001-x/spec.md")
        'the spec as approved, typo fixed' | Set-Content "$root/specs/001-x/spec.md"
        $h2 = (Get-TextHash "$root/specs/001-x/spec.md")
        $base = "Spec presented: specs/001-x/spec.md sha256 $h`nSpec agreed: yes build it`nSpec version: specs/001-x/spec.md sha256 $h"
        Get-SpecApprovalProblem $base $root | Should -Match 'changed after the operator approved it'
        Get-SpecApprovalProblem "$base`nSpec fix: specs/001-x/spec.md sha256 $h -> ${h2}: typo" $root | Should -BeNullOrEmpty
        Get-SpecApprovalProblem "$base`nSpec fix: specs/001-x/spec.md sha256 $('1' * 64) -> ${h2}: typo" $root | Should -Match 'did not approve'
        # An in-between version presented after approval, then replaced by a recorded fix (#3258).
        $mid = "$base`nSpec presented: specs/001-x/spec.md sha256 $('2' * 64)"
        Get-SpecApprovalProblem $mid $root | Should -Match 'not approved the version last presented'
        Get-SpecApprovalProblem "$mid`nSpec fix: specs/001-x/spec.md sha256 $h -> ${h2}: typo" $root | Should -BeNullOrEmpty
        Remove-Item $root -Recurse -Force
    }
    It 'still stands when the same text is presented again after approval, from a new place' {
        $root = Join-Path ([IO.Path]::GetTempPath()) "sa-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$root/specs/001-x" | Out-Null
        'the spec as approved' | Set-Content "$root/specs/001-x/assessment.md"
        $h = (Get-TextHash "$root/specs/001-x/assessment.md")
        $text = "Spec presented: .specify/bugs/s/assessment.md sha256 $h`nSpec agreed: yes fix it`nSpec version: .specify/bugs/s/assessment.md sha256 $h`nSpec presented: specs/001-x/assessment.md sha256 $h"
        Get-SpecApprovalProblem $text $root | Should -BeNullOrEmpty
        $text2 = $text + "`nSpec presented: specs/001-x/assessment.md sha256 $('0' * 64)"
        Get-SpecApprovalProblem $text2 $root | Should -Match 'not approved the version last presented'
        Remove-Item $root -Recurse -Force
    }
}

Describe 'a failing script check says what failed' {
    It 'keeps the output and quotes its end in the refusal' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "sc-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force $d | Out-Null
        $r = Test-Check -Check @{ type = 'script'; run = "Write-Output 'the build broke here'; exit 3"; message = 'done checks did not pass' } -Item @{ id = 1 } -Root $d
        $r.message | Should -Match 'done checks did not pass'
        $r.message | Should -Match 'the build broke here'
        Test-Path "$d/.specify/reviews/check-script.log" | Should -BeTrue
        Remove-Item $d -Recurse -Force
    }
}

Describe 'spec-fix.ps1 keeps the approval for a small fix only' {
    BeforeAll {
        $script:sf = Join-Path $repo 'extensions/workflow-gates/scripts/spec-fix.ps1'
        function New-SfRepo {
            $d = Join-Path ([IO.Path]::GetTempPath()) "sf-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            New-Item -ItemType Directory -Force "$d/.specify/items", "$d/specs/1-x" | Out-Null
            git -C $d init -q 2>$null; git -C $d config user.email t@t; git -C $d config user.name t
            '{"number":1}' | Set-Content "$d/.specify/items/current.json"
            (1..20 | ForEach-Object { "line $_ of the approved spec" }) -join "`n" | Set-Content "$d/specs/1-x/spec.md"
            git -C $d add -A; git -C $d commit -q -m approved
            $h = Get-TextHash "$d/specs/1-x/spec.md"
            "# 1`nSpec presented: specs/1-x/spec.md sha256 $h`nSpec agreed: yes build it`nSpec version: specs/1-x/spec.md sha256 $h" | Set-Content "$d/specs/1-x/item.md"
            $d
        }
        function Invoke-Sf($d, $why = 'fixed a typing mistake') { Push-Location $d; try { pwsh -NoProfile -File $sf -Reason $why 2>$null | Out-Null; $LASTEXITCODE } finally { Pop-Location } }
    }
    It 'records a small fix, and the approval then stands' {
        $d = New-SfRepo
        $t = Get-Content "$d/specs/1-x/spec.md"; $t[3] = 'line 4 of the approved spec, corrected'; $t | Set-Content "$d/specs/1-x/spec.md"
        Invoke-Sf $d | Should -Be 0
        $rec = (Get-Content "$d/specs/1-x/item.md" -Raw) -replace "`r`n", "`n"
        $rec | Should -Not -Match 'Spec fix:'
        $fx = @((Get-StoredSpec $d 1).approval.fixes)
        $fx.Count | Should -Be 1; $fx[0].reason | Should -Be 'fixed a typing mistake'; $fx[0].to | Should -Be (Get-TextHash "$d/specs/1-x/spec.md")
        Get-SpecApprovalProblem $rec $d | Should -BeNullOrEmpty
        $t = Get-Content "$d/specs/1-x/spec.md"; $t[5] = 'line 6 of the approved spec, corrected'; $t | Set-Content "$d/specs/1-x/spec.md"
        Get-SpecApprovalProblem $rec $d | Should -Match 'changed after the operator approved it'
        Remove-Item $d -Recurse -Force
    }
    It 'refuses a large change' {
        $d = New-SfRepo
        (1..20 | ForEach-Object { "a rewritten line $_" }) -join "`n" | Set-Content "$d/specs/1-x/spec.md"
        Invoke-Sf $d | Should -Be 1
        (Get-Content "$d/specs/1-x/item.md" -Raw) | Should -Not -Match 'Spec fix:'
        Remove-Item $d -Recurse -Force
    }
}

Describe 'spec-agreed.ps1 binds only the presented version, once' {
    BeforeAll {
        $script:sa = Join-Path $repo 'extensions/workflow-gates/scripts/spec-agreed.ps1'
        function New-SaRepo {
            $d = Join-Path ([IO.Path]::GetTempPath()) "sar-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            New-Item -ItemType Directory -Force "$d/.specify/items", "$d/.specify/wkr", "$d/specs/001-x" | Out-Null
            '{"number":1}' | Set-Content "$d/.specify/items/current.json"
            "the spec as presented`n`n## Assumptions`n`n- the API returns JSON. Validated: ran GET /x`n" | Set-Content "$d/specs/001-x/spec.md"
            $h = (Get-TextHash "$d/specs/001-x/spec.md")
            "# WKR-1`nWorking spec: ``specs/001-x/spec.md```n`n## Permanent names`n`nNone`n`n## Vertical slice`n`n### Step 1: can do x`n- Shows: page x`n- Screen: page x`n- API: GET /x`n- MCP: list_x`n- Data: not needed: reads only`n`n## End-to-end scenarios`n`nNone: unit only`n" | Set-Content "$d/.specify/wkr/1.md"
            Set-StoredSpecPresented $d 1 'specs/001-x/spec.md' $h
            Set-SaBoard $d 'Product Backlog Item'
            $d
        }
        function Set-SaBoard($d, $type) {
            New-Item -ItemType Directory -Force "$d/.specify/memory" | Out-Null
            $cfg = Get-Content (Join-Path $repo 'extensions/workflow-gates/workflow/workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
            $cfg.board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }
            $cfg | ConvertTo-Json -Depth 10 | Set-Content "$d/.specify/memory/workflow.json"
            @{ items = @(@{ id = 1; title = 'item 1'; type = $type; state = 'Specifying'; tags = @(); createdAt = '2026-11-01T00:00:00Z'; body = ''; comments = @(); pr = $null }) } | ConvertTo-Json -Depth 10 | Set-Content "$d/board.json"
        }
        function Invoke-Sa($d, $words = 'yes build it as written') { $env:NKDA_TRANSCRIPT_DIR = Join-Path $d '.transcripts'; New-Item -ItemType Directory -Force $env:NKDA_TRANSCRIPT_DIR | Out-Null; if ($words) { (@{ type = 'user'; message = @{ role = 'user'; content = "$words" } } | ConvertTo-Json -Compress) | Add-Content (Join-Path $env:NKDA_TRANSCRIPT_DIR 's.jsonl') }; Push-Location $d; try { if ($words) { pwsh -NoProfile -File $sa -Words $words 2>$null | Out-Null } else { pwsh -NoProfile -File $sa 2>$null | Out-Null }; $LASTEXITCODE } finally { Pop-Location } }
        function Get-SpecRecord($d) { Get-StoredSpec $d 1 }
    }
    It 'refuses to record the approval of a plan with a horizontal step' {
        $d = New-SaRepo; $f = "$d/.specify/wkr/1.md"
        (Get-Content $f -Raw).Replace('- Shows: page x', '- Shows: not needed: plumbing first') | Set-Content $f
        Invoke-Sa $d | Should -Be 1
        (Get-SpecRecord $d).approval | Should -BeNullOrEmpty
        Remove-Item $d -Recurse -Force
    }
    It 'records the approval in board state, bound to the presented version, and writes no line on the record' {
        $d = New-SaRepo; Invoke-Sa $d | Should -Be 0
        $a = (Get-SpecRecord $d).approval
        $a.words | Should -Be 'yes build it as written'
        $a.path | Should -Be 'specs/001-x/spec.md'
        $a.sha256 | Should -Be (Get-TextHash "$d/specs/001-x/spec.md")
        $a.at | Should -Not -BeNullOrEmpty
        $rec = Get-Content "$d/.specify/wkr/1.md" -Raw
        $rec | Should -Not -Match '(?m)^Spec (agreed|version|presented):'
        Get-SpecApprovalProblem ($rec -replace "`r`n", "`n") $d 1 | Should -BeNullOrEmpty
        Invoke-Sa $d $null | Should -Be 0   # the workflow's own step, run again without -Words
        Remove-Item $d -Recurse -Force
    }
    It 'refuses a Bug whose record has no Cause: or Fix: line (#248)' {
        $d = New-SaRepo; Set-SaBoard $d 'Bug'
        Invoke-Sa $d | Should -Be 1
        (Get-SpecRecord $d).approval | Should -BeNullOrEmpty
        Add-Content "$d/.specify/wkr/1.md" "`nCause: c`nFix: f"
        Invoke-Sa $d | Should -Be 0
        Remove-Item $d -Recurse -Force
    }
    It 'stops standing once Permanent names change after the approval (#248)' {
        $d = New-SaRepo; Invoke-Sa $d | Should -Be 0
        $f = "$d/.specify/wkr/1.md"
        Get-SpecApprovalProblem ((Get-Content $f -Raw) -replace "`r`n", "`n") $d 1 | Should -BeNullOrEmpty
        ((Get-Content $f -Raw) -replace "`r`n", "`n").Replace("## Permanent names`n`nNone", "## Permanent names`n`n- ExportNameLimit") | Set-Content $f
        Get-SpecApprovalProblem ((Get-Content $f -Raw) -replace "`r`n", "`n") $d 1 | Should -Match 'Permanent names, Cause: or Fix: changed'
        Remove-Item $d -Recurse -Force
    }
    It 'presents a spec changed after the approval, which then needs his approval again (#272)' {
        $d = New-SaRepo; Invoke-Sa $d | Should -Be 0
        ("a revised line`n" + (Get-Content "$d/specs/001-x/spec.md" -Raw)) | Set-Content "$d/specs/001-x/spec.md"
        Push-Location $d; try { pwsh -NoProfile -File (Join-Path $repo 'extensions/workflow-gates/scripts/present-spec.ps1') -Path specs/001-x/spec.md -Id 1 2>$null | Out-Null; $LASTEXITCODE | Should -Be 0 } finally { Pop-Location }
        Get-SpecApprovalProblem ((Get-Content "$d/.specify/wkr/1.md" -Raw) -replace "`r`n", "`n") $d 1 | Should -Not -BeNullOrEmpty
        Invoke-Sa $d 'approved, the revised version' | Should -Be 0
        Get-SpecApprovalProblem ((Get-Content "$d/.specify/wkr/1.md" -Raw) -replace "`r`n", "`n") $d 1 | Should -BeNullOrEmpty
        Remove-Item $d -Recurse -Force
    }
    It 'refuses without his words' {
        $d = New-SaRepo; Invoke-Sa $d $null | Should -Be 1
        (Get-SpecRecord $d).approval | Should -BeNullOrEmpty
        Remove-Item $d -Recurse -Force
    }
    It 'accepts a button he clicked as his latest turn' {
        foreach ($w in 'Approve as written', 'Yes, approve', 'Accept as written', 'Approve revised spec') {
            $d = New-SaRepo; Invoke-Sa $d $w | Should -Be 0
            (Get-SpecRecord $d).approval | Should -Not -BeNullOrEmpty
            Remove-Item $d -Recurse -Force
        }
        Test-IsFixedApprovalPhrase 'Approved, build it but keep the old names' | Should -BeFalse
        $r = Join-Path ([IO.Path]::GetTempPath()) "ra-$([guid]::NewGuid().ToString('N').Substring(0,8))"; New-Item -ItemType Directory $r | Out-Null
        Push-Location $r; try { pwsh -NoProfile -File (Join-Path $repo 'extensions/workflow-gates/scripts/record-approval.ps1') -Id 1 -Name WP -Words 'Approve as written' 2>$null | Out-Null; $LASTEXITCODE | Should -Be 1 } finally { Pop-Location }
        Test-Path "$r/.specify/manager/board-state.json" | Should -BeFalse
        Remove-Item $r -Recurse -Force
    }
    It 'passes an item in flight whose approval is in the legacy lines and board state has none' {
        $d = New-SaRepo; Remove-Item "$d/.specify/manager" -Recurse -Force
        $h = Get-TextHash "$d/specs/001-x/spec.md"
        Add-Content "$d/.specify/wkr/1.md" "Spec presented: specs/001-x/spec.md sha256 $h`nSpec agreed: yes build it`nSpec version: specs/001-x/spec.md sha256 $h"
        Invoke-Sa $d $null | Should -Be 0
        Remove-Item $d -Recurse -Force
    }
    It 'refuses a new approval while the presented spec has no Assumptions section, or an unchecked assumption (#148)' {
        foreach ($body in "the spec`n", "the spec`n`n## Assumptions`n`n- the API returns JSON`n") {
            $d = New-SaRepo; $body | Set-Content "$d/specs/001-x/spec.md"
            Set-StoredSpecPresented $d 1 'specs/001-x/spec.md' (Get-TextHash "$d/specs/001-x/spec.md")
            Invoke-Sa $d | Should -Be 1
            (Get-SpecRecord $d).approval | Should -BeNullOrEmpty
            Remove-Item $d -Recurse -Force
        }
    }
    It 'records a new approval when an assumption is Not validated, or the section is None (#148)' {
        foreach ($body in "the spec`n`n## Assumptions`n`n- the API returns JSON. Not validated: no access to the API`n", "the spec`n`n## Assumptions`n`nNone`n") {
            $d = New-SaRepo; $body | Set-Content "$d/specs/001-x/spec.md"
            Set-StoredSpecPresented $d 1 'specs/001-x/spec.md' (Get-TextHash "$d/specs/001-x/spec.md")
            Invoke-Sa $d | Should -Be 0
            (Get-SpecRecord $d).approval.words | Should -Be 'yes build it as written'
            Remove-Item $d -Recurse -Force
        }
    }
    It 'does not re-check the Assumptions of an item whose approval is already recorded (#148)' {
        $d = New-SaRepo; 'the spec, no section' | Set-Content "$d/specs/001-x/spec.md"
        $h = Get-TextHash "$d/specs/001-x/spec.md"
        Set-StoredSpecPresented $d 1 'specs/001-x/spec.md' $h
        Set-StoredSpecApproval $d 1 'yes build it as written' 'specs/001-x/spec.md' $h
        Invoke-Sa $d | Should -Be 0
        Invoke-Sa $d $null | Should -Be 0
        Remove-Item $d -Recurse -Force
    }
    It 'refuses to bind when the spec changed after it was presented' {
        $d = New-SaRepo; 'changed before binding' | Set-Content "$d/specs/001-x/spec.md"
        Invoke-Sa $d | Should -Be 1
        Remove-Item $d -Recurse -Force
    }
    It 'refuses to rebind after a change when rerun without a new approval' {
        $d = New-SaRepo; Invoke-Sa $d | Should -Be 0
        'changed after binding' | Set-Content "$d/specs/001-x/spec.md"
        $h2 = (Get-TextHash "$d/specs/001-x/spec.md")
        Set-StoredSpecPresented $d 1 'specs/001-x/spec.md' $h2
        Invoke-Sa $d | Should -Be 1   # the old approval's words, for a version presented since
        $t = (Get-Content "$d/.specify/wkr/1.md" -Raw) -replace "`r`n", "`n"
        Get-SpecApprovalProblem $t $d 1 | Should -Match 'not approved the version last presented'
        Invoke-Sa $d 'yes, the revised one too' | Should -Be 0   # his new approval of the version presented
        Get-SpecApprovalProblem $t $d 1 | Should -BeNullOrEmpty
        Remove-Item $d -Recurse -Force
    }
}

Describe 'sync-to-repo.ps1 creates a missing generated skill' {
    It 'writes the new command''s skill into a folder that holds the extension''s other skills' {
        $sync = Join-Path $repo 'scripts/sync-to-repo.ps1'
        $tgt = Join-Path ([IO.Path]::GetTempPath()) "sy-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$tgt/.specify/extensions", "$tgt/.agentdir/skills/speckit-workflow-gates-refine" | Out-Null
        'placeholder' | Set-Content "$tgt/.agentdir/skills/speckit-workflow-gates-refine/SKILL.md"
        pwsh -NoProfile -File $sync -Target $tgt -AllowUncommitted 2>$null | Out-Null
        $LASTEXITCODE | Should -Be 0
        Test-Path "$tgt/.agentdir/skills/speckit-workflow-gates-manager/SKILL.md" | Should -BeTrue
        (Get-Content "$tgt/.agentdir/skills/speckit-workflow-gates-manager/SKILL.md" -Raw) | Should -Match '(?m)^name: speckit-workflow-gates-manager$'
        Remove-Item $tgt -Recurse -Force
    }
    It 'removes a script and a skill that are gone from nkda-speckit (#93), and keeps the rest' {
        $sync = Join-Path $repo 'scripts/sync-to-repo.ps1'
        $tgt = Join-Path ([IO.Path]::GetTempPath()) "sy-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$tgt/.specify/extensions/workflow-gates/scripts", "$tgt/.agentdir/skills/speckit-workflow-gates-gone", "$tgt/.agentdir/skills/speckit-workflow-gates-refine" | Out-Null
        'old' | Set-Content "$tgt/.specify/extensions/workflow-gates/scripts/gone.ps1"
        'old' | Set-Content "$tgt/.agentdir/skills/speckit-workflow-gates-gone/SKILL.md"
        'placeholder' | Set-Content "$tgt/.agentdir/skills/speckit-workflow-gates-refine/SKILL.md"
        pwsh -NoProfile -File $sync -Target $tgt -AllowUncommitted 2>$null | Out-Null
        $LASTEXITCODE | Should -Be 0
        Test-Path "$tgt/.specify/extensions/workflow-gates/scripts/gone.ps1" | Should -BeFalse
        Test-Path "$tgt/.agentdir/skills/speckit-workflow-gates-gone" | Should -BeFalse
        Test-Path "$tgt/.specify/extensions/workflow-gates/scripts/guard.ps1" | Should -BeTrue
        Test-Path "$tgt/.agentdir/skills/speckit-workflow-gates-refine/SKILL.md" | Should -BeTrue
        Remove-Item $tgt -Recurse -Force
    }
}

Describe 'guard: product code only for an item in Building' {
    BeforeAll {
        function New-ProdRepo($state) {
            $d = Join-Path ([IO.Path]::GetTempPath()) "pc-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            New-Item -ItemType Directory -Force "$d/.specify/memory", "$d/.specify/extensions/workflow-gates/workflow", "$d/src", "$d/docs" | Out-Null
            Copy-Item (Join-Path $repo 'extensions/workflow-gates/workflow/*') "$d/.specify/extensions/workflow-gates/workflow/"
            $cfg = Get-Content (Join-Path $repo 'extensions/workflow-gates/workflow/workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
            $cfg.board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }; $cfg.productPaths = @('src/')
            $cfg | ConvertTo-Json -Depth 20 | Set-Content "$d/.specify/memory/workflow.json"
            @{ items = @(@{ id = 9; title = 'i'; type = 'Bug'; state = $state; tags = @(); createdAt = '2026-11-01T00:00:00Z'; body = ''; comments = @(); pr = $null }) } | ConvertTo-Json -Depth 10 | Set-Content "$d/board.json"
            git -C $d init -q
            $d
        }
        function Invoke-G($d, $file) { @{ tool_name = 'Edit'; tool_input = @{ file_path = (Join-Path $d $file) } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard 2>$null | Out-Null; $LASTEXITCODE }
    }
    It 'blocks a product edit on a branch with no item' {
        $d = New-ProdRepo 'Building'; Invoke-G $d 'src/a.cs' | Should -Be 2; Remove-Item $d -Recurse -Force
    }
    It 'blocks a product edit while the item is in <state>' -ForEach @(@{ state = 'Proposed' }, @{ state = 'Refining' }, @{ state = 'Specifying' }, @{ state = 'Specified' }) {
        $d = New-ProdRepo $state; New-Item -ItemType Directory -Force "$d/.specify/items" | Out-Null; '{"number":9}' | Set-Content "$d/.specify/items/current.json"
        Invoke-G $d 'src/a.cs' | Should -Be 2; Remove-Item $d -Recurse -Force
    }
    It 'allows a product edit while the item is in <state>' -ForEach @(@{ state = 'Building' }, @{ state = 'In review' }) {
        $d = New-ProdRepo $state; New-Item -ItemType Directory -Force "$d/.specify/items" | Out-Null; '{"number":9}' | Set-Content "$d/.specify/items/current.json"
        Invoke-G $d 'src/a.cs' | Should -Be 0; Remove-Item $d -Recurse -Force
    }
    It 'allows a non-product edit with no item' {
        $d = New-ProdRepo 'Proposed'; Invoke-G $d 'docs/a.md' | Should -Be 0; Remove-Item $d -Recurse -Force
    }
    It 'blocks a product edit in Building while a wait on the operator is recorded, and allows it once cleared (#296)' {
        $d = New-ProdRepo 'Building'; New-Item -ItemType Directory -Force "$d/.specify/items" | Out-Null; '{"number":9}' | Set-Content "$d/.specify/items/current.json"
        & (Get-Module Workflow) { param($r) $old = $script:StoreRoot; $script:StoreRoot = $r; try { Set-StoredWait 9 'operator' 'spec gate shown' 'Building' } finally { $script:StoreRoot = $old } } $d
        $err = @{ tool_name = 'Edit'; tool_input = @{ file_path = (Join-Path $d 'src/a.cs') } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 2
        $err | Should -Match 'waits on the operator \(spec gate shown\)'
        Invoke-G $d 'docs/a.md' | Should -Be 0
        & (Get-Module Workflow) { param($r) $old = $script:StoreRoot; $script:StoreRoot = $r; try { Clear-StoredWait 9 } finally { $script:StoreRoot = $old } } $d
        Invoke-G $d 'src/a.cs' | Should -Be 0; Remove-Item $d -Recurse -Force
    }
    It 'allows a product edit while the recorded wait is on someone else' {
        $d = New-ProdRepo 'Building'; New-Item -ItemType Directory -Force "$d/.specify/items" | Out-Null; '{"number":9}' | Set-Content "$d/.specify/items/current.json"
        & (Get-Module Workflow) { param($r) $old = $script:StoreRoot; $script:StoreRoot = $r; try { Set-StoredWait 9 'self' 'tests running' 'Building' } finally { $script:StoreRoot = $old } } $d
        Invoke-G $d 'src/a.cs' | Should -Be 0; Remove-Item $d -Recurse -Force
    }
    Context 'a directToMain change on main, with no item' {
        BeforeAll {
            function New-MainRepo($dtm, $branch = 'main') {
                $d = New-ProdRepo 'Proposed'
                $cfg = Get-Content "$d/.specify/memory/workflow.json" -Raw | ConvertFrom-Json -AsHashtable
                if ($dtm) { $cfg.directToMain = $dtm }
                $cfg | ConvertTo-Json -Depth 20 | Set-Content "$d/.specify/memory/workflow.json"
                git -C $d checkout -q -b $branch 2>$null; git -C $d -c user.email=t@t -c user.name=t commit -q --allow-empty -m base
                $d
            }
            $script:dtmSet = @{ allowed = $true; never = @('src/Secrets/**'); kinds = @(@{ name = 'fix'; prefix = 'fix'; paths = @('src/App/**') }) }
        }
        It 'allows an edit inside a kind''s paths' { $d = New-MainRepo $dtmSet; Invoke-G $d 'src/App/a.cs' | Should -Be 0; Remove-Item $d -Recurse -Force }
        It 'refuses it on a topic branch' { $d = New-MainRepo $dtmSet 'topic/x'; Invoke-G $d 'src/App/a.cs' | Should -Be 2; Remove-Item $d -Recurse -Force }
        It 'refuses an edit outside every kind''s paths' { $d = New-MainRepo $dtmSet; Invoke-G $d 'src/Other/a.cs' | Should -Be 2; Remove-Item $d -Recurse -Force }
        It 'refuses an edit under never' {
            $s = @{ allowed = $true; never = @('src/App/Secrets/**'); kinds = @(@{ name = 'fix'; prefix = 'fix'; paths = @('src/App/**') }) }
            $d = New-MainRepo $s; Invoke-G $d 'src/App/Secrets/k.cs' | Should -Be 2; Remove-Item $d -Recurse -Force
        }
        It 'refuses it when directToMain is not set' { $d = New-MainRepo $null; Invoke-G $d 'src/App/a.cs' | Should -Be 2; Remove-Item $d -Recurse -Force }
    }
}

Describe 'auto-advance: the item moves as soon as its evidence meets the policy' {
    BeforeAll {
        $script:aa = Join-Path $repo 'extensions/workflow-gates/scripts/auto-advance.ps1'
        function New-AaRepo($state, $record) {
            $d = Join-Path ([IO.Path]::GetTempPath()) "aa-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            New-Item -ItemType Directory -Force "$d/.specify/memory", "$d/.specify/items", "$d/.specify/wkr", "$d/.specify/extensions/workflow-gates/workflow" | Out-Null
            Copy-Item (Join-Path $repo 'extensions/workflow-gates/workflow/*') "$d/.specify/extensions/workflow-gates/workflow/"
            $cfg = Get-Content (Join-Path $repo 'extensions/workflow-gates/workflow/workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
            $cfg.board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }
            $cfg | ConvertTo-Json -Depth 20 | Set-Content "$d/.specify/memory/workflow.json"
            @{ items = @(@{ id = 5; title = 'i'; type = 'Feedback'; state = $state; tags = @(); createdAt = '2026-11-01T00:00:00Z'; body = ''; comments = @(); pr = $null }) } | ConvertTo-Json -Depth 10 | Set-Content "$d/board.json"
            '{"number":5}' | Set-Content "$d/.specify/items/current.json"
            $record | Set-Content "$d/.specify/wkr/5.md"
            git -C $d init -q
            $d
        }
        function Invoke-Aa($d, $file) { @{ tool_name = 'Edit'; tool_input = @{ file_path = (Join-Path $d $file) } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $aa }
        function StateIn($d) { ((Get-Content "$d/board.json" -Raw | ConvertFrom-Json).items | Where-Object id -eq 5).state }
        $script:refined = "# WKR-5`n## Scope`n`nsrc/a`n`n## Sources read`n`ndocs/a.md`n`n## Rubber duck`n`nexplained`n`n## Architecture check`n`nOpen findings: 0`n`n## Intent and outcome`n`ncan do x`n`n## Feature changed`n`nfeature y`n`n## Permanent names`n`nNone`n`n## Systems touched`n`nworkflow engine`n`n## Vertical slice`n`n### Step 1: can do x`n- Shows: page x`n- Screen: page x`n- API: GET /x`n- MCP: list_x`n- Data: not needed: reads only"
    }
    It 'moves a Refining item to Refined once its record meets the policy' {
        $d = New-AaRepo 'Refining' $refined
        Set-BoardRecord $d 5 -WpApproved
        $out = Invoke-Aa $d '.specify/wkr/5.md'
        StateIn $d | Should -Be 'Refined'
        "$out" | Should -Match 'moved from Refining to Refined'
        Remove-Item $d -Recurse -Force
    }
    It 'leaves a Refining item whose record is not complete, lists what is missing once, then stays quiet' {
        $d = New-AaRepo 'Refining' "# WKR-5`n## Scope`n`nsrc/a"
        $out = "$(Invoke-Aa $d '.specify/wkr/5.md')"
        StateIn $d | Should -Be 'Refining'
        $out | Should -Match 'Still missing'
        $out | Should -Match "Rubber duck"
        Invoke-Aa $d '.specify/wkr/5.md' | Should -BeNullOrEmpty
        Remove-Item $d -Recurse -Force
    }
    It 'the manager pass lists what a working item is missing, marked changed once' {
        $x = Ctx (New-Board @(Item 1 'Refining' "## Scope`n`na" 'Feedback'))
        $r = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root
        $f1 = @($r.failing | Where-Object id -eq 1)[0]
        $f1.to | Should -Be 'Refined'
        ($f1.missing -join ' ') | Should -Match 'Sources read'
        $f1.changed | Should -BeTrue
        $r2 = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root
        @($r2.failing | Where-Object id -eq 1)[0].changed | Should -BeFalse
    }
    It 'never moves an item out of a state that waits for Martin' {
        $d = New-AaRepo 'Proposed' $refined
        Invoke-Aa $d '.specify/wkr/5.md' | Out-Null
        StateIn $d | Should -Be 'Proposed'
        Remove-Item $d -Recurse -Force
    }
    It 'does nothing for a write that is not the item''s evidence' {
        $d = New-AaRepo 'Refining' $refined
        Invoke-Aa $d 'src/a.cs' | Out-Null
        StateIn $d | Should -Be 'Refining'
        Remove-Item $d -Recurse -Force
    }
}

Describe 'The manager reads a worker''s record from its worktree, and gives a restart a fresh window' {
    It 'reads evidence from the worktree recorded for the item' {
        $x = Ctx (New-Board @(Item 1 'Refining' '' 'Feedback'))
        $wt = Join-Path ([IO.Path]::GetTempPath()) "wt-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$wt/.specify/wkr" | Out-Null
        "## Scope`n`na`n`n## Sources read`n`nb`n`n## Rubber duck`n`nexplained`n`n## Architecture check`n`nOpen findings: 0`n`n## Intent and outcome`n`ncan do x`n`n## Feature changed`n`nfeature y`n`n## Permanent names`n`nNone`n`n## Systems touched`n`nworkflow engine`n`n## Vertical slice`n`n### Step 1: can do x`n- Shows: page x`n- Screen: page x`n- API: GET /x`n- MCP: list_x`n- Data: not needed: reads only" | Set-Content "$wt/.specify/wkr/1.md"
        Get-ItemEvidence (& $x.ad.GetItem 1) $x.root | Should -Not -Match 'Rubber duck'
        Set-BoardRecord $x.root 1 -WpApproved -Worktree $wt
        # Checks run against the worktree; a real git worktree resolves board state to the main checkout, this plain folder does not.
        Set-BoardRecord $wt 1 -WpApproved
        Get-ItemEvidence (& $x.ad.GetItem 1) $x.root | Should -Match 'Rubber duck'
        $r = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root
        ($r.ready | Where-Object id -eq 1).to | Should -Be 'Refined'
        Remove-Item $wt -Recurse -Force
    }
    It 'does not report a restarted item as hung again on the next pass' {
        $x = Ctx (New-Board @(Item 1 'Building' '' 'Bug' @() '2026-01-01T00:00:00Z'))
        $now = [datetime]'2027-06-01T00:00:00Z'
        $r = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root -Now $now
        ($r.actions | Where-Object action -eq 'restart-step').id | Should -Be 1
        $r2 = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root -Now $now.AddMinutes(5)
        @($r2.attention | Where-Object kind -eq 'hung').Count | Should -Be 0
    }
}

Describe 'guard: the workflow''s own files and here-strings, and intake text with spaces' {
    BeforeAll {
        $script:gr = Join-Path ([IO.Path]::GetTempPath()) "gw-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$gr/.specify/items", "$gr/.specify/wkr" | Out-Null; git -C $gr init -q
        '{"number":7}' | Set-Content "$gr/.specify/items/current.json"
        "---`npurpose: tidy the docs`npaths:`n  - docs/**`n---" | Set-Content "$gr/.specify/wkr/7.md"
        function Ask($o) { $out = $o | ConvertTo-Json -Compress -Depth 5 | pwsh -NoProfile -File $guard; [bool]($out -and ($out | ConvertFrom-Json).hookSpecificOutput.permissionDecision -eq 'ask') }
    }
    AfterAll { Remove-Item $gr -Recurse -Force }
    It 'lets the workflow write <f> without asking' -ForEach @(@{ f = '.specify/bugs/x/assessment.md' }, @{ f = '.specify/assessments/x/brief.md' }, @{ f = 'specs/001-x/spec.md' }) {
        Ask @{ tool_name = 'Write'; tool_input = @{ file_path = (Join-Path $gr $f) } } | Should -BeFalse
    }
    It 'lets a step create the workflow''s own folder <f> without asking' -ForEach @(@{ f = '.specify/reviews' }, @{ f = '.specify/bugs' }) {
        Ask @{ tool_name = 'PowerShell'; tool_input = @{ command = "New-Item -ItemType Directory -Force $f" }; cwd = $gr } | Should -BeFalse
    }
    It 'reads a here-string written to the item''s record as that record' {
        Ask @{ tool_name = 'PowerShell'; tool_input = @{ command = "@'`n## Questions`n- Q-1 x (for Martin) open`n'@ | Add-Content .specify/wkr/7.md" }; cwd = $gr } | Should -BeFalse
        Ask @{ tool_name = 'PowerShell'; tool_input = @{ command = "Add-Content -Path .specify/wkr/7.md -Value @'`nx`n'@" }; cwd = $gr } | Should -BeFalse
    }
    It 'still asks for a write outside the paths' {
        Ask @{ tool_name = 'PowerShell'; tool_input = @{ command = "Set-Content src/a.cs x" }; cwd = $gr } | Should -BeTrue
    }
    It 'intake reads an item reference from text with spaces and an apostrophe' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "it-$([guid]::NewGuid().ToString('N').Substring(0,6))"; New-Item -ItemType Directory $d | Out-Null
        $s = Join-Path $repo 'extensions/workflow-gates/scripts/intake.ps1'
        Push-Location $d
        try {
            # Through the system's own shell, as an agent's command line reaches it.
            if ($IsWindows) { cmd /c "pwsh -NoProfile -File $s -Text '#3312 Pipelines - it''s not remapped'" | Out-Null }
            else { sh -c "pwsh -NoProfile -File '$s' -Text `"#3312 Pipelines - it's not remapped`"" | Out-Null }
            $code = $LASTEXITCODE
        } finally { Pop-Location }
        $code | Should -Be 0
        (Get-Content "$d/.specify/items/current.json" -Raw | ConvertFrom-Json).number | Should -Be 3312
        Remove-Item $d -Recurse -Force
    }
    It 'new-item refuses a title that closely matches an open item, unless every match is named (#72)' {
        $a = Item 3 'Approved'; $a.title = 'Pipeline repository not remapped after migration'
        $b = Item 4 'Proposed'; $b.title = 'Pipeline repository remapped twice'
        $c = Item 5 'Closed'; $c.title = 'Pipeline repository not remapped'
        $e = Item 6 'Proposed'; $e.title = 'Chat rename asked inside a step'
        $d = New-Board @($a, $b, $c, $e)
        $s = Join-Path $repo 'extensions/workflow-gates/scripts/new-item.ps1'
        'body' | Set-Content "$d/body.md"
        $out = pwsh -NoProfile -File $s -Type Bug -Title 'Pipeline repository not remapped' -BodyFile "$d/body.md" -Root $d 2>&1; $LASTEXITCODE | Should -Be 1
        "$out" | Should -Match 'nothing was filed'
        "$out" | Should -Match '#3 '; "$out" | Should -Match '#4 '; "$out" | Should -Not -Match '#5 '; "$out" | Should -Not -Match '#6 '
        $out = pwsh -NoProfile -File $s -Type Bug -Title 'Pipeline repository not remapped' -BodyFile "$d/body.md" -Root $d -NotDuplicateOf 3 2>&1
        "$out" | Should -Match 'nothing was filed'
        # Every match named: the search passes (and filing then stops only because the test board is not GitHub).
        $out = pwsh -NoProfile -File $s -Type Bug -Title 'Pipeline repository not remapped' -BodyFile "$d/body.md" -Root $d -NotDuplicateOf 3,4 2>&1
        "$out" | Should -Not -Match 'nothing was filed'
        "$out" | Should -Match 'files GitHub issues'
        @(Get-DuplicateCandidates @($e) 'Pipeline repository not remapped').Count | Should -Be 0
        Remove-Item $d -Recurse -Force
    }
    It 'intake refuses a route that does not match the item''s type, before recording the item (#143)' {
        Get-RouteMismatch 'bugfix' 'Bug' | Should -BeNullOrEmpty
        Get-RouteMismatch 'speckit' 'Product Backlog Item' | Should -BeNullOrEmpty
        Get-RouteMismatch 'assess' 'Feedback' | Should -BeNullOrEmpty
        Get-RouteMismatch 'speckit' 'Bug' | Should -Match 'bugfix route'
        $d = New-Board @((Item 5 'Specifying' '' 'Bug'), (Item 6 'Specifying'))
        $s = Join-Path $repo 'extensions/workflow-gates/scripts/intake.ps1'
        Push-Location $d
        try {
            $out = pwsh -NoProfile -File $s -Route speckit -Text '#5' 2>&1; $bad = $LASTEXITCODE
            $goodOut = pwsh -NoProfile -File $s -Route speckit -Text '#6' 2>&1; $good = $LASTEXITCODE
        } finally { Pop-Location }
        $bad | Should -Be 1
        "$out" | Should -Match 'bugfix route'
        $good | Should -Be 0
        (Get-Content "$d/.specify/items/current.json" -Raw | ConvertFrom-Json).number | Should -Be 6
        Remove-Item $d -Recurse -Force
    }
}

Describe 'Stuck items keep their state: blocked plus a reason' {
    It 'set-blocked tags an item blocked and the reason, keeps its state, and clears both' {
        $x = Ctx (New-Board @(Item 4 'Building'))
        $sb = Join-Path $repo 'extensions/workflow-gates/scripts/set-blocked.ps1'
        Push-Location $x.root; try { pwsh -NoProfile -File $sb -Why spec-reconcile-required -Id 4 | Out-Null } finally { Pop-Location }
        $i = & $x.ad.GetItem 4
        $i.state | Should -Be 'Building'
        @($i.tags) | Should -Contain 'blocked'
        @($i.tags) | Should -Contain 'spec-reconcile-required'
        Push-Location $x.root; try { pwsh -NoProfile -File $sb -Why spec-reconcile-required -Clear -Id 4 | Out-Null } finally { Pop-Location }
        $i = & $x.ad.GetItem 4
        @($i.tags) | Should -Not -Contain 'blocked'
        @($i.tags) | Should -Not -Contain 'spec-reconcile-required'
    }
    It 'the watch keeps blocked while a reason tag is on, even with no open question' {
        $x = Ctx (New-Board @(Item 5 'Building' '' 'Bug' @('blocked', 'more-information-needed')))
        Sync-ItemWatch -Config $x.cfg -Id 5 -Adapter $x.ad -Root $x.root | Out-Null
        @((& $x.ad.GetItem 5).tags) | Should -Contain 'blocked'
    }
    It 'refuses outcome-check-failed: the end-to-end scenarios run in the merge queue, and a failure is fixed with no tag' {
        $x = Ctx (New-Board @(Item 6 'Building'))
        $sb = Join-Path $repo 'extensions/workflow-gates/scripts/set-blocked.ps1'
        Push-Location $x.root; try { pwsh -NoProfile -File $sb -Why outcome-check-failed -Id 6 2>&1 | Out-Null; $code = $LASTEXITCODE } finally { Pop-Location }
        $code | Should -Not -Be 0
        @((& $x.ad.GetItem 6).tags) | Should -Not -Contain 'outcome-check-failed'
        $x.cfg.blockedReasons | Should -Not -Contain 'outcome-check-failed'
    }
}

Describe 'End-to-end scenarios: the spec names the ones that apply' {
    BeforeAll {
        function Spec-Body($scen) { "## Vertical slice`n`n### Step 1: can do x`n- Shows: page x`n`n## End-to-end scenarios`n`n$scen`n`n## Spec`n`nok`n`n## Personas`n`nok`n`n## Red team`n`nok`n`n## MCP story`n`nok`n`n## API story`n`nok`n`n## Refactor assessment`n`nok`n" }
        # The spec's approval is its own check (below); these tests are about the scenarios.
        function Check-Spec($body) { $x = Ctx (New-Board @(Item 1 'Specifying' $body)); @((Test-Move -Config $x.cfg -Item (& $x.ad.GetItem 1) -To 'Specified' -Adapter $x.ad -Root $x.root -SkipScripts).failures | Where-Object { $_ -notmatch 'not approved the spec' }) }
    }
    It 'refuses Specified for any type, a Bug included, until the operator has approved the spec (#146)' {
        $x = Ctx (New-Board @(Item 1 'Specifying' "## Vertical slice`n`n### Step 1: can do x`n- Shows: page x`n`n## End-to-end scenarios`n`nNone: x`n`n## Cause`n`nc`n`n## Proposed fix`n`nf`n" '' 'Bug'))
        (Test-Move -Config $x.cfg -Item (& $x.ad.GetItem 1) -To 'Specified' -Adapter $x.ad -Root $x.root -SkipScripts).failures -join ' ' | Should -Match 'not approved the spec'
    }
    It 'passes with the scenarios that apply' {
        Check-Spec (Spec-Body '- Book a meeting: the invite names who and why') | Should -BeNullOrEmpty
    }
    It 'passes with None and a reason' {
        Check-Spec (Spec-Body 'None: a wording change only') | Should -BeNullOrEmpty
    }
    It 'refuses with no End-to-end scenarios section' {
        Check-Spec ((Spec-Body 'x') -replace '(?s)## End-to-end scenarios.*?(?=## Spec)', '') | Should -Contain "no 'End-to-end scenarios' section (the repo's scenarios that apply, or 'None: <reason>')"
    }
}

Describe 'The item record lives in specs/<issue>-<name>/' {
    It 'New-ItemFolder creates the folder from the title and moves an older record into it' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "ir-$([guid]::NewGuid().ToString('N').Substring(0,6))"; New-Item -ItemType Directory -Force "$d/.specify/wkr" | Out-Null
        'old record' | Set-Content "$d/.specify/wkr/42.md"
        $folder = New-ItemFolder $d 42 "Pipeline repo not remapped: it's broken"
        Split-Path $folder -Leaf | Should -Be '42-pipeline-repo-not-remapped-it-s-broken'
        Get-Content (Join-Path $folder 'item.md') -Raw | Should -Match 'old record'
        Test-Path "$d/.specify/wkr/42.md" | Should -BeFalse
        Get-ItemRecordPath $d 42 | Should -Be (Join-Path $folder 'item.md')
        Remove-Item $d -Recurse -Force
    }
    It 'the guard reads the Purpose and paths from specs/<issue>-<name>/item.md' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "ig-$([guid]::NewGuid().ToString('N').Substring(0,6))"
        New-Item -ItemType Directory -Force "$d/.specify/items", "$d/specs/7-tidy-docs" | Out-Null; git -C $d init -q
        '{"number":7}' | Set-Content "$d/.specify/items/current.json"
        "---`npurpose: tidy the docs`npaths:`n  - docs/**`n---" | Set-Content "$d/specs/7-tidy-docs/item.md"
        $out = @{ tool_name = 'Edit'; tool_input = @{ file_path = (Join-Path $d 'src/a.cs') } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard
        ($out | ConvertFrom-Json).hookSpecificOutput.permissionDecision | Should -Be 'ask'
        Remove-Item $d -Recurse -Force
    }
}

Describe 'Spec fingerprints ignore line endings' {
    It 'gives the same fingerprint for LF and CRLF copies of a spec' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "eol-$([guid]::NewGuid().ToString('N').Substring(0,6))"; New-Item -ItemType Directory $d | Out-Null
        [IO.File]::WriteAllText("$d/lf.md", "# Spec`nline one`nline two`n"); [IO.File]::WriteAllText("$d/crlf.md", "# Spec`r`nline one`r`nline two`r`n")
        Get-TextHash "$d/lf.md" | Should -Be (Get-TextHash "$d/crlf.md")
        [IO.File]::WriteAllText("$d/other.md", "# Spec`nline one`nline 2`n")
        Get-TextHash "$d/other.md" | Should -Not -Be (Get-TextHash "$d/lf.md")
        Remove-Item $d -Recurse -Force
    }
}

Describe 'An approval bound before the line-ending change stays valid' {
    It 'accepts a fingerprint recorded over the raw bytes while the file is unchanged' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "lg-$([guid]::NewGuid().ToString('N').Substring(0,6))"; New-Item -ItemType Directory $d | Out-Null
        [IO.File]::WriteAllText("$d/spec.md", "# Spec`r`nline one`r`n")
        $old = (Get-FileHash "$d/spec.md" -Algorithm SHA256).Hash.ToLower()
        Test-TextHash "$d/spec.md" $old | Should -BeTrue
        [IO.File]::WriteAllText("$d/spec.md", "# Spec`r`nline two`r`n")
        Test-TextHash "$d/spec.md" $old | Should -BeFalse
        Remove-Item $d -Recurse -Force
    }
}

Describe 'guard: only what a command writes, comments in paths, and folder/**' {
    BeforeAll {
        # Linux and macOS set no TEMP; these commands name it as a Windows agent writes them, so it is given one.
        if (-not $env:TEMP) { $env:TEMP = [IO.Path]::GetTempPath().TrimEnd('/', '\') }
        $script:gx = Join-Path ([IO.Path]::GetTempPath()) "gx-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$gx/.specify/items", "$gx/specs/9-x", "$gx/tools/e2e/scenarios/t9" | Out-Null; git -C $gx init -q
        '{"number":9}' | Set-Content "$gx/.specify/items/current.json"
        "---`npurpose: fix it`npaths:`n  - src/Lib/**/Review*.cs   # the new review category`n  - tools/e2e/scenarios/t9/**`n---" | Set-Content "$gx/specs/9-x/item.md"
        function AskX($cmd) { $out = @{ tool_name = 'PowerShell'; tool_input = @{ command = $cmd }; cwd = $gx } | ConvertTo-Json -Compress -Depth 5 | pwsh -NoProfile -File $guard; [bool]($out -and ($out | ConvertFrom-Json).hookSpecificOutput.permissionDecision -eq 'ask') }
    }
    AfterAll { Remove-Item $gx -Recurse -Force }
    It 'does not take the text being written for a file' { AskX '$f = ''specs/9-x/item.md''; Add-Content $f "`nSpec agreed: Spec agreed"' | Should -BeFalse }
    It 'does not take the source of a copy for a file being written' { AskX 'Copy-Item -Recurse src/Other/thing.cs "$env:TEMP/x/"' | Should -BeFalse }
    It 'still asks when a copy writes outside the paths' { AskX 'Copy-Item tools/e2e/scenarios/t9/a.ps1 src/Other/b.cs' | Should -BeTrue }
    It 'reads a path with a trailing comment' { AskX 'Set-Content src/Lib/Core/ReviewLog.cs x' | Should -BeFalse }
    It 'matches a folder against its own folder/** path' { AskX 'Remove-Item -Recurse tools/e2e/scenarios/t9' | Should -BeFalse }
    It 'does not take a > inside a quoted string for a redirection' { AskX '$b = gh api repos/o/n/pulls/1/reviews/2 --jq .body; $b -replace ''<[^>]+>'','''' -replace ''^\s*>\s*>?\s*'',''''' | Should -BeFalse }
    It 'still asks for a real redirection outside the paths' { AskX 'gh api x > src/Other/out.txt' | Should -BeTrue }
    It 'does not ask about a redirect to the temp folder, written with an environment variable' {
        AskX 'pwsh -File gate.ps1 *> "$env:TEMP\gate.log"' | Should -BeFalse
        AskX 'pwsh -File gate.ps1 > ${env:TEMP}/gate.log' | Should -BeFalse
        AskX 'pwsh -File gate.ps1 > %TEMP%\gate.log' | Should -BeFalse
    }
    It 'does not ask about a redirect to a variable it cannot follow' { AskX 'gh api x > $logPath' | Should -BeFalse }
    It 'follows a variable assigned in the same command' {
        AskX '$f=''src/Other/x.cs''; Set-Content $f ''text''' | Should -BeTrue
        AskX '$log="$env:TEMP\a.log"; pwsh -File g.ps1 *> $log' | Should -BeFalse
    }
    It 'does not read the text being added as the file' { AskX '$f=(gci specs).FullName; Add-Content $f "`nSpec agreed: Spec agreed"' | Should -BeFalse }
    It 'does not read a here-string as a command' {
        AskX "`$t = @'`nrm src/Other/x.cs`n<html><body>busy</body></html> > src/Other/y`n'@; Set-Content tools/e2e/scenarios/t9/a.ps1 `$t" | Should -BeFalse
        AskX "git commit -q -m @'`nScope -All; rm -rf src/Other`n'@" | Should -BeFalse
    }
    It 'does not take git rm for rm, nor a flag for a path' {
        AskX 'git rm -r -q --cached specs/1-x' | Should -BeFalse
        AskX 'rm -- src/Other/x.cs' | Should -BeTrue
    }
    It 'does not take an expression for a path' {
        AskX '$t=[IO.Path]::GetTempPath(); ./x.ps1 *> (Join-Path $t ''c.log'')' | Should -BeFalse
        AskX 'Set-Content (Resolve-Path src/Other/x.cs) ''y''' | Should -BeFalse
    }
    It 'treats .specify/feature.json as the workflow''s own file' { AskX 'Set-Content .specify/feature.json ''{}''' | Should -BeFalse }
    It 'does not ask about a file git ignores, such as test output' {
        AskX 'Remove-Item testResults.xml -ErrorAction SilentlyContinue' | Should -BeTrue
        'testResults.xml' | Set-Content "$gx/.gitignore"
        try { AskX 'Remove-Item testResults.xml -ErrorAction SilentlyContinue' | Should -BeFalse } finally { Remove-Item "$gx/.gitignore" -Force }
    }
}

Describe 'Docs say what the item added, and no temporary file reaches main' {
    BeforeAll {
        $script:dk = Join-Path $repo 'extensions/workflow-gates/scripts/docs-check.ps1'
        function New-DocsRepo([string]$record) {
            $d = Join-Path ([IO.Path]::GetTempPath()) "dk-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            New-Item -ItemType Directory -Force "$d/.specify/items", "$d/.specify/memory", "$d/.specify/extensions/workflow-gates/workflow", "$d/platform/specs/core", "$d/src/core", "$d/specs/5-x" | Out-Null
            Copy-Item (Join-Path $repo 'extensions/workflow-gates/workflow/*') "$d/.specify/extensions/workflow-gates/workflow/"
            '{ "specRoot": "platform/specs" }' | Set-Content "$d/.specify/memory/workflow.json"
            "- core: src/core/" | Set-Content "$d/platform/specs/systems.md"; 'old' | Set-Content "$d/platform/specs/core/README.md"
            '{"number":5}' | Set-Content "$d/.specify/items/current.json"
            git -C $d init -q -b main; git -C $d add -A; git -C $d -c user.email=t@t -c user.name=t commit -q -m base; git -C $d checkout -q -b topic
            'x' | Set-Content "$d/src/core/a.cs"
            $record | Set-Content "$d/specs/5-x/item.md"
            $d
        }
        function Run-Dk($d) { git -C $d add -A; Push-Location $d; try { pwsh -NoProfile -File $dk -Base main 2>$null | Out-Null; $LASTEXITCODE } finally { Pop-Location } }
    }
    It 'fails when a touched system''s docs are not named under Docs updated' {
        $d = New-DocsRepo "# 5"; 'The new review log.' | Set-Content "$d/platform/specs/core/README.md"
        Run-Dk $d | Should -Be 1; Remove-Item $d -Recurse -Force
    }
    It 'passes when the named doc changed and contains the phrase' {
        $d = New-DocsRepo "# 5`n## Docs updated`n- core: ``platform/specs/core/README.md``: review log"; 'The new review log.' | Set-Content "$d/platform/specs/core/README.md"
        Run-Dk $d | Should -Be 0; Remove-Item $d -Recurse -Force
    }
    It 'passes when main already has the approved text, and fails when it has not' {
        $d = New-DocsRepo "# 5`n## Docs updated`n- core: ``platform/specs/core/README.md``: old"; Run-Dk $d | Should -Be 0; Remove-Item $d -Recurse -Force
        $d = New-DocsRepo "# 5`n## Docs updated`n- core: ``platform/specs/core/README.md``: review log"; Run-Dk $d | Should -Be 1; Remove-Item $d -Recurse -Force
    }
    It 'fails when the named doc does not contain the phrase' {
        $d = New-DocsRepo "# 5`n## Docs updated`n- core: ``platform/specs/core/README.md``: review log"; 'Something else.' | Set-Content "$d/platform/specs/core/README.md"
        Run-Dk $d | Should -Be 1; Remove-Item $d -Recurse -Force
    }
    It 'accepts a Docs unchanged reason only if it came before Martin''s approval' {
        $d = New-DocsRepo "# 5`nDocs unchanged: core: internal rename only`nSpec agreed: yes do it"; Run-Dk $d | Should -Be 0; Remove-Item $d -Recurse -Force
        $d = New-DocsRepo "# 5`nSpec agreed: yes do it`nDocs unchanged: core: internal rename only"; Run-Dk $d | Should -Be 1; Remove-Item $d -Recurse -Force
    }
    It 'bug-to-item moves the stock assessment into the item''s folder' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "bt-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$d/.specify/items", "$d/.specify/bugs/slug", "$d/specs/6-thing" | Out-Null
        '{"number":6}' | Set-Content "$d/.specify/items/current.json"; '# 6' | Set-Content "$d/specs/6-thing/item.md"
        "## Reproduction`nfails`n## Root Cause Hypothesis`ncause`n## Proposed Remediation`nfix" | Set-Content "$d/.specify/bugs/slug/assessment.md"
        $bt = Join-Path $repo 'extensions/workflow-gates/scripts/bug-to-item.ps1'
        Push-Location $d; try { pwsh -NoProfile -File $bt 2>$null | Out-Null; $code = $LASTEXITCODE } finally { Pop-Location }
        $code | Should -Be 0
        Test-Path "$d/specs/6-thing/assessment.md" | Should -BeTrue
        Test-Path "$d/.specify/bugs" | Should -BeFalse
        (Get-Content "$d/specs/6-thing/item.md" -Raw) | Should -Match 'Working spec: `specs/6-thing/assessment.md`'
        Remove-Item $d -Recurse -Force
    }
    It 'bug-to-item writes the one-line Cause and Fix the spec approval needs' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "bt-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$d/.specify/items", "$d/.specify/bugs/slug", "$d/specs/6-thing" | Out-Null
        '{"number":6}' | Set-Content "$d/.specify/items/current.json"; '# 6' | Set-Content "$d/specs/6-thing/item.md"
        "## Reproduction`nfails`n## Root Cause Hypothesis`n- **The driver drops WorkItemIDs.**`nmore`n## Proposed Remediation`n1. Pass the IDs through.`n" | Set-Content "$d/.specify/bugs/slug/assessment.md"
        $bt = Join-Path $repo 'extensions/workflow-gates/scripts/bug-to-item.ps1'
        Push-Location $d; try { pwsh -NoProfile -File $bt 2>$null | Out-Null } finally { Pop-Location }
        $t = Get-Content "$d/specs/6-thing/item.md" -Raw
        $t | Should -Match '(?m)^Cause: The driver drops WorkItemIDs\.\s*$'
        $t | Should -Match '(?m)^Fix: Pass the IDs through\.\s*$'
        Remove-Item $d -Recurse -Force
    }
}

Describe 'An approved assessment moved into the item''s folder keeps its approval' {
    It 'the Ready check and bug-to-item accept the moved, unchanged assessment without a new presentation' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "mv-$([guid]::NewGuid().ToString('N').Substring(0,6))"
        New-Item -ItemType Directory -Force "$d/.specify/items", "$d/.specify/bugs/slug", "$d/specs/8-thing" | Out-Null
        '{"number":8}' | Set-Content "$d/.specify/items/current.json"
        $a = "## Reproduction`nfails`n## Root Cause Hypothesis`ncause`n## Proposed Remediation`nfix"; $a | Set-Content "$d/.specify/bugs/slug/assessment.md"
        $h = Get-TextHash "$d/.specify/bugs/slug/assessment.md"
        "# 8`nWorking spec: ``.specify/bugs/slug/assessment.md```nSpec presented: .specify/bugs/slug/assessment.md sha256 $h`nSpec agreed: yes fix it`nSpec version: .specify/bugs/slug/assessment.md sha256 $h" | Set-Content "$d/specs/8-thing/item.md"
        $bt = Join-Path $repo 'extensions/workflow-gates/scripts/bug-to-item.ps1'
        Push-Location $d; try { pwsh -NoProfile -File $bt 2>$null | Out-Null } finally { Pop-Location }
        Test-Path "$d/specs/8-thing/assessment.md" | Should -BeTrue
        $t = (Get-Content "$d/specs/8-thing/item.md" -Raw) -replace "`r`n", "`n"
        @([regex]::Matches($t, '(?m)^Spec presented:')).Count | Should -Be 1
        Push-Location $d; try { Get-SpecApprovalProblem $t '.' | Should -BeNullOrEmpty } finally { Pop-Location }
        Remove-Item $d -Recurse -Force
    }
}

Describe 'guard: an item may update the docs of the systems it touches' {
    BeforeAll {
        $script:gd2 = Join-Path ([IO.Path]::GetTempPath()) "gd2-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$gd2/.specify/items", "$gd2/.specify/memory", "$gd2/specs/4-x", "$gd2/platform/specs" | Out-Null; git -C $gd2 init -q
        '{ "docsRoot": "platform/specs" }' | Set-Content "$gd2/.specify/memory/workflow.json"
        "- core: src/Core/`n- hosting: src/Host/" | Set-Content "$gd2/platform/specs/systems.md"
        '{"number":4}' | Set-Content "$gd2/.specify/items/current.json"
        "---`npurpose: fix core`npaths:`n  - src/Core/**`n---" | Set-Content "$gd2/specs/4-x/item.md"
        function AskD($file) { $out = @{ tool_name = 'Write'; tool_input = @{ file_path = (Join-Path $gd2 $file) } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard; [bool]($out -and ($out | ConvertFrom-Json).hookSpecificOutput.permissionDecision -eq 'ask') }
    }
    AfterAll { Remove-Item $gd2 -Recurse -Force }
    It 'allows the docs of a system its paths touch' { AskD 'platform/specs/core/README.md' | Should -BeFalse }
    It 'asks for the docs of a system it does not touch' { AskD 'platform/specs/hosting/README.md' | Should -BeTrue }
}

Describe 'docs-check reads a Docs unchanged reason from the approved spec' {
    It 'accepts a waiver written in the approved assessment, and not one in an unapproved one' {
        $dk2 = Join-Path $repo 'extensions/workflow-gates/scripts/docs-check.ps1'
        $d = Join-Path ([IO.Path]::GetTempPath()) "wv-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$d/.specify/items", "$d/.specify/memory", "$d/.specify/extensions/workflow-gates/workflow", "$d/platform/specs/core", "$d/src/core", "$d/specs/7-x" | Out-Null
        Copy-Item (Join-Path $repo 'extensions/workflow-gates/workflow/*') "$d/.specify/extensions/workflow-gates/workflow/"
        '{ "specRoot": "platform/specs" }' | Set-Content "$d/.specify/memory/workflow.json"
        "- core: src/core/" | Set-Content "$d/platform/specs/systems.md"; '{"number":7}' | Set-Content "$d/.specify/items/current.json"
        git -C $d init -q -b main; git -C $d add -A; git -C $d -c user.email=t@t -c user.name=t commit -q -m base; git -C $d checkout -q -b topic
        'x' | Set-Content "$d/src/core/a.cs"
        "## Proposed Remediation`nfix`n- Docs unchanged: core: internal fix only" | Set-Content "$d/specs/7-x/assessment.md"
        $h = Get-TextHash "$d/specs/7-x/assessment.md"
        "# 7`nSpec presented: specs/7-x/assessment.md sha256 $h`nSpec agreed: yes fix it`nSpec version: specs/7-x/assessment.md sha256 $h" | Set-Content "$d/specs/7-x/item.md"
        git -C $d add -A
        Push-Location $d; try { pwsh -NoProfile -File $dk2 -Base main 2>$null | Out-Null; $LASTEXITCODE | Should -Be 0 } finally { Pop-Location }
        'changed after approval' | Add-Content "$d/specs/7-x/assessment.md"; git -C $d add -A
        Push-Location $d; try { pwsh -NoProfile -File $dk2 -Base main 2>$null | Out-Null; $LASTEXITCODE | Should -Be 1 } finally { Pop-Location }
        Remove-Item $d -Recurse -Force
    }
}

Describe 'Vertical slice check' {
    BeforeAll {
        Import-Module (Join-Path $repo 'extensions/workflow-gates/workflow/Workflow.psm1') -Force
        $script:L = @('Screen', 'API', 'MCP', 'Data')
        function S([string]$steps) { "## Vertical slice`n`n$steps`n`n## Next`n" }
    }
    It 'passes a step that shows its result, with no layers set (the core default)' {
        Get-SliceLayers @{} | Should -BeNullOrEmpty
        Get-SliceProblem (S "### Step 1: migrate links`n- Shows: devopsmigration execute reports each link") @() | Should -BeNullOrEmpty
    }
    It 'passes a step with every one of the repo''s layers' { Get-SliceProblem (S "### Step 1: see posts`n- Shows: Syndication page`n- Screen: page`n- API: GET /p`n- MCP: list_p`n- Data: not needed: reads only") $L | Should -BeNullOrEmpty }
    It 'refuses a missing section or no steps' {
        Get-SliceProblem "## Other`n`nx" $L | Should -Match 'no .Vertical slice.'
        Get-SliceProblem (S 'all layers') $L | Should -Match 'no steps'
    }
    It 'refuses a step with no Shows, or Shows not needed (the #207 case)' {
        Get-SliceProblem (S "### Step 1: import posts`n- API: import") @() | Should -Match 'no Shows line'
        Get-SliceProblem (S "### Step 1: import posts`n- Shows: not needed: later") @() | Should -Match 'Shows is empty'
    }
    It 'refuses a missing or empty layer the repo sets' {
        Get-SliceProblem (S "### Step 1: x`n- Shows: s`n- Screen: page`n- API: GET`n- Data: table") $L | Should -Match 'Step 1: x: no MCP line'
        Get-SliceProblem (S "### Step 1: x`n- Shows: s`n- Screen: page`n- API: tbd`n- MCP: t`n- Data: d") $L | Should -Match 'API is empty'
    }
    It 'refuses not needed with no reason' { Get-SliceProblem (S "### Step 1: x`n- Shows: s`n- Screen: page`n- API: a`n- MCP: not needed`n- Data: d") $L | Should -Match "not in the form 'not needed: <reason>'" }
    It 'names the expected form when a reason is written without the colon (#159)' { Get-SliceProblem (S "### Step 1: x`n- Shows: s`n- Screen: page`n- API: a`n- MCP: not needed, no MCP tool reads this`n- Data: d") $L | Should -Match "'not needed: <reason>'.*no MCP tool reads this" }
    It 'checks every step, not only the first' {
        Get-SliceProblem (S "### Step 1: a`n- Shows: s`n`n### Step 2: b`n- API: a") @() | Should -Match 'Step 2: b: no Shows line'
    }
    It 'shows the expected format in the refusal (#32)' {
        $m = (Test-Check -Check @{ type = 'slice'; message = 'not sliced: <step>: <the layer missing or empty>' } -Item @{ id = 1 } -Evidence (S "### Step 1: x`n- API: a") -Config @{ sliceLayers = @('API') }).message
        $m | Should -Match 'Step 1: x: no Shows line'
        $m | Should -Match '### Step n:'
        $m | Should -Match '- Shows:'
        $m | Should -Match 'for API'
    }
    It 'uses the repo''s own layers' {
        Get-SliceLayers @{ sliceLayers = @('CLI', 'Data') } | Should -Be @('CLI', 'Data')
        Get-SliceProblem (S "### Step 1: x`n- Shows: migrate output`n- CLI: migrate`n- Data: d") @('CLI', 'Data') | Should -BeNullOrEmpty
    }
}
Describe 'status.ps1 reports the facts for each WP' {
    BeforeAll {
        $script:st = Join-Path $repo 'extensions/workflow-gates/scripts/status.ps1'
        $script:sr = Join-Path ([IO.Path]::GetTempPath()) "st-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$sr/.specify/memory", "$sr/.specify/manager", "$sr/bin" | Out-Null
        git -C $sr init -q 2>$null
        $cfg = Get-Content (Join-Path $repo 'extensions/workflow-gates/workflow/workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
        $cfg.board = @{ adapter = 'file'; path = 'board.json' }
        $cfg | ConvertTo-Json -Depth 20 | Set-Content "$sr/.specify/memory/workflow.json"
        @{ items = @(
            @{ id = 1; title = 'one'; type = 'Bug'; state = 'Building'; tags = @(); createdAt = '2026-11-01T00:00:00Z'; body = ''; comments = @() },
            @{ id = 2; title = 'two'; type = 'Bug'; state = 'Validating'; tags = @('blocked'); createdAt = '2026-11-01T00:00:00Z'; body = "## Questions`n`n- Q-1 which way? open"; comments = @() },
            @{ id = 3; title = 'three'; type = 'Bug'; state = 'Proposed'; tags = @(); createdAt = '2026-11-01T00:00:00Z'; body = ''; comments = @() }
        ) } | ConvertTo-Json -Depth 6 | Set-Content "$sr/board.json"
        @{ '1' = @{ wkr = 'WKR-9'; moves = @() }; '2' = @{ wkr = 'WKR-9'; moves = @() } } | ConvertTo-Json -Depth 5 | Set-Content "$sr/.specify/manager/board-state.json"
        # A stand-in gh: no pull requests, no runs.
        'exit 1' | Set-Content "$sr/bin/ghstub.ps1"; New-GhShim "$sr/bin"
        function Invoke-St([switch]$J) { $o = $env:PATH; $env:PATH = Join-BinPath "$sr/bin" $o; try { Push-Location $sr; if ($J) { pwsh -NoProfile -File $st -Json } else { pwsh -NoProfile -File $st } } finally { Pop-Location; $env:PATH = $o } }
    }
    AfterAll { Remove-Item $sr -Recurse -Force -ErrorAction SilentlyContinue }
    It 'lists every WP with a WKR or In Progress, numbered within its WKR, and not the rest' {
        $r = (Invoke-St -J | Out-String | ConvertFrom-Json).rows
        @($r).Count | Should -Be 2
        ($r | Where-Object item -eq 1).wkr | Should -Be 'WKR-9'
        ($r | ForEach-Object wp | Sort-Object) -join ',' | Should -Be '1/2,2/2'
        ($r | Where-Object item -eq 2).questions | Should -Be 'Q-1'
    }
    It 'prints the facts as JSON only, with each item''s type, open questions and blocked tags, and no table' {
        $t = Invoke-St | Out-String
        $t | Should -Not -Match 'not checked'
        $t | Should -Not -Match '\| Worker state \|'
        $r2 = ($t | ConvertFrom-Json).rows | Where-Object item -eq 2
        $r2.type | Should -Be 'Bug'
        $r2.questions | Should -Be 'Q-1'
        $r2.blocked | Should -Be 'blocked'
    }
    It 'shows the board''s state in a stored [WKR#n][State] label, not the state it was stored with' {
        $bs = "$sr/.specify/manager/board-state.json"; $keep = Get-Content $bs -Raw
        try {
            @{ '1' = @{ wkr = '[WKR#1][Refining]'; moves = @() } } | ConvertTo-Json -Depth 5 | Set-Content $bs
            ((Invoke-St -J | Out-String | ConvertFrom-Json).rows | Where-Object item -eq 1).wkr | Should -Be '[WKR#1][Building]'
        } finally { Set-Content $bs $keep }
    }
}

Describe 'move-state: a worker moves only its own item' {
    It 'refuses a worker moving an item that is not in current.json' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "ms-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory (Join-Path $d '.specify/items') -Force | Out-Null
        '{ "number": 12 }' | Set-Content (Join-Path $d '.specify/items/current.json')
        $out = pwsh -NoProfile -File (Join-Path $PSScriptRoot '../../extensions/workflow-gates/scripts/move-state.ps1') -Id 99 -To Approved -Reason x -Root $d
        $LASTEXITCODE | Should -Be 1
        "$out" | Should -Match 'is not assigned to this worker'
        "$out" | Should -Not -Match 'manager'
        Remove-Item $d -Recurse -Force
    }
    It 'lets a worker move another item the board state assigns to it' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "ms-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory (Join-Path $d '.specify/items'), (Join-Path $d '.specify/manager') -Force | Out-Null
        '{ "number": 12 }' | Set-Content (Join-Path $d '.specify/items/current.json')
        @{ '12' = @{ wkr = 'WKR-7'; moves = @() }; '99' = @{ wkr = 'WKR-7'; moves = @() } } | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $d '.specify/manager/board-state.json')
        $out = pwsh -NoProfile -File (Join-Path $PSScriptRoot '../../extensions/workflow-gates/scripts/move-state.ps1') -Id 99 -To Approved -Reason x -Root $d -WhatIf 2>&1
        "$out" | Should -Not -Match 'is not assigned to this worker'
        Remove-Item $d -Recurse -Force
    }
}

Describe 'Out of Proposed to Removed or Closed: the manager''s move, with the reason in -Reason' {
    BeforeAll { $script:ms = Join-Path $repo 'extensions/workflow-gates/scripts/move-state.ps1' }
    It 'moves Proposed to Removed with the reason only in -Reason, and writes nothing on the item' {
        $x = Ctx (New-Board @(Item 1 'Proposed'))
        $out = pwsh -NoProfile -File $ms -Id 1 -To Removed -Reason 'Removed because: a duplicate of #2' -Root $x.root
        $LASTEXITCODE | Should -Be 0
        "$out" | Should -Match 'moved #1 Proposed -> Removed'
        StateOf $x 1 | Should -Be 'Removed'
        @((& $x.ad.GetItem 1).comments).Count | Should -Be 0
        (& $x.ad.GetItem 1).body | Should -Be ''
    }
    It 'moves Proposed to Closed with the reason only in -Reason' {
        $x = Ctx (New-Board @(Item 1 'Proposed'))
        (Step-Item $x 1 'Closed' 'Done by: PR #42').ok | Should -BeTrue
        StateOf $x 1 | Should -Be 'Closed'
    }
    It 'refuses either move without the reason' {
        $x = Ctx (New-Board @((Item 1 'Proposed'), (Item 2 'Proposed')))
        (Step-Item $x 1 'Removed' 'not wanted').failures | Should -Contain "no 'Removed because:' line giving the reason"
        (Step-Item $x 2 'Closed' 'already built').failures | Should -Contain "no 'Done by:' line naming the commit or pull request that already did it"
        StateOf $x 1 | Should -Be 'Proposed'; StateOf $x 2 | Should -Be 'Proposed'
    }
    It 'still refuses a worker moving its item out of Proposed' {
        $x = Ctx (New-Board @(Item 12 'Proposed'))
        New-Item -ItemType Directory -Force (Join-Path $x.root '.specify/items') | Out-Null
        '{ "number": 12 }' | Set-Content (Join-Path $x.root '.specify/items/current.json')
        $out = pwsh -NoProfile -File $ms -Id 12 -To Removed -Reason 'Removed because: not wanted' -Root $x.root
        $LASTEXITCODE | Should -Be 1
        "$out" | Should -Match 'only the manager moves an item out of it'
        StateOf $x 12 | Should -Be 'Proposed'
    }
    It 'does not take the reason as evidence for any other move' {
        $x = Ctx (New-Board @(Item 1 'Validating'))
        (Step-Item $x 1 'Closed' 'Outcome: met').failures | Should -Contain "no 'Outcome:' line. Read each part of the item's Signal from the released work yourself, then record 'Outcome: <met|not met|inconclusive>' followed by, for each part, what you read, where from and when. Ask the operator only for a part you cannot read; see worker.md."
    }
}

Describe 'One retrospective per worker: a parent''s items close without their own note' {
    It 'closes an item of a parent from Validating with no retrospective note of its own' {
        $p = Item 1 'Building' 'Outcome: met: the fix holds on the released site'; $p.children = @(2)
        $c2 = Item 2 'Validating' 'Outcome: met: the fix holds on the released site' 'Bug'; $c2.parent = 1; $c2.pr = @{ state = 'MERGED' }
        Mock Get-ItemArtifacts -ModuleName Workflow { @() }
        $x = Ctx (New-Board @($p, $c2))
        (Step-Item $x 2 'Closed').failures | Should -BeNullOrEmpty
    }
    It 'still needs the note for an item with no parent' {
        $c = Item 3 'In review' '' 'Bug'; $c.pr = @{ state = 'MERGED' }
        Mock Get-ItemArtifacts -ModuleName Workflow { @() }
        $x = Ctx (New-Board @($c))
        (Step-Item $x 3 'Closed').failures | Should -Contain 'no retrospective note: run the retro command (a blind analysis of the work against the Definition of Workflow) before the item closes'
    }
}

Describe 'Stale references are gone (#128)' {
    It 'does not take a WKR: line on the item as its owner' {
        $x = Ctx (New-Board @((Item 1 'Approved' "WKR: WKR-99" 'Bug')))
        $r = Invoke-WorkflowManager -Config $x.cfg -Adapter $x.ad -Root $x.root
        ($r.actions | Where-Object id -eq 1).action | Should -Be 'start-wkr'
        ($r.actions | Where-Object id -eq 1).wkr | Should -Be 'WKR-1'
    }
    It 'treats a "Package" type with no children as an item, not a parent' {
        Test-IsParent @{ type = 'Package' } | Should -BeFalse
        Test-IsParent @{ type = 'Product Backlog Item'; children = @(2) } | Should -BeTrue
    }
    It 'checks buildCommands is a list of strings, and defaults to none' {
        $cfg = Get-Content (Join-Path $repo 'extensions/workflow-gates/workflow/workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
        $cfg['order'] = $cfg.orderAfterMerge
        @(Get-WorkflowConfigProblem $cfg) | Should -BeNullOrEmpty
        @(Get-BuildCommands $cfg).Count | Should -Be 0
        $cfg.buildCommands = @('\bproof\.ps1\b'); @(Get-WorkflowConfigProblem $cfg) | Should -BeNullOrEmpty
        @(Get-BuildCommands $cfg) | Should -Be '\bproof\.ps1\b'
        $cfg.buildCommands = 'proof.ps1'; (@(Get-WorkflowConfigProblem $cfg) -join ' ') | Should -Match 'buildCommands is not a list of strings'
        $cfg.buildCommands = @('a', 3); (@(Get-WorkflowConfigProblem $cfg) -join ' ') | Should -Match 'buildCommands has an entry that is not a non-empty string'
    }
}

Describe 'chat-name: a worker is asked to rename a chat that does not match' {
    BeforeAll {
        $script:cn = Join-Path $PSScriptRoot '../../extensions/workflow-gates/scripts/chat-name.ps1'
        function Invoke-ChatName($dir, $title) {
            $tr = Join-Path $dir 't.jsonl'
            if ($title) { @{ type = 'custom-title'; customTitle = $title } | ConvertTo-Json -Compress | Set-Content $tr } else { '' | Set-Content $tr }
            @{ cwd = $dir; transcript_path = $tr } | ConvertTo-Json -Compress | pwsh -NoProfile -File $script:cn 2>$null
            $LASTEXITCODE
        }
    }
    It 'checks nothing outside a worker checkout' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "cn-$([guid]::NewGuid().ToString('N').Substring(0,8))"; New-Item -ItemType Directory $d | Out-Null
        Invoke-ChatName $d 'anything' | Should -Be 0
        Remove-Item $d -Recurse -Force
    }
    It 'prefixes the chat with the item''s type: BUG, PBI, FBK, else WKR' {
        Get-WorkerPrefix 'Bug' | Should -Be 'BUG'
        Get-WorkerPrefix 'Product Backlog Item' | Should -Be 'PBI'
        Get-WorkerPrefix 'Feedback' | Should -Be 'FBK'
        Get-WorkerPrefix 'Feature' | Should -Be 'WKR'
        Get-WorkerPrefix $null | Should -Be 'WKR'
    }
}

Describe 'record: a section recorded again replaces the first copy' {
    It 'leaves one copy of a section after a re-run' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "rec-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory (Join-Path $d '.specify/items') -Force | Out-Null
        '{ "number": 7 }' | Set-Content (Join-Path $d '.specify/items/current.json')
        $rec = Join-Path $PSScriptRoot '../../extensions/workflow-gates/scripts/record.ps1'
        Push-Location $d
        try {
            & $rec -Section 'Cause' -Body 'one'; & $rec -Section 'Proposed fix' -Body 'fix'; & $rec -Section 'Cause' -Body 'two'
            $text = Get-ChildItem -Recurse -Filter item.md | Select-Object -First 1 | Get-Content -Raw
        }
        finally { Pop-Location; Remove-Item $d -Recurse -Force }
        ([regex]::Matches($text, '(?m)^## Cause')).Count | Should -Be 1
        $text | Should -Match '(?s)## Cause\s+two\s+## Proposed fix\s+fix'
    }
}

Describe 'pr-ready: the item''s own local working copies are not uncommitted work' {
    It 'leaves untracked files under .specify/items/ out of the clean-tree check' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "prr-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory (Join-Path $d '.specify/items') -Force | Out-Null
        Push-Location $d
        try {
            git init -q -b main; git config user.email t@t; git config user.name t; git commit -q --allow-empty -m base
            '{ "number": 7 }' | Set-Content .specify/items/current.json
            'x' | Set-Content stray.txt
            $out = pwsh -NoProfile -File (Join-Path $PSScriptRoot '../../extensions/workflow-gates/scripts/pr-ready.ps1') 2>&1
            "$out" | Should -Match 'uncommitted changes: stray\.txt'
            "$out" | Should -Not -Match 'current\.json'
        } finally { Pop-Location; Remove-Item $d -Recurse -Force }
    }
    It 'leaves untracked review files under .specify/reviews/ out of the clean-tree check' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "prr-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory (Join-Path $d '.specify/reviews') -Force | Out-Null
        Push-Location $d
        try {
            git init -q -b main; git config user.email t@t; git config user.name t; git commit -q --allow-empty -m base
            'Open findings: 0' | Set-Content .specify/reviews/blind-review.md
            '{}' | Set-Content .specify/step-setup.json; '{}' | Set-Content .specify/step-baseline.json
            'x' | Set-Content stray.txt
            $out = pwsh -NoProfile -File (Join-Path $PSScriptRoot '../../extensions/workflow-gates/scripts/pr-ready.ps1') 2>&1
            "$out" | Should -Match 'uncommitted changes: stray\.txt'
            "$out" | Should -Not -Match 'blind-review\.md|step-setup|step-baseline'
        } finally { Pop-Location; Remove-Item $d -Recurse -Force }
    }
}

Describe 'pr-ready: the blind review, a parent''s work package and its parameters' {
    BeforeAll {
        $script:ready = (Resolve-Path (Join-Path $PSScriptRoot '../../extensions/workflow-gates/scripts/pr-ready.ps1')).Path
        $script:pcfg = Get-WorkflowConfig -Path (Join-Path $PSScriptRoot '../../extensions/workflow-gates/workflow/workflow.default.json')
        function Get-Package($States, $Body) {
            $kids = @{}; foreach ($k in $States.Keys) { $kids["$k"] = @{ id = "$k"; state = $States[$k]; type = 'Feature'; parent = 530 } }
            $ad = @{ GetItem = { param($i) $kids["$i"] }.GetNewClosure() }
            @(Get-ParentPackageProblems $pcfg $ad @{ id = 530; state = 'Building'; type = 'Feature'; children = @(221, 222, 223) } $Body)
        }
    }
    It 'accepts the Read: section before or after the count, and refuses <why>' -ForEach @(
        @{ why = 'nothing: count last'; text = "Read:`n- the diff`n`nOpen blockers: 0"; bad = $false }
        @{ why = 'nothing: Read: last'; text = "Open blockers: 0`n`nRead:`n- the diff"; bad = $false }
        @{ why = 'nothing: a review from before the marks, none open'; text = "Open findings: 0`n`nRead:`n- the diff"; bad = $false }
        @{ why = 'nothing: minor findings only'; text = "- **minor** a typo`n`nOpen blockers: 0`nMinor findings: 1"; bad = $false }
        @{ why = 'open findings with no marks'; text = "- a bug`n`nOpen findings: 1"; bad = $true }
        @{ why = 'open blockers'; text = "- **blocker** a bug`n`nOpen blockers: 1`n`nRead:`n- the diff"; bad = $true }
        @{ why = 'no count'; text = "Read:`n- the diff"; bad = $true }
        @{ why = 'a finding after the count'; text = "Open blockers: 0`n- a bug"; bad = $true }
    ) {
        $d = Join-Path ([IO.Path]::GetTempPath()) "prr-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory (Join-Path $d '.specify/reviews'), (Join-Path $d '.specify/items') -Force | Out-Null
        Push-Location $d
        try {
            git init -q -b main; git config user.email t@t; git config user.name t; git commit -q --allow-empty -m base
            '{ "number": 7 }' | Set-Content .specify/items/current.json
            $text | Set-Content .specify/reviews/blind-review.md
            $out = pwsh -NoProfile -File $ready 2>&1 | Out-String
            $out | Should -Match 'not ready'
            if ($bad) { $out | Should -Match 'blind-review\.md (has|lists)' } else { $out | Should -Not -Match 'blind-review\.md' }
        } finally { Pop-Location; Remove-Item $d -Recurse -Force }
    }
    It 'refuses an unknown parameter instead of ignoring it' {
        $out = pwsh -NoProfile -File $ready -Id 7 2>&1 | Out-String
        $LASTEXITCODE | Should -Not -Be 0
        $out | Should -Match "parameter name 'Id'"
    }
    It 'checks a parent by its items, and any other item by its own move' {
        Test-ReadyByItems $pcfg @{ id = 530; state = 'Building'; type = 'Feature'; children = @(221) } | Should -BeTrue
        Test-ReadyByItems $pcfg @{ id = 7; state = 'Building'; type = 'Feature'; children = @() } | Should -BeFalse
    }
    It 'passes a package whose named items are all in In review or past it, whatever the others are in' {
        (Get-Package @{ 221 = 'In review'; 222 = 'Validating'; 223 = 'Specified' } "Refs #530`nRefs #221`nRefs #222").Count | Should -Be 0
    }
    It 'names each item of the package that is still behind' {
        Get-Package @{ 221 = 'In review'; 222 = 'Building'; 223 = 'In review' } "Refs #221`nRefs #222" | Should -Be @('#222 is in Building, not In review or past it')
    }
    It 'refuses a pull request that names none of the parent''s items' {
        Get-Package @{ 221 = 'In review' } "Refs #530`nRefs #999" | Should -Match "names none of #530's items"
    }
}

Describe 'Outcome Done: did we meet the intended outcome' {
    It 'takes a Bug through Validating: it does not close from In review on merge' {
        $x = Ctx (New-Board @(Item 1 'In review' '' 'Bug'))
        (Step-Item $x 1 'Validating').failures -join ' ' | Should -Not -Match 'the next state is Closed'
    }
    It 'closes an item from Validating only with an Outcome: line' {
        $x = Ctx (New-Board @(Item 1 'Validating'))
        (Step-Item $x 1 'Closed').failures | Should -Contain "no 'Outcome:' line. Read each part of the item's Signal from the released work yourself, then record 'Outcome: <met|not met|inconclusive>' followed by, for each part, what you read, where from and when. Ask the operator only for a part you cannot read; see worker.md."
        $x2 = Ctx (New-Board @(Item 1 'Validating' 'Outcome: met: trainers open the Brief before 9 in 10 sessions (Martin)'))
        (Step-Item $x2 1 'Closed').failures | Should -Not -Contain "no 'Outcome:' line. Read each part of the item's Signal from the released work yourself, then record 'Outcome: <met|not met|inconclusive>' followed by, for each part, what you read, where from and when. Ask the operator only for a part you cannot read; see worker.md."
    }
}

Describe 'guard: a merge that brings origin/main into main may be pushed' {
    It 'allows a direct-to-main push whose only non-kind commit is a merge of origin/main' {
        $base = Join-Path ([IO.Path]::GetTempPath()) "gm-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        $origin = "$base/origin.git"; $a = "$base/a"; $b = "$base/b"
        git init -q --bare -b main $origin
        git clone -q $origin $a 2>$null; git -C $a config user.email t@t; git -C $a config user.name t
        New-Item -ItemType Directory "$a/.specify/memory" -Force | Out-Null
        '{ "directToMain": { "allowed": true, "kinds": [ { "name": "process", "prefix": "process", "paths": ["**"] } ] } }' | Set-Content "$a/.specify/memory/workflow.json"
        git -C $a add -A; git -C $a commit -q -m 'process: base'; git -C $a push -q origin main 2>$null
        git clone -q $origin $b 2>$null; git -C $b config user.email t@t; git -C $b config user.name t
        'y' | Set-Content "$b/y.txt"; git -C $b add -A; git -C $b commit -q -m 'process: from elsewhere'; git -C $b push -q origin main 2>$null
        'x' | Set-Content "$a/x.txt"; git -C $a add -A; git -C $a commit -q -m 'process: local change'
        git -C $a pull -q --no-rebase --no-edit origin main 2>$null
        $guard = Join-Path $PSScriptRoot '../../extensions/workflow-gates/scripts/guard.ps1'
        @{ tool_name = 'Bash'; tool_input = @{ command = 'git push origin main' }; cwd = $a } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard 2>$null
        $code = $LASTEXITCODE
        Remove-Item $base -Recurse -Force
        $code | Should -Be 0
    }
}

Describe 'An unset state field (#1)' {
    It 'writes the field on a move to the state it is read as, instead of reporting it already set' {
        $script:set = $null
        $ad = @{ GetItem = { param($id) @{ id = 1; state = 'Proposed'; stateSet = $false; type = 'Bug' } }; SetState = { param($item, $s) $script:set = $s } }
        $cfg = Get-WorkflowConfig
        $r = Move-WorkItem -Config $cfg -Id 1 -To 'Proposed' -Reason 'r' -Adapter $ad
        $r.ok | Should -BeTrue
        $r.message | Should -Match 'was empty'
        $script:set | Should -Be 'Proposed'
    }
    It 'reports already set when the field holds the state' {
        $ad = @{ GetItem = { param($id) @{ id = 1; state = 'Proposed'; stateSet = $true; type = 'Bug' } }; SetState = { throw 'not expected' } }
        (Move-WorkItem -Config (Get-WorkflowConfig) -Id 1 -To 'Proposed' -Reason 'r' -Adapter $ad).message | Should -Be 'already Proposed'
    }
}

Describe 'The manager folder ignores itself (#3)' {
    It 'creates .specify/manager/ with a .gitignore of *' {
        $d = Join-Path $TestDrive 'm/.specify/manager'
        New-ManagerDir $d
        (Get-Content (Join-Path $d '.gitignore') -Raw).Trim() | Should -Be '*'
    }
}

Describe 'auto-approve: a Bug is approved without the operator only when all five conditions pass' {
    BeforeAll {
        $script:aap = Join-Path $repo 'extensions/workflow-gates/scripts/auto-approve.ps1'
        function New-AutoRoot([string]$Type = 'Bug', [string[]]$Tags = @(), [string[]]$Paths = @('src/api/fix.cs'), [string]$Names = 'None', [string]$Extra = '', [string]$Systems, [string]$SpecRoot, [string]$Assumptions = '- the root cause is the null check. Validated: the reproduction test') {
            $r = Join-Path ([IO.Path]::GetTempPath()) "aa-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            New-Item -ItemType Directory -Force "$r/.specify/memory", "$r/specs/7-fix" | Out-Null
            git -C $r init -q 2>$null
            $cfg = Get-Content (Join-Path $repo 'extensions/workflow-gates/workflow/workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
            $cfg.board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }
            if ($SpecRoot) { $cfg.Remove('docsRoot'); $cfg.specRoot = $SpecRoot }
            $cfg | ConvertTo-Json -Depth 20 | Set-Content "$r/.specify/memory/workflow.json"
            @{ items = @(@{ id = 7; title = 'fix'; type = $Type; state = 'Proposed'; tags = @($Tags); createdAt = '2026-11-01T00:00:00Z'; body = ''; comments = @() }) } | ConvertTo-Json -Depth 6 | Set-Content "$r/board.json"
            $p = ($Paths | ForEach-Object { "  - $_" }) -join "`n"
            "---`npaths:`n$p`n---`n`n## Reproduction`n`nFails on main: test X red.`n`n## Permanent names`n`n$Names`n$Extra" | Set-Content "$r/specs/7-fix/item.md"
            $sysRoot = if ($SpecRoot) { $SpecRoot } else { 'docs/specs' }
            if ($Systems) { New-Item -ItemType Directory -Force "$r/$sysRoot" | Out-Null; Set-Content "$r/$sysRoot/systems.md" $Systems }
            "the assessment as judged`n`n## Assumptions`n`n$Assumptions`n" | Set-Content "$r/specs/7-fix/assessment.md"
            $a = "$r/assessment.md"; "Spec sha256: $(Get-TextHash "$r/specs/7-fix/assessment.md")`nVerdict: approve`nConfidence: 92%" | Set-Content $a
            (Get-Item "$r/specs/7-fix/item.md").LastWriteTimeUtc = (Get-Date).ToUniversalTime().AddMinutes(-5)
            (Get-Item "$r/specs/7-fix/assessment.md").LastWriteTimeUtc = (Get-Date).ToUniversalTime().AddMinutes(-5)
            $r
        }
        function Invoke-Aa($r, $gate) { $o = if ($gate -eq 'Spec') { pwsh -NoProfile -File $aap -Id 7 -Gate $gate -Assessment "$r/assessment.md" -Spec "$r/specs/7-fix/assessment.md" -Root $r 2>&1 | Out-String } else { pwsh -NoProfile -File $aap -Id 7 -Gate $gate -Assessment "$r/assessment.md" -Root $r 2>&1 | Out-String }; @{ code = $LASTEXITCODE; out = $o } }
        function Get-Approval($r) { & (Get-Module Workflow) { param($root) $old = $script:StoreRoot; $script:StoreRoot = $root; try { Get-StoredApproval 7 'WP' } finally { $script:StoreRoot = $old } } $r }
    }
    It 'approves the WP in board state' {
        $r = New-AutoRoot
        $x = Invoke-Aa $r 'WP'
        $x.code | Should -Be 0 -Because $x.out
        (Get-Approval $r).words | Should -BeLike 'auto: Fable 92%*'
    }
    It 'records the Spec approval in board state, bound to the -Spec file, and writes no line on the record' {
        $r = New-AutoRoot
        $x = Invoke-Aa $r 'Spec'
        $x.code | Should -Be 0 -Because $x.out
        $a = (Get-StoredSpec $r 7).approval
        $a.words | Should -BeLike 'auto: Fable 92%*'
        $a.path | Should -Be 'specs/7-fix/assessment.md'
        $a.sha256 | Should -Be (Get-TextHash "$r/specs/7-fix/assessment.md")
        Get-Content "$r/specs/7-fix/item.md" -Raw | Should -Not -Match 'Spec agreed:'
        Get-SpecApprovalProblem '' $r 7 | Should -BeNullOrEmpty
    }
    It 'reads the systems from specRoot when docsRoot is not set' {
        $x = Invoke-Aa (New-AutoRoot -Paths @('src/api/fix.cs', 'src/web/page.ts') -Systems "- Api: src/api`n- Web: src/web" -SpecRoot 'platform/specs') 'WP'
        $x.code | Should -Be 1; $x.out | Should -Match 'paths are not within one system \(Api, Web\)'
    }
    It 'counts a tests/ path as the system of the other paths (#224)' {
        $x = Invoke-Aa (New-AutoRoot -Paths @('src/api/fix.cs', 'tests/api/FixTests.cs') -Systems "- Api: src/api`n- Web: src/web") 'WP'
        $x.code | Should -Be 0 -Because $x.out
    }
    It 'refuses a Spec approval when the assessment names another version of the spec (#182)' {
        $r = New-AutoRoot; Add-Content "$r/specs/7-fix/assessment.md" 'a line added after Fable judged it'
        $x = Invoke-Aa $r 'Spec'
        $x.code | Should -Be 1
        $x.out | Should -Match 'not the version Fable assessed'
    }
    It 'refuses a Spec approval when the assessment has no Spec sha256 line (#182)' {
        $r = New-AutoRoot; "Verdict: approve`nConfidence: 92%" | Set-Content "$r/assessment.md"
        (Invoke-Aa $r 'Spec').out | Should -Match "does not start with 'Spec sha256"
    }
    It 'refuses a type not switched on' {
        $x = Invoke-Aa (New-AutoRoot -Type 'Product Backlog Item') 'WP'
        $x.code | Should -Be 1; $x.out | Should -Match 'not switched on for Product Backlog Item'
    }
    It 'refuses a confidence below the bar' {
        $r = New-AutoRoot; "Verdict: approve`nConfidence: 80%" | Set-Content "$r/assessment.md"
        $x = Invoke-Aa $r 'WP'; $x.code | Should -Be 1; $x.out | Should -Match 'confidence 80% is below 90%'
    }
    It 'refuses a verdict that is not approve' {
        $r = New-AutoRoot; "Verdict: reject`nConfidence: 95%" | Set-Content "$r/assessment.md"
        $x = Invoke-Aa $r 'WP'; $x.code | Should -Be 1; $x.out | Should -Match "verdict is not 'approve'"
    }
    It 'refuses a record changed after the assessment' {
        $r = New-AutoRoot; (Get-Item "$r/specs/7-fix/item.md").LastWriteTimeUtc = (Get-Date).ToUniversalTime().AddMinutes(5)
        $x = Invoke-Aa $r 'WP'; $x.code | Should -Be 1; $x.out | Should -Match 'item\.md changed after Fable assessed it'
    }
    It 'refuses Permanent names that are not None' {
        $x = Invoke-Aa (New-AutoRoot -Names 'OrderId') 'WP'
        $x.code | Should -Be 1; $x.out | Should -Match "'Permanent names' is not None"
    }
    It 'refuses a path under .specify/' {
        $x = Invoke-Aa (New-AutoRoot -Paths @('src/api/fix.cs', '.specify/memory/workflow.json')) 'WP'
        $x.code | Should -Be 1; $x.out | Should -Match 'touches workflow, rule or hook files: \.specify/memory/workflow\.json'
    }
    It 'refuses an open QUESTION' {
        $x = Invoke-Aa (New-AutoRoot -Extra "`n## Questions`n`n- Q-1 which way? open`n") 'WP'
        $x.code | Should -Be 1; $x.out | Should -Match 'an open QUESTION'
    }
    It 'refuses a blocked tag' {
        $x = Invoke-Aa (New-AutoRoot -Tags @('blocked')) 'WP'
        $x.code | Should -Be 1; $x.out | Should -Match 'tagged blocked'
    }
    It 'refuses paths spanning two systems' {
        $x = Invoke-Aa (New-AutoRoot -Paths @('src/api/fix.cs', 'src/web/page.ts') -Systems "- Api: src/api, src/shared`n- Web: src/web") 'WP'
        $x.code | Should -Be 1; $x.out | Should -Match 'paths are not within one system \(Api, Web\)'
    }
    It 'refers the Spec gate to the operator when an assumption is not validated, or there is no Assumptions section (#148)' {
        $x = Invoke-Aa (New-AutoRoot -Assumptions '- the root cause is the null check. Not validated: no reproduction yet') 'Spec'
        $x.code | Should -Be 1; $x.out | Should -Match 'an assumption is not validated'
        $r = New-AutoRoot; 'no section here' | Set-Content "$r/specs/7-fix/assessment.md"; (Get-Item "$r/specs/7-fix/assessment.md").LastWriteTimeUtc = (Get-Date).ToUniversalTime().AddMinutes(-5)
        $x = Invoke-Aa $r 'Spec'
        $x.code | Should -Be 1; $x.out | Should -Match 'no Assumptions section'
        (Get-StoredSpec $r 7).approval | Should -BeNullOrEmpty
    }
    It 'accepts an Assumptions section that says None (#148)' {
        $x = Invoke-Aa (New-AutoRoot -Assumptions 'None') 'Spec'
        $x.code | Should -Be 0 -Because $x.out
    }
    It 'accepts paths within one system' {
        $x = Invoke-Aa (New-AutoRoot -Paths @('src/api/fix.cs', 'src/shared/x.cs') -Systems "- Api: src/api, src/shared`n- Web: src/web") 'WP'
        $x.code | Should -Be 0 -Because $x.out
    }
}

Describe 'publish-item-docs: no item folder' {
    It 'fails and names the folder it looked for, never reporting a match' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "p112-$([guid]::NewGuid().ToString('N'))"
        New-Item -ItemType Directory "$d/.specify/items", "$d/.specify/memory", "$d/specs/3391" | Out-Null
        '{"number":3391}' | Set-Content "$d/.specify/items/current.json"
        '{"itemDocs":"artifacts"}' | Set-Content "$d/.specify/memory/workflow.json"
        $script = Join-Path $PSScriptRoot '../../extensions/workflow-gates/scripts/publish-item-docs.ps1'
        Push-Location $d
        try { $out = (pwsh -NoProfile -File $script 2>&1 | Out-String); $code = $LASTEXITCODE } finally { Pop-Location }
        $code | Should -Be 1
        $out | Should -Match 'no item folder for #3391'
        $out | Should -Not -Match 'already match'
    }
}

Describe 'Resolve-SkillsFolder follows a file-type link to a folder' {
    It 'returns the folder a link points at, even when the link is not a directory link' {
        $d = Join-Path ([IO.Path]::GetTempPath()) "rsf-$([guid]::NewGuid().ToString('N'))"
        New-Item -ItemType Directory "$d/target/skills", "$d/repo/.agent" -Force | Out-Null
        $link = "$d/repo/.agent/skills"
        try { New-Item -ItemType SymbolicLink -Path $link -Target '..\..\target\skills' -ErrorAction Stop | Out-Null } catch { Set-ItResult -Skipped -Because 'symbolic links need privilege here'; return }
        $r = & (Get-Module Workflow) { param($p) Resolve-SkillsFolder $p } $link
        $r | Should -Be ([IO.Path]::GetFullPath("$d/target/skills"))
    }
}

Describe 'WIP count: a parent and its items share one slot (#176)' {
    It 'counts a parent in Building once, however many of its items are there' {
        $items = @(@{ id = 530; state = 'Building' }) + (221..225 | % { @{ id = $_; state = 'Building'; parent = 530 } }) + @(@{ id = 9; state = 'Specified' })
        Get-WipCount $items 'Building' | Should -Be 1
    }
    It 'counts each item without a parent' {
        Get-WipCount @(@{ id = 1; state = 'Building' }, @{ id = 2; state = 'Building' }) 'Building' | Should -Be 2
    }
}


Describe 'open-pr.ps1 parses (Hub #530)' {
    It 'has no parse or call error in its WP section match' {
        $p = Join-Path $PSScriptRoot '..\..\extensions\workflow-gates\scripts\open-pr.ps1'
        $line = (Get-Content $p | Select-String '\[regex\]::Match\(' | Select-Object -First 1).Line
        $line | Should -Match '\[regex\]::Match\(\("\$record" -replace'
    }
}

Describe 'Policy checks that read the evidence the next state depends on (#37, #216, #20)' {
    BeforeAll {
        function Get-Chk($x, [string]$shift, [string]$type, [string]$name) { @($x.cfg.shifts[$shift].checks | Where-Object { $_.type -eq $type -and (-not $name -or $_['name'] -eq $name) })[0] }
        function Invoke-Chk($x, $chk, $id, [string]$ev) { Test-Check -Check $chk -Item (& $x.ad.GetItem $id) -Evidence $ev -Adapter $x.ad -Root $x.root -Config $x.cfg }
        function Set-Repro($root, $id, $sha, $exit, $ahead) {
            & (Get-Module Workflow) { param($r, $i, $s, $e, $a) $old = $script:StoreRoot; $script:StoreRoot = $r; try { Set-StoredRepro $i 'Invoke-Pester tests/x.Tests.ps1' $s $e 'Expected 1, got 2' $a } finally { $script:StoreRoot = $old } } $root $id $sha $exit $ahead
        }
    }
    It 'itemType: passes a Bug, refuses an item with no type' {
        $x = Ctx (New-Board @((Item 1 'Approved' '' 'Bug'), (Item 2 'Approved' '' $null)))
        $c = Get-Chk $x 'Approved>Refining' 'itemType'
        Invoke-Chk $x $c 1 '' | Should -BeNullOrEmpty
        (Invoke-Chk $x $c 2 '').message | Should -Be $c.message
    }
    It 'reproRun: passes a reproduction recorded on main before the branch moved, refuses one recorded after' {
        $sha = 'abcdef1234567890abcdef1234567890abcdef12'
        $x = Ctx (New-Board @((Item 1 'Refining' '' 'Bug'), (Item 2 'Refining' '' 'Bug')))
        Set-Repro $x.root 1 $sha 1 0; Set-Repro $x.root 2 $sha 1 3
        $c = Get-Chk $x 'Refining>Refined' 'reproRun'
        $ev = "## Reproduction`n`nCommand: Invoke-Pester tests/x.Tests.ps1`nCommit: abcdef1`nOutput: Expected 1, got 2`n"
        Invoke-Chk $x $c 1 $ev | Should -BeNullOrEmpty
        (Invoke-Chk $x $c 2 $ev).message | Should -Be $c.message
    }
    It 'e2eRunnable: passes scenarios the harness lists, refuses one it does not' {
        $root = New-Board @(Item 1 'Specifying')
        $p = Join-Path $root '.specify/memory/workflow.json'
        $cf = Get-Content $p -Raw | ConvertFrom-Json -AsHashtable; $cf.e2eProof = 'pwsh -File proof.ps1'; $cf.e2eScenarios = @('login', 'export'); $cf | ConvertTo-Json -Depth 10 | Set-Content $p
        $x = Ctx $root
        $c = Get-Chk $x 'Specifying>Specified' 'e2eRunnable'
        Invoke-Chk $x $c 1 "## End-to-end scenarios`n`n- ``login``: signs in`n" | Should -BeNullOrEmpty
        (Invoke-Chk $x $c 1 "## End-to-end scenarios`n`n- ``checkout``: pays`n").message | Should -Be $c.message
    }
    It 'file: passes when the item folder holds plan.md, refuses when it does not' {
        $x = Ctx (New-Board @((Item 1 'Specified'), (Item 2 'Specified')))
        New-Item -ItemType Directory -Force (Join-Path $x.root 'specs/1-a'), (Join-Path $x.root 'specs/2-b') | Out-Null
        'the plan' | Set-Content (Join-Path $x.root 'specs/1-a/plan.md')
        $c = Get-Chk $x 'Specified>Building' 'file' 'plan.md'
        Invoke-Chk $x $c 1 '' | Should -BeNullOrEmpty
        (Invoke-Chk $x $c 2 '').message | Should -Be 'no plan.md for the item'
    }
    It 'prDraft: passes an open draft pull request, refuses one that is not a draft' {
        $a = Item 1 'Building'; $a.pr = @{ state = 'OPEN'; isDraft = $true; body = 'Closes #1' }
        $b = Item 2 'Building'; $b.pr = @{ state = 'OPEN'; isDraft = $false; body = 'Closes #2' }
        $x = Ctx (New-Board @($a, $b))
        $c = Get-Chk $x 'Building>In review' 'prDraft'
        Invoke-Chk $x $c 1 '' | Should -BeNullOrEmpty
        (Invoke-Chk $x $c 2 '').message | Should -Be $c.message
    }
    It 'e2eProofReleased: passes when the spec does not defer the proof, refuses a deferred proof with none recorded' {
        $x = Ctx (New-Board @(Item 1 'Validating'))
        $c = Get-Chk $x 'Validating>Closed' 'e2eProofReleased'
        Invoke-Chk $x $c 1 "## End-to-end scenarios`n`n- login`n" | Should -BeNullOrEmpty
        (Invoke-Chk $x $c 1 "## End-to-end scenarios`n`n- login`n`nProof: after release`n").message | Should -Be $c.message
    }
    It 'e2eProofReleased: free text about release does not defer the proof; only the fixed line does' {
        $x = Ctx (New-Board @(Item 1 'Validating'))
        $c = Get-Chk $x 'Validating>Closed' 'e2eProofReleased'
        Invoke-Chk $x $c 1 "## End-to-end scenarios`n`n- login, run after merge on the released work (deferred)`n" | Should -BeNullOrEmpty
    }
    It 'e2eRunnable: with no e2eScenarios set, passes with a note' {
        $root = New-Board @(Item 1 'Specifying')
        $p = Join-Path $root '.specify/memory/workflow.json'
        $cf = Get-Content $p -Raw | ConvertFrom-Json -AsHashtable; $cf.e2eProof = 'pwsh -File proof.ps1'; $cf.Remove('e2eScenarios'); $cf.e2eList = 'echo login'; $cf | ConvertTo-Json -Depth 10 | Set-Content $p
        $x = Ctx $root
        $c = Get-Chk $x 'Specifying>Specified' 'e2eRunnable'
        Invoke-Chk $x $c 1 "## End-to-end scenarios`n`n- ``checkout``: pays`n" | Should -BeNullOrEmpty
    }
    It 'featureCheck: passes with no featureList; needs a checked line per feature at phone and desktop width (#398)' {
        $x = Ctx (New-Board @(Item 1 'Building'))
        $c = Get-Chk $x 'Building>In review' 'featureCheck'
        Invoke-Chk $x $c 1 '' | Should -BeNullOrEmpty
        "# Journeys`n`n- ``signup``: a new member joins`n- ``book``: books a table`n" | Set-Content (Join-Path $x.root 'journeys.md')
        $x.cfg.featureList = 'journeys.md'
        $ok = "## Feature check`n`n- signup phone: checked`n- signup desktop: checked`n- book phone [x]`n- book desktop [x]`n"
        Invoke-Chk $x $c 1 $ok | Should -BeNullOrEmpty
        $bad = "## Feature check`n`n- signup phone: checked`n- signup desktop: checked`n- book phone [x]`n- book desktop: not checked`n"
        (Invoke-Chk $x $c 1 $bad).message | Should -Be "$($c.message) (not checked: book at desktop width)"
        $x.cfg.featureList = 'missing.md'
        (Invoke-Chk $x $c 1 $ok).message | Should -Match 'featureList names missing\.md, which does not exist'
    }
    It 'noStash: refuses while a stash entry names the item, passes once it is dropped (#238)' {
        $x = Ctx (New-Board @((Item 1 'Building'), (Item 2 'Building')))
        git init -q -b main $x.root
        git -C $x.root add -A; git -C $x.root -c user.name=t -c user.email=t@t commit -q -m files
        $c = Get-Chk $x 'Building>In review' 'noStash'
        'x' | Set-Content (Join-Path $x.root 'wip.txt')
        git -C $x.root -c user.name=t -c user.email=t@t stash push -u -q -m '#1 half done'
        (Invoke-Chk $x $c 1 '').message | Should -Match ([regex]::Escape($c.message))
        Invoke-Chk $x $c 2 '' | Should -BeNullOrEmpty
        git -C $x.root stash drop -q
        Invoke-Chk $x $c 1 '' | Should -BeNullOrEmpty
    }
    It 'signal: passes a one-word Signal, refuses an empty or placeholder one' {
        $x = Ctx (New-Board @(Item 1 'Specifying'))
        $c = @{ type = 'signal'; message = 'no signal' }
        Invoke-Chk $x $c 1 "Signal: downloads`n" | Should -BeNullOrEmpty
        (Invoke-Chk $x $c 1 "Signal: TBD`n").message | Should -Be 'no signal'
        (Invoke-Chk $x $c 1 "Signal: <where>`n").message | Should -Be 'no signal'
        (Invoke-Chk $x $c 1 "nothing`n").message | Should -Be 'no signal'

    }
}
