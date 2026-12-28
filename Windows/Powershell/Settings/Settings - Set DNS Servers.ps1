<#
.SYNOPSIS
    Settings - Set DNS Servers
.DESCRIPTION
    Sets the IPv4 DNS servers on every connected network adapter to the configured list and verifies the result.
.NOTES
    Modifies:   Yes
    Timeout:    60
    Env:        DNS_SERVERS=1.1.1.1,1.0.0.1   Comma-separated DNS server IPv4 addresses, in order of preference
    Exit Codes: 0 Applied or already set | 1 Failed | 2 Some adapters failed
#>
$ServerList = if ($env:DNS_SERVERS) { $env:DNS_SERVERS } else { '1.1.1.1,1.0.0.1' }
$DnsServers = @($ServerList -split '[,; ]+' | Where-Object { $_ })

foreach ($server in $DnsServers) {
    $parsed = $null
    if (-not [System.Net.IPAddress]::TryParse($server, [ref]$parsed) -or $parsed.AddressFamily -ne 'InterNetwork') {
        Write-Output "ERROR: '$server' in DNS_SERVERS is not a valid IPv4 address"
        exit 1
    }
}
if ($DnsServers.Count -eq 0) {
    Write-Output 'ERROR: DNS_SERVERS is empty'
    exit 1
}

try {
    $adapters = @(Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' })
} catch {
    Write-Output "ERROR: could not list network adapters: $($_.Exception.Message)"
    exit 1
}
if ($adapters.Count -eq 0) {
    Write-Output 'ERROR: no connected network adapters found'
    exit 1
}

$desired = $DnsServers -join ','
$changed = 0
$failed  = 0
$lines   = @()
foreach ($adapter in $adapters) {
    $current = (Get-DnsClientServerAddress -InterfaceIndex $adapter.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses -join ','
    if ($current -eq $desired) {
        $lines += "  $($adapter.Name): already $desired"
        continue
    }
    try {
        Set-DnsClientServerAddress -InterfaceIndex $adapter.InterfaceIndex -ServerAddresses $DnsServers -ErrorAction Stop
        $verify = (Get-DnsClientServerAddress -InterfaceIndex $adapter.InterfaceIndex -AddressFamily IPv4 -ErrorAction Stop).ServerAddresses -join ','
        if ($verify -ne $desired) { throw "verification returned '$verify'" }
        $changed++
        $lines += "  $($adapter.Name): changed from '$current' to $desired"
    } catch {
        $failed++
        $lines += "  $($adapter.Name): FAILED - $($_.Exception.Message)"
    }
}

$status = 0
if ($failed -eq $adapters.Count) {
    Write-Output "ERROR: could not set DNS servers on any adapter"
    $status = 1
} elseif ($failed -gt 0) {
    Write-Output "WARNING: DNS set to $desired on $changed adapter(s), $failed adapter(s) failed"
    $status = 2
} elseif ($changed -eq 0) {
    Write-Output "OK: all connected adapters already use $desired"
} else {
    Write-Output "OK: DNS set to $desired on $changed adapter(s)"
}
$lines | Write-Output
exit $status
