BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\..\extensions\engineering-checks\workflow\Workflow.psm1') -Force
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
        It 'treats an unknown commit as a code change' { Test-NoCodeChange $r 'deadbeef' $c2 $null | Should -BeFalse }
    }
}
