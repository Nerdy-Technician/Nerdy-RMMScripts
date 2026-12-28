<#
.SYNOPSIS
    Check - Pending Third Party Updates
.DESCRIPTION
    Uses winget to list installed applications with an available upgrade and warns or alerts above the thresholds.
.NOTES
    Modifies:   No
    Timeout:    300
    Env:        UPDATES_WARN=1    Warning at or above this many pending upgrades
    Env:        UPDATES_ALERT=10  Alert at or above this many pending upgrades
    Exit Codes: 0 OK | 1 Alert | 2 Warning
    Requires:   winget (App Installer)
#>
$UpdatesWarn  = if ($env:UPDATES_WARN)  { [int]$env:UPDATES_WARN }  else { 1 }
$UpdatesAlert = if ($env:UPDATES_ALERT) { [int]$env:UPDATES_ALERT } else { 10 }

# As SYSTEM, winget is not on PATH, so resolve the newest App Installer package directly.
$winget = $null
$candidates = @(Get-ChildItem -Path "$env:ProgramFiles\WindowsApps" -Filter 'Microsoft.DesktopAppInstaller_*__8wekyb3d8bbwe' -Directory -ErrorAction SilentlyContinue |
    Where-Object { Test-Path -Path (Join-Path $_.FullName 'winget.exe') } |
    Sort-Object -Property @{ Expression = { try { [version]($_.Name.Split('_')[1]) } catch { [version]'0.0' } } } -Descending)
if ($candidates.Count -gt 0) {
    $winget = Join-Path $candidates[0].FullName 'winget.exe'
} else {
    $cmd = Get-Command -Name winget.exe -ErrorAction SilentlyContinue
    if ($cmd) { $winget = $cmd.Source }
}
if (-not $winget) {
    Write-Output 'SKIP: winget (App Installer) is not installed'
    exit 0
}

try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    $lines = @(& $winget upgrade --accept-source-agreements 2>&1 | ForEach-Object { "$_" })
} catch {
    Write-Output "ERROR: winget failed to run: $($_.Exception.Message)"
    exit 1
}

# Rows sit between the dashed separator under the header and the first blank or summary line.
$rows = @()
$sepIndex = -1
for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '^-{10,}\s*$') { $sepIndex = $i; break }
}
if ($sepIndex -ge 0) {
    for ($i = $sepIndex + 1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i].TrimEnd()
        if (-not $line.Trim()) { break }
        if ($line -match '^\d+\s+(upgrades?|package)') { break }
        $rows += $line
    }
} elseif (-not ($lines -match 'No (installed package|available upgrade|applicable update)')) {
    Write-Output 'ERROR: could not parse winget output'
    $lines | Where-Object { $_.Trim() } | Select-Object -Last 20 | Write-Output
    exit 1
}

$count = $rows.Count
$status = 0
if ($count -ge $UpdatesAlert) {
    Write-Output "ALERT: $count application upgrade(s) pending (alert threshold $UpdatesAlert)"
    $status = 1
} elseif ($count -ge $UpdatesWarn) {
    Write-Output "WARNING: $count application upgrade(s) pending (warning threshold $UpdatesWarn)"
    $status = 2
} else {
    Write-Output "OK: $count application upgrade(s) pending"
}
if ($count -gt 0) {
    $lines[$sepIndex - 1].Trim() | Write-Output
    $rows | Write-Output
}
exit $status
