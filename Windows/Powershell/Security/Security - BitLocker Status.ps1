<#
.SYNOPSIS
    Security - BitLocker Status
.DESCRIPTION
    Reports BitLocker encryption and protection status for every volume and alerts when the operating system drive is not protected.
.NOTES
    Modifies:   No
    Timeout:    60
    Exit Codes: 0 OS drive protected | 1 OS drive not protected or status unreadable
    Requires:   BitLocker feature (Windows Pro/Enterprise/Server)
#>
if (-not (Get-Command -Name 'Get-BitLockerVolume' -ErrorAction SilentlyContinue)) {
    Write-Output 'SKIP: BitLocker is not available on this system (Get-BitLockerVolume not found)'
    exit 0
}

try {
    $volumes = @(Get-BitLockerVolume -ErrorAction Stop)
} catch {
    Write-Output "ERROR: could not read BitLocker status: $($_.Exception.Message)"
    exit 1
}

$osVolume = $volumes | Where-Object { $_.VolumeType -eq 'OperatingSystem' } | Select-Object -First 1
if (-not $osVolume) {
    $osVolume = $volumes | Where-Object { $_.MountPoint -eq $env:SystemDrive } | Select-Object -First 1
}

$status = 0
if (-not $osVolume) {
    Write-Output "ALERT: could not find the operating system volume ($($env:SystemDrive))"
    $status = 1
} elseif ($osVolume.ProtectionStatus -ne 'On') {
    Write-Output "ALERT: BitLocker protection is $($osVolume.ProtectionStatus) on $($osVolume.MountPoint) ($($osVolume.VolumeStatus))"
    $status = 1
} else {
    Write-Output "OK: BitLocker protection is On for $($osVolume.MountPoint) ($($osVolume.EncryptionMethod))"
}

$volumes |
    Select-Object -Property MountPoint, VolumeType, VolumeStatus, ProtectionStatus, EncryptionMethod, EncryptionPercentage |
    Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
