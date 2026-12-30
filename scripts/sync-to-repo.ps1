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
# nkda-refine -> refine-item, wkr -> worker, ask-operator -> ask-approver, chat-name -> name-session, engineering-*
# overlays -> workflow-gates-*). The sync migrates an adopting repo to the new names: it rewrites the old ids in the
# repo's settings, workflow.json, memory scripts, installed workflows and adoption scripts, then removes the old
# extension folders, skills and overlays, printing each change. The rewrite is worked out first: if an old id would
# still be left in the repo's own files (its rule files are its manager's to change), the sync fails with the list
# and changes nothing.
$renames = [ordered]@{
    'extensions/engineering-checks(?=/|\b)'                     = 'extensions/workflow-gates'
    'extensions/common/'                                        = 'extensions/agent-evidence/'
    'speckit\.engineering-checks\.'                             = 'speckit.workflow-gates.'
    'speckit\.common\.'                                         = 'speckit.agent-evidence.'
    'speckit-engineering-checks-'                               = 'speckit-workflow-gates-'
    'speckit-common-'                                           = 'speckit-agent-evidence-'
    '(speckit[.-]workflow-gates[.-])wkr\b'                      = '${1}worker'
    '(speckit[.-]workflow-gates[.-])chat-name\b'                = '${1}name-session'
    '(speckit[.-]agent-evidence[.-])ask-operator\b'             = '${1}ask-approver'
    '\bnkda-adopt\b'                                            = 'adopt-workflow-gates'
    '\bnkda-refine\b'                                           = 'refine-item'
    '\bengineering-(speckit|bugfix|assess)(?=\.yml|\b)'         = 'workflow-gates-$1'
}
$oldIds = 'extensions/engineering-checks|extensions/common/|speckit\.engineering-checks\.|speckit\.common\.|speckit-engineering-checks-|speckit-common-|speckit[.-]workflow-gates[.-](wkr|chat-name)\b|speckit[.-]agent-evidence[.-]ask-operator\b|\bnkda-adopt\b|\bnkda-refine\b'
$migrate = @(
    @(Get-ChildItem $Target -Directory -Force -Filter '.*' -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'settings.json' } | Where-Object { (Test-Path $_) -and ((Get-Content $_ -Raw) -match '__speckit_event__') })
    (Join-Path $Target '.claude/settings.json')
    (Join-Path $Target '.specify/memory/workflow.json')
    @(Get-ChildItem (Join-Path $Target '.specify/memory') -Filter *.ps1 -File -ErrorAction SilentlyContinue | ForEach-Object FullName)
    @(Get-ChildItem (Join-Path $Target '.specify/workflows') -Recurse -Filter workflow.yml -File -ErrorAction SilentlyContinue | Where-Object { $_.Directory.Name -notin 'nkda-adopt', 'nkda-refine' } | ForEach-Object FullName)
    @(Get-ChildItem (Join-Path $Target '.specify/adopt') -Filter *.ps1 -File -ErrorAction SilentlyContinue | ForEach-Object FullName)
) | Where-Object { $_ -and (Test-Path $_ -PathType Leaf) } | Sort-Object -Unique
$rewrites = [ordered]@{}
foreach ($f in $migrate) {
    $t = [IO.File]::ReadAllText($f); $n = $t
    foreach ($k in $renames.Keys) { $n = [regex]::Replace($n, $k, $renames[$k]) }
    if ($n -ne $t) { $rewrites[$f] = $n }
}
# CLAUDE.md and AGENTS.md are often links to one file (.agents/agents.md): each file is checked, and named, once.
$checkFiles = @(@($migrate) + @('.specify/memory/done-checks.json', 'CLAUDE.md', 'AGENTS.md' | ForEach-Object { Join-Path $Target $_ }) | Where-Object { Test-Path $_ -PathType Leaf } | ForEach-Object {
    $it = Get-Item $_ -Force
    if ($it.LinkType -and $it.Target) { $to = [IO.Path]::GetFullPath((Join-Path $it.DirectoryName "$(@($it.Target)[0])")); if (Test-Path $to -PathType Leaf) { $to } else { $_ } } else { $_ }
} | Sort-Object -Unique)
$stale = @(foreach ($f in $checkFiles) {
    $t = if ($rewrites.Contains($f)) { $rewrites[$f] } else { [IO.File]::ReadAllText($f) }
    $i = 0; foreach ($line in ($t -split "`n")) { $i++; if ($line -match $oldIds) { "$($f.Substring($Target.Length + 1)):$i" } }
})
if ($stale.Count) { Write-Error "$Target would still name the pre-rename ids after the migration, in files the sync does not change; its manager changes them (new names in README.md). Nothing was synced:`n  $($stale -join "`n  ")"; exit 1 }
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

# A sync leaves nothing untracked in a worker's worktree (#93): what git does not track before the sync is noted, so
# each file the sync leaves untracked is reported at the end.
$untrackedBefore = @(git -C $Target status --porcelain --untracked-files=all 2>$null | Where-Object { $_ -like '?? *' } | ForEach-Object { $_.Substring(3).Trim('"') })
# The rename migration worked out above: write the rewrites, then remove what the old names left behind.
foreach ($f in $rewrites.Keys) { [IO.File]::WriteAllText($f, $rewrites[$f]); "migrated $($f.Substring($Target.Length + 1)) to the new names" }
$leftovers = @(
    @('.specify/extensions/engineering-checks', '.specify/extensions/common', '.specify/workflows/nkda-adopt', '.specify/workflows/nkda-refine' | ForEach-Object { Join-Path $Target $_ } | Where-Object { Test-Path $_ })
    # Skills and commands Spec Kit generated from the old extensions, in each agent's dot folder.
    @(Get-ChildItem $Target -Directory -Force -Filter '.*' -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne '.git' } | ForEach-Object {
        foreach ($sub in 'skills', 'commands', 'prompts') {
            $d = Resolve-SkillsFolder (Join-Path $_.FullName $sub)
            if ($d -and (Test-Path $d)) { Get-ChildItem $d -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^speckit[.-](engineering-checks|common)[.-]' } | ForEach-Object FullName }
        }
    })
    @(Get-ChildItem (Join-Path $Target '.specify/workflows/overlays') -Recurse -File -Filter *.yml -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(engineering|common)-' } | ForEach-Object FullName)
)
foreach ($l in $leftovers) { if (Test-Path $l) { Remove-Item $l -Recurse -Force; "removed $($l.Substring($Target.Length + 1)) (pre-rename name)" } }
# The removed extensions also leave Spec Kit's own records of them: the installed list and the registry.
$extYml = Join-Path $Target '.specify/extensions.yml'
if (Test-Path $extYml) {
    $y = Get-Content $extYml
    $kept = @($y | Where-Object { $_ -notmatch '^\s*-\s*(engineering-checks|common)\s*$' })
    if ($kept.Count -ne $y.Count) { Set-Content $extYml $kept; 'removed engineering-checks and common from .specify/extensions.yml (pre-rename names)' }
}
$reg = Join-Path $Target '.specify/extensions/.registry'
if (Test-Path $reg) {
    $j = Get-Content $reg -Raw | ConvertFrom-Json -AsHashtable
    $bag = if ($j.Contains('extensions')) { $j['extensions'] } else { $j }
    $gone = @('engineering-checks', 'common' | Where-Object { $bag.Contains($_) })
    if ($gone) { $gone | ForEach-Object { $bag.Remove($_) }; $j | ConvertTo-Json -Depth 20 | Set-Content $reg; "removed $($gone -join ', ') from .specify/extensions/.registry (pre-rename names)" }
}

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
    # A folder that holds any Spec Kit skill gets this extension's skills too: after the 2026-12-16 rename removed the
    # old ones, no folder held a speckit-<extension>-* skill yet, and none were written.
    $folders = @($folders | Where-Object { Get-ChildItem $_ -Directory -Filter 'speckit-*' -ErrorAction SilentlyContinue })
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
# Spec Kit writes skills for the workflows it runs (.<agent>/skills/speckit-*) into the worktree; they are never
# committed, so .gitignore keeps them out of every clean-worktree check. The extensions' own skills, written above, stay seen.
$giPath = Join-Path $Target '.gitignore'
$giText = if (Test-Path $giPath) { [IO.File]::ReadAllText($giPath) -replace "`r`n", "`n" } else { '' }
$giBlock = (@('# nkda-speckit: Spec Kit writes workflow skills during runs; they are never committed.', '/.*/skills/speckit-*/') +
    @(Get-ChildItem (Join-Path $src 'extensions') -Directory | ForEach-Object { "!/.*/skills/speckit-$($_.Name)-*/" }) + @('# end nkda-speckit')) -join "`n"
$giNew = if ($giText -match '(?s)# nkda-speckit: Spec Kit writes workflow skills.*?# end nkda-speckit') { $giText.Replace($Matches[0], $giBlock) } else { ($giText.TrimEnd("`n") + "`n`n" + $giBlock).TrimStart("`n") }
$giNew = $giNew.TrimEnd("`n") + "`n"
if ($giNew -ne $giText) { [IO.File]::WriteAllText($giPath, $giNew); 'updated .gitignore: Spec Kit workflow skills are ignored' }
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
    # Architecture work is held until its eight steps have run. Wired here, not as a Spec Kit event:
    # Spec Kit runs one command for each event, and those are taken. Called directly, it is also fast.
    foreach ($ev in 'UserPromptSubmit', 'Stop') {
        # An earlier version also held the architect's conversation.
        $list = @($settings.hooks[$ev] | Where-Object { $_ })
        $keep = @($list | Where-Object { -not ($_.hooks | Where-Object { "$($_.command)" -match 'arch_gate\.py' }) })
        if ($keep.Count -ne $list.Count) { if ($keep.Count) { $settings.hooks[$ev] = $keep } else { $settings.hooks.Remove($ev) }; $changed = $true; "removed the architecture gate from $ev" }
    }
    $gateTools = 'Bash|PowerShell|Agent|Task'
    $list = @($settings.hooks['PreToolUse'] | Where-Object { $_ })
    $gate = $list | Where-Object { $_.hooks | Where-Object { "$($_.command)" -match 'arch_gate\.py' } } | Select-Object -First 1
    if (-not $gate) {
        $gate = @{ matcher = $gateTools; hooks = @(@{ type = 'command'; command = "python3 `"`${CLAUDE_PROJECT_DIR}/.specify/extensions/workflow-gates/scripts/arch_gate.py`" PreToolUse"; timeout = 30 }) }
        $settings.hooks['PreToolUse'] = @($list + $gate); $changed = $true; 'added the architecture gate to PreToolUse'
    }
    elseif ($gate.matcher -ne $gateTools) { $gate.matcher = $gateTools; $changed = $true; 'narrowed the architecture gate to its own moves' }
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

# An overlay left from before the 2026-12-16 rename (engineering-*.yml, common-*.yml) still applies on top of the
# renamed one and undoes its steps (Hub #573: the plan output check never ran), so it is removed.
foreach ($o in Get-ChildItem (Join-Path $wfRoot 'overlays') -Recurse -File -Filter *.yml -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(engineering|common)-' }) {
    Remove-Item $o.FullName -Force; "removed $($o.FullName.Substring($Target.Length + 1)) (pre-rename overlay)"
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
$allowRules = @('PowerShell(pwsh *.specify/extensions/workflow-gates/scripts/open-pr.ps1*)', 'PowerShell(pwsh *.specify/extensions/workflow-gates/scripts/merge.ps1*)', 'PowerShell(pwsh *.specify/extensions/workflow-gates/scripts/wake.ps1*)', 'mcp__ccd_pr__set_monitor')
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

# Each file the sync wrote that git does not track is reported. In a worker's worktree (a linked worktree) the sync
# leaves none: they are removed again and the sync fails, so the shared files reach the worktree from main instead.
$leftUntracked = @(git -C $Target status --porcelain --untracked-files=all 2>$null | Where-Object { $_ -like '?? *' } | ForEach-Object { $_.Substring(3).Trim('"') } | Where-Object { $_ -notin $untrackedBefore })
if ($leftUntracked.Count) {
    $gdT = "$(git -C $Target rev-parse --absolute-git-dir 2>$null)".Trim(); $cdT = "$(git -C $Target rev-parse --git-common-dir 2>$null)".Trim()
    $cdFull = if ($cdT) { [IO.Path]::GetFullPath($(if ([IO.Path]::IsPathRooted($cdT)) { $cdT } else { Join-Path $Target $cdT })) } else { '' }
    $linked = $gdT -and $cdFull -and ([IO.Path]::GetFullPath($gdT).TrimEnd('\', '/') -ne $cdFull.TrimEnd('\', '/'))
    # Only a worker's worktree (it holds .specify/items/worker.json) is refused; a sync branch's own worktree is not.
    $workerWt = $linked -and (Test-Path (Join-Path $Target '.specify/items/worker.json'))
    if ($workerWt) {
        foreach ($u in $leftUntracked) { Remove-Item (Join-Path $Target $u) -Force -ErrorAction SilentlyContinue }
        Write-Error "the sync would leave untracked files in this worker's worktree, so it removed them: $($leftUntracked -join ', '). Sync the main checkout and commit there; the worktree gets them from main."
        exit 1
    }
    $leftUntracked | ForEach-Object { "untracked after the sync, commit it: $_" }
}
$drift = Get-SharedDrift $src $Target
if ($drift.Count) { $drift | ForEach-Object { Write-Error "still differs: $_" -ErrorAction Continue }; exit 1 }
"shared files in step with $src$(if ($commit) { " at $($commit.Substring(0, 7))" })"
exit 0
