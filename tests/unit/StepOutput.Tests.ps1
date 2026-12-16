Describe 'step-output: a Spec Kit step that wrote nothing stops the run (#138)' {
    BeforeAll { $script:S = Join-Path $PSScriptRoot '..\..\extensions\workflow-gates\scripts\step-output.ps1' }
    BeforeEach {
        $script:R = Join-Path ([IO.Path]::GetTempPath()) ("so-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Force (Join-Path $R 'specs/5-x'), (Join-Path $R '.specify/templates') | Out-Null
        Set-Content (Join-Path $R '.specify/feature.json') '{ "feature_directory": "specs/5-x" }'
        Set-Content (Join-Path $R '.specify/templates/plan-template.md') "# Plan`n[FILL]"
    }
    AfterEach { Remove-Item $R -Recurse -Force -ErrorAction SilentlyContinue }
    It 'fails when the file was never written' {
        pwsh -NoProfile -File $S -Expect plan.md -Root $R 2>&1 | Out-Null; $LASTEXITCODE | Should -Be 1
    }
    It 'fails when the file is still the template' {
        Set-Content (Join-Path $R 'specs/5-x/plan.md') "# Plan`n[FILL]"
        pwsh -NoProfile -File $S -Expect plan.md -Root $R 2>&1 | Out-Null; $LASTEXITCODE | Should -Be 1
    }
    It 'fails when the file is empty' {
        Set-Content (Join-Path $R 'specs/5-x/plan.md') ''
        pwsh -NoProfile -File $S -Expect plan.md -Root $R 2>&1 | Out-Null; $LASTEXITCODE | Should -Be 1
    }
    It 'passes a written plan' {
        Set-Content (Join-Path $R 'specs/5-x/plan.md') "# Plan`nBuild the night runner."
        pwsh -NoProfile -File $S -Expect plan.md -Root $R | Should -Match 'written'; $LASTEXITCODE | Should -Be 0
    }
}
