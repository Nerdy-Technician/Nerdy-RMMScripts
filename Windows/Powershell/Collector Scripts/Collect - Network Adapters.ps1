<#
.SYNOPSIS
    Collect - Network Adapters
.DESCRIPTION
    Prints connected adapters on one line as "Name: IPv4 (MAC, speed)", separated by semicolons, for a custom field.
.NOTES
    Modifies:   No
    Timeout:    30
    Exit Codes: 0 Collected | 1 Could not read adapter information
    Requires:   Windows 8 / Server 2012 or later (NetAdapter module)
#>
try {
    $adapters = @(Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' } | Sort-Object -Property ifIndex)
} catch {
    Write-Output "ERROR: could not read network adapters: $($_.Exception.Message)"
    exit 1
}

if ($adapters.Count -eq 0) {
    Write-Output 'No connected adapters'
    exit 0
}

$entries = foreach ($adapter in $adapters) {
    $ips = @(Get-NetIPAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty IPAddress)
    $ipText = if ($ips.Count -gt 0) { $ips -join ', ' } else { 'no IPv4' }
    # Speed is in bits per second (UInt64); LinkSpeed is a display string.
    $speed = if ($adapter.Speed -ge 1000000000) {
        '{0:0.#} Gbps' -f ($adapter.Speed / 1000000000)
    } else {
        '{0:0} Mbps' -f ($adapter.Speed / 1000000)
    }
    "$($adapter.Name): $ipText ($($adapter.MacAddress), $speed)"
}

Write-Output ($entries -join '; ')
exit 0
