<#
.SYNOPSIS
    Check - Duplicate IP Addresses
.DESCRIPTION
    Alerts when Windows has flagged a local IP address as a duplicate, and warns on recent address-conflict events (Tcpip 4199).
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        CONFLICT_LOOKBACK_HOURS=24   Hours of System log to search for address-conflict events
    Exit Codes: 0 OK | 1 Alert: an address is currently duplicate | 2 Warning: conflict logged recently
    Requires:   Windows 8 / Server 2012 or later
#>
$LookbackHours = if ($env:CONFLICT_LOOKBACK_HOURS) { [int]$env:CONFLICT_LOOKBACK_HOURS } else { 24 }

try {
    # Duplicate Address Detection marks a conflicting address with AddressState 'Duplicate'.
    $duplicates = @(Get-NetIPAddress -ErrorAction Stop | Where-Object { "$($_.AddressState)" -eq 'Duplicate' })
} catch {
    Write-Output "ERROR: could not read IP addresses: $($_.Exception.Message)"
    exit 1
}

$events = @()
try {
    $filter = @{
        LogName      = 'System'
        ProviderName = 'Tcpip'
        Id           = 4199
        StartTime    = (Get-Date).AddHours(-$LookbackHours)
    }
    $events = @(Get-WinEvent -FilterHashtable $filter -ErrorAction Stop)
} catch {
    if ($_.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*') {
        Write-Output "ERROR: could not read the System event log: $($_.Exception.Message)"
        exit 1
    }
}

if ($duplicates.Count -gt 0) {
    Write-Output "ALERT: $($duplicates.Count) IP address(es) currently in conflict on the network"
    $status = 1
} elseif ($events.Count -gt 0) {
    Write-Output "WARNING: $($events.Count) IP address conflict event(s) in the last $LookbackHours hour(s)"
    $status = 2
} else {
    Write-Output "OK: no duplicate IP addresses detected (last $LookbackHours hour(s) of events checked)"
    $status = 0
}

if ($duplicates.Count -gt 0) {
    $duplicates |
        Select-Object -Property InterfaceAlias, IPAddress, PrefixLength, AddressState, PrefixOrigin |
        Format-Table -AutoSize | Out-String -Width 200 | Write-Output
}
if ($events.Count -gt 0) {
    $events |
        Select-Object -First 10 -Property @{ Name = 'Time'; Expression = { $_.TimeCreated.ToString('yyyy-MM-dd HH:mm') } },
            @{ Name = 'Message'; Expression = { ($_.Message -split "`r?`n")[0] } } |
        Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Output
}
exit $status
