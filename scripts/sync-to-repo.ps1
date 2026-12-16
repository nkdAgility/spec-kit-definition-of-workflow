# Copies the shared extensions into a target repo and regenerates the agent skills Spec Kit made from their
# commands (creating any that are missing), then reports any shared file that still differs. Commits nothing.
# If the target's branch has a pull request ready for review, it is marked draft first: the sync changes it.
#   pwsh scripts/sync-to-repo.ps1 -Target <path to the repo>
param([Parameter(Mandatory)][string]$Target, [switch]$AllowUncommitted)
$ErrorActionPreference = 'Stop'
$src = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Import-Module (Join-Path $src 'extensions/workflow-gates/workflow/Workflow.psm1') -Force
$Target = (Resolve-Path $Target).Path
if (-not (Test-Path (Join-Path $Target '.specify/extensions'))) { Write-Error "$Target has no .specify/extensions: Spec Kit is not set up there."; exit 1 }
# The sync records the nkda-speckit commit it copies, so the shared files must be committed first.
if (-not $AllowUncommitted -and (git -C $src status --porcelain -- extensions workflows)) { Write-Error "nkda-speckit has uncommitted changes to extensions/ or workflows/: commit them first, so the sync records the commit it copies; nothing was synced."; exit 1 }
# The 2026-12-16 rename (engineering-checks -> workflow-gates, common -> agent-evidence, nkda-adopt -> adopt-workflow-gates,
# nkda-refine -> refine-item, wkr -> worker, ask-operator -> ask-approver, chat-name -> name-session). A repo whose own
# files still name the old ids would break on this sync, and those files are its manager's to change. So the sync refuses,
# and lists them, until the repo's manager has moved them to the new names.
$oldIds = 'extensions/engineering-checks|extensions/common/|speckit\.engineering-checks\.|speckit\.common\.|nkda-adopt|nkda-refine'
$ownFiles = @('.specify/memory/workflow.json', '.specify/memory/done-checks.json', 'CLAUDE.md', 'AGENTS.md', '.claude/settings.json') | ForEach-Object { Join-Path $Target $_ } | Where-Object { Test-Path $_ }
$stale = @($ownFiles | Select-String -Pattern $oldIds | ForEach-Object { "$($_.Path.Substring($Target.Length + 1)):$($_.LineNumber)" })
if ($stale.Count) { Write-Error "$Target still names the pre-rename ids in its own files; its manager changes them first (new names in README.md). Nothing was synced:`n  $($stale -join "`n  ")"; exit 1 }
# -AllowUncommitted (tests only) copies the working tree and records no sharedCommit.
$commit = if ($AllowUncommitted) { $null } else { (git -C $src rev-parse HEAD).Trim() }

# Draft until ready: the target's pull request is marked draft before anything in it changes.
Push-Location $Target
try {
    if ((git remote -v 2>$null) -match 'github\.com') {
    # gh 2.106 writes a hint to stderr after `gh pr view` on an open pull request: only stdout is JSON.
    $all = gh pr view --json number,isDraft,state 2>&1
    $out = ($all | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }) -join "`n"
    if ($LASTEXITCODE -ne 0) { $out = ($all | ForEach-Object { "$_" }) -join ' ' }
    if ($LASTEXITCODE -eq 0) {
        $pr = "$out" | ConvertFrom-Json
        if ($pr.state -eq 'OPEN' -and -not $pr.isDraft) {
            gh pr ready $pr.number --undo | Out-Null
            if ($LASTEXITCODE -ne 0) { Write-Error "PR #$($pr.number) is ready for review and could not be marked draft; nothing was synced."; exit 1 }
            "PR #$($pr.number) marked draft before the sync"
        }
    } elseif ("$out" -notmatch '(?i)no (open )?pull requests? found|no git remotes|none of the git remotes|not a git repository') {
        Write-Error "could not check the target branch's pull request ($out); nothing was synced."; exit 1
    }
    }  # no GitHub remote: no pull request to mark draft, so gh is not asked (it fails when not signed in)
} finally { Pop-Location }

Copy-Item (Join-Path $src 'extensions/*') (Join-Path $Target '.specify/extensions') -Recurse -Force
# A file removed or renamed upstream is removed here too (#93), in the folders nkda-speckit owns (commands, scripts,
# workflow), so the repo never runs a script or rule that no longer exists. Each removal is printed.
foreach ($e in Get-ChildItem (Join-Path $src 'extensions') -Directory) {
    foreach ($sub in 'commands', 'scripts', 'workflow') {
        $there = Join-Path $Target ".specify/extensions/$($e.Name)/$sub"
        if (-not (Test-Path $there)) { continue }
        foreach ($x in Get-ChildItem $there -Recurse -File) {
            $rel = $x.FullName.Substring($there.Length + 1)
            if (-not (Test-Path (Join-Path (Join-Path $e.FullName $sub) $rel))) { Remove-Item $x.FullName -Force; "removed $($x.FullName.Substring($Target.Length + 1)) (gone from nkda-speckit)" }
        }
    }
    # The skill of a command that no longer exists.
    $cmds = @(Get-ChildItem (Join-Path $e.FullName 'commands') -Filter *.md -ErrorAction SilentlyContinue | ForEach-Object { "speckit-$($e.Name)-$($_.BaseName)" })
    foreach ($sk in Get-ChildItem $Target -Directory -Force -Filter '.*' -ErrorAction SilentlyContinue | ForEach-Object { Get-ChildItem (Join-Path $_.FullName 'skills') -Directory -Filter "speckit-$($e.Name)-*" -ErrorAction SilentlyContinue }) {
        if ($sk.Name -notin $cmds) { Remove-Item $sk.FullName -Recurse -Force; "removed $($sk.FullName.Substring($Target.Length + 1)) (its command is gone)" }
    }
}
foreach ($e in Get-ChildItem (Join-Path $src 'extensions') -Directory) {
    # The skills folders that hold this extension's skills: the extension's own .specify-dev/agent-commands/<agent>/
    # and each agent's skills folder (a dot folder at the repo root).
    $folders = @(Get-ChildItem (Join-Path $Target ".specify/extensions/$($e.Name)/.specify-dev/agent-commands") -Directory -ErrorAction SilentlyContinue | ForEach-Object FullName) +
        @(Get-ChildItem $Target -Directory -Force -Filter '.*' -ErrorAction SilentlyContinue | ForEach-Object { Resolve-SkillsFolder (Join-Path $_.FullName 'skills') } | Where-Object { Test-Path $_ })
    $folders = @($folders | Where-Object { Get-ChildItem $_ -Directory -Filter "speckit-$($e.Name)-*" -ErrorAction SilentlyContinue })
    # A skill written as a link whose target does not resolve (a relative link made for .claude/skills/<name>/, where
    # .claude/skills is itself a link elsewhere) is removed, so it is written below as a real file.
    foreach ($dir in $folders) {
        foreach ($l in Get-ChildItem $dir -Recurse -Force -Filter SKILL.md -ErrorAction SilentlyContinue | Where-Object { $_.LinkType -and $_.Directory.Name -like "speckit-$($e.Name)-*" }) {
            $t = "$(@($l.Target)[0])"; $abs = if ([IO.Path]::IsPathRooted($t)) { $t } else { [IO.Path]::GetFullPath((Join-Path $l.DirectoryName $t)) }
            if (-not [IO.File]::Exists($abs)) { Remove-Item $l.FullName -Force; "replaced the broken link $($l.FullName.Substring($Target.Length + 1))" }
        }
    }
    foreach ($c in Get-ChildItem (Join-Path $e.FullName 'commands') -Filter *.md -ErrorAction SilentlyContinue) {
        $n = "speckit-$($e.Name)-$($c.BaseName)"; $text = Get-SkillText $e.Name $c.FullName
        foreach ($p in Get-SkillCopies $Target $e.Name $n) { [IO.File]::WriteAllText($p, $text) }
        foreach ($dir in $folders) {
            $p = Join-Path $dir "$n/SKILL.md"
            if (-not (Test-Path $p)) { New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null; [IO.File]::WriteAllText($p, $text); "created $($p.Substring($Target.Length + 1))" }
        }
    }
}
# Extension events (extension.yml "events:") are hooks in the agent's settings; add any that are missing, written the
# way Spec Kit writes them, so a new event reaches the repo without a reinstall.
$native = @{ pre_tool_use = 'PreToolUse'; post_tool_use = 'PostToolUse'; session_start = 'SessionStart'; session_end = 'SessionEnd'; user_prompt_submit = 'UserPromptSubmit'; stop = 'Stop' }
$settingsPath = Get-ChildItem $Target -Directory -Force -Filter '.*' -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'settings.json' } | Where-Object { (Test-Path $_) -and ((Get-Content $_ -Raw) -match '__speckit_event__') } | Select-Object -First 1
if ($settingsPath) {
    # The hooks start with python3: without it the hook fails with a code other than 2 and the guard silently does not run
    # (github/spec-kit issue 5619, #181).
    if (-not (Get-Command python3 -ErrorAction SilentlyContinue)) { Write-Warning "python3 is not on PATH here: the guard hook will not run in $Target until it is." }
    $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json -AsHashtable
    if (-not $settings.ContainsKey('hooks')) { $settings.hooks = @{} }
    $changed = $false
    foreach ($e in Get-ChildItem (Join-Path $src 'extensions') -Directory) {
        $yml = (Get-Content (Join-Path $e.FullName 'extension.yml') -Raw) -replace "`r`n", "`n"
        $block = [regex]::Match($yml, '(?ms)^events:\n(.*?)(?=^\S|\z)').Groups[1].Value
        foreach ($m in [regex]::Matches($block, '(?m)^  (?<ev>\w+):\n    command: (?<cmd>\S+)\n    timeout: (?<t>\d+)')) {
            $ev = $native[$m.Groups['ev'].Value]; if (-not $ev) { continue }
            $cmd = "python3 `"`${CLAUDE_PROJECT_DIR}/.specify/events.py`" $($m.Groups['cmd'].Value) $($m.Groups['ev'].Value) $($m.Groups['t'].Value)"
            $list = @($settings.hooks[$ev])
            if ($list | Where-Object { $_.hooks | Where-Object { $_.command -eq $cmd } }) { continue }
            $settings.hooks[$ev] = @(@($list | Where-Object { $_ }) + @(@{ matcher = '*'; hooks = @(@{ type = 'command'; command = $cmd; timeout = [int]$m.Groups['t'].Value + 5; __speckit_event__ = $true }) }))
            $changed = $true; "added the $($m.Groups['ev'].Value) event for $($m.Groups['cmd'].Value)"
        }
    }
    # Each tool hook runs only on the tools it inspects, not on every read and search (#181): the guard on shell, edit and
    # MCP calls (an archive among them), auto-advance on shell and edit calls. Spec Kit writes '*'; a reinstall puts it back.
    $matchers = @{ 'speckit.workflow-gates.guard' = 'Bash|PowerShell|Write|Edit|MultiEdit|NotebookEdit|mcp__.*'; 'speckit.workflow-gates.auto-advance' = 'Bash|PowerShell|Write|Edit|MultiEdit|NotebookEdit' }
    foreach ($ev in 'PreToolUse', 'PostToolUse') {
        foreach ($entry in @($settings.hooks[$ev] | Where-Object { $_ })) {
            foreach ($k in $matchers.Keys) {
                if (@($entry.hooks | Where-Object { "$($_.command)" -match [regex]::Escape($k) }).Count -and $entry.matcher -ne $matchers[$k]) { $entry.matcher = $matchers[$k]; $changed = $true; "$ev $k runs on: $($matchers[$k])" }
            }
        }
    }
    if ($changed) { $settings | ConvertTo-Json -Depth 10 | Set-Content $settingsPath -Encoding utf8 }
}

# Shared workflows and overlays: each one is installed or replaced by its shared copy, so a change to a workflow step
# reaches the repo without a reinstall. Workflows go first, so an overlay finds the workflow it extends. A workflow goes to .specify/workflows/<its id>/, an
# overlay to .specify/workflows/overlays/<the workflow it extends>/.
$wfRoot = Join-Path $Target '.specify/workflows'
foreach ($w in Get-ChildItem (Join-Path $src 'workflows') -Recurse -Filter *.yml -ErrorAction SilentlyContinue | Sort-Object { $_.Directory.Name -eq 'overlays' }) {
    $yml = Get-Content $w.FullName -Raw
    $dest = if ($w.Directory.Name -eq 'overlays') {
        $ext = [regex]::Match($yml, '(?m)^extends:\s*"?([\w-]+)"?').Groups[1].Value
        if ($ext) { Join-Path $wfRoot "overlays/$ext/$($w.Name)" }
    } else {
        $id = [regex]::Match($yml, '(?m)^\s+id:\s*"?([\w-]+)"?').Groups[1].Value
        if ($id) { Join-Path $wfRoot "$id/workflow.yml" }
    }
    if (-not $dest) { continue }
    if (Test-Path $dest) { if ((Get-Content $dest -Raw) -ne $yml) { [IO.File]::WriteAllText($dest, $yml); "updated $($dest.Substring($Target.Length + 1))" }; continue }
    # A shared workflow the repo lacks is installed (the workers' rules name it). An overlay is installed only when the
    # workflow it extends is there, so a repo never gets an overlay for a workflow it does not run.
    if ($w.Directory.Name -eq 'overlays' -and -not (Test-Path (Join-Path $wfRoot "$ext/workflow.yml"))) { continue }
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    [IO.File]::WriteAllText($dest, $yml); "installed $($dest.Substring($Target.Length + 1))"
}

# sharedCommit: the commit this sync copied. pr-ready checks the shared copies against it, not the live checkout,
# so work in progress in nkda-speckit never blocks an item.
$cfgPath = Join-Path $Target '.specify/memory/workflow.json'
if ($commit -and (Test-Path $cfgPath)) {
    $cfgText = [IO.File]::ReadAllText($cfgPath)
    $new = if ($cfgText -match '"sharedCommit"\s*:\s*"[^"]*"') { $cfgText -replace '"sharedCommit"\s*:\s*"[^"]*"', "`"sharedCommit`": `"$commit`"" }
           else { $cfgText -replace '^\s*\{', "{`n  `"sharedCommit`": `"$commit`"," }
    if ($new -ne $cfgText) { [IO.File]::WriteAllText($cfgPath, $new) }
}

# The permission rules the workers' rules depend on: worker.md tells the worker to run merge.ps1 itself, so the harness
# must allow it (#161). Each is added to the repo's .claude/settings.json if missing; nothing else there is touched.
$allowRules = @('PowerShell(pwsh *.specify/extensions/workflow-gates/scripts/merge.ps1*)', 'PowerShell(pwsh *.specify/extensions/workflow-gates/scripts/wake.ps1*)')
$setPath = Join-Path $Target '.claude/settings.json'
$set = if (Test-Path $setPath) { Get-Content $setPath -Raw | ConvertFrom-Json } else { [pscustomobject]@{} }
if (-not $set.PSObject.Properties['permissions']) { $set | Add-Member permissions ([pscustomobject]@{}) }
if (-not $set.permissions.PSObject.Properties['allow']) { $set.permissions | Add-Member allow @() }
$missing = @($allowRules | Where-Object { $_ -notin @($set.permissions.allow) })
if ($missing) {
    $set.permissions.allow = @(@($set.permissions.allow) + $missing)
    New-Item -ItemType Directory -Force (Split-Path $setPath) | Out-Null
    [IO.File]::WriteAllText($setPath, ($set | ConvertTo-Json -Depth 20) + "`n"); "allowed in .claude/settings.json: $($missing -join ', ')"
}

# .specify/nkda-version.json: the nkda-speckit version this sync copied (GitVersion, from nkda-speckit's history) and the
# Spec Kit version nkda-speckit is pinned to, so each repo says what it runs.
if ($commit) {
    $ver = "$(dotnet-gitversion $src /showvariable SemVer 2>$null)".Trim()
    if ($LASTEXITCODE -ne 0 -or -not $ver) { Write-Error 'dotnet-gitversion failed: install it with "dotnet tool install -g GitVersion.Tool"'; exit 1 }
    $pin = (Get-Content (Join-Path $src 'tests/upgrade/speckit-version.txt')).Trim().TrimStart('v')
    $vf = Join-Path $Target '.specify/nkda-version.json'
    [IO.File]::WriteAllText($vf, ([ordered]@{ nkdaSpeckit = $ver; nkdaCommit = $commit; speckit = $pin } | ConvertTo-Json) + "`n")
    "nkda-speckit $ver, Spec Kit $pin"
}

$drift = Get-SharedDrift $src $Target
if ($drift.Count) { $drift | ForEach-Object { Write-Error "still differs: $_" -ErrorAction Continue }; exit 1 }
"shared files in step with $src$(if ($commit) { " at $($commit.Substring(0, 7))" })"
exit 0
