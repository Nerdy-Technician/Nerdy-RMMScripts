<#
.SYNOPSIS
    Check - Recent BSOD Events
.DESCRIPTION
    Searches the System log for bugcheck (blue screen) reports in a recent window and alerts when any are found.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        BSOD_DAYS=7   Look-back window (days)
    Exit Codes: 0 OK | 1 Alert
#>
$BsodDays = if ($env:BSOD_DAYS) { [int]$env:BSOD_DAYS } else { 7 }

$filter = @{
    LogName      = 'System'
    ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'
    Id           = 1001
    StartTime    = (Get-Date).AddDays(-$BsodDays)
}
try {
    $events = @(Get-WinEvent -FilterHashtable $filter -ErrorAction Stop)
} catch {
    if ($_.FullyQualifiedErrorId -match 'NoMatchingEventsFound') {
        $events = @()
    } else {
        Write-Output "ERROR: could not read the System event log: $($_.Exception.Message)"
        exit 1
    }
}

if ($events.Count -eq 0) {
    Write-Output "OK: no blue screen events in the last $BsodDays day(s)"
    exit 0
}

Write-Output "ALERT: $($events.Count) blue screen event(s) in the last $BsodDays day(s), most recent $($events[0].TimeCreated)"
$events | ForEach-Object {
    $text = "$($_.Message)" -replace '\s+', ' '
    $code = [regex]::Match($text, '0x[0-9a-fA-F]{8}(\s*\([^)]*\))?').Value
    [PSCustomObject]@{
        Time      = $_.TimeCreated
        BugCheck  = $code
    }
} | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit 1
