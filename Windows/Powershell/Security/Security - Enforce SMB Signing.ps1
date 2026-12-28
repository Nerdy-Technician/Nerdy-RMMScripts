<#
.SYNOPSIS
    Security - Enforce SMB Signing
.DESCRIPTION
    Requires SMB signing on both the SMB server and client to prevent NTLM relay attacks, and verifies the result.
.NOTES
    Modifies:   Yes
    Timeout:    60
    Exit Codes: 0 Enforced or already enforced | 1 Failed
    Requires:   Windows 8 / Server 2012+
#>

# Script help above must stay separated from the first function by blank lines.

function Get-SmbSigningState {
    $server = Get-SmbServerConfiguration -ErrorAction Stop
    $client = Get-SmbClientConfiguration -ErrorAction Stop
    [PSCustomObject]@{
        ServerRequired = [bool]$server.RequireSecuritySignature
        ServerEnabled  = [bool]$server.EnableSecuritySignature
        ClientRequired = [bool]$client.RequireSecuritySignature
        ClientEnabled  = [bool]$client.EnableSecuritySignature
    }
}

function Test-SigningEnforced {
    param($State)
    return ($State.ServerRequired -and $State.ServerEnabled -and $State.ClientRequired -and $State.ClientEnabled)
}

try {
    $before = Get-SmbSigningState
} catch {
    Write-Output "ERROR: could not read SMB configuration: $($_.Exception.Message)"
    exit 1
}

if (Test-SigningEnforced -State $before) {
    Write-Output 'OK: SMB signing is already required on server and client'
    exit 0
}

$changes = @()
try {
    if (-not ($before.ServerRequired -and $before.ServerEnabled)) {
        Set-SmbServerConfiguration -RequireSecuritySignature $true -EnableSecuritySignature $true -Force -Confirm:$false -ErrorAction Stop
        $changes += 'server'
    }
    if (-not ($before.ClientRequired -and $before.ClientEnabled)) {
        Set-SmbClientConfiguration -RequireSecuritySignature $true -EnableSecuritySignature $true -Force -Confirm:$false -ErrorAction Stop
        $changes += 'client'
    }
    $after = Get-SmbSigningState
} catch {
    Write-Output "ERROR: could not apply SMB signing: $($_.Exception.Message)"
    exit 1
}

if (-not (Test-SigningEnforced -State $after)) {
    Write-Output 'ERROR: SMB signing did not verify as required after applying'
    $after | Format-List | Out-String | Write-Output
    exit 1
}

Write-Output "OK: SMB signing now required on $($changes -join ' and '); applies to new SMB connections"
exit 0
