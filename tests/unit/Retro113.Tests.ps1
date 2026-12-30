# What #113's retrospective led to: whose words count as an approval, true waits, and what may go into a pull request.
BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    $repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $script:scripts = Join-Path $repo 'extensions/workflow-gates/scripts'
    Import-Module (Join-Path $repo 'extensions/workflow-gates/workflow/Workflow.psm1') -Force
    $script:made = [Collections.Generic.List[string]]::new()
    function New-Dir($p) { $d = Join-Path ([IO.Path]::GetTempPath()) "$p-$([guid]::NewGuid().ToString('N').Substring(0,8))"; New-Item -ItemType Directory -Force $d | Out-Null; $script:made.Add($d); $d }
    function Row($d, $o) { $o | ConvertTo-Json -Compress -Depth 9 | Add-Content "$d/s.jsonl" }
    function At([double]$m) { (Get-Date).ToUniversalTime().AddMinutes($m).ToString('o') }
    function Typed($d, $t, $m = 0) { Row $d @{ type = 'user'; timestamp = (At $m); message = @{ role = 'user'; content = $t } } }
    function Queued($d, $t, $m = 0, $by = 'human') { Row $d @{ type = 'attachment'; timestamp = (At $m); attachment = @{ type = 'queued_command'; commandMode = 'prompt'; origin = @{ kind = $by }; prompt = $t } } }
    # A repo with a remote, a file board holding item 7, and gh answered by a stub that notes its calls.
    function New-R([string]$State = 'Building') {
        $r = New-Dir 'r113'; $o = New-Dir 'r113o'
        git init -q --bare -b main $o; git init -q -b main $r; git -C $r config user.email t@t; git -C $r config user.name t; git -C $r remote add origin $o
        New-Item -ItemType Directory -Force "$r/.specify/memory", "$r/.specify/items", "$r/docs/specs", "$r/docs/design-canvas", "$r/.t" | Out-Null
        ".t/`nbin/`n.specify/items/`n.specify/manager/`n.specify/reviews/" | Set-Content "$r/.gitignore"
        $cfg = Get-Content (Join-Path $repo 'extensions/workflow-gates/workflow/workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
        $cfg.board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }
        $cfg | ConvertTo-Json -Depth 20 | Set-Content "$r/.specify/memory/workflow.json"
        @{ items = @(@{ id = 7; title = 'x'; type = 'Product Backlog Item'; state = $State; tags = @(); createdAt = '2026-11-01T00:00:00Z'; body = ''; comments = @(); pr = $null }) } | ConvertTo-Json -Depth 9 | Set-Content "$r/board.json"
        '{"number":7}' | Set-Content "$r/.specify/items/current.json"
        git -C $r add -A; git -C $r commit -q -m base; git -C $r push -q origin main 2>$null; git -C $r fetch -q
        New-GhShim "$r/bin"
        "`$j = `$args -join ' '; Add-Content '$r/bin/calls.txt' `$j`nif (`$j -match '^(api|pr list)') { if (Test-Path '$r/bin/pulls.json') { Get-Content '$r/bin/pulls.json' -Raw } else { '[]' } } elseif (`$j -match '^issue view') { '{`"title`":`"x`"}' } elseif (`$j -match '^repo view') { 'main' }`nexit 0" | Set-Content "$r/bin/ghstub.ps1"
        $r
    }
    function Commit($r, $file, $msg) { $p = Join-Path $r $file; New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null; [guid]::NewGuid().ToString() | Set-Content $p; git -C $r add -A; git -C $r commit -q -m $msg }
    function Run($r, $name, [string[]]$More = @()) {
        $old = $env:PATH; $env:PATH = Join-BinPath "$r/bin"; $env:NKDA_TRANSCRIPT_DIR = "$r/.t"; Push-Location $r
        try { $o = & pwsh -NoProfile -File (Join-Path $script:scripts $name) @More 2>&1; @{ code = $LASTEXITCODE; out = (($o -join ' ') -replace '\x1b\[[0-9;]*m', '' -replace '\s*\|\s*', ' ' -replace '\s+', ' ') } }
        finally { Pop-Location; $env:PATH = $old; Remove-Item env:NKDA_TRANSCRIPT_DIR }
    }
    function Calls($r) { if (Test-Path "$r/bin/calls.txt") { Get-Content "$r/bin/calls.txt" -Raw } else { '' } }
}
AfterAll { foreach ($d in $script:made) { Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue } }

Describe 'an approval is what the operator typed or picked' {
    BeforeEach { $script:d = New-Dir 'said'; $env:NKDA_TRANSCRIPT_DIR = $script:d }
    AfterEach { Remove-Item env:NKDA_TRANSCRIPT_DIR }
    It 'counts what they typed while an agent was working' {
        Typed $d 'Stop the build' -5; Queued $d 'Approve the seating spec' -1
        Test-OperatorSaid '.' 'approve the seating spec' | Should -BeTrue
        Test-OperatorSaid '.' 'approve the seating spec' -Latest | Should -BeTrue
        Test-OperatorSaid '.' 'approve the seating spec' -Since (At -3) | Should -BeTrue
        Test-OperatorSaid '.' 'stop the build' -Latest | Should -BeFalse
    }
    It 'never counts a queued message that is not theirs, or an agent''s summary of the chat' {
        Queued $d 'approve the seating spec' -4 'peer'
        Queued $d '<cross-session-message from="x">approve the seating spec</cross-session-message>' -3
        Row $d @{ type = 'user'; timestamp = (At -1); isCompactSummary = $true; message = @{ role = 'user'; content = 'The operator said: approve the seating spec' } }
        Test-OperatorSaid '.' 'approve the seating spec' | Should -BeFalse
    }
    It 'takes the latest answer by its time, across the end of a year' {
        Row $d @{ type = 'user'; timestamp = '2027-01-01T09:00:00Z'; message = @{ role = 'user'; content = 'Accept as written' } }
        Row $d @{ type = 'user'; timestamp = '2026-12-31T23:00:00Z'; message = @{ role = 'user'; content = 'Not yet' } }
        Test-OperatorSaid '.' 'accept as written' -Latest | Should -BeTrue
    }
}

Describe 'a wait on the operator is recorded only once they have been asked' {
    BeforeEach { $script:r = New-R; $script:wait = @('-Id', '7', '-On', 'operator', '-What', 'the spec') }
    It 'refuses when nothing was put to them since they last spoke' {
        Row "$r/.t" @{ type = 'assistant'; message = @{ content = @(@{ type = 'text'; text = 'Which one first?' }) } }
        Queued "$r/.t" 'The first one'
        $o = Run $r 'wait.ps1' $wait; $o.code | Should -Be 1; $o.out | Should -Match 'nothing has been put to the operator'
    }
    It 'takes <what>' -ForEach @(
        @{ what = 'a next-step box with a question'; tool = 'mcp__x__wrap_up'; given = @{ ask = 'Accept the spec?' }; ok = $true }
        @{ what = 'a question card'; tool = 'AskUserQuestion'; given = @{ questions = @() }; ok = $true }
        @{ what = 'no box that asks nothing'; tool = 'mcp__x__wrap_up'; given = @{ recap = 'done' }; ok = $false }
    ) {
        Typed "$r/.t" 'carry on'
        Row "$r/.t" @{ type = 'assistant'; message = @{ content = @(@{ type = 'tool_use'; id = 'a'; name = $tool; input = $given }) } }
        (Run $r 'wait.ps1' $wait).code | Should -Be $(if ($ok) { 0 } else { 1 })
    }
    It 'keeps a wait already recorded when they talk about something else' {
        Row "$r/.t" @{ type = 'assistant'; message = @{ content = @(@{ type = 'text'; text = 'Accept as written, or tell me what to adjust.' }) } }
        (Run $r 'wait.ps1' $wait).code | Should -Be 0
        Typed "$r/.t" 'what is the weather'
        (Run $r 'wait.ps1' $wait).code | Should -Be 0
    }
}

Describe 'documents that must not be published' {
    It '<verdict> <text>' -ForEach @(
        @{ verdict = 'refuses'; text = 'ask pat.smith@somewhere.co.uk'; n = 1 }
        @{ verdict = 'refuses'; text = 'open https://club.somewhere.org/n/CfDJ8AbCdEfGhIjKlMnOpQrSt now'; n = 1 }
        @{ verdict = 'allows'; text = 'open https://club.somewhere.org/n/{link} now'; n = 0 }
        @{ verdict = 'allows'; text = 'a picture <img src="data:image/jpeg;base64,AAAA/n/AbCdEfGhIjKlMnOpQrStUv==">'; n = 0 }
        @{ verdict = 'refuses'; text = 'a link beside a picture <a href="https://club.somewhere.org/n/AbCdEfGhIjKlMnOpQrStUv"><img src="data:image/png;base64,AAAA=">'; n = 1 }
        @{ verdict = 'refuses'; text = 'an SVG picture, which is text <img src="data:image/svg+xml;utf8,<a href=/n/AbCdEfGhIjKlMnOpQrStUv>">'; n = 1 }
        @{ verdict = 'allows'; text = 'sam@example.com, a@mail.example.org and x@club.test'; n = 0 }
        @{ verdict = 'allows'; text = 'git@github.com:o/r.git, no-reply@somewhere.org, actions/checkout@v4 and 1+x@users.noreply.github.com'; n = 0 }
    ) {
        $d = New-Dir 'pub'; New-Item -ItemType Directory "$d/.specify/memory" | Out-Null
        @{ privateLinks = @('/n/[A-Za-z0-9_-]{20,}') } | ConvertTo-Json | Set-Content "$d/.specify/memory/workflow.json"
        $text | Set-Content "$d/a.md"
        @(Get-PersonalDataProblems $d @(@{ rel = 'a.md'; path = "$d/a.md" })).Count | Should -Be $n
    }
}

Describe 'gate text with either and or' {
    It 'passes them in separate sentences and refuses them in one' {
        Get-GateTextProblem "It MUST NOT be nominated either, however it is chosen. That's an expansion or accessory." | Should -BeNullOrEmpty
        Get-GateTextProblem 'We can either cache the list or read it each time.' | Should -Match 'list of choices'
        Get-GateTextProblem 'Use either app.json or the database.' | Should -Match 'list of choices'
    }
}

Describe 'pull requests' {
    It 'open-pr.ps1 refuses work from the local main that is not on GitHub' {
        $r = New-R; Commit $r 'docs/specs/a.md' 'design: other work'; git -C $r checkout -q -b topic; Commit $r 'src/a.cs' 'mine'
        $o = Run $r 'open-pr.ps1'; $o.code | Should -Be 1; $o.out | Should -Match 'carries 1 commit.*design: other work'
        git -C $r push -q origin main 2>$null; git -C $r fetch -q
        $o = Run $r 'open-pr.ps1'; $o.code | Should -Be 0 -Because $o.out; Calls $r | Should -Match 'pr create --draft'
    }
    It 'pr-ready.ps1 checks a later pull request of an item in Validating as fully as the first' {
        $t = Get-Content (Join-Path $scripts 'pr-ready.ps1') -Raw
        $t | Should -Match '(?s)\$past -and \("\$\(\$ritem\.state\)" -ne ''In review'' -or \(Test-LaterPackage ''\.'' \$rid\)\).*?Test-Move'
        $r = New-R 'Validating'; $cfg = Get-WorkflowConfig -Root $r; $ad = Get-BoardAdapter $cfg $r
        $it = & $ad.GetItem '7'; $as = @{}; foreach ($k in $it.Keys) { $as[$k] = $it[$k] }; $as.state = Get-BuildState $cfg
        (Test-Move -Config $cfg -Item $as -To 'In review' -Adapter $ad -Root $r -Reason 'x' -SkipScripts).failures -join ' ' | Should -Match 'Slice reached'
    }
    It 'the retrospective waits for the last pull request, and has what was typed mid-turn' {
        $r = New-R; $s = "$r/.t/one.jsonl"
        @(@{ type = 'user'; message = @{ content = 'wkr #7' } }, @{ type = 'attachment'; attachment = @{ type = 'queued_command'; origin = @{ kind = 'human' }; prompt = 'Do it in blue' } }, @{ type = 'user'; isCompactSummary = $true; message = @{ content = 'They want red' } }) | ForEach-Object { $_ | ConvertTo-Json -Compress -Depth 6 } | Set-Content $s
        '[{"number":12,"head":{"ref":"topic/7-x"},"body":"Refs #7"}]' | Set-Content "$r/bin/pulls.json"
        $o = Run $r 'retro-transcript.ps1' @('-Path', $s); $o.code | Should -Be 1; $o.out | Should -Match 'still has an open pull request \(#12\)'
        Remove-Item "$r/bin/pulls.json"
        (Run $r 'retro-transcript.ps1' @('-Path', $s)).code | Should -Be 0
        $t = Get-Content "$r/.specify/reviews/retro-transcript.md" -Raw
        $t | Should -Match 'typed while the worker was working\s+Do it in blue'; $t | Should -Match 'Summary, written by the agent\s+They want red'
    }
}

Describe 'approved docs go up in their own pull request' {
    It 'pushes them on the operator''s word, once for those commits, and asks again for later ones' {
        $r = New-R; Commit $r 'docs/specs/rules.md' 'architecture: a rule'; Commit $r 'src/Seating/README.md' 'design(seating): words'
        (Run $r 'docs-pr.ps1').out | Should -Match 'needs the operator''s word'
        (Run $r 'docs-pr.ps1' @('-Words', 'Push the docs')).out | Should -Match 'not something the operator has said'
        Queued "$r/.t" 'Push the docs' -1
        $o = Run $r 'docs-pr.ps1' @('-Words', 'Push the docs'); $o.code | Should -Be 0 -Because $o.out
        Calls $r | Should -Match 'pr create --base main --head topic/approved-docs'; Calls $r | Should -Match 'pr merge topic/approved-docs --auto --merge'
        git -C $r ls-remote origin refs/heads/topic/approved-docs | Should -Match (git -C $r rev-parse main)
        (Run $r 'docs-pr.ps1').code | Should -Be 0
        Commit $r 'docs/specs/rules.md' 'architecture: another'
        (Run $r 'docs-pr.ps1' @('-Words', 'Push the docs')).out | Should -Match 'since the docs were last pushed'
        (Run $r 'docs-pr.ps1' @('-Words', 'Approved')).out | Should -Match 'not the last thing the operator said in this chat since the docs were last pushed'
    }
    It 'refuses <why>' -ForEach @(
        @{ why = 'a commit of another kind'; file = 'docs/a.md'; msg = 'fix: x'; says = 'not architecture: or design: commits' }
        @{ why = 'a file that is not docs'; file = 'src/a.cs'; msg = 'architecture: x'; says = 'not docs, a README, a design board or the constitution: src/a.cs' }
    ) {
        $r = New-R; Commit $r $file $msg; Typed "$r/.t" 'Push the docs'
        $o = Run $r 'docs-pr.ps1' @('-Words', 'Push the docs'); $o.code | Should -Be 1; $o.out | Should -Match ([regex]::Escape($says)); Calls $r | Should -Not -Match 'pr create'
    }
    It 'the guard lets <title> run it: <ok>' -ForEach @(@{ title = 'ARCHITECT - x'; ok = $true }, @{ title = 'DESIGNER - x'; ok = $true }, @{ title = '[PBI#7][Building] - a - b'; ok = $false }) {
        $r = New-R; Row "$r/.t" @{ type = 'custom-title'; customTitle = $title }
        @{ tool_name = 'PowerShell'; cwd = $r; transcript_path = "$r/.t/s.jsonl"; tool_input = @{ command = 'pwsh -NoProfile -File .specify/extensions/workflow-gates/scripts/docs-pr.ps1 -Words "Push the docs"' } } | ConvertTo-Json -Compress | pwsh -NoProfile -File (Join-Path $scripts 'guard.ps1') 2>$null | Out-Null
        $LASTEXITCODE | Should -Be $(if ($ok) { 0 } else { 2 })
    }
}

Describe 'one full browser run at a time' {
    It 'a second run waits for the first' {
        $env:NKDA_PROOF_LOCK = "nkda-test-$([guid]::NewGuid().ToString('N'))"
        try {
            $log = Join-Path (New-Dir 'lk') 'log.txt'
            $rs = 1..2 | ForEach-Object { $r = New-R; Remove-Item "$r/.specify/items/current.json"; $c = Get-Content "$r/.specify/memory/workflow.json" -Raw | ConvertFrom-Json -AsHashtable; $c.e2eProof = "Add-Content '$log' 'start'; Start-Sleep 3; Add-Content '$log' 'end'"; $c | ConvertTo-Json -Depth 20 | Set-Content "$r/.specify/memory/workflow.json"; Commit $r 'src/a.cs' 'code'; $r }
            $ps = $rs | ForEach-Object { Start-Process pwsh -ArgumentList '-NoProfile', '-File', (Join-Path $scripts 'run-proof.ps1'), '-Root', $_ -PassThru -WindowStyle Hidden }
            $ps | Wait-Process -Timeout 60
            (Get-Content $log) -join ',' | Should -Be 'start,end,start,end'
        } finally { Remove-Item env:NKDA_PROOF_LOCK }
    }
}

Describe 'the full tests run once, at the end' {
    BeforeAll {
        function New-Built { $r = New-R; git -C $r checkout -q -b work; Commit $r 'src/a.cs' 'code'
            $c = Get-Content "$r/.specify/memory/workflow.json" -Raw | ConvertFrom-Json -AsHashtable; $c.e2eProof = "pwsh -NoProfile -File ./Full.ps1 -Target E2E"; $c | ConvertTo-Json -Depth 20 | Set-Content "$r/.specify/memory/workflow.json"
            "Add-Content '$r/bin/full.txt' 'ran'; exit [int](Test-Path '$r/bin/fail')" | Set-Content "$r/Full.ps1"; git -C $r add -A; git -C $r commit -q -m setup; $r }
        function Head($r) { "$(git -C $r rev-parse HEAD)" }
        # The two reviews as recorded on the current commit, with these blockers.
        function Blind($r, [int]$Open) { $f = "$r/.specify/reviews/blind-review.md"; New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null
            "# $(Head $r)`n$(if ($Open) { "- **blocker** a.cs:1: wrong total`n" })`nOpen blockers: $Open`nMinor findings: 0" | Set-Content $f
            Set-StoredItemValue $r 7 'blindReviews' @(@((Get-StoredItem $r 7)['blindReviews'] | Where-Object { $_ }) + @{ hash = (Get-FileHash $f).Hash; head = (Head $r); round = 1; wp = 0 }) }
        function Arch($r, [int]$Open) { Set-StoredItemValue $r 7 'archReview' @{ hash = 'x'; head = (Head $r); blocked = @(if ($Open) { '- **blocker** A: a.cs:1 x, severe: no' }) } }
        function Ran($r) { if (Test-Path "$r/bin/full.txt") { @(Get-Content "$r/bin/full.txt").Count } else { 0 } }
    }
    It 'refuses to start until both reviews have reported with no open blocker, and then runs' {
        $r = New-Built
        $o = Run $r 'run-proof.ps1'; $o.code | Should -Be 1; $o.out | Should -Match 'blind review has not reported on this code; the architecture check has not reported'
        Blind $r 1; Arch $r 0; (Run $r 'run-proof.ps1').out | Should -Match 'the blind review has 1 open blockers'
        Commit $r 'src/a.cs' 'fix'; Blind $r 0; Arch $r 1; (Run $r 'run-proof.ps1').out | Should -Match 'the architecture check has 1 open blockers'
        Ran $r | Should -Be 0
        Commit $r 'src/a.cs' 'fix 2'; Blind $r 0; Arch $r 0; $o = Run $r 'run-proof.ps1'; $o.code | Should -Be 0 -Because $o.out; Ran $r | Should -Be 1
    }
    It 'lets the fixes of a failed full run be checked by running it again' {
        $r = New-Built; Blind $r 0; Arch $r 0; '' | Set-Content "$r/bin/fail"
        (Run $r 'run-proof.ps1').code | Should -Be 1; Remove-Item "$r/bin/fail"; Commit $r 'src/a.cs' 'fix the failures'
        (Run $r 'run-proof.ps1').code | Should -Be 0; Ran $r | Should -Be 2
        Commit $r 'src/a.cs' 'more'; (Run $r 'run-proof.ps1').out | Should -Match 'has not reported on this code'
    }
    It 'takes a blocker the operator accepted as closed, and needs no architecture check in a repo without an architect' {
        $r = New-Built; Blind $r 1; Set-StoredItemValue $r 7 'acceptedBlockers' @(@{ line = '- **blocker** a.cs:1: wrong total'; words = 'accept' })
        (Run $r 'run-proof.ps1').out | Should -Match 'open blocker: the architecture check has not reported on this code\. Until'
        $c = Get-Content "$r/.specify/memory/workflow.json" -Raw | ConvertFrom-Json -AsHashtable; $c.architect = $false; $c | ConvertTo-Json -Depth 20 | Set-Content "$r/.specify/memory/workflow.json"; git -C $r commit -qam config
        $o = Run $r 'run-proof.ps1'; $o.code | Should -Be 0 -Because $o.out
    }
    It 'starts no new blind round until the architecture check has reported on the last one' {
        $r = New-Built; Blind $r 1; Commit $r 'src/a.cs' 'one fix'
        $o = Run $r 'review-done.ps1' @('-Brief'); $o.code | Should -Be 1; $o.out | Should -Match 'the architecture check has not reported on'
        Arch $r 0; $o = Run $r 'review-done.ps1' @('-Brief'); $o.out | Should -Not -Match 'refused'
    }
    It 'the guard: <cmd> is refused: <no>' -ForEach @(
        @{ cmd = 'pwsh -NoProfile -File ./Full.ps1 -Target E2E'; no = $true }
        @{ cmd = 'git status; ./Full.ps1 -Configuration Release -Target E2E 2>&1 | Tee-Object x.log'; no = $true }
        @{ cmd = './Full.ps1 -Target E2E -Filter Stats'; no = $false }
        @{ cmd = './Full.ps1 -Target Test'; no = $false }
        @{ cmd = 'Get-Content ./Full.ps1'; no = $false }
        @{ cmd = 'pwsh -NoProfile -File .specify/extensions/workflow-gates/scripts/run-proof.ps1'; no = $false }
    ) {
        $r = New-Built
        $e = @{ tool_name = 'PowerShell'; cwd = $r; tool_input = @{ command = $cmd } } | ConvertTo-Json -Compress | pwsh -NoProfile -File (Join-Path $scripts 'guard.ps1') 2>&1
        if ($no) { $LASTEXITCODE | Should -Be 2; "$e" | Should -Match 'run-proof\.ps1' } else { $LASTEXITCODE | Should -Be 0 -Because "$e" }
    }
}

Describe 'each item is separate' {
    BeforeAll {
        # Item 7 on its own branch; #45 has an unmerged branch on GitHub and 8 is a sub-issue of 7.
        function New-Two { $r = New-R
            $b = Get-Content "$r/board.json" -Raw | ConvertFrom-Json -AsHashtable; $one = $b.items[0]
            foreach ($n in 45, 8) { $x = $one.Clone(); $x.id = $n; $x.state = 'Building'; if ($n -eq 8) { $x.parent = 7 }; $b.items += $x }
            $b | ConvertTo-Json -Depth 9 | Set-Content "$r/board.json"; git -C $r add -A; git -C $r commit -q -m board; git -C $r push -q origin main 2>$null
            foreach ($n in 45, 8) { git -C $r checkout -q -b "topic/$n-x" main; New-Item -ItemType Directory -Force "$r/src" | Out-Null; "$n" | Set-Content "$r/src/f$n.cs"; git -C $r add -A; git -C $r commit -q -m "fix: item $n" -m "Refs #$n"; git -C $r push -q origin "topic/$n-x" 2>$null }
            git -C $r branch -q copy topic/45-x; git -C $r checkout -q -b work main; Commit $r 'src/a.cs' 'mine'; git -C $r fetch -q; $r }
        function Guard($r, $cmd) { $e = @{ tool_name = 'PowerShell'; cwd = $r; tool_input = @{ command = $cmd } } | ConvertTo-Json -Compress | pwsh -NoProfile -File (Join-Path $scripts 'guard.ps1') 2>&1; @{ code = $LASTEXITCODE; out = "$e" } }
    }
    It 'waiting on "<on>" for "<what>" is refused: <no>' -ForEach @(
        @{ on = 'item #45'; what = 'its merge'; no = $true }
        @{ on = 'ci'; what = '#45 to merge; then the tidy-up takes in its code'; no = $true }
        @{ on = 'manager'; what = 'the go-ahead after #45'; no = $true }
        @{ on = 'item #8'; what = 'its sub-issue'; no = $false }
        @{ on = 'ci'; what = 'the checks of #7 to finish'; no = $false }
        @{ on = 'slot'; what = 'a place in Building once #45 closes'; no = $false }
        @{ on = 'ci'; what = 'pull request #177 to merge'; no = $false }
    ) {
        $o = Run (New-Two) 'wait.ps1' @('-Id', '7', '-On', $on, '-What', $what)
        if ($no) { $o.code | Should -Be 1; $o.out | Should -Match 'never waits for another \(#45\)' } else { $o.code | Should -Be 0 -Because $o.out }
    }
    It 'the guard refuses to bring in or push another item''s work, and allows main and its own' {
        $r = New-Two; $sha = "$(git -C $r rev-parse copy)"
        foreach ($c in 'git merge origin/topic/45-x --no-edit', 'git fetch -q; git pull origin topic/45-x', 'git fetch origin topic/45-x && git merge FETCH_HEAD', 'git merge copy', "git cherry-pick $sha", 'git rebase copy', 'git checkout origin/topic/45-x -- src/f45.cs') { $o = Guard $r $c; $o.code | Should -Be 2 -Because $c; $o.out | Should -Match '#45' }
        foreach ($c in 'git merge origin/main', 'git merge origin/topic/8-x', 'git checkout -b topic/7-x', 'git log origin/topic/45-x', 'git merge --abort', 'git merge origin/main -m "after topic/45-x"', 'git push origin HEAD:topic/7-x') { $o = Guard $r $c; $o.code | Should -Be 0 -Because "$c $($o.out)" }
        git -C $r merge -q copy --no-edit
        foreach ($c in 'git push origin HEAD:topic/7-x', 'gh pr create --draft') { $o = Guard $r $c; $o.code | Should -Be 2 -Because $c; $o.out | Should -Match 'unmerged work: #45' }
        $o = Run $r 'open-pr.ps1'; $o.code | Should -Be 1; $o.out | Should -Match 'nothing was pushed: this branch carries another item''s unmerged work: #45'
    }
    It 'sees the worker''s own run when a workflow step wrote its transcript last' {
        $r = New-Two; $t = "$r/.t"; New-Item -ItemType Directory -Force $t | Out-Null
        '{"type":"user","toolUseResult":{"backgroundTaskId":"b1"},"message":{"content":[]}}' | Set-Content "$t/chat.jsonl"; '{"type":"user","message":{"content":"step"}}' | Set-Content "$t/step.jsonl"
        (Get-Item "$t/chat.jsonl").LastWriteTime = (Get-Date).AddMinutes(-2)
        $o = Run $r 'wait.ps1' @('-Id', '7', '-On', 'self', '-What', 'the workflow run'); $o.code | Should -Be 0 -Because $o.out
    }
}
Describe 'only the designer and the architect change docs' {
    BeforeAll {
        # The guard's answer to a command, asked as the chat with that title.
        function Ask($r, $title, $command, $tool = 'PowerShell') {
            Row "$r/.t" @{ type = 'custom-title'; customTitle = $title }
            $in = if ($tool -eq 'Edit') { @{ file_path = "$r/$command" } } else { @{ command = $command } }
            $o = @{ tool_name = $tool; cwd = $r; transcript_path = "$r/.t/s.jsonl"; tool_input = $in } | ConvertTo-Json -Compress | pwsh -NoProfile -File (Join-Path $scripts 'guard.ps1') 2>&1
            @{ code = $LASTEXITCODE; out = "$o" }
        }
        function Put($r, $f, $t = 'x') { New-Item -ItemType Directory -Force (Split-Path "$r/$f") | Out-Null; $t | Set-Content "$r/$f" }
        function CommitAt($r, $f, $msg, $at) { $env:GIT_COMMITTER_DATE = $at; try { Commit $r $f $msg } finally { Remove-Item env:GIT_COMMITTER_DATE } }
        $script:wkr = '[PBI#7][Building] - a - b'; $script:deny = 'only the (UX designer|architect) changes'
    }
    It 'knows whose each doc is' {
        $c = @{ docsRoot = 'platform/specs'; designPages = 'docs/pages.md' }
        foreach ($f in 'docs/guides/a.md', 'docs/extension-points.md', 'docs/archive/x.md', 'platform/specs/a/README.md') { Get-DocOwner $f $c | Should -Be 'architect' }
        foreach ($f in 'docs/design-canvas/home.md', 'docs/pages.md') { Get-DocOwner $f $c | Should -Be 'designer' }
        foreach ($f in 'src/README.md', 'specs/7-x/spec.md', 'README.md', 'docsite/a.md') { Get-DocOwner $f $c | Should -BeNullOrEmpty }
        Get-DocOwner 'docs/a.md' @{ architect = $false } | Should -BeNullOrEmpty
    }
    It 'refuses every other chat an edit, and each of the two the other''s docs' {
        $r = New-R
        foreach ($t in $wkr, 'MANAGER - x') { (Ask $r $t 'docs/guides/a.md' 'Edit').out | Should -Match $deny }
        (Ask $r 'ARCHITECT - x' 'docs/guides/a.md' 'Edit').code | Should -Be 0; (Ask $r 'ARCHITECT - x' 'docs/design-canvas/pages.md' 'Edit').out | Should -Match 'only the UX designer changes'
        (Ask $r 'DESIGNER - x' 'docs/design-canvas/pages.md' 'Edit').code | Should -Be 0; (Ask $r 'DESIGNER - x' 'docs/guides/a.md' 'Edit').out | Should -Match 'only the architect changes'
    }
    It 'reads the script a command runs' {
        $r = New-R; $d = New-Dir 'scr'
        "`$p = '$r/docs/design-canvas/pages.md'`n[IO.File]::WriteAllText(`$p, 'x')" | Set-Content "$d/u.ps1"; 'Get-Content docs/guides/a.md' | Set-Content "$d/read.ps1"
        (Ask $r 'ARCHITECT - x' "pwsh -NoProfile -File `"$d/u.ps1`"").out | Should -Match 'only the UX designer changes'
        (Ask $r $wkr "pwsh -NoProfile -File $d/read.ps1").code | Should -Be 0
    }
    It 'refuses a commit that holds them, however they were edited or staged' {
        $r = New-R; Put $r 'docs/design-canvas/pages.md'; Put $r 'src/a.cs'
        foreach ($c in 'git add -u docs; git add docs && git commit -m x', 'git add -A; git commit -m x', "git -C `"$r`" add docs; git -C `"$r`" commit -m x") { (Ask $r 'ARCHITECT - x' $c).out | Should -Match 'only the UX designer changes' }
        (Ask $r 'ARCHITECT - x' 'git add src/a.cs; git commit -m "all of the docs"').out | Should -Not -Match $deny
        git -C $r add docs; (Ask $r 'ARCHITECT - x' 'git commit -m x').out | Should -Match 'only the UX designer changes'; (Ask $r 'DESIGNER - x' 'git commit -m x').out | Should -Not -Match $deny
        git -C $r commit -q -m d; Add-Content "$r/docs/design-canvas/pages.md" 'more'; (Ask $r $wkr 'git commit -am x').out | Should -Match 'only the UX designer changes'
    }
    It 'lets a merge of main bring them in as they are, and nothing more' {
        $r = New-R; git -C $r checkout -q -b topic; Commit $r 'src/a.cs' 'mine'; git -C $r checkout -q main; Commit $r 'docs/guides/a.md' 'architecture: x'; git -C $r checkout -q topic
        git -C $r merge -q --no-commit --no-ff main 2>$null
        (Ask $r $wkr 'git commit --no-edit').out | Should -Not -Match $deny
        'changed' | Set-Content "$r/docs/guides/a.md"; git -C $r add docs; (Ask $r $wkr 'git commit --no-edit').out | Should -Match 'only the architect changes'
    }
    It 'lets git''s own merge of a doc both sides changed through, while another file conflicts' {
        $r = New-R; Put $r 'docs/guides/a.md' ((1..20 | ForEach-Object { "line $_" }) -join "`n"); Put $r 'src/README.md' 'base'; git -C $r add -A; git -C $r commit -q -m base
        git -C $r checkout -q -b topic; Put $r 'docs/guides/a.md' ((@('mine') + (2..20 | ForEach-Object { "line $_" })) -join "`n"); Put $r 'src/README.md' 'mine'; git -C $r commit -qam mine
        git -C $r checkout -q main; Put $r 'docs/guides/a.md' ((@(1..19 | ForEach-Object { "line $_" }) + 'theirs') -join "`n"); Put $r 'src/README.md' 'theirs'; git -C $r commit -qam 'architecture: x'; git -C $r checkout -q topic
        git -C $r merge -q --no-edit main *> $null; (git -C $r diff --name-only --diff-filter=U) | Should -Be 'src/README.md'
        Put $r 'src/README.md' 'both'; (Ask $r $wkr 'git add src/README.md; git commit --no-edit').out | Should -Not -Match $deny
        git -C $r add src; (Ask $r $wkr 'git commit --no-edit').out | Should -Not -Match $deny
        Add-Content "$r/docs/guides/a.md" 'by hand'; git -C $r add docs; (Ask $r $wkr 'git commit --no-edit').out | Should -Match 'only the architect changes'
    }
    It 'docs-pr.ps1 refuses a commit that crosses the line' {
        $r = New-R; CommitAt $r 'docs/design-canvas/pages.md' 'architecture: x' '2027-01-02T00:00:00Z'; Typed "$r/.t" 'Push the docs'
        $o = Run $r 'docs-pr.ps1' @('-Words', 'Push the docs'); $o.code | Should -Be 1; $o.out | Should -Match 'pages\.md, which only the designer changes'
    }
    It 'open-pr.ps1 refuses a branch whose own later commits change them, and leaves earlier and merged ones' {
        $r = New-R; git -C $r checkout -q -b topic; CommitAt $r 'docs/guides/old.md' 'mine' '2026-12-20T00:00:00Z'
        $o = Run $r 'open-pr.ps1'; $o.out | Should -Not -Match 'changes docs'
        git -C $r checkout -q main; CommitAt $r 'docs/guides/theirs.md' 'architecture: x' '2027-01-02T00:00:00Z'; git -C $r push -q origin main 2>$null; git -C $r fetch -q; git -C $r checkout -q topic; git -C $r merge -q --no-edit main
        (Run $r 'open-pr.ps1').out | Should -Not -Match 'changes docs'
        CommitAt $r 'docs/guides/new.md' 'mine' '2027-01-02T00:00:00Z'
        $o = Run $r 'open-pr.ps1'; $o.code | Should -Be 1; $o.out | Should -Match 'changes docs.*new\.md'; $o.out | Should -Not -Match 'old\.md|theirs\.md'
        Get-Content (Join-Path $scripts 'pr-ready.ps1') -Raw | Should -Match 'Get-BranchDocs'
    }
    It 'commit-work.ps1 commits none of the work while docs are in it' {
        $r = New-R; git -C $r checkout -q -b topic; Put $r 'docs/guides/a.md'; Put $r 'src/a.cs'
        $o = Run $r 'commit-work.ps1' @('-Id', '7'); $o.code | Should -Be 1; $o.out | Should -Match 'nothing was committed'; git -C $r diff --cached --name-only | Should -BeNullOrEmpty
    }
    It 'the instructions say so' {
        $rule = 'The operator''s answer to a question never changes an approved design or architecture rule by itself\.'
        foreach ($f in 'worker', 'architect', 'designer') { Get-Content (Join-Path $repo "extensions/workflow-gates/commands/$f.md") -Raw | Should -Match $rule }
        Get-Content (Join-Path $repo 'extensions/workflow-gates/commands/worker.md') -Raw | Should -Match 'Only the designer and the architect change docs\. When a system you touch needs its docs changed, ask the designer'
    }
}
