<#
.SYNOPSIS
    Monitor - CPU Usage
.DESCRIPTION
    Averages total CPU utilisation over several samples, alerts above the thresholds and lists the busiest processes.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        CPU_WARN=65     Warning threshold (% average)
    Env:        CPU_ALERT=85    Alert threshold (% average)
    Env:        CPU_SAMPLES=5   Number of one-second samples to average
    Exit Codes: 0 OK | 1 Alert | 2 Warning
#>
$CpuWarn    = if ($env:CPU_WARN)    { [int]$env:CPU_WARN }    else { 65 }
$CpuAlert   = if ($env:CPU_ALERT)   { [int]$env:CPU_ALERT }   else { 85 }
$CpuSamples = if ($env:CPU_SAMPLES) { [int]$env:CPU_SAMPLES } else { 5 }
if ($CpuSamples -lt 1) { $CpuSamples = 1 }

try {
    $readings = for ($i = 0; $i -lt $CpuSamples; $i++) {
        if ($i -gt 0) { Start-Sleep -Seconds 1 }
        (Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop | Measure-Object -Property LoadPercentage -Average).Average
    }
    $cpu = [math]::Round(($readings | Measure-Object -Average).Average, 1)
} catch {
    Write-Output "ERROR: could not read CPU load: $($_.Exception.Message)"
    exit 1
}

$status = 0
if ($cpu -ge $CpuAlert) {
    Write-Output "ALERT: CPU usage $cpu% (alert threshold $CpuAlert%)"
    $status = 1
} elseif ($cpu -ge $CpuWarn) {
    Write-Output "WARNING: CPU usage $cpu% (warning threshold $CpuWarn%)"
    $status = 2
} else {
    Write-Output "OK: CPU usage $cpu% (below $CpuWarn%)"
}

try {
    $cores = [int]$env:NUMBER_OF_PROCESSORS
    if ($cores -lt 1) { $cores = 1 }
    $top = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfProc_Process -ErrorAction Stop |
        Where-Object { $_.Name -ne '_Total' -and $_.Name -ne 'Idle' } |
        Sort-Object -Property PercentProcessorTime -Descending |
        Select-Object -First 5 |
        ForEach-Object {
            [PSCustomObject]@{
                Process = $_.Name
                PID     = $_.IDProcess
                CpuPct  = [math]::Round($_.PercentProcessorTime / $cores, 1)
            }
        }
    Write-Output 'Top processes:'
    $top | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
} catch {
    Write-Output "Top processes unavailable: $($_.Exception.Message)"
}
exit $status
