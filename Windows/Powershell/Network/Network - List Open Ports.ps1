<#
.SYNOPSIS
    Network - List Open Ports
.DESCRIPTION
    Lists listening TCP ports and bound UDP endpoints with the owning process name and PID.
.NOTES
    Modifies:   No
    Timeout:    60
    Exit Codes: 0 Listed | 1 Could not read connection information
    Requires:   Windows 8 / Server 2012 or later
#>
try {
    $tcp = @(Get-NetTCPConnection -State Listen -ErrorAction Stop)
    $udp = @(Get-NetUDPEndpoint -ErrorAction Stop)
} catch {
    Write-Output "ERROR: could not read listening ports: $($_.Exception.Message)"
    exit 1
}

$processNames = @{}
foreach ($process in Get-Process -ErrorAction SilentlyContinue) {
    $processNames[[int]$process.Id] = $process.ProcessName
}

function ConvertTo-PortRow {
    param($Endpoint, [string]$Protocol)
    $processId = [int]$Endpoint.OwningProcess
    $name = $processNames[$processId]
    if (-not $name) { $name = '?' }
    [PSCustomObject]@{
        Protocol = $Protocol
        Address  = $Endpoint.LocalAddress
        Port     = [int]$Endpoint.LocalPort
        PID      = $processId
        Process  = $name
    }
}

$rows = @()
$rows += foreach ($endpoint in $tcp) { ConvertTo-PortRow -Endpoint $endpoint -Protocol 'TCP' }
$rows += foreach ($endpoint in $udp) { ConvertTo-PortRow -Endpoint $endpoint -Protocol 'UDP' }
$rows = @($rows | Sort-Object -Property Protocol, Port, Address -Unique)

$tcpPorts = @($rows | Where-Object { $_.Protocol -eq 'TCP' } | Select-Object -ExpandProperty Port -Unique).Count
$udpPorts = @($rows | Where-Object { $_.Protocol -eq 'UDP' } | Select-Object -ExpandProperty Port -Unique).Count
Write-Output "OK: $tcpPorts TCP port(s) listening, $udpPorts UDP port(s) bound"
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit 0
