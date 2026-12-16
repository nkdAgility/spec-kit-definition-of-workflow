# Reports where Spec Kit versions are off: the pin against the latest release, and each adopting repo's installed
# version (.specify/init-options.json on its main) against the pin. Exits 1 when anything is off.
#   pwsh tests/upgrade/drift.ps1 [-Repos owner/name,...] [-Issue]
# -Issue opens (or updates) one open issue in this repo titled "Spec Kit version drift" with the report.
# The adopting repos come from -Repos, or the DRIFT_REPOS variable (comma separated; a repository variable in CI).
param([string[]]$Repos = @("$env:DRIFT_REPOS" -split ',' | ForEach-Object Trim | Where-Object { $_ }), [switch]$Issue)
$ErrorActionPreference = 'Stop'
$pin = (Get-Content (Join-Path $PSScriptRoot 'speckit-version.txt')).Trim().TrimStart('v')
$latest = "$(gh api repos/github/spec-kit/releases/latest --jq .tag_name)".Trim().TrimStart('v')
$off = [Collections.Generic.List[string]]::new()
if ($latest -and $latest -ne $pin) { $off.Add("the pin is v$pin; the latest Spec Kit release is v$latest") }
$nkda = "$(dotnet-gitversion (Join-Path $PSScriptRoot '..\..') /showvariable SemVer 2>$null)".Trim()
foreach ($r in $Repos) {
    $nv = try { gh api "repos/$r/contents/.specify/nkda-version.json" -H 'Accept: application/vnd.github.raw' 2>$null | ConvertFrom-Json } catch { $null }
    if (-not $nv) { $off.Add("${r}: no .specify/nkda-version.json, so its nkda-speckit version is not known") }
    elseif ($nkda -and "$($nv.nkdaSpeckit)" -ne $nkda) { $off.Add("${r}: nkda-speckit $($nv.nkdaSpeckit), latest $nkda") }
}
foreach ($r in $Repos) {
    $v = try { "$(gh api "repos/$r/contents/.specify/init-options.json" -H 'Accept: application/vnd.github.raw' 2>$null | ConvertFrom-Json | ForEach-Object speckit_version)".Trim().TrimStart('v') } catch { '' }
    if (-not $v) { $off.Add("${r}: its installed version could not be read"); continue }
    if ($v -ne $pin) { $off.Add("${r}: installed v$v, pin v$pin") }
}
if (-not $off.Count) { "Spec Kit versions agree: v$pin everywhere, and it is the latest"; exit 0 }
$report = ($off | ForEach-Object { "- $_" }) -join "`n"
$report
if ($Issue) {
    $t = 'Spec Kit version drift'
    $n = gh issue list --state open --search "in:title `"$t`"" --json number -q '.[0].number'
    if ($n) { gh issue comment $n --body $report | Out-Null } else { gh issue create --title $t --body $report | Out-Null }
}
exit 1
