<#
.SYNOPSIS
    Collect - Uptime
.DESCRIPTION
    Prints time since the last boot as a single value, e.g. "3d 4h 12m", for a collector task or custom field.
.NOTES
    Modifies:   No
    Timeout:    30
    Exit Codes: 0 Collected | 1 Could not read boot time
#>
try {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read boot time: $($_.Exception.Message)"
    exit 1
}

$uptime = (Get-Date) - $os.LastBootUpTime
Write-Output ('{0}d {1}h {2}m' -f $uptime.Days, $uptime.Hours, $uptime.Minutes)
exit 0
