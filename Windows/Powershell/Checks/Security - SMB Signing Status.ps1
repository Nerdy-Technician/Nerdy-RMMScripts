<#
.SYNOPSIS
    Security - SMB Signing Status
.DESCRIPTION
    Checks whether SMB signing is required by the SMB server and, optionally, the SMB client and alerts if not.
.NOTES
    Modifies:   No
    Timeout:    30
    Env:        SMB_CHECK_CLIENT=1   Also require client-side signing (1 = yes, 0 = server only)
    Fix:        Security - Enforce SMB Signing
    Exit Codes: 0 OK | 1 Alert
    Requires:   Windows 8 / Server 2012+
#>
$CheckClient = if ($env:SMB_CHECK_CLIENT) { [int]$env:SMB_CHECK_CLIENT } else { 1 }

if (-not (Get-Command -Name Get-SmbServerConfiguration -ErrorAction SilentlyContinue)) {
    Write-Output 'SKIP: the SmbShare PowerShell module is not available'
    exit 0
}

try {
    $server = Get-SmbServerConfiguration -ErrorAction Stop
    $client = Get-SmbClientConfiguration -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read SMB configuration: $($_.Exception.Message)"
    exit 1
}

$problems = @()
if (-not $server.RequireSecuritySignature) { $problems += 'server' }
if ($CheckClient -eq 1 -and -not $client.RequireSecuritySignature) { $problems += 'client' }

if ($problems.Count -gt 0) {
    Write-Output "ALERT: SMB signing is not required on the $($problems -join ' and ') (exposed to NTLM relay)"
    $status = 1
} elseif ($CheckClient -eq 1) {
    Write-Output 'OK: SMB signing is required on both server and client'
    $status = 0
} else {
    Write-Output 'OK: SMB signing is required on the server'
    $status = 0
}
@(
    [PSCustomObject]@{ Side = 'Server'; Required = $server.RequireSecuritySignature; Enabled = $server.EnableSecuritySignature }
    [PSCustomObject]@{ Side = 'Client'; Required = $client.RequireSecuritySignature; Enabled = $client.EnableSecuritySignature }
) | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
