<#
.SYNOPSIS
    Security - Disable RDP UDP Transport
.DESCRIPTION
    Sets the Remote Desktop policy that forces RDP over TCP only (DisableUdpTransport=1) and verifies it; applies to new sessions.
.NOTES
    Modifies:   Yes
    Timeout:    30
    Exit Codes: 0 Applied or already set | 1 Failed
#>
$PolicyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services'
$ValueName = 'DisableUdpTransport'

function Get-PolicyValue {
    $props = Get-ItemProperty -Path $PolicyKey -Name $ValueName -ErrorAction SilentlyContinue
    if ($props) { return $props.$ValueName }
    return $null
}

if ((Get-PolicyValue) -eq 1) {
    Write-Output 'OK: RDP UDP transport is already disabled'
    exit 0
}

try {
    if (-not (Test-Path -Path $PolicyKey)) {
        New-Item -Path $PolicyKey -Force -ErrorAction Stop | Out-Null
    }
    New-ItemProperty -Path $PolicyKey -Name $ValueName -PropertyType DWord -Value 1 -Force -ErrorAction Stop | Out-Null
} catch {
    Write-Output "ERROR: could not set ${ValueName}: $($_.Exception.Message)"
    exit 1
}

if ((Get-PolicyValue) -ne 1) {
    Write-Output "ERROR: $ValueName did not verify as 1 after applying"
    exit 1
}

Write-Output 'OK: RDP UDP transport disabled (DisableUdpTransport=1); takes effect for new RDP sessions after Remote Desktop Services restarts'
exit 0
