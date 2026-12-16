Describe 'Get-ItemOutstandingWork: a squash-merged item holds nothing outstanding' {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot '..\..\extensions\workflow-gates\workflow\Workflow.psm1') -Force
        function New-Pair {
            $b = Join-Path ([IO.Path]::GetTempPath()) ("ow-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
            git init -q --bare -b main "$b/origin.git"; git clone -q "$b/origin.git" "$b/main" 2>$null
            git -C "$b/main" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init; git -C "$b/main" push -q origin HEAD:main 2>$null
            git clone -q "$b/origin.git" "$b/wt" 2>$null; git -C "$b/wt" checkout -q -b topic/5-x
            'a' | Set-Content "$b/wt/a.txt"; git -C "$b/wt" add a.txt; git -C "$b/wt" -c user.email=t@t -c user.name=t commit -q -m a
            $b
        }
    }
    It 'reports the commit while main does not have its change' {
        $b = New-Pair
        git -C "$b/wt" fetch -q origin
        @(Get-ItemOutstandingWork -Root "$b/wt" -Id 5 -Pulls @() -Worktree "$b/wt") -join ' ' | Should -Match 'not on origin/main'
        Remove-Item $b -Recurse -Force
    }
    It 'clears it once main has the same change as a squash, and ignores generated skills' {
        $b = New-Pair
        'a' | Set-Content "$b/main/a.txt"; git -C "$b/main" add a.txt; git -C "$b/main" -c user.email=t@t -c user.name=t commit -q -m squash; git -C "$b/main" push -q origin HEAD:main 2>$null
        New-Item -ItemType Directory -Force "$b/wt/.agents/skills/speckit-workflow-gates-x" | Out-Null; 'x' | Set-Content "$b/wt/.agents/skills/speckit-workflow-gates-x/SKILL.md"; New-Item -ItemType Directory -Force "$b/wt/.specify/items" | Out-Null; '{"session":"s"}' | Set-Content "$b/wt/.specify/items/worker.json"
        @(Get-ItemOutstandingWork -Root "$b/wt" -Id 5 -Pulls @() -Worktree "$b/wt") | Should -BeNullOrEmpty
        Remove-Item $b -Recurse -Force
    }
}
