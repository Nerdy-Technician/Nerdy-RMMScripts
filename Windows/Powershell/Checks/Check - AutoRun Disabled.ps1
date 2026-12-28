<#
.SYNOPSIS
    Check - AutoRun Disabled
.DESCRIPTION
    Checks the machine AutoRun policy and alerts unless AutoRun is disabled for all drive types (NoDriveTypeAutoRun = 0xFF).
.NOTES
    Modifies:   No
    Timeout:    30
    Fix:        Settings - Disable AutoRun
    Exit Codes: 0 OK | 1 Alert
#>
$key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'

try {
    $props = $null
    if (Test-Path -Path $key) { $props = Get-ItemProperty -Path $key -ErrorAction Stop }
} catch {
    Write-Output "ERROR: could not read $key : $($_.Exception.Message)"
    exit 1
}

$driveTypes = $null
$noAutorun = $null
if ($props) {
    $driveTypes = $props.NoDriveTypeAutoRun
    $noAutorun = $props.NoAutorun
}

$driveTypesText = 'not set'
if ($null -ne $driveTypes) { $driveTypesText = '0x{0:X2} ({0})' -f [int]$driveTypes }
$noAutorunText = 'not set'
if ($null -ne $noAutorun) { $noAutorunText = "$noAutorun" }

if ($null -ne $driveTypes -and ([int]$driveTypes -band 0xFF) -eq 0xFF) {
    Write-Output 'OK: AutoRun is disabled for all drive types'
    $status = 0
} else {
    Write-Output "ALERT: AutoRun is not disabled for all drive types (NoDriveTypeAutoRun = $driveTypesText, expected 0xFF)"
    $status = 1
}
Write-Output "NoDriveTypeAutoRun: $driveTypesText"
Write-Output "NoAutorun:          $noAutorunText"
exit $status
