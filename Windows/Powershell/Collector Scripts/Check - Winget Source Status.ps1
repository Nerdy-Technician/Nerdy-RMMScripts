<#
.SYNOPSIS
    Check - Winget Source Status
.DESCRIPTION
    Locates winget (also when running as SYSTEM) and alerts if it fails or has no package sources configured.
.NOTES
    Modifies:   No
    Timeout:    60
    Exit Codes: 0 OK (or winget not installed) | 1 Alert: winget fails or has no sources
    Requires:   App Installer (winget)
#>

# winget is not on PATH for SYSTEM; resolve the newest App Installer package folder instead.
$winget = $null
$command = Get-Command -Name winget.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($command) {
    $winget = $command.Source
} else {
    $candidate = Get-ChildItem -Path "$env:ProgramFiles\WindowsApps\Microsoft.DesktopAppInstaller_*__8wekyb3d8bbwe\winget.exe" -ErrorAction SilentlyContinue |
        Sort-Object -Property { [version]($_.Directory.Name -split '_')[1] } -Descending |
        Select-Object -First 1
    if ($candidate) { $winget = $candidate.FullName }
}

if (-not $winget) {
    Write-Output 'SKIP: winget (App Installer) is not installed'
    exit 0
}

try {
    $output = & $winget source list 2>&1
    $code = $LASTEXITCODE
} catch {
    Write-Output "ALERT: could not run winget: $($_.Exception.Message)"
    exit 1
}

if ($code -ne 0) {
    Write-Output "ALERT: 'winget source list' failed with exit code $code"
    $output | Out-String -Width 200 | Write-Output
    exit 1
}

# Output is a two-column table (Name, Argument) below a line of dashes.
$lines = @($output | ForEach-Object { "$_" })
$sepIndex = -1
for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '^-{5,}') { $sepIndex = $i; break }
}
$sources = @()
if ($sepIndex -ge 0 -and $sepIndex -lt ($lines.Count - 1)) {
    $sources = @($lines[($sepIndex + 1)..($lines.Count - 1)] |
        Where-Object { $_.Trim() } |
        ForEach-Object { ($_.Trim() -split '\s+')[0] })
}

if ($sources.Count -eq 0) {
    Write-Output 'ALERT: winget has no package sources configured'
    $output | Out-String -Width 200 | Write-Output
    exit 1
}

Write-Output "OK: $($sources.Count) winget source(s): $($sources -join ', ')"
exit 0
