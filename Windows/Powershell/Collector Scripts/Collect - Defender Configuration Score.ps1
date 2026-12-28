<#
.SYNOPSIS
    Collect - Defender Configuration Score
.DESCRIPTION
    Scores six Microsoft Defender protections and prints one value, e.g. "5/6 (missing: Tamper Protection)".
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        DEFENDER_SIG_MAX_AGE=3   Signatures older than this many days lose a point
    Exit Codes: 0 Collected (or Defender not available) | 1 Could not read Defender status
#>
$SigMaxAge = if ($env:DEFENDER_SIG_MAX_AGE) { [int]$env:DEFENDER_SIG_MAX_AGE } else { 3 }

if (-not (Get-Command -Name Get-MpComputerStatus -ErrorAction SilentlyContinue)) {
    Write-Output 'SKIP: Microsoft Defender cmdlets not available'
    exit 0
}

try {
    $mp = Get-MpComputerStatus -ErrorAction Stop
} catch {
    # Fails when Defender is disabled or replaced by a third-party antivirus.
    Write-Output "ERROR: could not read Defender status: $($_.Exception.Message)"
    exit 1
}

$checks = [ordered]@{
    'Antivirus'             = [bool]$mp.AntivirusEnabled
    'Real-time Protection'  = [bool]$mp.RealTimeProtectionEnabled
    'Behavior Monitoring'   = [bool]$mp.BehaviorMonitorEnabled
    'Download Scanning'     = [bool]$mp.IoavProtectionEnabled
    'Tamper Protection'     = [bool]$mp.IsTamperProtected
    "Signatures <= $SigMaxAge d" = ($mp.AntivirusSignatureAge -le $SigMaxAge)
}

$missing = @($checks.Keys | Where-Object { -not $checks[$_] })
$score = $checks.Count - $missing.Count

if ($missing.Count -eq 0) {
    Write-Output "$score/$($checks.Count) (all protections on)"
} else {
    Write-Output "$score/$($checks.Count) (missing: $($missing -join ', '))"
}
exit 0
