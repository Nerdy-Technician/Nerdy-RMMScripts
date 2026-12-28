<#
.SYNOPSIS
    Check - Internet Connectivity
.DESCRIPTION
    Tests reachability of the configured hosts (ICMP, falling back to TCP 443) and DNS resolution; alerts when nothing is reachable.
.NOTES
    Modifies:   No
    Timeout:    90
    Env:        INTERNET_HOSTS=1.1.1.1,8.8.8.8,www.google.com   Comma-separated hosts to test
    Env:        DNS_TEST_NAME=www.microsoft.com                 Name that must resolve through DNS
    Exit Codes: 0 OK | 1 Alert: no host reachable | 2 Warning: some hosts unreachable or DNS failing
#>
$HostList    = if ($env:INTERNET_HOSTS) { $env:INTERNET_HOSTS } else { '1.1.1.1,8.8.8.8,www.google.com' }
$DnsTestName = if ($env:DNS_TEST_NAME)  { $env:DNS_TEST_NAME }  else { 'www.microsoft.com' }

$targets = @($HostList -split '[,;\s]+' | Where-Object { $_ })
if ($targets.Count -eq 0) {
    Write-Output 'ERROR: INTERNET_HOSTS contains no hosts'
    exit 1
}

# Returns $true when a TCP connection to the port succeeds within the timeout.
function Test-TcpPort {
    param([string]$ComputerName, [int]$Port, [int]$TimeoutMs = 3000)
    $client = New-Object -TypeName System.Net.Sockets.TcpClient
    try {
        $async = $client.BeginConnect($ComputerName, $Port, $null, $null)
        if (-not $async.AsyncWaitHandle.WaitOne($TimeoutMs)) { return $false }
        $client.EndConnect($async)
        return $true
    } catch {
        return $false
    } finally {
        $client.Close()
    }
}

try {
    $results = foreach ($target in $targets) {
        $method = 'unreachable'
        if (Test-Connection -ComputerName $target -Count 2 -Quiet -ErrorAction SilentlyContinue) {
            $method = 'ICMP'
        } elseif (Test-TcpPort -ComputerName $target -Port 443) {
            $method = 'TCP 443'
        }
        [PSCustomObject]@{
            Target    = $target
            Reachable = ($method -ne 'unreachable')
            Via       = $method
        }
    }

    $dnsOk = $false
    $dnsDetail = ''
    try {
        $answers = @(Resolve-DnsName -Name $DnsTestName -DnsOnly -NoHostsFile -QuickTimeout -ErrorAction Stop |
            Where-Object { $_.Type -eq 'A' -or $_.Type -eq 'AAAA' })
        if ($answers.Count -gt 0) {
            $dnsOk = $true
            $dnsDetail = ($answers | Select-Object -ExpandProperty IPAddress -First 3) -join ', '
        } else {
            $dnsDetail = 'no A/AAAA records returned'
        }
    } catch {
        $dnsDetail = $_.Exception.Message
    }
} catch {
    Write-Output "ERROR: connectivity test failed: $($_.Exception.Message)"
    exit 1
}

$up = @($results | Where-Object { $_.Reachable }).Count
$total = $results.Count

if ($up -eq 0) {
    Write-Output "ALERT: none of $total host(s) reachable"
    $status = 1
} elseif ($up -lt $total -or -not $dnsOk) {
    $problems = @()
    if ($up -lt $total) { $problems += "$($total - $up) of $total host(s) unreachable" }
    if (-not $dnsOk) { $problems += "DNS lookup of $DnsTestName failed" }
    Write-Output "WARNING: $($problems -join '; ')"
    $status = 2
} else {
    Write-Output "OK: all $total host(s) reachable and DNS resolving"
    $status = 0
}

$results | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
if ($dnsOk) {
    Write-Output "DNS: $DnsTestName -> $dnsDetail"
} else {
    Write-Output "DNS: $DnsTestName FAILED ($dnsDetail)"
}
exit $status
