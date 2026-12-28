<#
.SYNOPSIS
    Check - Windows Update Status
.DESCRIPTION
    Searches Windows Update for pending software updates, alerting on critical updates and warning on any other pending update or required reboot.
.NOTES
    Modifies:   No
    Timeout:    900
    Fix:        Maintain - Reset Windows Update Components
    Exit Codes: 0 OK | 1 Alert | 2 Warning
#>
try {
    $session = New-Object -ComObject Microsoft.Update.Session -ErrorAction Stop
    $searcher = $session.CreateUpdateSearcher()
    $result = $searcher.Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
} catch {
    Write-Output "ERROR: could not query Windows Update: $($_.Exception.Message)"
    exit 1
}

$rebootRequired = $false
try {
    $rebootRequired = [bool](New-Object -ComObject Microsoft.Update.SystemInfo -ErrorAction Stop).RebootRequired
} catch {
    $rebootRequired = $false
}

$updates = @()
for ($i = 0; $i -lt $result.Updates.Count; $i++) {
    $update = $result.Updates.Item($i)
    $kb = @($update.KBArticleIDs | ForEach-Object { "KB$_" }) -join ','
    $severity = $update.MsrcSeverity
    if (-not $severity) { $severity = 'Unspecified' }
    $updates += [PSCustomObject]@{
        Severity = $severity
        KB       = $kb
        Title    = $update.Title
    }
}
$critical = @($updates | Where-Object { $_.Severity -eq 'Critical' })
$total = $updates.Count

$status = 0
if ($critical.Count -gt 0) {
    Write-Output "ALERT: $($critical.Count) critical update(s) pending ($total total)"
    $status = 1
} elseif ($total -gt 0) {
    Write-Output "WARNING: $total update(s) pending"
    $status = 2
} elseif ($rebootRequired) {
    Write-Output 'WARNING: no updates pending but a reboot is required to finish installing updates'
    $status = 2
} else {
    Write-Output 'OK: no pending Windows updates'
}
Write-Output "Reboot required: $rebootRequired"
if ($total -gt 0) {
    $updates | Sort-Object -Property Severity, Title | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
}
exit $status
