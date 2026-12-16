Describe 'Every script parses' {
    $files = Get-ChildItem (Join-Path $PSScriptRoot '../../extensions'), (Join-Path $PSScriptRoot '../../workflows') -Recurse -Include *.ps1, *.psm1 | ForEach-Object { @{ Path = $_.FullName; Name = $_.Name } }
    It '<Name> has no parse errors' -TestCases $files {
        param($Path)
        $errors = $null
        [void][Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$errors)
        @($errors).Count | Should -Be 0
    }
}
