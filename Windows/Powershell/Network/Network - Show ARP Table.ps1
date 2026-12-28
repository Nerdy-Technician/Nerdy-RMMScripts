<#
.SYNOPSIS
    Network - Show ARP Table
.DESCRIPTION
    Shows the IPv4 neighbour (ARP) cache per interface, excluding unreachable and multicast/broadcast entries.
.NOTES
    Modifies:   No
    Timeout:    30
    Exit Codes: 0 Listed | 1 Could not read the neighbour cache
    Requires:   Windows 8 / Server 2012 or later
#>
try {
    $neighbors = @(Get-NetNeighbor -AddressFamily IPv4 -ErrorAction Stop | Where-Object {
        "$($_.State)" -ne 'Unreachable' -and
        $_.LinkLayerAddress -and
        $_.LinkLayerAddress -notmatch '^(00-){5}00$|^(FF-){5}FF$|^01-00-5E-'
    })
} catch {
    Write-Output "ERROR: could not read the ARP table: $($_.Exception.Message)"
    exit 1
}

Write-Output "OK: $($neighbors.Count) ARP entr(ies)"
if ($neighbors.Count -gt 0) {
    $neighbors |
        Sort-Object -Property InterfaceAlias, @{ Expression = { [version]$_.IPAddress } } |
        Select-Object -Property InterfaceAlias, IPAddress, LinkLayerAddress, State |
        Format-Table -AutoSize | Out-String -Width 200 | Write-Output
}
exit 0
