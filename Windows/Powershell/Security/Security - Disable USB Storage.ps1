<#
.SYNOPSIS
    Security - Disable USB Storage
.DESCRIPTION
    Disables the USB mass storage driver (USBSTOR Start=4) so USB drives no longer mount, and verifies the setting.
.NOTES
    Modifies:   Yes
    Timeout:    30
    Exit Codes: 0 Disabled or already disabled | 1 Failed
#>
$ServiceKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\USBSTOR'
$Disabled   = 4

function Get-UsbStorStart {
    $props = Get-ItemProperty -Path $ServiceKey -Name 'Start' -ErrorAction SilentlyContinue
    if ($props) { return $props.Start }
    return $null
}

if (-not (Test-Path -Path $ServiceKey)) {
    Write-Output 'ERROR: USBSTOR service key not found; cannot disable USB storage'
    exit 1
}

$current = Get-UsbStorStart
if ($current -eq $Disabled) {
    Write-Output 'OK: USB mass storage is already disabled (USBSTOR Start=4)'
    exit 0
}

try {
    Set-ItemProperty -Path $ServiceKey -Name 'Start' -Value $Disabled -Type DWord -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not set USBSTOR Start=4: $($_.Exception.Message)"
    exit 1
}

if ((Get-UsbStorStart) -ne $Disabled) {
    Write-Output 'ERROR: USBSTOR Start did not verify as 4 after applying'
    exit 1
}

Write-Output "OK: USB mass storage disabled (USBSTOR Start changed from $current to 4); already-connected drives stay mounted until removed"
exit 0
