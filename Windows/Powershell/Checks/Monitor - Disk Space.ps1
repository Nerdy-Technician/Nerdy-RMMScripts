<#
.SYNOPSIS
    Monitor - Disk Space
.DESCRIPTION
    Reports usage for every fixed drive and alerts when any drive is above the thresholds.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        DISK_WARN=75    Warning threshold (% used)
    Env:        DISK_ALERT=90   Alert threshold (% used)
    Exit Codes: 0 OK | 1 Alert | 2 Warning
#>
$DiskWarn  = if ($env:DISK_WARN)  { [int]$env:DISK_WARN }  else { 75 }
$DiskAlert = if ($env:DISK_ALERT) { [int]$env:DISK_ALERT } else { 90 }

try {
    $drives = Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType = 3' -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read drive information: $($_.Exception.Message)"
    exit 1
}

$status = 0
$rows = foreach ($drive in $drives) {
    if (-not $drive.Size) { continue }
    $pct = [math]::Round((($drive.Size - $drive.FreeSpace) / $drive.Size) * 100, 1)
    $level = 'OK'
    if ($pct -ge $DiskAlert) { $level = 'ALERT'; $status = 1 }
    elseif ($pct -ge $DiskWarn) { $level = 'WARNING'; if ($status -eq 0) { $status = 2 } }
    [PSCustomObject]@{
        Drive   = $drive.DeviceID
        Level   = $level
        UsedPct = $pct
        FreeGB  = [math]::Round($drive.FreeSpace / 1GB, 1)
        SizeGB  = [math]::Round($drive.Size / 1GB, 1)
    }
}

switch ($status) {
    1 { Write-Output "ALERT: one or more drives at or above $DiskAlert% used" }
    2 { Write-Output "WARNING: one or more drives at or above $DiskWarn% used" }
    default { Write-Output "OK: all drives below $DiskWarn% used" }
}
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
