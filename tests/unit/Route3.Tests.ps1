# Route 3 (spec/change-routes.md): the manager changes its repo's own workflow and rules straight on main, with the
# operator's approval of the exact text recorded first.
BeforeAll {
    $script:guard = Join-Path $PSScriptRoot '..\..\extensions\engineering-checks\scripts\guard.ps1'
    Import-Module (Join-Path $PSScriptRoot '..\..\extensions\engineering-checks\workflow\Workflow.psm1') -Force
    $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "r3-$([guid]::NewGuid().ToString('N').Substring(0,8))"
    function New-R3Repo($name) {
        $o = "$tmp/$name.git"; $r = "$tmp/$name"
        git init -q --bare -b main $o 2>$null; git init -q -b main $r 2>$null
        git -C $r config user.email t@t; git -C $r config user.name t; git -C $r remote add origin $o
        New-Item -ItemType Directory -Force "$r/.specify/memory" | Out-Null
        '{ "states": [] }' | Set-Content "$r/.specify/memory/workflow.json"
        git -C $r add -A; git -C $r commit -q -m 'chore: start'; git -C $r push -q origin main 2>$null
        (Resolve-Path $r).Path
    }
    function Approve($r, $file) {
        $blob = "$(git -C $r hash-object -- "$r/$file")".Trim()
        & (Get-Module Workflow) { param($x, $f, $b) $script:StoreRoot = $x; Add-StoredChange '7' 'yes, approved' @{ $f = $b } } $r $file $blob
    }
    function Invoke-Push($r) { @{ tool_name = 'PowerShell'; cwd = $r; tool_input = @{ command = 'git push' } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard 2>$null | Out-Null; $LASTEXITCODE }
    function Invoke-Edit($cwd, $file) { @{ tool_name = 'Edit'; cwd = $cwd; tool_input = @{ file_path = $file } } | ConvertTo-Json -Compress | pwsh -NoProfile -File $guard 2>$null | Out-Null; $LASTEXITCODE }
}
AfterAll { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }

Describe 'Route 3: the repo''s own rule files' {
    It 'counts <f> as <is>' -ForEach @(
        @{ f = '.specify/memory/workflow.json'; is = $true }, @{ f = 'AGENTS.md'; is = $true }, @{ f = 'notes.md'; is = $true },
        @{ f = 'README.md'; is = $false }, @{ f = '.specify/extensions/engineering-checks/scripts/guard.ps1'; is = $false }, @{ f = 'src/a.cs'; is = $false }) {
        Test-RepoRuleFile $f | Should -Be $is
    }
}

Describe 'Route 3: a workflow change goes straight to main only with the approved text' {
    It 'pushes an approved workflow: commit even where directToMain is not set' {
        $r = New-R3Repo 'ok'
        '{ "states": [], "itemDocs": "artifacts" }' | Set-Content "$r/.specify/memory/workflow.json"
        Approve $r '.specify/memory/workflow.json'
        git -C $r add -A; git -C $r commit -q -m 'workflow: keep item documents as artifacts'
        Invoke-Push $r | Should -Be 0
    }
    It 'refuses text changed after the approval' {
        $r = New-R3Repo 'changed'
        '{ "states": [], "itemDocs": "artifacts" }' | Set-Content "$r/.specify/memory/workflow.json"
        Approve $r '.specify/memory/workflow.json'
        '{ "states": [], "itemDocs": "files" }' | Set-Content "$r/.specify/memory/workflow.json"
        git -C $r add -A; git -C $r commit -q -m 'workflow: item documents'
        Invoke-Push $r | Should -Be 2
    }
    It 'refuses a workflow: commit that also touches a synced or product file' {
        $r = New-R3Repo 'mixed'
        'x' | Set-Content "$r/AGENTS.md"; Approve $r 'AGENTS.md'
        New-Item -ItemType Directory -Force "$r/src" | Out-Null; 'y' | Set-Content "$r/src/a.cs"
        git -C $r add -A; git -C $r commit -q -m 'workflow: rules and code'
        Invoke-Push $r | Should -Be 2
    }
    It 'refuses any other commit where directToMain is not set' {
        $r = New-R3Repo 'other'
        'x' | Set-Content "$r/notes.md"; Approve $r 'notes.md'
        git -C $r add -A; git -C $r commit -q -m 'chore: notes'
        Invoke-Push $r | Should -Be 2
    }
}

Describe 'Route 3: workflow.json is edited in the main checkout, never a worktree' {
    It 'lets the main checkout edit its own workflow.json' {
        $r = New-R3Repo 'edit'
        Invoke-Edit $r "$r/.specify/memory/workflow.json" | Should -Be 0
    }
    It 'refuses the edit from a worktree' {
        $r = New-R3Repo 'tree'
        $w = "$tmp/tree-wt"; git -C $r worktree add -q -b topic $w 2>$null
        Invoke-Edit $w "$w/.specify/memory/workflow.json" | Should -Be 2
    }
    It 'refuses an edit of another repo''s workflow.json' {
        $r = New-R3Repo 'elsewhere'
        Invoke-Edit $r 'C:/r/.specify/memory/workflow.json' | Should -Be 2
    }
}
