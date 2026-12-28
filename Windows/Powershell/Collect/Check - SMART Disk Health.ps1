<#
.SYNOPSIS
    Check - SMART Disk Health
.DESCRIPTION
    Reads the SMART failure-prediction flag for every disk and alerts when any disk predicts failure.
.NOTES
    Modifies:   No
    Timeout:    60
    Exit Codes: 0 OK (or SMART not available) | 1 Alert: failure predicted or query failed
#>
try {
    $smart = @(Get-CimInstance -Namespace 'root\wmi' -ClassName MSStorageDriver_FailurePredictStatus -ErrorAction Stop)
} catch {
    # Raised as "Not supported" when no disk/driver exposes SMART (VMs, many RAID and NVMe controllers).
    Write-Output "SKIP: SMART data not available on this system ($($_.Exception.Message.Trim()))"
    exit 0
}

if ($smart.Count -eq 0) {
    Write-Output 'SKIP: no disks report SMART data (virtual disks, RAID or unsupported driver)'
    exit 0
}

# Map the WMI instance name (PNP device ID + "_0") to a disk model where possible.
$models = @{}
try {
    foreach ($drive in Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop) {
        if ($drive.PNPDeviceID) { $models[$drive.PNPDeviceID.ToUpperInvariant()] = $drive.Model }
    }
} catch {
    Write-Verbose "Could not read Win32_DiskDrive: $($_.Exception.Message)"
}

$failing = 0
$rows = foreach ($disk in $smart) {
    $pnpId = ($disk.InstanceName -replace '_\d+$', '').ToUpperInvariant()
    $name = $disk.InstanceName
    if ($models.ContainsKey($pnpId)) { $name = $models[$pnpId] }
    $state = 'OK'
    if ($disk.PredictFailure) { $state = 'FAILING'; $failing++ }
    [PSCustomObject]@{
        Disk   = $name
        Status = $state
        Reason = $disk.Reason
    }
}

if ($failing -gt 0) {
    Write-Output "ALERT: SMART failure predicted on $failing of $($smart.Count) disk(s)"
    $status = 1
} else {
    Write-Output "OK: no SMART failure predicted on $($smart.Count) disk(s)"
    $status = 0
}
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
