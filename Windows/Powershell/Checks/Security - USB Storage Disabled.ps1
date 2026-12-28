<#
.SYNOPSIS
    Security - USB Storage Disabled
.DESCRIPTION
    Checks that USB mass storage is blocked via the USBSTOR driver (Start = 4) or the removable storage Deny All policy and alerts if not.
.NOTES
    Modifies:   No
    Timeout:    30
    Fix:        Security - Disable USB Storage
    Exit Codes: 0 OK | 1 Alert
#>
$usbKey    = 'HKLM:\SYSTEM\CurrentControlSet\Services\USBSTOR'
$policyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\RemovableStorageDevices'

$start = (Get-ItemProperty -Path $usbKey -Name Start -ErrorAction SilentlyContinue).Start
$denyAll = (Get-ItemProperty -Path $policyKey -Name Deny_All -ErrorAction SilentlyContinue).Deny_All

$startText = 'not set'
if ($null -ne $start) { $startText = "$start" }
$denyText = 'not set'
if ($null -ne $denyAll) { $denyText = "$denyAll" }

if ($start -eq 4) {
    Write-Output 'OK: USB mass storage driver is disabled (USBSTOR Start = 4)'
    $status = 0
} elseif ($denyAll -eq 1) {
    Write-Output 'OK: all removable storage access is denied by policy (Deny_All = 1)'
    $status = 0
} else {
    Write-Output "ALERT: USB mass storage is not disabled (USBSTOR Start = $startText, Deny_All = $denyText)"
    $status = 1
}
Write-Output "USBSTOR Start: $startText (4 = disabled, 3 = on demand)"
Write-Output "Deny_All:      $denyText"
exit $status
