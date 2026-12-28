<#
.SYNOPSIS
    Network - Show DNS Config
.DESCRIPTION
    Shows the DNS servers and connection-specific suffix configured on each connected interface.
.NOTES
    Modifies:   No
    Timeout:    30
    Exit Codes: 0 Listed | 1 Could not read DNS client configuration
    Requires:   Windows 8 / Server 2012 or later
#>
try {
    $servers  = @(Get-DnsClientServerAddress -ErrorAction Stop)
    $clients  = @(Get-DnsClient -ErrorAction Stop)
    $upIndexes = @(Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' } | Select-Object -ExpandProperty ifIndex)
} catch {
    Write-Output "ERROR: could not read DNS configuration: $($_.Exception.Message)"
    exit 1
}

$suffixes = @{}
foreach ($client in $clients) { $suffixes[[int]$client.InterfaceIndex] = $client.ConnectionSpecificSuffix }

$rows = foreach ($index in ($servers | Select-Object -ExpandProperty InterfaceIndex -Unique)) {
    if ($upIndexes -notcontains $index) { continue }
    $entries = @($servers | Where-Object { $_.InterfaceIndex -eq $index })
    $ipv4 = @($entries | Where-Object { $_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses })
    $ipv6 = @($entries | Where-Object { $_.AddressFamily -eq 23 } | ForEach-Object { $_.ServerAddresses })
    [PSCustomObject]@{
        Interface   = $entries[0].InterfaceAlias
        IPv4Servers = ($ipv4 -join ', ')
        IPv6Servers = ($ipv6 -join ', ')
        Suffix      = $suffixes[[int]$index]
    }
}
$rows = @($rows)

$global = ''
try {
    $global = (Get-DnsClientGlobalSetting -ErrorAction Stop).SuffixSearchList -join ', '
} catch {
    Write-Verbose "Could not read global DNS settings: $($_.Exception.Message)"
}

Write-Output "OK: DNS configuration for $($rows.Count) connected interface(s)"
if ($rows.Count -gt 0) {
    $rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
}
if ($global) { Write-Output "Suffix search list: $global" }
exit 0
