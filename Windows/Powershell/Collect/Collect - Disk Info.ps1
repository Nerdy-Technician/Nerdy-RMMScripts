<#
.SYNOPSIS
    Collect - Disk Info
.DESCRIPTION
    Lists every physical disk with model, bus and media type, size and health status.
.NOTES
    Modifies:   No
    Timeout:    60
    Exit Codes: 0 Collected | 1 Could not read disk information
    Requires:   Windows 8 / Server 2012 or later (Storage module)
#>
try {
    $disks = @(Get-PhysicalDisk -ErrorAction Stop | Sort-Object -Property DeviceId)
} catch {
    Write-Output "ERROR: could not read physical disk information: $($_.Exception.Message)"
    exit 1
}

if ($disks.Count -eq 0) {
    Write-Output 'No physical disks found'
    exit 0
}

$totalGB = 0
$rows = foreach ($disk in $disks) {
    $sizeGB = [math]::Round($disk.Size / 1GB, 1)
    $totalGB += $sizeGB
    [PSCustomObject]@{
        Disk        = $disk.DeviceId
        Model       = $disk.FriendlyName
        BusType     = $disk.BusType
        MediaType   = $disk.MediaType
        SizeGB      = $sizeGB
        Health      = $disk.HealthStatus
        Operational = ($disk.OperationalStatus -join ', ')
        Serial      = ("$($disk.SerialNumber)").Trim()
    }
}

$unhealthy = @($disks | Where-Object { "$($_.HealthStatus)" -ne 'Healthy' }).Count
Write-Output "$($disks.Count) physical disk(s), $([math]::Round($totalGB, 1)) GB total, $unhealthy not healthy"
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit 0
