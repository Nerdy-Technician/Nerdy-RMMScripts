<#
.SYNOPSIS
    Check - NTP Sync
.DESCRIPTION
    Checks that Windows Time is synchronising from an external or domain source and that the last sync is recent.
.NOTES
    Modifies:   No
    Timeout:    30
    Env:        NTP_MAX_SYNC_HOURS=24   Warn when the last successful sync is older than this (hours)
    Fix:        Maintain - Resync Time
    Exit Codes: 0 OK | 1 Alert | 2 Warning
#>
$MaxSyncHours = if ($env:NTP_MAX_SYNC_HOURS) { [int]$env:NTP_MAX_SYNC_HOURS } else { 24 }

function Get-W32Value {
    param([string[]]$Lines, [string]$Name)
    foreach ($line in $Lines) {
        $m = [regex]::Match($line, '^\s*' + [regex]::Escape($Name) + '\s*:\s*(.*)$')
        if ($m.Success) { return $m.Groups[1].Value.Trim() }
    }
    return $null
}

try {
    $service = Get-Service -Name W32Time -ErrorAction Stop
} catch {
    Write-Output "ALERT: Windows Time service (W32Time) is not installed: $($_.Exception.Message)"
    exit 1
}
if ($service.Status -ne 'Running') {
    Write-Output "ALERT: Windows Time service is $($service.Status)"
    exit 1
}

$lines = @(& w32tm.exe /query /status 2>&1 | ForEach-Object { "$_" })
if ($LASTEXITCODE -ne 0) {
    Write-Output 'ALERT: Windows Time service did not answer w32tm /query /status'
    $lines | Write-Output
    exit 1
}

$source   = Get-W32Value -Lines $lines -Name 'Source'
$stratum  = Get-W32Value -Lines $lines -Name 'Stratum'
$offset   = Get-W32Value -Lines $lines -Name 'Phase Offset'
$lastSync = Get-W32Value -Lines $lines -Name 'Last Successful Sync Time'

$syncTime = [datetime]::MinValue
$syncKnown = $false
if ($lastSync) { $syncKnown = [datetime]::TryParse($lastSync, [ref]$syncTime) }

$status = 0
if (-not $source -or $source -match 'Local CMOS Clock|Free-running') {
    Write-Output "ALERT: clock is not synchronised to an external time source (Source: $source)"
    $status = 1
} elseif ($syncKnown -and ((Get-Date) - $syncTime).TotalHours -gt $MaxSyncHours) {
    $age = [math]::Round(((Get-Date) - $syncTime).TotalHours, 1)
    Write-Output "WARNING: last successful time sync was $age h ago from $source (limit $MaxSyncHours h)"
    $status = 2
} elseif (-not $syncKnown) {
    Write-Output "WARNING: syncing from $source but the last successful sync time is unknown ($lastSync)"
    $status = 2
} else {
    Write-Output "OK: time synchronised from $source (last sync $lastSync)"
}
Write-Output "Source:     $source"
Write-Output "Stratum:    $stratum"
Write-Output "Offset:     $offset"
Write-Output "Last sync:  $lastSync"
exit $status
