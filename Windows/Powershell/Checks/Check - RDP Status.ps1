<#
.SYNOPSIS
    Check - RDP Status
.DESCRIPTION
    Reports whether Remote Desktop is enabled, whether NLA is required and the listening port, and alerts on an unexpected or insecure state.
.NOTES
    Modifies:   No
    Timeout:    30
    Env:        RDP_EXPECTED=any   Expected RDP state: any, enabled or disabled
    Exit Codes: 0 OK | 1 Alert
#>
$RdpExpected = if ($env:RDP_EXPECTED) { $env:RDP_EXPECTED.Trim().ToLower() } else { 'any' }
if ($RdpExpected -notin @('any', 'enabled', 'disabled')) {
    Write-Output "ERROR: RDP_EXPECTED must be any, enabled or disabled (got '$RdpExpected')"
    exit 1
}

$tsKey  = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
$rdpKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp'
$tsPolicyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services'

try {
    $ts  = Get-ItemProperty -Path $tsKey -ErrorAction Stop
    $rdp = Get-ItemProperty -Path $rdpKey -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read Remote Desktop settings: $($_.Exception.Message)"
    exit 1
}
$policy = Get-ItemProperty -Path $tsPolicyKey -ErrorAction SilentlyContinue

# Group Policy values override the local settings when present.
$deny = $ts.fDenyTSConnections
if ($policy -and $null -ne $policy.fDenyTSConnections) { $deny = $policy.fDenyTSConnections }
$nla = $rdp.UserAuthentication
if ($policy -and $null -ne $policy.UserAuthentication) { $nla = $policy.UserAuthentication }
$port = $rdp.PortNumber
if ($null -eq $port) { $port = 3389 }

$enabled = ($deny -eq 0)
$nlaRequired = ($nla -eq 1)

$status = 0
if ($RdpExpected -eq 'disabled' -and $enabled) {
    Write-Output "ALERT: Remote Desktop is enabled but expected disabled (port $port, NLA required: $nlaRequired)"
    $status = 1
} elseif ($RdpExpected -eq 'enabled' -and -not $enabled) {
    Write-Output 'ALERT: Remote Desktop is disabled but expected enabled'
    $status = 1
} elseif ($enabled -and -not $nlaRequired) {
    Write-Output "ALERT: Remote Desktop is enabled without Network Level Authentication (port $port)"
    $status = 1
} elseif ($enabled) {
    Write-Output "OK: Remote Desktop is enabled with NLA required (port $port)"
} else {
    Write-Output 'OK: Remote Desktop is disabled'
}
Write-Output "RDP enabled:  $enabled"
Write-Output "NLA required: $nlaRequired"
Write-Output "Port:         $port"
exit $status
