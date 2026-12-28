<#
.SYNOPSIS
    Audit - Failed Logins
.DESCRIPTION
    Counts failed logon events (4625) in the Security log over a recent window and reports the top accounts and sources.
.NOTES
    Modifies:   No
    Timeout:    120
    Env:        FAILED_LOGIN_HOURS=24   Look-back window (hours)
    Env:        FAILED_LOGIN_WARN=10    Warning at or above this many failed logons
    Env:        FAILED_LOGIN_ALERT=20   Alert at or above this many failed logons
    Exit Codes: 0 OK | 1 Alert | 2 Warning
#>
$Hours      = if ($env:FAILED_LOGIN_HOURS) { [int]$env:FAILED_LOGIN_HOURS } else { 24 }
$LoginWarn  = if ($env:FAILED_LOGIN_WARN)  { [int]$env:FAILED_LOGIN_WARN }  else { 10 }
$LoginAlert = if ($env:FAILED_LOGIN_ALERT) { [int]$env:FAILED_LOGIN_ALERT } else { 20 }
$MaxEvents  = 5000

$since = (Get-Date).AddHours(-$Hours)
try {
    $events = @(Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 4625; StartTime = $since } -MaxEvents $MaxEvents -ErrorAction Stop)
} catch {
    if ($_.FullyQualifiedErrorId -match 'NoMatchingEventsFound') {
        $events = @()
    } else {
        Write-Output "ERROR: could not read the Security event log: $($_.Exception.Message)"
        exit 1
    }
}

$count = $events.Count
$countText = "$count"
if ($count -ge $MaxEvents) { $countText = "$MaxEvents+" }

$status = 0
if ($count -ge $LoginAlert) { $status = 1 }
elseif ($count -ge $LoginWarn) { $status = 2 }

switch ($status) {
    1 { Write-Output "ALERT: $countText failed logons in the last $Hours h (alert threshold $LoginAlert)" }
    2 { Write-Output "WARNING: $countText failed logons in the last $Hours h (warning threshold $LoginWarn)" }
    default { Write-Output "OK: $countText failed logons in the last $Hours h (below $LoginWarn)" }
}

if ($count -gt 0) {
    # 4625 properties: 5 TargetUserName, 6 TargetDomainName, 10 LogonType, 19 IpAddress
    $records = foreach ($evt in $events) {
        $props = $evt.Properties
        [PSCustomObject]@{
            Account   = '{0}\{1}' -f $props[6].Value, $props[5].Value
            LogonType = $props[10].Value
            Source    = $props[19].Value
        }
    }

    Write-Output 'Top accounts:'
    $records | Group-Object -Property Account | Sort-Object -Property Count -Descending | Select-Object -First 10 -Property Count, Name |
        Format-Table -AutoSize | Out-String -Width 200 | Write-Output

    Write-Output 'Top sources:'
    $records | Group-Object -Property Source | Sort-Object -Property Count -Descending | Select-Object -First 10 -Property Count, Name |
        Format-Table -AutoSize | Out-String -Width 200 | Write-Output

    Write-Output 'Most recent:'
    $events | Select-Object -First 10 | ForEach-Object {
        [PSCustomObject]@{
            Time      = $_.TimeCreated
            Account   = '{0}\{1}' -f $_.Properties[6].Value, $_.Properties[5].Value
            LogonType = $_.Properties[10].Value
            Source    = $_.Properties[19].Value
        }
    } | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
}
exit $status
