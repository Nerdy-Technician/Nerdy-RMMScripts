<#
.SYNOPSIS
    Network - Show Routes
.DESCRIPTION
    Shows the routing table with next hop, interface and effective metric, excluding host and multicast routes by default.
.NOTES
    Modifies:   No
    Timeout:    30
    Env:        ROUTE_FAMILY=IPv4   IPv4, IPv6 or All
    Env:        ROUTE_ALL=0         Set to 1 to include host (/32, /128) and multicast routes
    Exit Codes: 0 Listed | 1 Could not read the routing table
    Requires:   Windows 8 / Server 2012 or later
#>
$RouteFamily = if ($env:ROUTE_FAMILY) { $env:ROUTE_FAMILY } else { 'IPv4' }
$RouteAll    = ($env:ROUTE_ALL -eq '1')

if (@('IPv4', 'IPv6', 'All') -notcontains $RouteFamily) {
    Write-Output "ERROR: ROUTE_FAMILY must be IPv4, IPv6 or All (got '$RouteFamily')"
    exit 1
}

try {
    if ($RouteFamily -eq 'All') {
        $routes = @(Get-NetRoute -ErrorAction Stop)
    } else {
        $routes = @(Get-NetRoute -AddressFamily $RouteFamily -ErrorAction Stop)
    }
    $interfaceMetrics = @{}
    foreach ($interface in Get-NetIPInterface -ErrorAction Stop) {
        $interfaceMetrics["$($interface.ifIndex)-$($interface.AddressFamily)"] = [int]$interface.InterfaceMetric
    }
} catch {
    Write-Output "ERROR: could not read the routing table: $($_.Exception.Message)"
    exit 1
}

if (-not $RouteAll) {
    $routes = @($routes | Where-Object {
        $_.DestinationPrefix -notmatch '/(32|128)$' -and
        $_.DestinationPrefix -notmatch '^(22[4-9]|23\d)\.|^ff00::' -and
        $_.DestinationPrefix -ne '255.255.255.255/32'
    })
}

$rows = foreach ($route in $routes) {
    $ifMetric = $interfaceMetrics["$($route.ifIndex)-$($route.AddressFamily)"]
    [PSCustomObject]@{
        Destination = $route.DestinationPrefix
        NextHop     = $route.NextHop
        Interface   = $route.InterfaceAlias
        Metric      = ([int]$route.RouteMetric + [int]$ifMetric)
        Protocol    = "$($route.Protocol)"
    }
}
$rows = @($rows | Sort-Object -Property Destination, Metric)

Write-Output "OK: $($rows.Count) route(s) ($RouteFamily)"
if ($rows.Count -gt 0) {
    $rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
}
exit 0
