BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../../extensions/workflow-gates/workflow/Workflow.psm1') -Force
}
Describe 'Is this a code change (proofs only for code)' {
    It 'counts docs, text, images and records as non-code anywhere' {
        foreach ($p in 'README.md', 'src/App/README.md', 'notes.txt', 'docs/guide/x.cs', 'specs/12-x/item.md', '.specify/reviews/blind-review.md', 'img/a.png') {
            Test-CodeFile $p $null | Should -BeFalse -Because $p
        }
    }
    It 'counts every other file as code, inside or outside src/' {
        foreach ($p in 'src/App/Program.cs', 'build/build.ps1', '.github/workflows/ci.yml', 'package.json', 'infra/main.bicep') {
            Test-CodeFile $p $null | Should -BeTrue -Because $p
        }
    }
    It 'adds the repo''s own nonCodePaths' {
        Test-CodeFile 'content/posts/a.yml' @{ nonCodePaths = @('content/') } | Should -BeFalse
    }
    It 'sees only comment and layout changes in a .cs file as no code change' {
        $a = "/// <summary>Adds.</summary>`npublic int Add(int a, int b) { return a + b; } // sum"
        $b = "/// <summary>Adds two numbers.</summary>`npublic int Add(int a, int b)`n{`n    /* simple */ return a + b;`n}"
        (Get-CodeOnly $a 'src/M.cs') | Should -BeExactly (Get-CodeOnly $b 'src/M.cs')
    }
    It 'sees a changed statement as a code change' {
        (Get-CodeOnly 'return a + b;' 'src/M.cs') | Should -Not -BeExactly (Get-CodeOnly 'return a - b;' 'src/M.cs')
    }
    It 'keeps strings, so // inside one is not a comment and a changed string counts' {
        (Get-CodeOnly 'var u = "https://a"; // x' 'src/M.cs') | Should -BeExactly 'varu="https://a";'
        (Get-CodeOnly 'var u = "a";' 'src/M.cs') | Should -Not -BeExactly (Get-CodeOnly 'var u = "b";' 'src/M.cs')
    }
    It 'strips PowerShell comments' {
        (Get-CodeOnly "<# help #>`n`$x = 1 # note" 'a.ps1') | Should -BeExactly (Get-CodeOnly '$x = 1' 'a.ps1')
    }
    It 'strips Razor comments, and still sees a change to the markup beside them' {
        (Get-CodeOnly "@* Ann's `"sheet`" *@`n<p>Hi</p>" 'src/S.razor') | Should -BeExactly (Get-CodeOnly "@* a shared`n sheet *@ <p>Hi</p>" 'src/S.razor')
        (Get-CodeOnly '@* a *@<p>Hi</p>' 'src/S.cshtml') | Should -Not -BeExactly (Get-CodeOnly '@* a *@<p>Bye</p>' 'src/S.cshtml')
        (Get-CodeOnly 'a @* b *@' 'src/S.cs') | Should -Not -BeExactly (Get-CodeOnly 'a' 'src/S.cs')
    }
    Context 'between two commits' {
        BeforeAll {
            $script:r = Join-Path ([IO.Path]::GetTempPath()) "cc-$([guid]::NewGuid().ToString('n').Substring(0,8))"
            New-Item -ItemType Directory $r | Out-Null
            git -C $r init -q; git -C $r config user.email t@t; git -C $r config user.name t
            New-Item -ItemType Directory "$r/src" | Out-Null
            Set-Content "$r/src/a.cs" 'class A {}'; git -C $r add -A; git -C $r commit -qm one
            $script:c1 = "$(git -C $r rev-parse HEAD)".Trim()
            Set-Content "$r/README.md" 'docs'; New-Item -ItemType Directory "$r/specs" | Out-Null; Set-Content "$r/specs/item.md" 'x'
            git -C $r add -A; git -C $r commit -qm two
            $script:c2 = "$(git -C $r rev-parse HEAD)".Trim()
            Set-Content "$r/src/a.cs" "/// <summary>A.</summary>`nclass A {} // doc"; git -C $r add -A; git -C $r commit -qm comments
            $script:c2b = "$(git -C $r rev-parse HEAD)".Trim()
            Set-Content "$r/src/a.cs" 'class B {}'; git -C $r add -A; git -C $r commit -qm three
            $script:c3 = "$(git -C $r rev-parse HEAD)".Trim()
        }
        AfterAll { Remove-Item -Recurse -Force $r -ErrorAction SilentlyContinue }
        It 'keeps a proof across docs and record commits' { Test-NoCodeChange $r $c1 $c2 $null | Should -BeTrue }
        It 'keeps a proof across a comment-only change to a .cs file' { Test-NoCodeChange $r $c1 $c2b $null | Should -BeTrue }
        It 'drops it once code changes' { Test-NoCodeChange $r $c1 $c3 $null | Should -BeFalse }
        It 'keeps a verdict for the change to the code, whatever other commits hold it' {
            git -C $r checkout -q $c1; Set-Content "$r/src/a.cs" 'class B {}'; Set-Content "$r/notes.md" 'more'; git -C $r add -A; git -C $r commit -qm again
            $c4 = "$(git -C $r rev-parse HEAD)".Trim()
            Set-Content "$r/src/a.cs" 'class C {}'; git -C $r add -A; git -C $r commit -qm other; $c5 = "$(git -C $r rev-parse HEAD)".Trim()
            & (Get-Module Workflow) { param($r, $a, $b) $script:StoreRoot = $r; Set-StoredCodeVerdict $r $a $b $null $false 'same' } $r $c1 $c3
            $no = { param($to) & (Get-Module Workflow) { param($r, $a, $b) $script:StoreRoot = $r; Test-NoCodeChange $r $a $b $null } $r $c1 $to }
            & $no $c3 | Should -BeTrue; & $no $c4 | Should -BeTrue; & $no $c5 | Should -BeFalse
        }
        It 'still takes an older verdict for a commit pair when it found no change, and asks again when it found one' {
            $v = { param($code) & (Get-Module Workflow) { param($r, $a, $b, $c) $script:StoreRoot = $r; Write-BoardState @{ codeVerdicts = @{ "$a..$b" = @{ code = $c; reason = 'old' } } }; Get-StoredCodeVerdict $r $a $b $null } $r $c1 $c3 $code }
            (& $v $false).reason | Should -Be 'old'; & $v $true | Should -BeNullOrEmpty
        }
        It 'treats an unknown commit as a code change' { Test-NoCodeChange $r 'deadbeef' $c2 $null | Should -BeFalse }
    }
}
