<#
.SYNOPSIS
    Settings - Disable RDP
.DESCRIPTION
    Denies Remote Desktop connections (fDenyTSConnections=1), disables the Remote Desktop firewall rules and verifies both.
.NOTES
    Modifies:   Yes
    Timeout:    60
    Exit Codes: 0 Disabled or already disabled | 1 Failed
#>
$TsKey       = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
$TsPolicyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services'
# Locale-independent group name of the built-in "Remote Desktop" firewall rules
$RdpRuleGroup = '@FirewallAPI.dll,-28752'

function Get-RegValue {
    param([string]$Path, [string]$Name)
    $props = Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
    if ($props) { return $props.$Name }
    return $null
}

$changes = @()
try {
    if ((Get-RegValue -Path $TsKey -Name 'fDenyTSConnections') -ne 1) {
        Set-ItemProperty -Path $TsKey -Name 'fDenyTSConnections' -Value 1 -Type DWord -ErrorAction Stop
        $changes += 'denied RDP connections'
    }
    # A policy value of 0 would override the local setting and keep RDP allowed
    $policyBefore = Get-RegValue -Path $TsPolicyKey -Name 'fDenyTSConnections'
    if ($null -ne $policyBefore -and $policyBefore -ne 1) {
        Remove-ItemProperty -Path $TsPolicyKey -Name 'fDenyTSConnections' -ErrorAction Stop
        $changes += 'removed policy override'
    }

    $rules = @(Get-NetFirewallRule -Group $RdpRuleGroup -ErrorAction SilentlyContinue)
    $enabledRules = @($rules | Where-Object { $_.Enabled -eq 'True' })
    if ($enabledRules.Count -gt 0) {
        $enabledRules | Disable-NetFirewallRule -ErrorAction Stop
        $changes += "disabled $($enabledRules.Count) firewall rule(s)"
    }
} catch {
    Write-Output "ERROR: could not disable RDP: $($_.Exception.Message)"
    exit 1
}

# Verify
$problems = @()
if ((Get-RegValue -Path $TsKey -Name 'fDenyTSConnections') -ne 1) { $problems += 'fDenyTSConnections is not 1' }
$policyValue = Get-RegValue -Path $TsPolicyKey -Name 'fDenyTSConnections'
if ($null -ne $policyValue -and $policyValue -ne 1) { $problems += 'a policy still allows RDP' }
$stillEnabled = @(Get-NetFirewallRule -Group $RdpRuleGroup -ErrorAction SilentlyContinue | Where-Object { $_.Enabled -eq 'True' })
if ($stillEnabled.Count -gt 0) { $problems += "$($stillEnabled.Count) Remote Desktop firewall rule(s) still enabled" }

if ($problems.Count -gt 0) {
    Write-Output "ERROR: RDP disable did not verify: $($problems -join '; ')"
    exit 1
}

if ($changes.Count -eq 0) {
    Write-Output 'OK: RDP is already disabled and its firewall rules are off'
} else {
    Write-Output "OK: RDP disabled ($($changes -join ', ')); existing sessions stay connected until they log off"
}
exit 0
