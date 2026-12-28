<#
.SYNOPSIS
    Monitor - Event Log Error Rate
.DESCRIPTION
    Counts Critical and Error events in the System and Application logs over a recent window and lists the noisiest sources.
.NOTES
    Modifies:   No
    Timeout:    120
    Env:        EVENTLOG_HOURS=1    Look-back window (hours)
    Env:        EVENTLOG_WARN=25    Warning at or above this many events
    Env:        EVENTLOG_ALERT=50   Alert at or above this many events
    Exit Codes: 0 OK | 1 Alert | 2 Warning
#>
$EventHours = if ($env:EVENTLOG_HOURS) { [int]$env:EVENTLOG_HOURS } else { 1 }
$EventWarn  = if ($env:EVENTLOG_WARN)  { [int]$env:EVENTLOG_WARN }  else { 25 }
$EventAlert = if ($env:EVENTLOG_ALERT) { [int]$env:EVENTLOG_ALERT } else { 50 }

$filter = @{
    LogName   = 'System', 'Application'
    Level     = 1, 2
    StartTime = (Get-Date).AddHours(-$EventHours)
}
try {
    $events = @(Get-WinEvent -FilterHashtable $filter -ErrorAction Stop)
} catch {
    if ($_.FullyQualifiedErrorId -match 'NoMatchingEventsFound') {
        $events = @()
    } else {
        Write-Output "ERROR: could not read the event logs: $($_.Exception.Message)"
        exit 1
    }
}

$count = $events.Count
$status = 0
if ($count -ge $EventAlert) {
    Write-Output "ALERT: $count critical/error events in the last $EventHours h (alert threshold $EventAlert)"
    $status = 1
} elseif ($count -ge $EventWarn) {
    Write-Output "WARNING: $count critical/error events in the last $EventHours h (warning threshold $EventWarn)"
    $status = 2
} else {
    Write-Output "OK: $count critical/error events in the last $EventHours h (below $EventWarn)"
}

if ($count -gt 0) {
    Write-Output 'Top sources:'
    $events | Group-Object -Property LogName, ProviderName, Id | Sort-Object -Property Count -Descending | Select-Object -First 10 | ForEach-Object {
        $first = $_.Group[0]   # Get-WinEvent returns newest first within a log
        [PSCustomObject]@{
            Count    = $_.Count
            Log      = $first.LogName
            Source   = $first.ProviderName
            EventId  = $first.Id
            LastSeen = $first.TimeCreated
        }
    } | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
}
exit $status
