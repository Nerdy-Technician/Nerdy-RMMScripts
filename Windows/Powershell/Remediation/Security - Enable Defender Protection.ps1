<#
.SYNOPSIS
    Security - Enable Defender Protection
.DESCRIPTION
    Fix for Checks/Monitor - Windows Defender Status and Check - Antivirus Status: turns on Defender real-time protection, updates signatures and verifies.
.NOTES
    Modifies:   Yes
    Timeout:    600
    Env:        DEFENDER_MAX_SIG_AGE_DAYS=2  Signatures older than this many days after the update count as a partial fix
    Exit Codes: 0 Protected or already protected | 1 Failed | 2 Partly fixed (e.g. signature update failed)
    Requires:   Microsoft Defender Antivirus
#>
$MaxSigAge = if ($env:DEFENDER_MAX_SIG_AGE_DAYS) { [int]$env:DEFENDER_MAX_SIG_AGE_DAYS } else { 2 }

# Do not touch Defender when a third-party antivirus is the primary product
$thirdParty = @()
try {
    $thirdParty = @(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName AntiVirusProduct -ErrorAction Stop |
        Where-Object { $_.displayName -notmatch 'Windows Defender|Microsoft Defender' -and ('{0:X6}' -f $_.productState).Substring(2, 2) -match '^1' })
} catch {
    $null = $_  # SecurityCenter2 does not exist on Windows Server
}
if ($thirdParty.Count -gt 0) {
    Write-Output "SKIP: third-party antivirus is active ($(($thirdParty | ForEach-Object { $_.displayName }) -join ', ')); Defender left unchanged"
    exit 0
}

try {
    $mpStatus = Get-MpComputerStatus -ErrorAction Stop
} catch {
    Write-Output "ERROR: Microsoft Defender is not available: $($_.Exception.Message)"
    exit 1
}
if ($mpStatus.AMRunningMode -and $mpStatus.AMRunningMode -notin @('Normal', 'Not running')) {
    Write-Output "SKIP: Defender is running in '$($mpStatus.AMRunningMode)'; another antivirus is primary"
    exit 0
}

$actions = New-Object System.Collections.Generic.List[string]
$notes   = New-Object System.Collections.Generic.List[string]

$service = Get-Service -Name WinDefend -ErrorAction SilentlyContinue
if ($service -and $service.Status -ne 'Running') {
    try {
        Start-Service -Name WinDefend -ErrorAction Stop
        $actions.Add('started WinDefend')
    } catch {
        Write-Output "ERROR: could not start the WinDefend service: $($_.Exception.Message)"
        exit 1
    }
}

# Policy that forces protection off wins over Set-MpPreference; report it rather than fight it
$policyRoot = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender'
$rtPolicy   = Get-ItemProperty -Path "$policyRoot\Real-Time Protection" -ErrorAction SilentlyContinue
if ($rtPolicy.DisableRealtimeMonitoring -eq 1) { $notes.Add('policy DisableRealtimeMonitoring=1 is set') }
if ((Get-ItemProperty -Path $policyRoot -ErrorAction SilentlyContinue).DisableAntiSpyware -eq 1) { $notes.Add('policy DisableAntiSpyware=1 is set') }

try {
    $pref = Get-MpPreference -ErrorAction Stop
    if ($pref.DisableRealtimeMonitoring) { Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop; $actions.Add('enabled real-time monitoring') }
    if ($pref.DisableBehaviorMonitoring) { Set-MpPreference -DisableBehaviorMonitoring $false -ErrorAction Stop; $actions.Add('enabled behaviour monitoring') }
    if ($pref.DisableIOAVProtection)     { Set-MpPreference -DisableIOAVProtection $false -ErrorAction Stop; $actions.Add('enabled download scanning (IOAV)') }
} catch {
    Write-Output "ERROR: could not change Defender preferences: $($_.Exception.Message)"
    if ($notes.Count -gt 0) { Write-Output "NOTE: $($notes -join '; ')" }
    exit 1
}

$sigUpdated = $true
try {
    Update-MpSignature -ErrorAction Stop
    $actions.Add('updated signatures')
} catch {
    $sigUpdated = $false
    $notes.Add("signature update failed: $($_.Exception.Message)")
}

Start-Sleep -Seconds 5
try {
    $after = Get-MpComputerStatus -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not verify Defender status: $($_.Exception.Message)"
    exit 1
}

$rows = [PSCustomObject]@{
    RealTime       = $after.RealTimeProtectionEnabled
    Behavior       = $after.BehaviorMonitorEnabled
    IOAV           = $after.IoavProtectionEnabled
    Antivirus      = $after.AntivirusEnabled
    SignatureAge   = $after.AntivirusSignatureAge
    SignatureVer   = $after.AntivirusSignatureVersion
    TamperProtect  = $after.IsTamperProtected
}
$changed = if ($actions.Count -gt 0) { $actions -join '; ' } else { 'no changes needed' }

if (-not $after.RealTimeProtectionEnabled -or -not $after.AntivirusEnabled) {
    Write-Output "ERROR: real-time protection is still off after the change ($changed)"
    $status = 1
} elseif (-not $sigUpdated -or $after.AntivirusSignatureAge -gt $MaxSigAge) {
    Write-Output "WARNING: real-time protection on, but signatures are $($after.AntivirusSignatureAge) day(s) old ($changed)"
    $status = 2
} else {
    Write-Output "OK: Defender real-time protection on and signatures current ($changed)"
    $status = 0
}
if ($notes.Count -gt 0) { Write-Output "NOTE: $($notes -join '; ')" }
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
