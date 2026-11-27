BeforeAll {
    $script:repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
    $script:imp = Join-Path $repo 'extensions\engineering-checks\scripts\import-backlog.ps1'
}

Describe 'import-backlog.ps1: a backlog in files, imported after a dry run Martin approves' {
    BeforeEach {
        $script:r = Join-Path ([IO.Path]::GetTempPath()) "ib-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$r/.specify/memory", "$r/backlog" | Out-Null
        $c = Get-Content (Join-Path $repo 'extensions\engineering-checks\workflow\workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
        $c.board = @{ adapter = 'file'; path = 'board.json'; moveComments = $false }
        $c | ConvertTo-Json -Depth 10 | Set-Content "$r/.specify/memory/workflow.json"
        "---`ntype: Bug`n---`n# Login fails`n`nIt fails." | Set-Content "$r/backlog/a.md"
        "# Export to CSV`n`nWanted." | Set-Content "$r/backlog/b.md"
    }
    It 'lists each item with its type and Proposed, and writes the list for approval' {
        Push-Location $r; try { $out = pwsh -NoProfile -File $imp -Path backlog | Out-String; $code = $LASTEXITCODE } finally { Pop-Location }
        $code | Should -Be 0
        $out | Should -Match 'backlog/a.md \| Bug \| Proposed \| Login fails'
        $out | Should -Match 'backlog/b.md \| Product Backlog Item \| Proposed \| Export to CSV'
        @(Get-Content "$r/.specify/adopt/backlog.json" -Raw | ConvertFrom-Json).Count | Should -Be 2
    }
    It 'refuses an unknown type' {
        "---`ntype: Epic`n---`n# Big" | Set-Content "$r/backlog/c.md"
        Push-Location $r; try { $out = pwsh -NoProfile -File $imp -Path backlog | Out-String; $code = $LASTEXITCODE } finally { Pop-Location }
        $code | Should -Be 1
        $out | Should -Match "type 'Epic' is not one of"
    }
    It 'refuses to apply when the files changed after the dry run' {
        Push-Location $r; try {
            pwsh -NoProfile -File $imp -Path backlog | Out-Null
            "# Export to CSV`n`nChanged." | Set-Content backlog/b.md
            $out = pwsh -NoProfile -File $imp -Path backlog -Apply 2>&1 | Out-String; $code = $LASTEXITCODE
        } finally { Pop-Location }
        $code | Should -Be 1
        $out | Should -Match 'changed since the dry run'
    }
}
