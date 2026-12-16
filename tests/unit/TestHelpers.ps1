# Shared helpers for the unit tests, so they run the same on Windows, Linux and macOS.
# Dot-source it in a BeforeAll: . (Join-Path $PSScriptRoot 'TestHelpers.ps1')

# Puts a stand-in gh in $Bin that runs $Bin/ghstub.ps1 with the same arguments: gh.cmd on Windows, an executable
# shell script on Linux and macOS. Write ghstub.ps1 yourself, before or after.
function New-GhShim([string]$Bin) {
    New-Item -ItemType Directory -Force $Bin | Out-Null
    if ($IsWindows) {
        "@pwsh -NoProfile -File `"%~dp0ghstub.ps1`" %*" | Set-Content (Join-Path $Bin 'gh.cmd')
    } else {
        $sh = Join-Path $Bin 'gh'
        [IO.File]::WriteAllText($sh, "#!/bin/sh`nexec pwsh -NoProfile -File `"`$(dirname `"`$0`")/ghstub.ps1`" `"`$@`"`n")
        chmod +x $sh
    }
}

# The PATH with $Bin first, using this system's separator.
function Join-BinPath([string]$Bin, [string]$Rest = $env:PATH) { "$Bin$([IO.Path]::PathSeparator)$Rest" }
