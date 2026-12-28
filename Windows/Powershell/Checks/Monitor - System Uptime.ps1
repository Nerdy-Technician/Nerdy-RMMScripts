<#
.SYNOPSIS
    Monitor - System Uptime
.DESCRIPTION
    Reports time since the last boot and warns or alerts when the system has not been restarted within the thresholds.
.NOTES
    Modifies:   No
    Timeout:    30
    Env:        UPTIME_WARN_DAYS=30    Warning threshold (days since boot)
    Env:        UPTIME_ALERT_DAYS=60   Alert threshold (days since boot)
    Exit Codes: 0 OK | 1 Alert | 2 Warning
#>
$UptimeWarn  = if ($env:UPTIME_WARN_DAYS)  { [int]$env:UPTIME_WARN_DAYS }  else { 30 }
$UptimeAlert = if ($env:UPTIME_ALERT_DAYS) { [int]$env:UPTIME_ALERT_DAYS } else { 60 }

try {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read the last boot time: $($_.Exception.Message)"
    exit 1
}

$uptime = (Get-Date) - $os.LastBootUpTime
$days = [math]::Round($uptime.TotalDays, 1)
$text = '{0}d {1}h {2}m' -f $uptime.Days, $uptime.Hours, $uptime.Minutes

$status = 0
if ($days -ge $UptimeAlert) {
    Write-Output "ALERT: up for $days days (alert threshold $UptimeAlert days)"
    $status = 1
} elseif ($days -ge $UptimeWarn) {
    Write-Output "WARNING: up for $days days (warning threshold $UptimeWarn days)"
    $status = 2
} else {
    Write-Output "OK: up for $days days (below $UptimeWarn days)"
}
Write-Output "Last boot: $($os.LastBootUpTime) | Uptime: $text"
exit $status
