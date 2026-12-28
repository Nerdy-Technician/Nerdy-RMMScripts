<#
.SYNOPSIS
    Network - Add Hosts File Entry
.DESCRIPTION
    Ensures the hosts file maps HOSTS_NAME to HOSTS_IP, disabling conflicting entries for that name; no change if already present.
.NOTES
    Modifies:   Yes
    Timeout:    30
    Env:        HOSTS_IP=     IP address to map (required)
    Env:        HOSTS_NAME=   Host name to map to HOSTS_IP (required)
    Exit Codes: 0 Entry added or already present | 1 Failed
#>
$EntryIP   = if ($env:HOSTS_IP)   { $env:HOSTS_IP.Trim() }   else { '' }
$EntryName = if ($env:HOSTS_NAME) { $env:HOSTS_NAME.Trim() } else { '' }

$HostsFile = Join-Path -Path $env:SystemRoot -ChildPath 'System32\drivers\etc\hosts'

if (-not $EntryIP -or -not $EntryName) {
    Write-Output 'ERROR: HOSTS_IP and HOSTS_NAME must both be set'
    exit 1
}
$parsedIP = $null
if (-not [System.Net.IPAddress]::TryParse($EntryIP, [ref]$parsedIP)) {
    Write-Output "ERROR: HOSTS_IP '$EntryIP' is not a valid IP address"
    exit 1
}
if ($EntryName -notmatch '^(?=.{1,253}$)[A-Za-z0-9]([A-Za-z0-9\-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9\-]{0,61}[A-Za-z0-9])?)*$') {
    Write-Output "ERROR: HOSTS_NAME '$EntryName' is not a valid host name"
    exit 1
}

try {
    $lines = @()
    if (Test-Path -LiteralPath $HostsFile) {
        $lines = @(Get-Content -LiteralPath $HostsFile -ErrorAction Stop)
    }

    $present = $false
    $conflicts = 0
    $stamp = Get-Date -Format 'yyyy-MM-dd'
    $newLines = foreach ($line in $lines) {
        $content = ($line -split '#', 2)[0].Trim()
        if ($content) {
            $fields = @($content -split '\s+')
            $names = @($fields | Select-Object -Skip 1)
            if ($names -contains $EntryName) {
                if ($fields[0] -eq $EntryIP) {
                    $present = $true
                } else {
                    # Same name pointing elsewhere: comment it out so the new mapping wins.
                    $conflicts++
                    "# Disabled by RMM $stamp (replaced by $EntryIP): $line"
                    continue
                }
            }
        }
        $line
    }

    if ($present -and $conflicts -eq 0) {
        Write-Output "OK: hosts file already maps $EntryName to $EntryIP, no change made"
        exit 0
    }

    Copy-Item -LiteralPath $HostsFile -Destination "$HostsFile.bak" -Force -ErrorAction SilentlyContinue
    $output = @($newLines)
    if (-not $present) { $output += "$EntryIP`t$EntryName" }
    # UTF-8 without BOM: a BOM can make Windows ignore the first line of the hosts file.
    [System.IO.File]::WriteAllLines($HostsFile, [string[]]$output, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false))
    Clear-DnsClientCache -ErrorAction SilentlyContinue
} catch {
    Write-Output "ERROR: could not update the hosts file: $($_.Exception.Message)"
    exit 1
}

$message = "OK: hosts file now maps $EntryName to $EntryIP"
if ($conflicts -gt 0) { $message += " ($conflicts conflicting line(s) commented out)" }
Write-Output $message
Write-Output "Backup of the previous file: $HostsFile.bak"
exit 0
