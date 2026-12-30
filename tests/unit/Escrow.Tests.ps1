# Reviews count blockers, an item is built in work packages, escrow gets one merged, and leftovers wait for the operator.
BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    $repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $script:scripts = Join-Path $repo 'extensions/workflow-gates/scripts'
    Import-Module (Join-Path $repo 'extensions/workflow-gates/workflow/Workflow.psm1') -Force
    $script:defaultCfg = Join-Path $repo 'extensions/workflow-gates/workflow/workflow.default.json'
    $script:made = [Collections.Generic.List[string]]::new()
    $script:read = "`n`nRead:`n- issue #12`n- specs/12-x/spec.md`n- the repo's rules: AGENTS.md`n- the diff`n"
    # Item 12 in a git repo with a file board, its record, and any reviews given.
    function New-ItemRepo([string]$State = 'Building', [string]$Record = '# #12 x', [string]$Review, [string]$Report, [string]$Type = 'Product Backlog Item') {
        $r = Join-Path ([IO.Path]::GetTempPath()) "esc-$([guid]::NewGuid().ToString('N').Substring(0,8))"; $script:made.Add($r)
        git init -q -b main $r; git -C $r config user.email t@t; git -C $r config user.name t
        New-Item -ItemType Directory -Force "$r/.specify/memory", "$r/.specify/items", "$r/.specify/reviews", "$r/specs/12-x", "$r/.t" | Out-Null
        $cfg = Get-Content $script:defaultCfg -Raw | ConvertFrom-Json -AsHashtable
        $cfg.board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }; $cfg.architect = $false
        $cfg | ConvertTo-Json -Depth 20 | Set-Content "$r/.specify/memory/workflow.json"
        @{ items = @(@{ id = 12; title = 'x'; type = $Type; state = $State; tags = @(); createdAt = '2026-11-01T00:00:00Z'; body = ''; comments = @(); pr = $null }) } | ConvertTo-Json -Depth 9 | Set-Content "$r/board.json"
        '{"number":12}' | Set-Content "$r/.specify/items/current.json"
        $Record | Set-Content "$r/specs/12-x/item.md"; 'spec' | Set-Content "$r/specs/12-x/spec.md"
        if ($Review) { "$Review$script:read" | Set-Content "$r/.specify/reviews/blind-review.md" }
        if ($Report) { $Report | Set-Content "$r/.specify/reviews/completion-report.md" }
        git -C $r commit -q --allow-empty -m init
        $r
    }
    function Invoke-In($r, $name, [string[]]$ScriptArgs) {
        $env:NKDA_TRANSCRIPT_DIR = "$r/.t"; Push-Location $r
        try { $o = & pwsh -NoProfile -File (Join-Path $script:scripts $name) @ScriptArgs 2>&1; @{ out = (($o -join "`n") -replace '\s+', ' '); code = $LASTEXITCODE } } finally { Pop-Location; Remove-Item env:NKDA_TRANSCRIPT_DIR }
    }
    $script:turn = 0
    function Say($r, [string]$Text) { $script:turn++; @{ type = 'user'; timestamp = "2026-12-25T10:00:$('{0:00}' -f $script:turn)Z"; message = @{ role = 'user'; content = $Text } } | ConvertTo-Json -Compress | Add-Content "$r/.t/s.jsonl" }
    function Test-To($r, $to, [scriptblock]$Policy) {
        $c = Get-WorkflowConfig -Root $r; if ($Policy) { & $Policy $c }
        Test-Move -Config $c -Item (& (Get-BoardAdapter $c $r).GetItem 12) -To $to -Adapter (Get-BoardAdapter $c $r) -Root $r -SkipScripts
    }
    $script:wps = "# #12 x`n`n## Vertical slice`n`n### WP1: run a night`n- Shows: the sheet`n`n### WP2: switch the view`n- Shows: the switch`n"
}
AfterAll { foreach ($d in $script:made) { Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue } }

Describe 'a review of the diff counts blockers, not findings' {
    It 'reads the counts, the marks and what was not read' {
        $r = New-ItemRepo -Review "- **blocker** a.cs:1: wrong total`n- **blocker: security** b.cs:2: open door`n- **minor** c.cs:3: a name for a blocker`nRead the second one first.`n`n## Not this item`n- **blocker** d.cs: another item's`n`n## Not read`n- e.cs`n`nOpen blockers: 2`nMinor findings: 1"
        $c = Get-ReviewCount "$r/.specify/reviews/blind-review.md"
        $c.problem | Should -BeNullOrEmpty
        $c.blockers | Should -Be 2; $c.minor | Should -Be 1
        $c.marked.Count | Should -Be 2; $c.severe.Count | Should -Be 1
        $c.unread | Should -Be @('- e.cs')
    }
    It 'reads lost data, security and privacy from the mark, never from the words' {
        $r = New-ItemRepo -Review "- **blocker** a.cs:1: not a security or privacy hole`n- **blocker: privacy** b.cs:2: shows an address`n`nOpen blockers: 2`nMinor findings: 0"
        @((Get-ReviewCount "$r/.specify/reviews/blind-review.md").severe) | Should -Match 'b\.cs'
        "- **blocker** A: a.cs:1 not lost data, severe: no`n- **blocker** B: b.cs:2 x, severe: no (unverified: names no file and line)`n- **blocker** C: c.cs:3 x, severe: yes`n- **blocker** D: d.cs:4 no mark`n`nOpen blockers: 4" | Set-Content "$r/.specify/reviews/arch-review-9.md"
        $c = Get-ReviewCount "$r/.specify/reviews/arch-review-9.md"; $c.marked.Count | Should -Be 4
        @($c.severe | ForEach-Object { $_.Substring(14, 1) }) -join '' | Should -Be 'CD'
        Remove-Item $r -Recurse -Force
    }
    It 'passes minor findings once the completion report lists the leftovers, and holds a blocker' {
        $r = New-ItemRepo -Review "- **minor** a.cs:1: a name`n`nOpen blockers: 0`nMinor findings: 1" -Report "## Done`nall`n"
        (Invoke-In $r 'review-done.ps1' @('-Record')).code | Should -Be 0
        $o = Invoke-In $r 'review-done.ps1' @(); $o.code | Should -Be 1; $o.out | Should -Match "no '## Leftovers' section"
        "## Done`nall`n`n## Leftovers`n- a.cs:1: a name`n" | Set-Content "$r/.specify/reviews/completion-report.md"
        (Invoke-In $r 'review-done.ps1' @()).code | Should -Be 0
        $r = New-ItemRepo -Review "- **blocker** a.cs:1: wrong total`n`nOpen blockers: 1`nMinor findings: 0"
        $o = Invoke-In $r 'review-done.ps1' @('-Record'); $o.code | Should -Be 1; $o.out | Should -Match 'has 1 open blockers'
    }
    It 'refuses a review that left files unread' {
        $r = New-ItemRepo -Review "## Not read`n- big.cs`n`nOpen blockers: 0`nMinor findings: 0"
        $o = Invoke-In $r 'review-done.ps1' @('-Record'); $o.code | Should -Be 1; $o.out | Should -Match 'not complete.*big\.cs'
        $r = New-ItemRepo -Review "Not read: none`n`nOpen blockers: 0`nMinor findings: 0"
        (Invoke-In $r 'review-done.ps1' @('-Record')).code | Should -Be 0
    }
    It 'gives every review the same parts of the product, and stops after two rounds of fixes' {
        $r = New-ItemRepo -Review "- **blocker** a.cs:1: wrong total`n`nOpen blockers: 1`nMinor findings: 0"
        git -C $r add specs; git -C $r commit -q -m "One`n`nRefs #12"; $first = git -C $r rev-parse HEAD
        Invoke-In $r 'review-done.ps1' @('-Brief') | Out-Null
        Get-Content "$r/.specify/reviews/review-inputs.md" -Raw | Should -Match 'This is the first review'
        (Invoke-In $r 'review-done.ps1' @('-Record')).out | Should -Not -Match 'two rounds'
        git -C $r commit -q --allow-empty -m fix1
        Invoke-In $r 'review-done.ps1' @('-Brief') | Out-Null
        Get-Content "$r/.specify/reviews/review-inputs.md" -Raw | Should -Match "later review: it covers all the parts listed[\s\S]*the parts this item touches[\s\S]*- specs/12-x/: item\.md, spec\.md[\s\S]*git diff $first\.\.HEAD shows"
        "- **blocker** a.cs:1: wrong total`n`nOpen blockers: 1`nMinor findings: 0$read" | Set-Content "$r/.specify/reviews/blind-review.md"
        (Invoke-In $r 'review-done.ps1' @('-Record')).out | Should -Not -Match 'two rounds'
        git -C $r commit -q --allow-empty -m fix2
        "- **blocker** a.cs:1: wrong total`n`nOpen blockers: 1`nMinor findings: 0$read" | Set-Content "$r/.specify/reviews/blind-review.md"
        $o = Invoke-In $r 'review-done.ps1' @('-Record'); $o.code | Should -Be 1; $o.out | Should -Match 'two rounds of fixes: stop'
    }
    It 'gives a later reviewer the open blockers, and moves the old report out of the worktree' {
        $r = New-ItemRepo -Review "- **blocker** a.cs:1: wrong total`n- **minor** b.cs:1: a name`n`nOpen blockers: 1`nMinor findings: 1"; $f = "$r/.specify/reviews/blind-review.md"
        Invoke-In $r 'review-done.ps1' @('-Record') | Out-Null
        git -C $r commit -q --allow-empty -m fix1; Invoke-In $r 'review-done.ps1' @('-Brief') | Out-Null
        Test-Path $f | Should -BeFalse
        $in = Get-Content "$r/.specify/reviews/review-inputs.md" -Raw
        $in | Should -Match 'the blockers to check:\s+- \*\*blocker\*\* a\.cs:1: wrong total'; $in | Should -Not -Match 'a name|blind-review\.md'
        # Run again, it says the same.
        Invoke-In $r 'review-done.ps1' @('-Brief') | Out-Null; Get-Content "$r/.specify/reviews/review-inputs.md" -Raw | Should -Be $in
        "Open blockers: 0`nMinor findings: 0$read" | Set-Content $f; (Invoke-In $r 'review-done.ps1' @('-Record')).out | Should -Match 'review 2 of this work package'
        git -C $r commit -q --allow-empty -m more; Invoke-In $r 'review-done.ps1' @('-Brief') | Out-Null
        Get-Content "$r/.specify/reviews/review-inputs.md" -Raw | Should -Match 'the blockers to check: none'
    }
    It 'keeps every review and the count when the branch goes back or is rebased' {
        $r = New-ItemRepo -Review "- **blocker** a.cs:1: wrong total`n`nOpen blockers: 1`nMinor findings: 0"; $f = "$r/.specify/reviews/blind-review.md"
        git -C $r add -A; git -C $r reset -q -- .specify/reviews; '.specify/' | Set-Content "$r/.gitignore"; git -C $r rm -rq --cached .specify; git -C $r add .gitignore; git -C $r commit -q -m base
        'one' | Set-Content "$r/a.cs"; git -C $r add a.cs; git -C $r commit -q -m a; $a = git -C $r rev-parse HEAD; $first = Get-Content $f -Raw
        Invoke-In $r 'review-done.ps1' @('-Record') | Out-Null
        'two' | Set-Content "$r/a.cs"; git -C $r commit -qam b
        Invoke-In $r 'review-done.ps1' @('-Brief') | Out-Null; "- **blocker** a.cs:2: still wrong`n`nOpen blockers: 1`nMinor findings: 0$read" | Set-Content $f; Invoke-In $r 'review-done.ps1' @('-Record') | Out-Null
        # Back to the first commit: its review is back, with no new round, and another review of it is not taken.
        git -C $r reset -q --hard $a
        (Invoke-In $r 'review-done.ps1' @()).out | Should -Not -Match 'review the latest code again|edited afterwards'
        Get-Content $f -Raw | Should -Be $first
        Invoke-In $r 'review-done.ps1' @('-Brief') | Out-Null
        Get-Content "$r/.specify/reviews/review-inputs.md" -Raw | Should -Match 'already reviewed'
        (Invoke-In $r 'review-done.ps1' @('-Record')).out | Should -Match 'already recorded'
        "Open blockers: 0`nMinor findings: 0$read" | Set-Content $f
        (Invoke-In $r 'review-done.ps1' @('-Record')).out | Should -Match 'one review per head commit'; Get-Content $f -Raw | Should -Be $first
        # Rebased: no review is on the branch, so the next is complete, and it is the third.
        git -C $r reset -q --hard "$a~1"; 'three' | Set-Content "$r/a.cs"; git -C $r add a.cs; git -C $r commit -q -m c
        Invoke-In $r 'review-done.ps1' @('-Brief') | Out-Null; Get-Content "$r/.specify/reviews/review-inputs.md" -Raw | Should -Match 'This is the first review: it is complete'
        "- **blocker** a.cs:3: wrong again`n`nOpen blockers: 1`nMinor findings: 0$read" | Set-Content $f
        (Invoke-In $r 'review-done.ps1' @('-Record')).out | Should -Match 'review 3 of this work package.*two rounds of fixes: stop'
        # An edited report still fails the check.
        Add-Content $f 'edited'; (Invoke-In $r 'review-done.ps1' @()).out | Should -Match 'edited afterwards'
    }
    It 'does not record a report that cannot be counted or is of an earlier commit, and lets a corrected one replace one that was' {
        $r = New-ItemRepo -Review "Open blockers: 0`nMinor findings: 1`n`n- **minor** a.cs:1: a name"; $f = "$r/.specify/reviews/blind-review.md"
        git -C $r add -A; git -C $r reset -q -- .specify/reviews; '.specify/' | Set-Content "$r/.gitignore"; git -C $r rm -rq --cached .specify; git -C $r add .gitignore; git -C $r commit -q -m base
        'one' | Set-Content "$r/a.cs"; git -C $r add a.cs; git -C $r commit -q -m a; $a = "$(git -C $r rev-parse HEAD)"; 'two' | Set-Content "$r/a.cs"; git -C $r commit -qam b; $b = "$(git -C $r rev-parse HEAD)"
        $o = Invoke-In $r 'review-done.ps1' @('-Record'); $o.code | Should -Be 1; $o.out | Should -Match 'after its count.*Nothing was recorded'
        $good = "- **minor** a.cs:1: a name`n`nOpen blockers: 0`nMinor findings: 1$read"
        "# Blind review: #12, commit $a`n`n$good" | Set-Content $f; (Invoke-In $r 'review-done.ps1' @('-Record')).out | Should -Match 'is of [0-9a-f]{7}, not the current commit'
        # One recorded by an earlier version, against the wrong commit.
        "Open blockers: 0`nMinor findings: 1`n`n- **minor** a.cs:1: a name$read" | Set-Content $f
        Set-StoredItemValue $r 12 'blindReviews' @(@{ hash = (Get-FileHash $f).Hash; head = $b; round = 4; wp = 0 }); New-Item -ItemType Directory -Force "$r/.specify/manager/reviews" | Out-Null; Copy-Item $f "$r/.specify/manager/reviews/12-$((Get-FileHash $f).Hash.ToLowerInvariant().Substring(0,16)).md"
        "# Blind review: #12, commit $b`n`n$good" | Set-Content $f
        $o = Invoke-In $r 'review-done.ps1' @('-Record'); $o.code | Should -Be 0 -Because $o.out; $o.out | Should -Match 'review 4 of this work package'
        # One that names a blocker is never replaced.
        "Open blockers: 1`nMinor findings: 0`n`n- **blocker** a.cs:1: wrong$read" | Set-Content $f
        Set-StoredItemValue $r 12 'blindReview' $null; Set-StoredItemValue $r 12 'blindReviews' @(@{ hash = (Get-FileHash $f).Hash; head = $b; round = 4; wp = 0 }); New-Item -ItemType Directory -Force "$r/.specify/manager/reviews" | Out-Null; Copy-Item $f "$r/.specify/manager/reviews/12-$((Get-FileHash $f).Hash.ToLowerInvariant().Substring(0,16)).md"
        "# Blind review: #12, commit $b`n`n$good" | Set-Content $f; (Invoke-In $r 'review-done.ps1' @('-Record')).out | Should -Match 'one review per head commit'
    }
    It 'takes on the one review kept before every review was' {
        $r = New-ItemRepo -Review "- **blocker** a.cs:1: wrong total`n`nOpen blockers: 1`nMinor findings: 0"; $f = "$r/.specify/reviews/blind-review.md"
        Set-StoredItemValue $r 12 'blindReview' @{ hash = (Get-FileHash $f).Hash; head = "$(git -C $r rev-parse HEAD)"; round = 2; wp = 0 }
        git -C $r commit -q --allow-empty -m fix; Invoke-In $r 'review-done.ps1' @('-Brief') | Out-Null
        Get-Content "$r/.specify/reviews/review-inputs.md" -Raw | Should -Match 'the blockers to check:\s+- \*\*blocker\*\* a\.cs:1'
        "Open blockers: 0`nMinor findings: 0$read" | Set-Content $f; (Invoke-In $r 'review-done.ps1' @('-Record')).out | Should -Match 'review 3 of'
    }
}

Describe 'an item is built in work packages of its own' {
    It 'starts with the first section, and stays in Building until the last package is ready' {
        $r = New-ItemRepo -Record $script:wps
        $p = Get-ItemPackages $r 12; $p.total | Should -Be 2; $p.current | Should -Be 1; $p.left | Should -BeTrue
        $none = { param($c) $c.shifts['Building>In review'].checks = @() }
        (Test-To $r 'In review' $none).hold | Should -Match 'stays in Building: WP1 of 2 is ready'
        Set-StoredItemValue $r 12 'workPackage' @{ current = 2; total = 2 }
        (Test-To $r 'In review' $none).hold | Should -BeNullOrEmpty
        # With the record removed from the branch, the count kept still stands.
        Remove-Item "$r/specs/12-x/item.md"; (Get-ItemPackages $r 12).total | Should -Be 2
    }
    It 'moves nothing for an earlier package, and says what to do' {
        $r = New-ItemRepo -Record $script:wps
        $c = Get-WorkflowConfig -Root $r; $c.shifts['Building>In review'].checks = @()
        $m = Move-WorkItem -Config $c -Id 12 -To 'In review' -Reason 'r' -Root $r
        $m.ok | Should -BeTrue; $m.moved | Should -BeFalse; $m.message | Should -Match 'then build WP2'
    }
    It 'names a branch for each package' {
        $r = New-ItemRepo -Record $script:wps
        Get-TopicBranch $r 12 | Should -Be 'topic/12-x'
        Set-StoredItemValue $r 12 'workPackage' @{ current = 2; total = 2 }
        Get-TopicBranch $r 12 | Should -Be 'topic/12-wp2-x'
    }
    It 'open-pr.ps1 opens the first package with no issues listed, on its own branch, naming the item' {
        $r = New-ItemRepo -Record $script:wps
        $origin = "$r-origin"; $script:made.Add($origin); git init -q --bare $origin; git -C $r remote add origin $origin
        New-GhShim "$r/bin"
        @"
Add-Content '$r/bin/calls.txt' (`$args -join ' ')
`$j = `$args -join ' '
if (`$j -match '^issue view') { '{"title":"Sheet view"}' }
elseif (`$j -match '^api ') { '[]' }
elseif (`$j -match '^pr list') { '[]' }
elseif (`$j -match '^repo view') { 'main' }
exit 0
"@ | Set-Content "$r/bin/ghstub.ps1"
        $old = $env:PATH; $env:PATH = Join-BinPath "$r/bin"
        try {
            $o = Invoke-In $r 'open-pr.ps1' @(); $o.code | Should -Be 0 -Because $o.out
            Get-Content "$r/bin/calls.txt" -Raw | Should -Match 'pr create --draft --base main --head topic/12-wp1-x --title Sheet view: WP1'
            # gh.cmd cuts an argument at its first line break, so only the body's first line is seen here.
            Get-Content "$r/bin/calls.txt" -Raw | Should -Match '--body Part of #12, WP1'
            (Invoke-In $r 'open-pr.ps1' @('-Wp', '3')).out | Should -Match "no '### WP3' section"
            (Get-StoredItem $r 12)['workPackage']['current'] | Should -Be 1
        } finally { $env:PATH = $old }
        git -C $origin branch --list | Should -Match 'topic/12-wp1-x'
    }
}

Describe 'escrow' {
    It 'is given only by the operator''s whole latest turn, starting escrow #<id>, for this worktree''s item' {
        $r = New-ItemRepo
        Say $r 'do not escrow #12 yet'
        (Invoke-In $r 'escrow.ps1' @('-Id', '12', '-Words', 'escrow #12')).out | Should -Match 'not the whole'
        (Invoke-In $r 'escrow.ps1' @('-Id', '12', '-Words', 'do not escrow #12 yet')).out | Should -Match "do not start 'escrow #12'"
        Say $r 'escrow #13'
        (Invoke-In $r 'escrow.ps1' @('-Id', '13', '-Words', 'escrow #13')).out | Should -Match 'item is #12'
        Get-ItemEscrow $r 12 | Should -BeNullOrEmpty
        Say $r 'Escrow #12, the rest to the backlog'
        (Invoke-In $r 'escrow.ps1' @('-Id', '12', '-Words', 'Escrow #12, the rest to the backlog')).code | Should -Be 0
        (Get-ItemEscrow $r 12)['words'] | Should -Be 'Escrow #12, the rest to the backlog'
    }
    It 'passes open blockers of an older commit, but only with the leftovers listed' {
        $r = New-ItemRepo -Review "- **blocker** a.cs:1: wrong total`n`nOpen blockers: 1`nMinor findings: 0" -Report "## Done`nx`n"
        Invoke-In $r 'review-done.ps1' @('-Record') | Out-Null
        'code' | Set-Content "$r/a.cs"; git -C $r add a.cs; git -C $r commit -q -m 'fix the build'
        Say $r 'escrow #12'; (Invoke-In $r 'escrow.ps1' @('-Id', '12', '-Words', 'escrow #12')).code | Should -Be 0
        $o = Invoke-In $r 'review-done.ps1' @(); $o.code | Should -Be 1; $o.out | Should -Match "does not list the open findings"
        "## Leftovers`n- a.cs:1: wrong total`n" | Set-Content "$r/.specify/reviews/completion-report.md"
        (Invoke-In $r 'review-done.ps1' @()).code | Should -Be 0
    }
    It 'holds a <kind> blocker until the operator accepts it by name' -ForEach @(@{ kind = 'security' }, @{ kind = 'data' }, @{ kind = 'privacy' }) {
        $r = New-ItemRepo -Review "- **blocker: $kind** a.cs:1: the hole`n`nOpen blockers: 1`nMinor findings: 0"
        $f = "$r/.specify/reviews/blind-review.md"
        Say $r 'escrow #12'; Invoke-In $r 'escrow.ps1' @('-Id', '12', '-Words', 'escrow #12') | Out-Null
        Get-ReviewProblem $f $r 12 | Should -Match 'escrow does not pass.*the hole'
        Say $r 'I accept the hole'
        (Invoke-In $r 'escrow.ps1' @('-Id', '12', '-Accept', 'something else', '-Words', 'I accept the hole')).code | Should -Be 1
        (Invoke-In $r 'escrow.ps1' @('-Id', '12', '-Accept', 'the hole', '-Words', 'I accept the hole')).code | Should -Be 0
        Get-ReviewProblem $f $r 12 | Should -BeNullOrEmpty
    }
    It 'holds a review whose blockers are not all marked' {
        $r = New-ItemRepo -Review "- a.cs:1: no mark`n`nOpen blockers: 1`nMinor findings: 0"
        Set-StoredItemValue $r 12 'escrow' @{ words = 'escrow #12'; wp = 0; at = 'x' }
        Get-ReviewProblem "$r/.specify/reviews/blind-review.md" $r 12 | Should -Match 'cannot tell'
    }
    It 'waives the hand check and unbuilt parts, never the build, the tests or the proof' {
        $r = New-ItemRepo -Record "# #12 x`n`n## Spec departures`n- one open`n"
        $before = Test-To $r 'In review'
        Set-StoredItemValue $r 12 'escrow' @{ words = 'escrow #12'; wp = 0; at = 'x' }
        $after = Test-To $r 'In review'
        $gone = @($before.failures | Where-Object { $_ -notin $after.failures })
        ($gone -join ' ') | Should -Match 'Output done evidence'; ($gone -join ' ') | Should -Match 'Spec departures'
        $gone.Count | Should -Be 3
        ($after.skipped -join ' ') | Should -Match 'the build or the tests do not pass'
        ($after.failures -join ' ') | Should -Match 'Slice reached'
        $src = Get-Content (Join-Path $script:scripts '../workflow/workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
        $proof = $src.shifts['Building>In review'].checks | Where-Object { $_.type -eq 'e2eProof' }
        & (Get-Module Workflow) { param($c) Test-EscrowWaives $c } $proof | Should -BeFalse
    }
    It 'covers only the work package it was given for, and ends when that merges' {
        $r = New-ItemRepo -Record $script:wps
        Set-StoredItemValue $r 12 'escrow' @{ words = 'escrow #12'; wp = 1; at = 'x' }
        Get-ItemEscrow $r 12 | Should -Not -BeNullOrEmpty
        Set-StoredItemValue $r 12 'workPackage' @{ current = 2; total = 2 }
        Get-ItemEscrow $r 12 | Should -BeNullOrEmpty
        $r = New-ItemRepo -State 'In review'
        Set-StoredItemValue $r 12 'escrow' @{ words = 'escrow #12'; wp = 0; at = 'x' }
        $c = Get-WorkflowConfig -Root $r; $c.shifts['In review>Validating'].checks = @()
        (Move-WorkItem -Config $c -Id 12 -To 'Validating' -Reason 'merged' -Root $r).moved | Should -BeTrue
        Get-ItemEscrow $r 12 | Should -BeNullOrEmpty
    }
}

Describe 'leftovers wait for the operator before the item closes' {
    It 'reads the list, and None as an empty one' {
        $r = New-ItemRepo -Report "## Leftovers`n- one`n- two`n"
        $l = Get-Leftovers "$r/.specify/reviews/completion-report.md"; $l | Should -Be @('- one', '- two')
        "## Leftovers`n`nNone`n" | Set-Content "$r/.specify/reviews/completion-report.md"
        $l = Get-Leftovers "$r/.specify/reviews/completion-report.md"; $null -eq $l | Should -BeFalse; $l.Count | Should -Be 0
    }
    It 'refuses Closed until his answer is recorded, and again for a later package''s list' {
        $r = New-ItemRepo -State 'Validating' -Record $script:wps
        $none = { param($c) $c.shifts['Validating>Closed'].checks = @() }
        (Test-To $r 'Closed' $none).ok | Should -BeTrue
        Set-StoredLeftovers $r 12 @('- one')
        ((Test-To $r 'Closed' $none).failures -join ' ') | Should -Match 'where these leftovers go.*- one'
        Say $r 'put it in the backlog'
        (Invoke-In $r 'record-approval.ps1' @('-Id', '12', '-Name', 'Leftovers', '-Words', 'put it in the backlog')).code | Should -Be 0
        (Test-To $r 'Closed' $none).ok | Should -BeTrue
        Set-StoredLeftovers $r 12 @('- one')
        (Test-To $r 'Closed' $none).ok | Should -BeTrue
        Set-StoredItemValue $r 12 'workPackage' @{ current = 2; total = 2 }
        Set-StoredLeftovers $r 12 @('- two')
        ((Test-To $r 'Closed' $none).failures -join ' ') | Should -Match '- two'
    }
}

Describe 'escrow ends when a pull request of the item merges' {
    BeforeEach {
        $r = New-ItemRepo -State 'Validating' -Review "- **blocker** a.cs:1: wrong total`n`nOpen blockers: 1`nMinor findings: 0"
        Set-StoredItemValue $r 12 'escrow' @{ words = 'escrow #12'; wp = 0; at = '2026-12-29T00:26:16.1003145Z' }
        $review = "$r/.specify/reviews/blind-review.md"
    }
    It 'covers the move to In review after the merge, and ends with that move or with code not on main' {
        git -C $r remote add origin https://example.test/x.git; git -C $r checkout -q -b topic/12-x; $head = "$(git -C $r rev-parse HEAD)"
        Mock gh -ModuleName Workflow { $global:LASTEXITCODE = 0; "[{""number"":182,""headRefName"":""topic/12-x"",""headRefOid"":""$head""}]" }
        Get-ItemEscrow $r 12 | Should -Not -BeNullOrEmpty; Get-ReviewProblem $review $r 12 | Should -BeNullOrEmpty
        'new' | Set-Content "$r/new.cs"; git -C $r add new.cs; git -C $r -c user.name=t -c user.email=t@t commit -q -m later
        Get-EscrowEnd $r 12 | Should -Match '#182 has merged'
        git -C $r reset -q --hard $head; Get-ItemEscrow $r 12 | Should -Not -BeNullOrEmpty
        Set-StoredItemValue $r 12 'moves' @(@{ from = 'Building'; to = 'In review'; shift = 'OutputDone'; at = '2026-12-30T01:00:00Z' })
        Get-EscrowEnd $r 12 | Should -Match '#182 has merged'
    }
    It 'stands in a repo with no pull requests, and passes the blocker' { Get-ItemEscrow $r 12 | Should -Not -BeNullOrEmpty; Get-ReviewProblem $review $r 12 | Should -BeNullOrEmpty }
    It '<why>' -ForEach @(
        @{ why = 'ends when its branch merges in Validating, with no shift recorded'; prs = '[{"number":164,"headRefName":"topic/12-a-night"}]'; code = 0; end = '#164 has merged' }
        @{ why = 'ends when the branch of a work package merges'; prs = '[{"number":165,"headRefName":"topic/12-wp2-a-night"}]'; code = 0; end = '#165 has merged' }
        @{ why = 'ends when the branch checked out here merges'; prs = '[{"number":166,"headRefName":"work"}]'; code = 0; end = '#166 has merged' }
        @{ why = 'does not count when GitHub cannot be read'; prs = ''; code = 1; end = 'could not be read' }
        @{ why = 'stands when only other pull requests merge'; prs = '[{"number":1,"headRefName":"topic/123-x"},{"number":2,"headRefName":"chore/sync-12"}]'; code = 0; end = $null }
        @{ why = 'stands when nothing has merged since'; prs = '[]'; code = 0; end = $null }
    ) {
        git -C $r remote add origin https://example.test/x.git; git -C $r checkout -q -b work
        Mock gh -ModuleName Workflow { $global:LASTEXITCODE = $code; $prs }
        if ($end) {
            Get-ItemEscrow $r 12 | Should -BeNullOrEmpty; Get-EscrowEnd $r 12 | Should -Match $end
            Get-ReviewProblem $review $r 12 | Should -Match "has 1 open blockers; escrow has ended: .*$end"
        } else { Get-ItemEscrow $r 12 | Should -Not -BeNullOrEmpty; Get-ReviewProblem $review $r 12 | Should -BeNullOrEmpty }
        Should -Invoke gh -ModuleName Workflow -ParameterFilter { "$args" -match 'merged:>=2026-12-29T00:26:16Z' }
    }
}
