<#
.SYNOPSIS
    Collect - Entra Join Status
.DESCRIPTION
    Prints the device join type (Entra, Hybrid, Domain, Workgroup), tenant and Entra device ID from dsregcmd /status.
.NOTES
    Modifies:   No
    Timeout:    30
    Exit Codes: 0 Collected | 1 Could not collect
    Requires:   Windows 10+
#>
# WorkplaceJoined is per user; run as SYSTEM it reflects the SYSTEM context and is normally NO.
$dsregcmd = Join-Path -Path $env:SystemRoot -ChildPath 'System32\dsregcmd.exe'
if (-not (Test-Path -Path $dsregcmd)) {
    Write-Output "ERROR: dsregcmd.exe not found (requires Windows 10 or later)"
    exit 1
}

try {
    $output = & $dsregcmd /status 2>&1
} catch {
    Write-Output "ERROR: dsregcmd /status failed: $($_.Exception.Message)"
    exit 1
}
if ($LASTEXITCODE -ne 0 -or -not $output) {
    Write-Output "ERROR: dsregcmd /status returned exit code $LASTEXITCODE"
    exit 1
}

$state = @{}
foreach ($line in $output) {
    $m = [regex]::Match([string]$line, '^\s*([A-Za-z]+)\s*:\s*(.*?)\s*$')
    if ($m.Success -and -not $state.ContainsKey($m.Groups[1].Value)) {
        $state[$m.Groups[1].Value] = $m.Groups[2].Value
    }
}

$aad       = $state['AzureAdJoined'] -eq 'YES'
$domain    = $state['DomainJoined'] -eq 'YES'
$workplace = $state['WorkplaceJoined'] -eq 'YES'

if ($aad -and $domain) { $joinType = 'Hybrid Joined' }
elseif ($aad) { $joinType = 'Entra Joined' }
elseif ($domain) { $joinType = 'Domain Joined' }
elseif ($workplace) { $joinType = 'Workplace Registered' }
else { $joinType = 'Not Joined' }

$parts = @($joinType)
if ($domain -and $state['DomainName']) { $parts += "Domain: $($state['DomainName'])" }
if ($state['TenantName']) { $parts += "Tenant: $($state['TenantName'])" }
elseif ($aad -and $state['TenantId']) { $parts += "Tenant: $($state['TenantId'])" }
if ($state['DeviceId']) { $parts += "Device: $($state['DeviceId'])" }

Write-Output ($parts -join ' | ')
exit 0
