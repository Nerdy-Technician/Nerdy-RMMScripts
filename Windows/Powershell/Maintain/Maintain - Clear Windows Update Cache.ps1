<#
.SYNOPSIS
    Maintain - Clear Windows Update Cache
.DESCRIPTION
    Stops Windows Update and BITS, empties the SoftwareDistribution download cache, restarts the services and reports the space freed.
.NOTES
    Modifies:   Yes
    Timeout:    300
    Exit Codes: 0 Cache cleared or already empty | 1 Failed | 2 Some files could not be removed
#>
$CachePath = Join-Path -Path $env:SystemRoot -ChildPath 'SoftwareDistribution\Download'
$Services  = @('wuauserv', 'bits')

$wasRunning = @()
foreach ($name in $Services) {
    $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Stopped') {
        try {
            Stop-Service -Name $name -Force -ErrorAction Stop
            $wasRunning += $name
        } catch {
            Write-Output "ERROR: could not stop service ${name}: $($_.Exception.Message)"
            exit 1
        }
    }
}

$freedBytes = 0
$failed = 0
$cacheRoot = Get-Item -Path $CachePath -Force -ErrorAction SilentlyContinue
if ($cacheRoot -and ($cacheRoot.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
    foreach ($name in $wasRunning) { Start-Service -Name $name -ErrorAction SilentlyContinue }
    Write-Output "ERROR: $CachePath is a reparse point (junction/symlink); refusing to clear it"
    exit 1
}
if ($cacheRoot) {
    foreach ($item in Get-ChildItem -Path $CachePath -Force -ErrorAction SilentlyContinue) {
        $size = 0
        if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            # Remove the link itself without following it
            try {
                $item.Delete()
            } catch {
                $failed++
            }
            continue
        }
        if ($item.PSIsContainer) {
            $size = (Get-ChildItem -Path $item.FullName -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
        } else {
            $size = $item.Length
        }
        try {
            Remove-Item -Path $item.FullName -Recurse -Force -ErrorAction Stop
            if ($size) { $freedBytes += $size }
        } catch {
            $failed++
        }
    }
}

$startFailed = @()
foreach ($name in $wasRunning) {
    try {
        Start-Service -Name $name -ErrorAction Stop
    } catch {
        $startFailed += $name
    }
}

$freedMB = [math]::Round($freedBytes / 1MB, 1)
if ($startFailed.Count -gt 0) {
    Write-Output "ERROR: cache cleared ($freedMB MB) but service(s) failed to restart: $($startFailed -join ', ')"
    exit 1
}
if ($failed -gt 0) {
    Write-Output "WARNING: freed $freedMB MB from $CachePath, $failed item(s) could not be removed"
    exit 2
}
Write-Output "OK: freed $freedMB MB from $CachePath"
exit 0
