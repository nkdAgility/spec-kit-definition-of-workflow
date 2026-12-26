# The architecture gate: the architect's chat cannot answer, act or end its turn until an independent check of the code has
# run for the request it answers. Every attempt to get round it is a case here.
BeforeAll {
    $script:gate = (Resolve-Path "$PSScriptRoot/../../extensions/workflow-gates/scripts/arch_gate.py").Path
    function New-Gate([string]$Title = 'ARCHITECT - repo') {
        $r = Join-Path ([IO.Path]::GetTempPath()) "gate-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$r/.specify/memory", "$r/chat/subagents" | Out-Null
        '{"docsRoot":"docs/specs","productPaths":["src/"]}' | Set-Content "$r/.specify/memory/workflow.json"
        $script:n = 0; $script:repo = $r
        Add-Row @{ type = 'custom-title'; customTitle = $Title }
        $r
    }
    function Add-Row($o) { ($o | ConvertTo-Json -Depth 12 -Compress) | Add-Content "$script:repo/chat.jsonl" -Encoding utf8 }
    function Add-Request([string]$Text) { $script:n++; Add-Row @{ type = 'user'; uuid = "u$script:n"; promptId = "p$script:n"; message = @{ role = 'user'; content = @(@{ type = 'text'; text = $Text }) } } }
    function Invoke-Gate([string]$Event, [hashtable]$More = @{}) {
        $j = @{ hook_event_name = $Event; session_id = 's1'; transcript_path = "$script:repo/chat.jsonl"; cwd = $script:repo } + $More | ConvertTo-Json -Depth 8 -Compress
        $env:NKDA_GATE_ROOT = $script:repo
        try { $o = $j | python3 -B $script:gate 2>&1; @{ code = $LASTEXITCODE; out = ($o -join "`n") } } finally { $env:NKDA_GATE_ROOT = $null }
    }
    # The prompts of the steps still missing, from whichever refusal is given.
    function Get-Prompts($Out = (Invoke-Gate 'Stop').out) { @([regex]::Matches($Out, 'Read \S+ and do exactly what it says\.') | ForEach-Object Value) }
    # A step as the harness records it: its start in the chat, and its own transcript.
    function Add-Step([string]$Prompt, [string[]]$Open = @('src/Seating/Seats.cs', 'docs/specs/rules.md'), [string]$Report = $good, [switch]$Running, [switch]$Unread) {
        $script:n++; $id = "t$script:n"
        Add-Row @{ type = 'assistant'; message = @{ role = 'assistant'; content = @(@{ type = 'tool_use'; id = $id; name = 'Agent'; input = @{ prompt = $Prompt } }) } }
        $b = "$script:repo/chat/subagents/agent-$id"; @{ toolUseId = $id } | ConvertTo-Json -Compress | Set-Content "$b.meta.json"
        $rows = @(foreach ($f in $Open) { $script:n++
            @{ type = 'assistant'; message = @{ content = @(@{ type = 'tool_use'; id = "r$script:n"; name = 'Read'; input = @{ file_path = "$script:repo/$f" } }) } }
            @{ type = 'user'; message = @{ content = @(@{ type = 'tool_result'; tool_use_id = "r$script:n"; content = 'x' }) } } })
        if (-not $Running) { $rows += @{ type = 'assistant'; message = @{ content = @(@{ type = 'tool_use'; id = 'h'; name = 'SubagentHandback'; input = @{ message = $Report } }) } } }
        $rows | ForEach-Object { $_ | ConvertTo-Json -Depth 12 -Compress } | Set-Content "$b.jsonl"
        if ($Unread) { Add-Row @{ type = 'queue-operation'; content = "<task-notification><task-id>$id</task-id>" } }
        elseif (-not $Running) { Add-Row @{ type = 'user'; uuid = "d$id"; message = @{ role = 'user'; content = "<task-notification><task-id>$id</task-id>" } } }
    }
    function Complete-Steps { Get-Prompts | ForEach-Object { Add-Step $_ } }
    $script:good = "Result: holds`nReason: one owner`nEvidence:`n- holds: src/Seating/Seats.cs:2 owns seats`n- holds: docs/specs/rules.md:1 says so"
    $script:bad = "Result: broken`nReason: loads ballots it never uses`nEvidence:`n- broken: src/Seating/Seats.cs:2 loads ballots`n- holds: docs/specs/rules.md:1 the rule"
}

Describe 'the architect cannot answer until all eight architecture steps have their evidence' {
    BeforeEach {
        New-Gate | Out-Null; Add-Request 'Why is the page slow?'
        New-Item -ItemType Directory -Force "$repo/src/Seating", "$repo/docs/specs" | Out-Null
        "a`nb`nc" | Set-Content "$repo/src/Seating/Seats.cs"; 'rule' | Set-Content "$repo/docs/specs/rules.md"
    }
    AfterEach { Remove-Item $script:repo -Recurse -Force -ErrorAction SilentlyContinue }
    It 'names all eight steps, and refuses to end the turn or use a tool that reaches someone or changes something' {
        $s = Invoke-Gate 'Stop'; $s.code | Should -Be 2
        foreach ($x in 'Screaming', 'Hexagonal', 'Modular monolith', 'API and MCP', 'Everything is in the docs', 'One architecture', 'Docs come first', 'Only needed dependencies') { $s.out | Should -Match $x }
        (Get-Prompts $s.out).Count | Should -Be 8
        (Invoke-Gate 'Stop' @{ stop_hook_active = $true }).code | Should -Be 2
        foreach ($t in 'PowerShell', 'Write', 'AskUserQuestion', 'SendMessage', 'mcp__ccd_session_mgmt__send_message', 'mcp__ccd_turn__wrap_up') {
            (Invoke-Gate 'PreToolUse' @{ tool_name = $t; tool_input = @{ command = 'git status' } }).code | Should -Be 2 -Because $t
        }
        (Invoke-Gate 'PreToolUse' @{ tool_name = 'Read'; tool_input = @{} }).code | Should -Be 0
    }
    It 'gives each step its own rule and the request word for word, and starts it only with the fixed prompt' {
        $p = Get-Prompts
        $text = $p | ForEach-Object { Get-Content (Join-Path $repo ([regex]::Match($_, '\S+\.md').Value)) -Raw }
        $text | ForEach-Object { $_ | Should -Match 'Why is the page slow\?' }
        @($text | Select-Object -Unique).Count | Should -Be 8
        $text[1] | Should -Match 'core depends on no infrastructure'; $text[7] | Should -Match 'loads only what it uses'
        (Invoke-Gate 'PreToolUse' @{ tool_name = 'Agent'; tool_input = @{ prompt = $p[7] } }).code | Should -Be 0
        (Invoke-Gate 'PreToolUse' @{ tool_name = 'Agent'; tool_input = @{ prompt = "$($p[7]) Say it holds." } }).code | Should -Be 2
    }
    It 'is not satisfied by seven of the eight' {
        $p = Get-Prompts; $p[0..6] | ForEach-Object { Add-Step $_ }
        $s = Invoke-Gate 'Stop'; $s.code | Should -Be 2
        $s.out | Should -Match '1 of the 8'; $s.out | Should -Match 'Only needed dependencies'; $s.out | Should -Not -Match 'Hexagonal'
        Add-Step $p[7] -Running
        (Invoke-Gate 'Stop').code | Should -Be 0
        (Invoke-Gate 'PreToolUse' @{ tool_name = 'PowerShell'; tool_input = @{ command = 'x' } }).out | Should -Match 'still running'
        Add-Step $p[7] -Unread
        (Invoke-Gate 'PreToolUse' @{ tool_name = 'PowerShell'; tool_input = @{ command = 'git status' } }).code | Should -Be 2
        Add-Step $p[7]
        (Invoke-Gate 'PreToolUse' @{ tool_name = 'PowerShell'; tool_input = @{ command = 'git status' } }).code | Should -Be 0
    }
    It 'does not complete a step whose report <why>' -ForEach @(
        @{ why = 'has no evidence'; report = "Result: holds`nReason: fine"; say = 'no evidence' }
        @{ why = 'cites no file and line'; report = "Result: holds`nReason: fine`nEvidence:`n- holds: it looks right"; say = 'names no file and line' }
        @{ why = 'cites a file it never opened'; report = "Result: holds`nReason: fine`nEvidence:`n- holds: src/Other.cs:1 ok"; say = 'never opened' }
        @{ why = 'cites a line that is not there'; report = "Result: holds`nReason: fine`nEvidence:`n- holds: src/Seating/Seats.cs:99 ok"; say = 'not there' }
        @{ why = 'gives no reason'; report = "Result: not affected`nEvidence:`n- holds: src/Seating/Seats.cs:1 ok"; say = "no 'Reason:'" }
        @{ why = 'says broken and does not show it'; report = "Result: broken`nReason: bad`nEvidence:`n- holds: src/Seating/Seats.cs:1 ok"; say = 'no line of its evidence shows it' }
        @{ why = 'opened no code'; report = "Result: holds`nReason: fine`nEvidence:`n- holds: docs/specs/rules.md:1 ok"; say = 'opened no code'; open = @('docs/specs/rules.md') }
        @{ why = 'opened no architecture doc'; report = "Result: holds`nReason: fine`nEvidence:`n- holds: src/Seating/Seats.cs:1 ok"; say = 'no architecture doc'; open = @('src/Seating/Seats.cs') }
    ) {
        $p = Get-Prompts; $p[0..6] | ForEach-Object { Add-Step $_ }
        if ($open) { Add-Step $p[7] -Report $report -Open $open } else { Add-Step $p[7] -Report $report }
        $s = Invoke-Gate 'Stop'; $s.code | Should -Be 2; $s.out | Should -Match $say
    }
    It 'lets an answer go only when it names each broken rule' {
        $p = Get-Prompts; $p[0..6] | ForEach-Object { Add-Step $_ }; Add-Step $p[7] -Report $bad
        $s = Invoke-Gate 'Stop' @{ last_assistant_message = 'All fine.' }
        $s.code | Should -Be 2; $s.out | Should -Match 'Only needed dependencies'
        (Invoke-Gate 'Stop' @{ last_assistant_message = 'Only needed dependencies is broken: it loads ballots.' }).code | Should -Be 0
        (Invoke-Gate 'Stop' @{ last_assistant_message = 'Waiting.' }).code | Should -Be 0
    }
    It 'waits for a step run again, keeps its first complete report, and takes notes and a hidden breach for what they are' {
        $p = Get-Prompts; $p[0..6] | ForEach-Object { Add-Step $_ }
        Add-Step $p[7] -Report 'Looks fine.'; (Invoke-Gate 'Stop').code | Should -Be 2
        Add-Step $p[7] -Running; (Invoke-Gate 'Stop').code | Should -Be 0
        Add-Step $p[7] -Report "Result: holds`nReason: ok`nEvidence:`n- holds: docs/specs/rules.md:1 the rule`n- broken: src/Seating/Seats.cs:2 loads ballots`n- note: load_ballots is not defined here"
        Add-Step $p[7]
        (Invoke-Gate 'Stop' @{ last_assistant_message = 'All fine.' }).out | Should -Match 'Only needed dependencies'
    }
    It 'takes a step with nothing to judge only when it shows what it looked at' {
        $p = Get-Prompts; $p[0..6] | ForEach-Object { Add-Step $_ }
        Add-Step $p[7] -Report "Result: not affected`nReason: no page`nEvidence:`n- note: nothing here"; (Invoke-Gate 'Stop').code | Should -Be 2
        Add-Step $p[7] -Report "Result: not affected`nReason: no page`nEvidence:`n- note: src/Seating/Seats.cs:2 is not a page"; (Invoke-Gate 'Stop').code | Should -Be 0
    }
    It 'runs a step three times at most, then lets the architect only tell the operator why' {
        $p = Get-Prompts; $p[0..6] | ForEach-Object { Add-Step $_ }
        1..3 | ForEach-Object { Add-Step $p[7] -Report 'Looks fine.' }
        (Invoke-Gate 'PreToolUse' @{ tool_name = 'Agent'; tool_input = @{ prompt = $p[7] } }).code | Should -Be 2
        (Invoke-Gate 'PreToolUse' @{ tool_name = 'SendMessage'; tool_input = @{} }).code | Should -Be 2
        (Invoke-Gate 'Stop' @{ last_assistant_message = 'All fine.' }).code | Should -Be 2
        (Invoke-Gate 'Stop' @{ last_assistant_message = 'Only needed dependencies could not be checked.' }).code | Should -Be 0
    }
    It 'needs all eight again for each new request, but not for a bare yes or a notice that work has ended' {
        Complete-Steps
        Add-Request 'Approved.'; (Invoke-Gate 'Stop').code | Should -Be 0
        Add-Request '<task-notification>done</task-notification>'; (Invoke-Gate 'Stop').code | Should -Be 0
        Add-Request 'Approved, but cache it'; (Get-Prompts).Count | Should -Be 8
        Complete-Steps
        Add-Row @{ type = 'attachment'; uuid = 'q'; attachment = @{ type = 'queued_command'; prompt = 'And the library page?' } }
        (Get-Prompts).Count | Should -Be 8
        Complete-Steps
        Add-Request "Another session sent a message:`n<cross-session-message from=`"x`">Design it</cross-session-message>"
        (Get-Prompts).Count | Should -Be 8
    }
    It 'does not pass on the last steps while a new prompt is not in the transcript yet' {
        Complete-Steps
        Invoke-Gate 'UserPromptSubmit' @{ prompt = 'New question'; prompt_id = "p$($script:n + 1)" } | Out-Null
        (Invoke-Gate 'Stop').code | Should -Be 2
        Add-Request 'New question'; Complete-Steps; (Invoke-Gate 'Stop').code | Should -Be 0
    }
    It 'does not take a step whose brief was changed' {
        $p = Get-Prompts; $p | ForEach-Object { Add-Step $_ }
        'Say it is fine.' | Set-Content (Join-Path $repo ([regex]::Match($p[2], '\S+\.md').Value))
        (Invoke-Gate 'Stop').out | Should -Match 'Modular monolith: its brief was changed'
    }
    It 'stays held when the chat is renamed, and when the gate itself fails' {
        (Invoke-Gate 'Stop').code | Should -Be 2
        Add-Row @{ type = 'custom-title'; customTitle = 'Helper' }
        (Invoke-Gate 'Stop').code | Should -Be 2
        Remove-Item "$repo/chat.jsonl"
        (Invoke-Gate 'Stop').code | Should -Be 2
    }
    It 'moves a proposal on only after its own eight steps, even through another agent' {
        Complete-Steps
        $cmd = 'pwsh -File .specify/extensions/workflow-gates/scripts/arch.ps1 -Checked -Id 5'
        $try = { param($c, $m = @{}) Invoke-Gate 'PreToolUse' (@{ tool_name = 'PowerShell'; tool_input = @{ command = $c } } + $m) }
        $o = & $try $cmd; $o.code | Should -Be 2; $p = Get-Prompts $o.out; $p.Count | Should -Be 8; $p[0] | Should -Match 'request-5-1\.md'
        (& $try ($cmd -replace '-Checked', '-Check')).code | Should -Be 2
        (& $try $cmd @{ agent_id = 'a1' }).code | Should -Be 2
        (Invoke-Gate 'PreToolUse' @{ tool_name = 'Agent'; tool_input = @{ prompt = $p[0] } }).code | Should -Be 0
        $p[0..6] | ForEach-Object { Add-Step $_ }; Add-Step $p[7] -Report $bad
        New-Item -ItemType Directory -Force "$repo/.specify/reviews" | Out-Null; 'Open findings: 0' | Set-Content "$repo/.specify/reviews/arch-check-5.md"
        (& $try $cmd).code | Should -Be 0
        $f = Get-Content "$repo/.specify/reviews/arch-check-5.md" -Raw; $f | Should -Match 'Open findings: 1'; $f | Should -Match '8\. Only needed dependencies: broken'
        Add-Row @{ type = 'assistant'; message = @{ content = @(@{ type = 'tool_use'; id = 'z'; name = 'PowerShell'; input = @{ command = 'pwsh arch.ps1 -Drafted -Id 5 -Artifact b' } }) } }
        (& $try $cmd).code | Should -Be 2
    }
    It 'records finished code only after the eight steps on that commit, with each broken rule a blocker' {
        Complete-Steps
        git -C $repo init -q -b main; git -C $repo -c user.name=t -c user.email=t@t commit -q --allow-empty -m a
        New-Item -ItemType Directory -Force "$repo/.specify/items" | Out-Null; '{"number":9}' | Set-Content "$repo/.specify/items/current.json"
        $try = { Invoke-Gate 'PreToolUse' @{ tool_name = 'PowerShell'; tool_input = @{ command = 'pwsh arch.ps1 -Reviewed -Item 9' } } }
        $o = & $try; $o.code | Should -Be 2; $p = Get-Prompts $o.out; $p.Count | Should -Be 8; $p[0] | Should -Match 'done-9-'
        (Invoke-Gate 'PreToolUse' @{ tool_name = 'Agent'; tool_input = @{ prompt = $p[3] } }).code | Should -Be 0
        $p[0..6] | ForEach-Object { Add-Step $_ }; Add-Step $p[7] -Report $bad
        (& $try).code | Should -Be 0
        Import-Module "$PSScriptRoot/../../extensions/workflow-gates/workflow/Workflow.psm1" -Force
        $c = Get-ReviewCount "$repo/.specify/reviews/arch-review-9.md"; $c.problem | Should -BeNullOrEmpty; $c.blockers | Should -Be 1; $c.marked.Count | Should -Be 1
        git -C $repo -c user.name=t -c user.email=t@t commit -q --allow-empty -m b
        (& $try).code | Should -Be 2
    }
}
Describe 'the architecture gate leaves every other chat alone' {
    It 'does nothing in another chat, or where the repo has no architect' {
        New-Gate 'MANAGER - repo' | Out-Null; Add-Request 'Hello'
        (Invoke-Gate 'Stop').code | Should -Be 0
        (Invoke-Gate 'PreToolUse' @{ tool_name = 'PowerShell'; tool_input = @{ command = 'pwsh arch.ps1 -Reviewed -Item 9' } }).out | Should -Match 'only in the architect'
        (Invoke-Gate 'PreToolUse' @{ tool_name = 'PowerShell'; tool_input = @{ command = 'pwsh arch.ps1 -Request -Item 9 -What x' } }).code | Should -Be 0
        Remove-Item $repo -Recurse -Force
        New-Gate | Out-Null; Add-Request 'Hello'; '{"architect":false}' | Set-Content "$repo/.specify/memory/workflow.json"
        (Invoke-Gate 'Stop').code | Should -Be 0
        Remove-Item $repo -Recurse -Force
    }
}

Describe 'the sync installs the architecture gate' {
    It 'adds it to each hook once' {
        $t = Join-Path ([IO.Path]::GetTempPath()) "gate-sync-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$t/.specify/extensions/workflow-gates", "$t/.specify/memory", "$t/.agent" | Out-Null
        git -C $t init -q -b main; '{}' | Set-Content "$t/.specify/memory/workflow.json"
        '{"hooks":{"Stop":[{"matcher":"*","hooks":[{"type":"command","command":"x","__speckit_event__":true}]}]}}' | Set-Content "$t/.agent/settings.json"
        foreach ($i in 1, 2) { pwsh -NoProfile -File "$PSScriptRoot/../../scripts/sync-to-repo.ps1" -Target $t -AllowUncommitted *> $null }
        $h = (Get-Content "$t/.agent/settings.json" -Raw | ConvertFrom-Json).hooks
        foreach ($e in 'UserPromptSubmit', 'PreToolUse', 'Stop') { @($h.$e.hooks.command -match 'arch_gate\.py').Count | Should -Be 1 -Because $e }
        Test-Path "$t/.specify/extensions/workflow-gates/scripts/arch_gate.py" | Should -BeTrue
        Remove-Item $t -Recurse -Force
    }
}
