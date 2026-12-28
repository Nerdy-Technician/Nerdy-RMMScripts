<#
.SYNOPSIS
    Monitor - RAM Usage
.DESCRIPTION
    Reports physical memory usage, alerts above the thresholds and lists the processes using the most memory.
.NOTES
    Modifies:   No
    Timeout:    30
    Env:        RAM_WARN=65    Warning threshold (% used)
    Env:        RAM_ALERT=85   Alert threshold (% used)
    Exit Codes: 0 OK | 1 Alert | 2 Warning
#>
$RamWarn  = if ($env:RAM_WARN)  { [int]$env:RAM_WARN }  else { 65 }
$RamAlert = if ($env:RAM_ALERT) { [int]$env:RAM_ALERT } else { 85 }

try {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read memory information: $($_.Exception.Message)"
    exit 1
}

# Win32_OperatingSystem reports memory in KB.
$totalGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
$freeGB  = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
$used    = [math]::Round(($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / $os.TotalVisibleMemorySize * 100, 1)

$status = 0
if ($used -ge $RamAlert) {
    Write-Output "ALERT: RAM usage $used% (alert threshold $RamAlert%)"
    $status = 1
} elseif ($used -ge $RamWarn) {
    Write-Output "WARNING: RAM usage $used% (warning threshold $RamWarn%)"
    $status = 2
} else {
    Write-Output "OK: RAM usage $used% (below $RamWarn%)"
}
Write-Output "Total: $totalGB GB | Free: $freeGB GB"

Write-Output 'Top processes by working set:'
Get-Process -ErrorAction SilentlyContinue |
    Sort-Object -Property WorkingSet64 -Descending |
    Select-Object -First 5 |
    ForEach-Object {
        [PSCustomObject]@{
            Process      = $_.ProcessName
            PID          = $_.Id
            WorkingSetMB = [math]::Round($_.WorkingSet64 / 1MB, 0)
        }
    } | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
