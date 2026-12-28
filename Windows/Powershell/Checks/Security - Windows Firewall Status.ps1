<#
.SYNOPSIS
    Security - Windows Firewall Status
.DESCRIPTION
    Reads the effective Windows Firewall profiles, alerting when a required profile is off and warning when one allows inbound traffic by default.
.NOTES
    Modifies:   No
    Timeout:    30
    Env:        FW_REQUIRED_PROFILES=Domain,Private,Public   Profiles that must be enabled
    Fix:        Security - Enable Windows Firewall Profiles
    Exit Codes: 0 OK | 1 Alert | 2 Warning
    Requires:   Windows 8 / Server 2012+
#>
$RequiredRaw = if ($env:FW_REQUIRED_PROFILES) { $env:FW_REQUIRED_PROFILES } else { 'Domain,Private,Public' }
$Required = @($RequiredRaw -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })

if (-not (Get-Command -Name Get-NetFirewallProfile -ErrorAction SilentlyContinue)) {
    Write-Output 'SKIP: the NetSecurity PowerShell module is not available'
    exit 0
}

try {
    # ActiveStore is the effective policy, including Group Policy.
    $profiles = @(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop)
} catch {
    Write-Output "ERROR: could not read firewall profiles: $($_.Exception.Message)"
    exit 1
}

$disabled = @()
$allowInbound = @()
$rows = foreach ($fwProfile in $profiles) {
    $enabled = ("$($fwProfile.Enabled)" -eq 'True')
    $inbound = "$($fwProfile.DefaultInboundAction)"
    if (-not $enabled -and $Required -contains $fwProfile.Name) { $disabled += $fwProfile.Name }
    if ($enabled -and $inbound -eq 'Allow') { $allowInbound += $fwProfile.Name }
    [PSCustomObject]@{
        Profile  = $fwProfile.Name
        Enabled  = $enabled
        Inbound  = $inbound
        Outbound = "$($fwProfile.DefaultOutboundAction)"
    }
}

$status = 0
if ($disabled.Count -gt 0) {
    Write-Output "ALERT: Windows Firewall is off for profile(s): $($disabled -join ', ')"
    $status = 1
} elseif ($allowInbound.Count -gt 0) {
    Write-Output "WARNING: Windows Firewall allows inbound connections by default for: $($allowInbound -join ', ')"
    $status = 2
} else {
    Write-Output "OK: Windows Firewall is on for all required profiles ($($Required -join ', '))"
}
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
