<#
.SYNOPSIS
    Check - Windows Activation
.DESCRIPTION
    Reports the Windows license status, alerting when unlicensed or in notification mode and warning while in a grace period.
.NOTES
    Modifies:   No
    Timeout:    90
    Exit Codes: 0 OK | 1 Alert | 2 Warning
#>
$windowsAppId = '55c92734-d682-4d71-983e-d6ec3f16059f'
$filter = "ApplicationID = '$windowsAppId' AND PartialProductKey IS NOT NULL"

try {
    $licenses = @(Get-CimInstance -ClassName SoftwareLicensingProduct -Filter $filter -ErrorAction Stop)
} catch {
    Write-Output "ERROR: could not query licensing information: $($_.Exception.Message)"
    exit 1
}

if ($licenses.Count -eq 0) {
    Write-Output 'ALERT: no Windows product key is installed'
    exit 1
}

$statusNames = @{
    0 = 'Unlicensed'; 1 = 'Licensed'; 2 = 'OOB Grace'; 3 = 'OOT Grace'
    4 = 'Non-Genuine Grace'; 5 = 'Notification'; 6 = 'Extended Grace'
}
$lic = $licenses | Sort-Object -Property @{ Expression = { $_.LicenseStatus -eq 1 } } -Descending | Select-Object -First 1
$code = [int]$lic.LicenseStatus
$name = $statusNames[$code]
if (-not $name) { $name = "Unknown ($code)" }
$graceDays = [math]::Round($lic.GracePeriodRemaining / 1440, 1)

$status = 0
if ($code -eq 1) {
    Write-Output "OK: Windows is activated ($($lic.Name))"
} elseif ($code -in @(2, 3, 4, 6)) {
    Write-Output "WARNING: Windows is not activated: $name, $graceDays day(s) of grace remaining"
    $status = 2
} else {
    Write-Output "ALERT: Windows is not activated: $name"
    $status = 1
}
Write-Output "Product:     $($lic.Name)"
Write-Output "Description: $($lic.Description)"
Write-Output "Status:      $name"
Write-Output "Key ending:  $($lic.PartialProductKey)"
exit $status
