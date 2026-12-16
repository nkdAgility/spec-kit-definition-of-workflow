#requires -Version 7.4
<#
.SYNOPSIS
    The one entry point: tests, lints, builds and packages every Spec Kit component in this repo, stamped
    with the version GitVersion gives.

.DESCRIPTION
    Stages:
      Test     Pester over tests/unit, then the manifest lint (the community catalog's own checks).
      Build    Copies each component to dist/components/<id>/ (without tests) with the LICENSE, and writes
               the version into every manifest. In source each manifest carries "0.0.0"; nothing else
               is allowed there, because GitVersion is the only source of the version.
      Package  Zips each built component to dist/artifacts/<id>-<version>.zip, the shared workflows and
               overlays to dist/artifacts/workflows-<version>.zip, writes SHA256SUMS, and writes
               dist/artifacts/catalog.json, catalog.presets.json and catalog.bundles.json pointing at
               the release's download URLs (install_allowed: true).
      Upgrade  tests/upgrade/run.ps1 against the pinned Spec Kit, or -SpecKit <tag>.
      All      Test, Build, Package (the default). Upgrade runs only when asked: it is slow.

    The version comes from GitVersion_SemVer when CI sets it, otherwise from `dotnet-gitversion`.
    This script never installs anything into a project and never publishes.

.EXAMPLE
    ./build.ps1
.EXAMPLE
    ./build.ps1 -Stage Test
.EXAMPLE
    ./build.ps1 -Stage Build, Package -ReleaseTag v1.3.0
#>
[CmdletBinding()]
param(
    [ValidateSet('Test', 'Build', 'Package', 'Upgrade', 'All')] [string[]] $Stage = @('All'),
    [string] $Version,
    [string] $ReleaseTag,
    [string] $SpecKit
)

# No Set-StrictMode here: it would reach into the Pester run and fail tests written without it.
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$repoUrl = 'https://github.com/nkdAgility/spec-kit-definition-of-workflow'
if ($Stage -contains 'All') { $Stage = @('Test', 'Build', 'Package') }

function Get-Components {
    foreach ($kind in @(@{ dir = 'extensions'; file = 'extension.yml'; key = 'extension' },
                        @{ dir = 'presets';    file = 'preset.yml';    key = 'preset' },
                        @{ dir = 'bundles';    file = 'bundle.yml';    key = 'bundle' })) {
        foreach ($d in Get-ChildItem (Join-Path $root $kind.dir) -Directory -ErrorAction SilentlyContinue) {
            $manifest = Join-Path $d.FullName $kind.file
            if (-not (Test-Path $manifest)) { continue }
            $text = Get-Content -Raw $manifest
            $field = { param($n) $m = [regex]::Match($text, "(?m)^\s{2}${n}:\s*`"?([^`"#\r\n]+?)`"?\s*(#.*)?$"); if ($m.Success) { $m.Groups[1].Value.Trim() } else { $null } }
            [pscustomobject]@{
                kind = $kind.key; path = $d.FullName; rel = "$($kind.dir)/$($d.Name)"; manifest = $manifest; text = $text
                id = & $field 'id'; name = & $field 'name'; version = & $field 'version'; description = & $field 'description'
                license = & $field 'license'; repository = & $field 'repository'; homepage = & $field 'homepage'
            }
        }
    }
}

function Get-Version {
    if ($Version) { return $Version }
    if ($env:GitVersion_SemVer) { return $env:GitVersion_SemVer }
    $gv = Get-Command dotnet-gitversion -ErrorAction SilentlyContinue
    if (-not $gv) { throw 'No version: pass -Version, set GitVersion_SemVer, or install GitVersion (dotnet tool install -g GitVersion.Tool).' }
    $v = (& dotnet-gitversion $root /output json | ConvertFrom-Json).SemVer
    if (-not $v) { throw 'GitVersion returned no SemVer.' }
    $v
}

function Test-Manifests {
    $problems = [System.Collections.Generic.List[string]]::new()
    foreach ($c in Get-Components) {
        $where = $c.rel
        if ($c.text -notmatch '(?m)^schema_version:\s*"1\.0"') { $problems.Add("${where}: schema_version must be ""1.0""") }
        if ($c.id -notmatch '^[a-z][a-z0-9-]*$') { $problems.Add("${where}: id '$($c.id)' must match ^[a-z][a-z0-9-]*$") }
        if ($c.id -ne (Split-Path $c.path -Leaf)) { $problems.Add("${where}: folder name must be the id '$($c.id)'") }
        if ($c.version -ne '0.0.0') { $problems.Add("${where}: version must be ""0.0.0"" in source; GitVersion stamps it at build") }
        foreach ($m in [regex]::Matches($c.text, '(?m)^\s+version:\s*"(\d[^"]*)"')) { if ($m.Groups[1].Value -ne '0.0.0') { $problems.Add("${where}: every version in source must be ""0.0.0"", found $($m.Groups[1].Value)") } }
        if (-not $c.description -or $c.description.Length -ge 200) { $problems.Add("${where}: description must be present and under 200 characters") }
        foreach ($f in 'license', 'repository', 'homepage') { if (-not $c.$f) { $problems.Add("${where}: $f is missing") } }
        $tags = [regex]::Match($c.text, '(?ms)^tags:\s*\n((?:\s+-\s*.+\n?)+)')
        $tagList = if ($tags.Success) { @([regex]::Matches($tags.Groups[1].Value, '-\s*"?([^"\r\n]+)"?') | ForEach-Object { $_.Groups[1].Value.Trim() }) } else { @() }
        if ($tagList.Count -lt 2 -or $tagList.Count -gt 5) { $problems.Add("${where}: needs 2-5 tags, has $($tagList.Count)") }
        foreach ($t in $tagList) { if ($t -cne $t.ToLowerInvariant()) { $problems.Add("${where}: tag '$t' must be lowercase") } }
        if (-not (Test-Path (Join-Path $c.path 'README.md'))) { $problems.Add("${where}: README.md is missing") }
        if ($c.kind -eq 'extension') {
            foreach ($m in [regex]::Matches($c.text, '(?m)^\s+-\s*name:\s*(speckit\.\S+)\s*\n\s+file:\s*(\S+)')) {
                $cmd = $m.Groups[1].Value; $file = $m.Groups[2].Value
                if ($cmd -notmatch "^speckit\.$([regex]::Escape($c.id))\.[a-z0-9-]+$") { $problems.Add("${where}: command $cmd must be speckit.$($c.id).<name>") }
                if (-not (Test-Path (Join-Path $c.path $file))) { $problems.Add("${where}: $cmd names $file, which does not exist") }
            }
        }
        if ($c.kind -eq 'preset') {
            foreach ($m in [regex]::Matches($c.text, '(?m)^\s+file:\s*"?([^"\r\n]+)"?')) { if (-not (Test-Path (Join-Path $c.path $m.Groups[1].Value))) { $problems.Add("${where}: $($m.Groups[1].Value) does not exist") } }
        }
    }
    if (-not (Test-Path (Join-Path $root 'LICENSE'))) { $problems.Add('LICENSE is missing at the root') }
    # Every workflow keeps its jobs: a workflow without them fails on GitHub before it runs anything.
    foreach ($w in Get-ChildItem (Join-Path $root '.github/workflows') -Filter *.yml -ErrorAction SilentlyContinue) { $wt = Get-Content -Raw $w.FullName; foreach ($k in 'on', 'jobs') { if ($wt -notmatch "(?m)^${k}:") { $problems.Add(".github/workflows/$($w.Name): no top-level ${k}:") } }; if (([regex]::Matches($wt, '(?m)^concurrency:')).Count -gt 1) { $problems.Add(".github/workflows/$($w.Name): concurrency is declared twice") } }
    $problems
}

if ($Stage -contains 'Test') {
    if (-not (Get-Module -ListAvailable Pester | Where-Object { $_.Version.Major -ge 5 })) { throw 'Pester 5 is needed: Install-Module Pester -MinimumVersion 5.5.0 -Scope CurrentUser' }
    # Riskiest first, and stop at the first failure: the test files a change touches (or whose code it touches) run
    # first, then the rest from fastest to slowest, so a failure shows in seconds, not at the end of the run.
    $all = @(Get-ChildItem (Join-Path $root 'tests/unit') -Filter *.Tests.ps1 | ForEach-Object Name)
    $slowest = @('Workflow.Tests.ps1', 'SystemFixes.Tests.ps1', 'Merge.Tests.ps1', 'WorkflowRun.Tests.ps1', 'Handback.Tests.ps1', 'Route3.Tests.ps1')
    $changed = @(git -C $root diff --name-only HEAD 2>$null) + @(git -C $root diff --name-only '@{upstream}...HEAD' 2>$null) + @(git -C $root ls-files --others --exclude-standard 2>$null)
    $touched = [Collections.Generic.List[string]]::new()
    foreach ($c in $changed | Where-Object { $_ } | Select-Object -Unique) {
        $n = Split-Path $c -Leaf
        if ($n -like '*.Tests.ps1' -and $n -in $all) { $touched.Add($n); continue }
        $stem = [IO.Path]::GetFileNameWithoutExtension($n)
        if ($stem.Length -lt 4) { continue }
        foreach ($t in $all) { if ($t -notin $touched -and (Select-String -Path (Join-Path $root "tests/unit/$t") -SimpleMatch $stem -Quiet)) { $touched.Add($t) } }
    }
    $rest = @($all | Where-Object { $_ -notin $touched } | Sort-Object { $i = [array]::IndexOf($slowest, $_); if ($i -lt 0) { -100 } else { -$i } })
    $ordered = @(@($touched) + $rest | Select-Object -Unique | ForEach-Object { Join-Path $root "tests/unit/$_" })
    "test order: $((@($ordered) | ForEach-Object { Split-Path $_ -Leaf }) -join ', ')"
    $cfg = New-PesterConfiguration
    $cfg.Run.Path = $ordered; $cfg.Run.PassThru = $true; $cfg.Run.SkipRemainingOnFailure = 'Run'; $cfg.Output.Verbosity = 'Normal'
    $cfg.TestResult.Enabled = $true; $cfg.TestResult.OutputPath = Join-Path $root 'dist/test-results.xml'
    New-Item -ItemType Directory -Force (Join-Path $root 'dist') | Out-Null
    # No test reaches GitHub: a gh first on the PATH fails loudly, so a test without its own stand-in gh fails here,
    # the same on every machine, not only on CI where gh is not signed in. A test's own stand-in goes ahead of it.
    $nogh = Join-Path $root 'dist/no-gh'; New-Item -ItemType Directory -Force $nogh | Out-Null
    'Write-Error "real gh called from a test (gh $args): give the test a stand-in gh (tests/unit/TestHelpers.ps1)"; exit 1' | Set-Content (Join-Path $nogh 'ghstub.ps1')
    . (Join-Path $root 'tests/unit/TestHelpers.ps1'); New-GhShim $nogh
    # No test touches this repo. A git hook (pre-push) runs with GIT_DIR and friends set, and with them a test's
    # `git -C <temp repo>` acts on this repo instead: it once committed fixtures here and pushed them to main. So every
    # GIT_* variable is cleared for the run, and the run fails if this repo's refs or config changed during it.
    $gitVars = @(Get-ChildItem env: | Where-Object Name -like 'GIT_*'); $gitVars | ForEach-Object { Remove-Item "env:$($_.Name)" }
    # This checkout's HEAD, its config, and any commit by the tests' author (t <t@t>): other sessions' worktrees share the refs, so they are not compared.
    $repoState = { "$(git -C $root rev-parse HEAD 2>$null)|$(git -C $root config --local --list 2>$null)|$(@(git -C $root log --all --author='t@t' --format=%H 2>$null).Count)" }
    $before = & $repoState
    $oldPath = $env:PATH; $env:PATH = Join-BinPath $nogh
    try { $r = Invoke-Pester -Configuration $cfg } finally { $env:PATH = $oldPath; $gitVars | ForEach-Object { Set-Item "env:$($_.Name)" $_.Value } }
    if ((& $repoState) -ne $before) { throw "a test changed this repository's refs or git config: find it before anything is pushed (git reflog, git config --local --list)." }
    if ($r.FailedCount -gt 0 -or $r.FailedContainersCount -gt 0) { throw "$($r.FailedCount) test(s) failed." }
    $lint = @(Test-Manifests)
    if ($lint.Count) { $lint | ForEach-Object { Write-Host "lint: $_" -ForegroundColor Red }; throw "$($lint.Count) manifest problem(s)." }
    'tests and manifest lint: passed'
}

if ($Stage -contains 'Build' -or $Stage -contains 'Package') {
    $v = Get-Version
    if ($v -notmatch '^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$') { throw "Version '$v' is not SemVer." }
}

if ($Stage -contains 'Build') {
    $out = Join-Path $root 'dist/components'
    if (Test-Path $out) { Remove-Item $out -Recurse -Force }
    foreach ($c in Get-Components) {
        $target = Join-Path $out $c.id
        Copy-Item $c.path $target -Recurse
        Get-ChildItem $target -Directory -Recurse -Filter tests | Remove-Item -Recurse -Force
        Copy-Item (Join-Path $root 'LICENSE') $target
        $m = Join-Path $target (Split-Path $c.manifest -Leaf)
        $text = [regex]::Replace((Get-Content -Raw $m), '(?m)^(\s+version:\s*)"0\.0\.0"', "`${1}""$v""")
        [IO.File]::WriteAllText($m, $text)
    }
    "built $v into dist/components"
}

if ($Stage -contains 'Package') {
    $built = Join-Path $root 'dist/components'
    if (-not (Test-Path $built)) { throw 'Nothing built: run the Build stage first.' }
    $art = Join-Path $root 'dist/artifacts'
    if (Test-Path $art) { Remove-Item $art -Recurse -Force }
    New-Item -ItemType Directory -Force $art | Out-Null
    $tag = if ($ReleaseTag) { $ReleaseTag } else { "v$v" }
    $catalogs = @{ extension = [ordered]@{}; preset = [ordered]@{}; bundle = [ordered]@{} }
    foreach ($c in Get-Components) {
        $zip = Join-Path $art "$($c.id)-$v.zip"
        Compress-Archive -Path (Join-Path $built "$($c.id)/*") -DestinationPath $zip
        $catalogs[$c.kind][$c.id] = [ordered]@{
            id = $c.id; name = $c.name; description = $c.description; author = 'nkdAgility'; version = $v; license = $c.license
            download_url = "$repoUrl/releases/download/$tag/$($c.id)-$v.zip"; sha256 = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLowerInvariant()
            repository = $repoUrl; homepage = $c.homepage; documentation = "$repoUrl/tree/main/docs"; changelog = "$repoUrl/blob/main/CHANGELOG.md"
            requires = [ordered]@{ speckit_version = [regex]::Match($c.text, 'speckit_version:\s*"([^"]+)"').Groups[1].Value }
        }
    }
    Compress-Archive -Path (Join-Path $root 'workflows/*'), (Join-Path $root 'LICENSE') -DestinationPath (Join-Path $art "workflows-$v.zip")
    $now = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    foreach ($k in @(@{ kind = 'extension'; file = 'catalog.json'; key = 'extensions' }, @{ kind = 'preset'; file = 'catalog.presets.json'; key = 'presets' }, @{ kind = 'bundle'; file = 'catalog.bundles.json'; key = 'bundles' })) {
        $doc = [ordered]@{ schema_version = '1.0'; updated_at = $now; catalog_url = "$repoUrl/releases/download/$tag/$($k.file)"; install_allowed = $true; $k.key = $catalogs[$k.kind] }
        [IO.File]::WriteAllText((Join-Path $art $k.file), ($doc | ConvertTo-Json -Depth 10) + "`n")
    }
    $sums = Get-ChildItem $art -File | Sort-Object Name | ForEach-Object { "$((Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant())  $($_.Name)" }
    [IO.File]::WriteAllLines((Join-Path $art 'SHA256SUMS'), $sums)
    "packaged $v into dist/artifacts ($tag)"
}

if ($Stage -contains 'Upgrade') {
    $a = @{}; if ($SpecKit) { $a['SpecKit'] = $SpecKit }  # a hashtable: an array would pass '-SpecKit' as a value
    & (Join-Path $root 'tests/upgrade/run.ps1') @a
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
