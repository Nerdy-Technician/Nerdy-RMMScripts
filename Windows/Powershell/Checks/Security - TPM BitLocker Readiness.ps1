<#
.SYNOPSIS
    Security - TPM BitLocker Readiness
.DESCRIPTION
    Checks that a TPM is present and ready and that BitLocker protects the OS drive, alerting on a missing TPM and warning when BitLocker is off.
.NOTES
    Modifies:   No
    Timeout:    60
    Exit Codes: 0 OK | 1 Alert | 2 Warning
    Requires:   Windows 8 / Server 2012+
#>
if (-not (Get-Command -Name Get-Tpm -ErrorAction SilentlyContinue)) {
    Write-Output 'SKIP: the TrustedPlatformModule PowerShell module is not available'
    exit 0
}

try {
    $tpm = Get-Tpm -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read TPM status: $($_.Exception.Message)"
    exit 1
}

$tpmVersion = ''
try {
    $tpmWmi = Get-CimInstance -Namespace 'root/cimv2/Security/MicrosoftTpm' -ClassName Win32_Tpm -ErrorAction Stop | Select-Object -First 1
    if ($tpmWmi) { $tpmVersion = ("$($tpmWmi.SpecVersion)" -split ',')[0].Trim() }
} catch {
    $tpmVersion = ''
}

$osDrive = $env:SystemDrive
$volume = $null
$bitLockerNote = ''
if (Get-Command -Name Get-BitLockerVolume -ErrorAction SilentlyContinue) {
    try {
        $volume = Get-BitLockerVolume -MountPoint $osDrive -ErrorAction Stop
    } catch {
        $bitLockerNote = "could not read BitLocker status: $($_.Exception.Message)"
    }
} else {
    $bitLockerNote = 'BitLocker is not available on this edition'
}

$protected = $false
if ($volume) { $protected = ("$($volume.ProtectionStatus)" -eq 'On') }

$status = 0
if (-not $tpm.TpmPresent) {
    Write-Output 'ALERT: no TPM is present (BitLocker with TPM protector is not possible)'
    $status = 1
} elseif (-not $tpm.TpmReady) {
    Write-Output 'ALERT: a TPM is present but not ready (enable or initialise it in firmware)'
    $status = 1
} elseif ($bitLockerNote) {
    Write-Output "WARNING: TPM is ready but $bitLockerNote"
    $status = 2
} elseif (-not $protected) {
    Write-Output "WARNING: TPM is ready but BitLocker protection is off on $osDrive"
    $status = 2
} else {
    Write-Output "OK: TPM is ready and BitLocker protects $osDrive"
}

Write-Output "TPM present: $($tpm.TpmPresent) | Ready: $($tpm.TpmReady) | Enabled: $($tpm.TpmEnabled) | Spec version: $tpmVersion"
if ($volume) {
    $volume | Select-Object -Property MountPoint, VolumeStatus, ProtectionStatus, EncryptionPercentage, EncryptionMethod,
        @{ Name = 'Protectors'; Expression = { ($_.KeyProtector | ForEach-Object { "$($_.KeyProtectorType)" }) -join ', ' } } |
        Format-Table -AutoSize | Out-String -Width 200 | Write-Output
}
exit $status
