<#
.SYNOPSIS
    Monitor - Windows Defender Status
.DESCRIPTION
    Checks Microsoft Defender antivirus and real-time protection state and the age of its definitions.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        DEFENDER_SIG_WARN_DAYS=1    Warning when definitions are older than this (days)
    Env:        DEFENDER_SIG_ALERT_DAYS=3   Alert when definitions are older than this (days)
    Fix:        Security - Enable Defender Protection
    Exit Codes: 0 OK | 1 Alert | 2 Warning
    Requires:   Microsoft Defender (Defender PowerShell module)
#>
$SigWarnDays  = if ($env:DEFENDER_SIG_WARN_DAYS)  { [int]$env:DEFENDER_SIG_WARN_DAYS }  else { 1 }
$SigAlertDays = if ($env:DEFENDER_SIG_ALERT_DAYS) { [int]$env:DEFENDER_SIG_ALERT_DAYS } else { 3 }

if (-not (Get-Command -Name Get-MpComputerStatus -ErrorAction SilentlyContinue)) {
    Write-Output 'SKIP: the Microsoft Defender PowerShell module is not available'
    exit 0
}

$service = Get-Service -Name WinDefend -ErrorAction SilentlyContinue
if (-not $service) {
    Write-Output 'SKIP: Microsoft Defender Antivirus is not installed'
    exit 0
}
if ($service.Status -ne 'Running') {
    Write-Output "SKIP: Microsoft Defender Antivirus service is $($service.Status) (another antivirus may be active)"
    exit 0
}

try {
    $mp = Get-MpComputerStatus -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read Defender status: $($_.Exception.Message)"
    exit 1
}

$mode = "$($mp.AMRunningMode)"
if ($mode -and $mode -ne 'Normal') {
    Write-Output "SKIP: Microsoft Defender is running in '$mode' (another antivirus is primary)"
    exit 0
}

$sigAge = [math]::Round(((Get-Date) - $mp.AntivirusSignatureLastUpdated).TotalDays, 1)

$status = 0
if (-not $mp.AntivirusEnabled) {
    Write-Output 'ALERT: Microsoft Defender antivirus is disabled'
    $status = 1
} elseif (-not $mp.RealTimeProtectionEnabled) {
    Write-Output 'ALERT: Microsoft Defender real-time protection is disabled'
    $status = 1
} elseif ($sigAge -gt $SigAlertDays) {
    Write-Output "ALERT: Defender definitions are $sigAge day(s) old (alert above $SigAlertDays)"
    $status = 1
} elseif ($sigAge -gt $SigWarnDays) {
    Write-Output "WARNING: Defender definitions are $sigAge day(s) old (warning above $SigWarnDays)"
    $status = 2
} else {
    Write-Output "OK: Defender real-time protection on, definitions $sigAge day(s) old"
}
[PSCustomObject]@{
    RunningMode        = $mode
    AntivirusEnabled   = $mp.AntivirusEnabled
    RealTimeProtection = $mp.RealTimeProtectionEnabled
    TamperProtected    = $mp.IsTamperProtected
    SignatureVersion   = $mp.AntivirusSignatureVersion
    SignatureUpdated   = $mp.AntivirusSignatureLastUpdated
    EngineVersion      = $mp.AMEngineVersion
    QuickScanAge       = $mp.QuickScanAge
} | Format-List | Out-String -Width 200 | Write-Output
exit $status
