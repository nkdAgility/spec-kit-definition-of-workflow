# Upgrade test: installs our pieces on a pinned Spec Kit in a clean probe project and checks the wiring.
# Usage: pwsh tests/upgrade/run.ps1 [-SpecKit <tag>|latest] [-Integration codex|claude]
# The pinned version is in tests/upgrade/speckit-version.txt; wkr.md names the same version (a unit test checks they agree).
param([string]$SpecKit = (Get-Content (Join-Path $PSScriptRoot 'speckit-version.txt')).Trim(), [string]$Integration = 'codex')
$ErrorActionPreference = 'Stop'
if ($SpecKit -eq 'latest') { $SpecKit = (gh api repos/github/spec-kit/releases/latest --jq .tag_name).Trim() }
"Spec Kit $SpecKit, integration $Integration"
$env:PYTHONIOENCODING = 'utf-8'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$sk = "git+https://github.com/github/spec-kit.git@$SpecKit"
$work = Join-Path ([IO.Path]::GetTempPath()) "nkda-upgrade-$([guid]::NewGuid().ToString('N').Substring(0,8))"
New-Item -ItemType Directory $work | Out-Null
$failures = [Collections.Generic.List[string]]::new()
function Spec { $out = uvx --from $sk specify @args 2>&1; $script:code = $LASTEXITCODE; $script:lastOut = $out; $out }
# A failed check shows the output of the last specify command, so a CI failure says why.
function Check([string]$name, [bool]$ok) { if ($ok) { "PASS $name" } else { "FAIL $name"; if ($script:lastOut) { $script:lastOut | Select-Object -Last 30 | ForEach-Object { "    $_" } }; $failures.Add($name) } }

Push-Location $work
try {
    git init -q
    Spec init --here --integration $Integration --script ps --offline --force --ignore-agent-tools | Out-Null; Check 'init' ($code -eq 0)
    Spec workflow add bugfix | Out-Null; Check 'add stock bugfix' ($code -eq 0)
    Spec workflow add assess | Out-Null; Check 'add stock assess' ($code -eq 0)
    # The stock workflows call commands from their own extensions (speckit.bug.*, speckit.assess.*): install them too.
    foreach ($e in 'bug', 'assess') { Spec extension add $e | Out-Null; Check "stock extension $e" ($code -eq 0) }
    foreach ($e in 'agent-evidence', 'workflow-gates') { Spec extension add (Join-Path $repo "extensions/$e") --dev | Out-Null; Check "extension $e" ($code -eq 0) }
    Spec preset add --dev (Join-Path $repo 'presets/definition-of-done') | Out-Null; Check 'preset definition-of-done' ($code -eq 0)

    # 1. Each overlay resolves against the stock workflow (a missing anchor fails here).
    $expect = @{
        speckit = 'nkda-intake','nkda-specify-setup','specify','nkda-specify-output','nkda-challenge','nkda-challenge-clean','nkda-plan-setup','plan','nkda-plan-output','nkda-define-e2e-scenarios','nkda-spec-to-item','nkdatype','nkda-full-bar','nkda-api-story','nkda-mcp-story','nkda-personas','nkda-refactor-assessment','nkda-specified','review-plan','nkda-spec-agreed','nkda-ready','nkda-tasks-setup','tasks','nkda-tasks-output','nkda-analyze','nkda-analyze-clean','nkda-implement-setup','implement','nkda-implement-changed','nkda-build','nkda-done-checks','nkda-build-failed','nkda-implement-fix','nkda-done','nkda-docs-check','nkda-blind-review-brief','nkda-blind-review','nkda-blind-review-clean','nkda-output-confidence','nkda-output-done','nkda-e2e-proof','nkda-open-pr','nkda-merge-queue'
        bugfix  = 'nkda-intake','assess','nkda-bug-to-item','nkda-define-e2e-scenarios','nkda-auto-approve','nkda-specified','review-assessment','nkda-spec-agreed','nkda-ready','fix','test','nkda-docs-check','nkda-blind-review-brief','nkda-blind-review','nkda-blind-review-clean','nkda-output-confidence','nkda-output-done','nkda-e2e-proof','nkda-open-pr','nkda-merge-queue'
        assess  = 'nkda-intake','intake','research','define','shape','nkda-challenge','nkda-challenge-clean','decide','review-verdict'
    }
    foreach ($wf in $expect.Keys) {
        Spec workflow overlay add (Join-Path $repo "workflows\overlays/workflow-gates-$wf.yml") | Out-Null; Check "overlay $wf added" ($code -eq 0)
        $steps = Spec workflow resolve $wf | Select-String '^\s+• ([a-z0-9-]+): ' | ForEach-Object { $_.Matches[0].Groups[1].Value }
        Check "overlay $wf resolves in order" ($code -eq 0 -and (($steps -join ',') -eq ($expect[$wf] -join ',')))
        if (($steps -join ',') -ne ($expect[$wf] -join ',')) { "    expected: $($expect[$wf] -join ',')"; "    resolved: $($steps -join ',')" }
    }

    Spec workflow add (Join-Path $repo 'workflows/refine/workflow.yml') | Out-Null; Check 'refine workflow installs' ($code -eq 0)
    $steps = Spec workflow resolve refine-item | Select-String '^\s+• ([a-z0-9-]+): ' | ForEach-Object { $_.Matches[0].Groups[1].Value }
    Check 'refine workflow resolves' (($steps -join ',') -eq 'intake,refining,refine,approve-wp,refined')
    Spec workflow add (Join-Path $repo 'workflows/adopt/workflow.yml') | Out-Null; Check 'adopt workflow installs' ($code -eq 0)
    $steps = Spec workflow resolve adopt-workflow-gates | Select-String '^\s+• ([a-z0-9-]+): ' | ForEach-Object { $_.Matches[0].Groups[1].Value }
    Check 'adopt workflow resolves' (($steps -join ',') -eq 'board,docs-plan,approve-docs,docs-apply,reconcile-plan,approve-reconcile,reconcile-apply,carry-over,check')

    # 2. The preset wraps the stock prompts rather than replacing them.
    $composed = Get-Content .specify/presets/definition-of-done/.composed/speckit.specify.md -Raw
    Check 'preset wraps specify (stock text kept, Agreed gate added)' ($composed -match 'Agreed gate' -and $composed.Length -gt 2000)

    # 3. A non-zero shell exit fails its step and stops the run.
    @"
schema_version: "1.0"
workflow: { id: probe-exit, name: probe, version: "0.0.1", author: nkda, description: probe }
steps:
  - { id: fail, type: shell, run: "exit 3" }
  - { id: after, type: shell, run: "echo x > after.txt" }
"@ | Set-Content probe-exit.yml
    Spec workflow run probe-exit.yml | Out-Null
    Check 'failing shell step stops the run' ($code -ne 0 -and -not (Test-Path after.txt))

    # 3b. A hung agent step is stopped by its time limit, and the run stops.
    if ($IsWindows) {
        "@echo off`r`nping -n 20 127.0.0.1 > nul" | Set-Content hang-agent.cmd -Encoding ascii
        $env:SPECKIT_INTEGRATION_CODEX_EXECUTABLE = (Join-Path $work 'hang-agent.cmd')
    } else {
        [IO.File]::WriteAllText((Join-Path $work 'hang-agent'), "#!/bin/sh`nsleep 20`n"); chmod +x (Join-Path $work 'hang-agent')
        $env:SPECKIT_INTEGRATION_CODEX_EXECUTABLE = (Join-Path $work 'hang-agent')
    }
    @"
schema_version: "1.0"
workflow: { id: probe-hang, name: probe, version: "0.0.1", author: nkda, description: probe }
steps:
  - { id: stuck, type: prompt, integration: "codex", timeout: 3, prompt: "anything" }
  - { id: after, type: shell, run: "echo x > after-hang.txt" }
"@ | Set-Content probe-hang.yml
    $out = Spec workflow run probe-hang.yml
    Remove-Item env:SPECKIT_INTEGRATION_CODEX_EXECUTABLE
    Check 'a hung agent step times out and stops the run' ($code -ne 0 -and ($out -match 'timed out') -and -not (Test-Path after-hang.txt))

    # 4. The guard blocks (exit 2) through the real dispatcher, and lets normal work through.
    $py = (Get-Command python3, python -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    function Guard($json) { $json | & $py .specify/events.py speckit.workflow-gates.guard pre_tool_use 30 2>$null | Out-Null; $LASTEXITCODE }
    Check 'guard wired into the harness hooks' ([bool](Get-ChildItem -Recurse -Force -File -Include *.toml, *.json | Select-String 'workflow-gates.guard' -List))
    Check 'guard blocks push to main' ((Guard '{"tool_name":"Bash","tool_input":{"command":"git push origin main"}}') -eq 2)
    Check 'guard blocks run-state edit' ((Guard '{"tool_name":"Edit","tool_input":{"file_path":".specify/workflows/runs/x/state.json"}}') -eq 2)
    Check 'guard blocks unreadable input' ((Guard 'not json') -eq 2)
    Check 'guard allows push to a branch' ((Guard '{"tool_name":"Bash","tool_input":{"command":"git push origin feature-x"}}') -eq 0)
    Check 'guard blocks a hand edit of board state' ((Guard '{"tool_name":"Bash","tool_input":{"command":"gh issue edit 1 --add-label state:Building"}}') -eq 2)
    Check 'guard allows a normal edit' ((Guard '{"tool_name":"Edit","tool_input":{"file_path":"src/a.cs"}}') -eq 0)
}
finally {
    Pop-Location
    # The unit tests run in build.ps1 -Stage Test, which keeps them off GitHub and off this repo; not here.

    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }

if ($failures.Count) { "`n$($failures.Count) failed on Spec Kit $SpecKit"; exit 1 }
"`nAll checks passed on Spec Kit $SpecKit"
exit 0
