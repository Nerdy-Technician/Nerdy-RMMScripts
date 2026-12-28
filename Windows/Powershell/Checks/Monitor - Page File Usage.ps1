<#
.SYNOPSIS
    Monitor - Page File Usage
.DESCRIPTION
    Reports current and peak usage of each page file and alerts when usage is above the thresholds.
.NOTES
    Modifies:   No
    Timeout:    30
    Env:        PAGEFILE_WARN=60    Warning threshold (% used)
    Env:        PAGEFILE_ALERT=80   Alert threshold (% used)
    Exit Codes: 0 OK | 1 Alert | 2 Warning
#>
$PageWarn  = if ($env:PAGEFILE_WARN)  { [int]$env:PAGEFILE_WARN }  else { 60 }
$PageAlert = if ($env:PAGEFILE_ALERT) { [int]$env:PAGEFILE_ALERT } else { 80 }

try {
    $pageFiles = @(Get-CimInstance -ClassName Win32_PageFileUsage -ErrorAction Stop)
} catch {
    Write-Output "ERROR: could not read page file information: $($_.Exception.Message)"
    exit 1
}

$pageFiles = @($pageFiles | Where-Object { $_.AllocatedBaseSize -gt 0 })
if ($pageFiles.Count -eq 0) {
    Write-Output 'SKIP: no page file is configured'
    exit 0
}

$status = 0
$rows = foreach ($pf in $pageFiles) {
    $pct = [math]::Round(($pf.CurrentUsage / $pf.AllocatedBaseSize) * 100, 1)
    $level = 'OK'
    if ($pct -ge $PageAlert) { $level = 'ALERT'; $status = 1 }
    elseif ($pct -ge $PageWarn) { $level = 'WARNING'; if ($status -eq 0) { $status = 2 } }
    [PSCustomObject]@{
        PageFile    = $pf.Name
        Level       = $level
        UsedPct     = $pct
        UsedMB      = $pf.CurrentUsage
        PeakMB      = $pf.PeakUsage
        AllocatedMB = $pf.AllocatedBaseSize
    }
}

switch ($status) {
    1 { Write-Output "ALERT: page file usage at or above $PageAlert%" }
    2 { Write-Output "WARNING: page file usage at or above $PageWarn%" }
    default { Write-Output "OK: page file usage below $PageWarn%" }
}
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
