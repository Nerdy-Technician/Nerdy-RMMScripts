<#
.SYNOPSIS
    Maintain - Resync Time
.DESCRIPTION
    Fix for Checks/Check - NTP Sync: configures the Windows Time source, restarts w32time, forces a resync and reports the clock offset.
.NOTES
    Modifies:   Yes
    Timeout:    120
    Env:        NTP_SERVERS=time.windows.com  Comma-separated NTP servers for standalone machines and the PDC
    Env:        NTP_MODE=auto                 auto (domain members follow the domain hierarchy), manual (always use NTP_SERVERS) or domain
    Env:        NTP_MAX_OFFSET=5              Offset in seconds above which the result counts as a partial fix
    Exit Codes: 0 Synced | 1 Failed | 2 Partly fixed (offset unknown or above NTP_MAX_OFFSET)
#>
$NtpServers = if ($env:NTP_SERVERS) { $env:NTP_SERVERS } else { 'time.windows.com' }
$NtpMode    = if ($env:NTP_MODE) { $env:NTP_MODE.ToLower() } else { 'auto' }
$MaxOffset  = if ($env:NTP_MAX_OFFSET) { [double]$env:NTP_MAX_OFFSET } else { 5 }
$W32tm      = Join-Path -Path $env:SystemRoot -ChildPath 'System32\w32tm.exe'

if ($NtpMode -notin @('auto', 'manual', 'domain')) {
    Write-Output "ERROR: NTP_MODE must be auto, manual or domain (got '$NtpMode')"
    exit 1
}

try {
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read computer information: $($_.Exception.Message)"
    exit 1
}
# DomainRole: 0/2 standalone, 1/3 domain member, 4 backup DC, 5 primary DC (PDC emulator syncs externally)
$useDomain = $false
if ($NtpMode -eq 'domain') { $useDomain = $true }
elseif ($NtpMode -eq 'auto' -and $cs.PartOfDomain -and $cs.DomainRole -ne 5) { $useDomain = $true }

$peers = @($NtpServers -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if (-not $useDomain -and $peers.Count -eq 0) {
    Write-Output "ERROR: NTP_SERVERS is empty"
    exit 1
}

# Make sure the service exists, starts automatically and is running
$service = Get-Service -Name w32time -ErrorAction SilentlyContinue
if (-not $service) {
    $null = & $W32tm /register 2>&1
    $service = Get-Service -Name w32time -ErrorAction SilentlyContinue
    if (-not $service) {
        Write-Output "ERROR: Windows Time service (w32time) is not registered and could not be registered"
        exit 1
    }
}
try {
    if ($service.StartType -eq 'Disabled' -or $service.StartType -eq 'Manual') {
        Set-Service -Name w32time -StartupType Automatic -ErrorAction Stop
    }
    if ($service.Status -ne 'Running') { Start-Service -Name w32time -ErrorAction Stop }
} catch {
    Write-Output "ERROR: could not start the Windows Time service: $($_.Exception.Message)"
    exit 1
}

# 0x8 = client mode, so requests are sent from the client port (works through most firewalls)
if ($useDomain) {
    $configOut = & $W32tm /config /syncfromflags:domhier /update 2>&1
    $sourceText = 'domain hierarchy'
} else {
    $peerList = ($peers | ForEach-Object { "$_,0x8" }) -join ' '
    $configOut = & $W32tm /config "/manualpeerlist:$peerList" /syncfromflags:manual /update 2>&1
    $sourceText = $peers -join ', '
}
if ($LASTEXITCODE -ne 0) {
    Write-Output "ERROR: w32tm /config failed: $(($configOut | Out-String).Trim())"
    exit 1
}

try {
    Restart-Service -Name w32time -Force -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not restart the Windows Time service: $($_.Exception.Message)"
    exit 1
}
Start-Sleep -Seconds 3

$resyncOut = & $W32tm /resync /rediscover 2>&1
if ($LASTEXITCODE -ne 0) {
    Start-Sleep -Seconds 5
    $resyncOut = & $W32tm /resync /rediscover 2>&1
}
if ($LASTEXITCODE -ne 0) {
    Write-Output "ERROR: w32tm /resync failed: $(($resyncOut | Out-String).Trim())"
    & $W32tm /query /status 2>&1 | Write-Output
    exit 1
}

# Verify: current source, then measure the offset against it
$statusOut = @(& $W32tm /query /status 2>&1)
$sourceLine = $statusOut | Where-Object { [string]$_ -match '^\s*Source:' } | Select-Object -First 1
$currentSource = if ($sourceLine) { ([string]$sourceLine -replace '^\s*Source:\s*', '').Trim() } else { '' }
$target = ($currentSource -replace ',0x[0-9a-fA-F]+$', '').Trim()

$offset = $null
if ($target -and $target -notmatch 'Local CMOS Clock|Free-running|VM IC Time') {
    $chart = @(& $W32tm /stripchart "/computer:$target" /samples:3 /dataonly 2>&1)
    foreach ($line in $chart) {
        $m = [regex]::Match([string]$line, ',\s*([+-]?\d+(?:[.,]\d+)?)s\s*$')
        if ($m.Success) { $offset = [double]::Parse($m.Groups[1].Value.Replace(',', '.'), [Globalization.CultureInfo]::InvariantCulture) }
    }
}

$lastSync = $statusOut | Where-Object { [string]$_ -match '^\s*Last Successful Sync Time:' } | Select-Object -First 1
if ($currentSource -match 'Local CMOS Clock|Free-running') {
    Write-Output "WARNING: resync ran but the clock source is still '$currentSource' (configured: $sourceText)"
    $status = 2
} elseif ($null -eq $offset) {
    Write-Output "WARNING: resynced from $currentSource but the offset could not be measured"
    $status = 2
} elseif ([math]::Abs($offset) -gt $MaxOffset) {
    Write-Output "WARNING: resynced from $currentSource but offset is $offset s (limit $MaxOffset s)"
    $status = 2
} else {
    Write-Output "OK: time resynced from $currentSource, offset $offset s"
    $status = 0
}
Write-Output "Configured source: $sourceText"
if ($lastSync) { Write-Output ([string]$lastSync).Trim() }
exit $status
