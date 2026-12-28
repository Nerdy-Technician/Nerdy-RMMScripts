<#
.SYNOPSIS
    Monitor - Disk IO Activity
.DESCRIPTION
    Samples busy time, queue length and IOPS for each physical disk and alerts when average busy time is above the thresholds.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        DISKIO_WARN=80     Warning threshold (% busy, average)
    Env:        DISKIO_ALERT=95    Alert threshold (% busy, average)
    Env:        DISKIO_SAMPLES=5   Number of one-second samples to average
    Exit Codes: 0 OK | 1 Alert | 2 Warning
#>
$DiskIoWarn    = if ($env:DISKIO_WARN)    { [int]$env:DISKIO_WARN }    else { 80 }
$DiskIoAlert   = if ($env:DISKIO_ALERT)   { [int]$env:DISKIO_ALERT }   else { 95 }
$DiskIoSamples = if ($env:DISKIO_SAMPLES) { [int]$env:DISKIO_SAMPLES } else { 5 }
if ($DiskIoSamples -lt 1) { $DiskIoSamples = 1 }

# CIM perf classes are used instead of Get-Counter because counter paths are localised.
# The first formatted sample is often zero, so it is taken as a primer and discarded.
$class = 'Win32_PerfFormattedData_PerfDisk_PhysicalDisk'
try {
    $null = Get-CimInstance -ClassName $class -ErrorAction Stop
    $samples = for ($i = 0; $i -lt $DiskIoSamples; $i++) {
        Start-Sleep -Seconds 1
        Get-CimInstance -ClassName $class -ErrorAction Stop | Where-Object { $_.Name -ne '_Total' }
    }
} catch {
    Write-Output "ERROR: could not read disk performance data: $($_.Exception.Message)"
    exit 1
}

if (-not $samples) {
    Write-Output 'SKIP: no physical disk performance counters are available'
    exit 0
}

$status = 0
$rows = foreach ($group in ($samples | Group-Object -Property Name)) {
    $idle = ($group.Group | Measure-Object -Property PercentIdleTime -Average).Average
    $busy = [math]::Round([math]::Max(0, 100 - $idle), 1)
    $level = 'OK'
    if ($busy -ge $DiskIoAlert) { $level = 'ALERT'; $status = 1 }
    elseif ($busy -ge $DiskIoWarn) { $level = 'WARNING'; if ($status -eq 0) { $status = 2 } }
    [PSCustomObject]@{
        Disk      = $group.Name
        Level     = $level
        BusyPct   = $busy
        AvgQueue  = [math]::Round(($group.Group | Measure-Object -Property CurrentDiskQueueLength -Average).Average, 1)
        ReadsSec  = [math]::Round(($group.Group | Measure-Object -Property DiskReadsPerSec -Average).Average, 1)
        WritesSec = [math]::Round(($group.Group | Measure-Object -Property DiskWritesPerSec -Average).Average, 1)
        ReadMBs   = [math]::Round(($group.Group | Measure-Object -Property DiskReadBytesPerSec -Average).Average / 1MB, 2)
        WriteMBs  = [math]::Round(($group.Group | Measure-Object -Property DiskWriteBytesPerSec -Average).Average / 1MB, 2)
    }
}

switch ($status) {
    1 { Write-Output "ALERT: one or more disks at or above $DiskIoAlert% busy over $DiskIoSamples s" }
    2 { Write-Output "WARNING: one or more disks at or above $DiskIoWarn% busy over $DiskIoSamples s" }
    default { Write-Output "OK: all disks below $DiskIoWarn% busy over $DiskIoSamples s" }
}
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
