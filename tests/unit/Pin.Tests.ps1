Describe 'The Spec Kit pin is one version (#179)' {
    It 'wkr.md names only the version in tests/upgrade/speckit-version.txt' {
        $repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
        $pin = (Get-Content (Join-Path $repo 'tests/upgrade/speckit-version.txt') -Raw).Trim()
        $named = @([regex]::Matches((Get-Content (Join-Path $repo 'extensions/engineering-checks/commands/wkr.md') -Raw), 'v\d+\.\d+\.\d+') | ForEach-Object Value | Select-Object -Unique)
        $named | Should -Be @($pin)
    }
    It 'wf-run.ps1 runs only the pinned version' {
        $repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
        $pin = (Get-Content (Join-Path $repo 'tests/upgrade/speckit-version.txt') -Raw).Trim()
        $named = @([regex]::Matches((Get-Content (Join-Path $repo 'extensions/engineering-checks/scripts/wf-run.ps1') -Raw), 'v\d+\.\d+\.\d+') | ForEach-Object Value | Select-Object -Unique)
        $named | Should -Be @($pin)
    }
}
