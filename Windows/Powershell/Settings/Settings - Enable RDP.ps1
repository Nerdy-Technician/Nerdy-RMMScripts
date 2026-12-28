<#
.SYNOPSIS
    Settings - Enable RDP
.DESCRIPTION
    Allows Remote Desktop connections with Network Level Authentication, enables the Remote Desktop firewall rules and verifies both.
.NOTES
    Modifies:   Yes
    Timeout:    60
    Env:        RDP_REQUIRE_NLA=1   Set to 0 to leave the Network Level Authentication setting unchanged
    Exit Codes: 0 Enabled or already enabled | 1 Failed
#>
$RequireNla = if ($env:RDP_REQUIRE_NLA) { $env:RDP_REQUIRE_NLA -ne '0' } else { $true }

$TsKey       = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
$RdpTcpKey   = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp'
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
    if ((Get-RegValue -Path $TsKey -Name 'fDenyTSConnections') -ne 0) {
        Set-ItemProperty -Path $TsKey -Name 'fDenyTSConnections' -Value 0 -Type DWord -ErrorAction Stop
        $changes += 'allowed RDP connections'
    }
    # A policy value of 1 would override the local setting and keep RDP denied
    if ((Get-RegValue -Path $TsPolicyKey -Name 'fDenyTSConnections') -eq 1) {
        Remove-ItemProperty -Path $TsPolicyKey -Name 'fDenyTSConnections' -ErrorAction Stop
        $changes += 'removed policy override'
    }
    if ($RequireNla -and (Get-RegValue -Path $RdpTcpKey -Name 'UserAuthentication') -ne 1) {
        Set-ItemProperty -Path $RdpTcpKey -Name 'UserAuthentication' -Value 1 -Type DWord -ErrorAction Stop
        $changes += 'required NLA'
    }

    $rules = @(Get-NetFirewallRule -Group $RdpRuleGroup -ErrorAction Stop)
    $disabledRules = @($rules | Where-Object { $_.Enabled -ne 'True' })
    if ($disabledRules.Count -gt 0) {
        $disabledRules | Enable-NetFirewallRule -ErrorAction Stop
        $changes += "enabled $($disabledRules.Count) firewall rule(s)"
    }

    $service = Get-Service -Name 'TermService' -ErrorAction Stop
    if ($service.StartType -eq 'Disabled') {
        Set-Service -Name 'TermService' -StartupType Manual -ErrorAction Stop
        $changes += 'set TermService to Manual'
    }
    if ($service.Status -ne 'Running') {
        Start-Service -Name 'TermService' -ErrorAction Stop
        $changes += 'started TermService'
    }
} catch {
    Write-Output "ERROR: could not enable RDP: $($_.Exception.Message)"
    exit 1
}

# Verify
$problems = @()
if ((Get-RegValue -Path $TsKey -Name 'fDenyTSConnections') -ne 0) { $problems += 'fDenyTSConnections is not 0' }
if ((Get-RegValue -Path $TsPolicyKey -Name 'fDenyTSConnections') -eq 1) { $problems += 'a policy still denies RDP' }
if ($RequireNla -and (Get-RegValue -Path $RdpTcpKey -Name 'UserAuthentication') -ne 1) { $problems += 'NLA is not required' }
$stillDisabled = @(Get-NetFirewallRule -Group $RdpRuleGroup -ErrorAction SilentlyContinue | Where-Object { $_.Enabled -ne 'True' })
if ($stillDisabled.Count -gt 0) { $problems += "$($stillDisabled.Count) Remote Desktop firewall rule(s) still disabled" }
if ((Get-Service -Name 'TermService').Status -ne 'Running') { $problems += 'TermService is not running' }

if ($problems.Count -gt 0) {
    Write-Output "ERROR: RDP enable did not verify: $($problems -join '; ')"
    exit 1
}

if ($changes.Count -eq 0) {
    Write-Output 'OK: RDP is already enabled and its firewall rules are on'
} else {
    Write-Output "OK: RDP enabled ($($changes -join ', '))"
}
exit 0
