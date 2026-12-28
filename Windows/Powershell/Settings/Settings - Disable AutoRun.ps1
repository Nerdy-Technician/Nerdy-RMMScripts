<#
.SYNOPSIS
    Settings - Disable AutoRun
.DESCRIPTION
    Disables AutoRun/AutoPlay for all drive types machine-wide (NoDriveTypeAutoRun=0xFF, NoAutorun=1) and verifies the policy.
.NOTES
    Modifies:   Yes
    Timeout:    30
    Exit Codes: 0 Applied or already set | 1 Failed
#>
$PolicyKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
$Desired = [ordered]@{
    NoDriveTypeAutoRun = 0xFF
    NoAutorun          = 1
}

function Get-PolicyValue {
    param([string]$Name)
    $props = Get-ItemProperty -Path $PolicyKey -Name $Name -ErrorAction SilentlyContinue
    if ($props) { return $props.$Name }
    return $null
}

$changed = @()
try {
    if (-not (Test-Path -Path $PolicyKey)) {
        New-Item -Path $PolicyKey -Force -ErrorAction Stop | Out-Null
    }
    foreach ($name in $Desired.Keys) {
        if ((Get-PolicyValue -Name $name) -ne $Desired[$name]) {
            New-ItemProperty -Path $PolicyKey -Name $name -PropertyType DWord -Value $Desired[$name] -Force -ErrorAction Stop | Out-Null
            $changed += $name
        }
    }
} catch {
    Write-Output "ERROR: could not apply AutoRun policy: $($_.Exception.Message)"
    exit 1
}

foreach ($name in $Desired.Keys) {
    if ((Get-PolicyValue -Name $name) -ne $Desired[$name]) {
        Write-Output "ERROR: $name did not verify as $($Desired[$name]) after applying"
        exit 1
    }
}

if ($changed.Count -eq 0) {
    Write-Output 'OK: AutoRun is already disabled for all drive types'
} else {
    Write-Output "OK: AutoRun disabled for all drive types (set: $($changed -join ', '))"
}
exit 0
