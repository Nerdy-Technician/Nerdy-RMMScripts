<#
.SYNOPSIS
    Network - Show IP Addresses
.DESCRIPTION
    Shows active IPv4 and IPv6 addresses per interface with prefix, origin (DHCP/manual) and default gateway.
.NOTES
    Modifies:   No
    Timeout:    30
    Exit Codes: 0 Listed | 1 Could not read IP configuration
    Requires:   Windows 8 / Server 2012 or later
#>
try {
    $addresses = @(Get-NetIPAddress -ErrorAction Stop | Where-Object {
        "$($_.AddressState)" -eq 'Preferred' -and $_.InterfaceAlias -notlike 'Loopback*'
    })
    $defaultRoutes = @(Get-NetRoute -ErrorAction Stop | Where-Object { $_.DestinationPrefix -eq '0.0.0.0/0' -or $_.DestinationPrefix -eq '::/0' })
} catch {
    Write-Output "ERROR: could not read IP configuration: $($_.Exception.Message)"
    exit 1
}

$rows = foreach ($address in $addresses) {
    $gateways = @($defaultRoutes | Where-Object {
        $_.InterfaceIndex -eq $address.InterfaceIndex -and $_.AddressFamily -eq $address.AddressFamily
    } | Select-Object -ExpandProperty NextHop -Unique)
    [PSCustomObject]@{
        Interface = $address.InterfaceAlias
        Family    = "$($address.AddressFamily)"
        Address   = "$($address.IPAddress)/$($address.PrefixLength)"
        Origin    = "$($address.PrefixOrigin)"
        Gateway   = ($gateways -join ', ')
    }
}
$rows = @($rows | Sort-Object -Property Interface, Family, Address)

Write-Output "OK: $($rows.Count) active IP address(es)"
if ($rows.Count -gt 0) {
    $rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
}
exit 0
