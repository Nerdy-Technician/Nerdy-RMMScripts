<#
.SYNOPSIS
    Maintain - Clear All Print Queues
.DESCRIPTION
    Stops the Print Spooler, deletes every queued print job file and starts the spooler again, reporting how many jobs were removed.
.NOTES
    Modifies:   Yes
    Timeout:    120
    Exit Codes: 0 Queues cleared or already empty | 1 Failed | 2 Some job files could not be removed
#>
$SpoolPath = Join-Path -Path $env:SystemRoot -ChildPath 'System32\spool\PRINTERS'

try {
    Stop-Service -Name 'Spooler' -Force -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not stop the Print Spooler: $($_.Exception.Message)"
    exit 1
}

$removed = 0
$failed  = 0
if (Test-Path -Path $SpoolPath) {
    foreach ($file in Get-ChildItem -Path $SpoolPath -File -ErrorAction SilentlyContinue) {
        try {
            Remove-Item -Path $file.FullName -Force -ErrorAction Stop
            $removed++
        } catch {
            $failed++
            Write-Output "Could not remove $($file.Name): $($_.Exception.Message)"
        }
    }
}

try {
    Start-Service -Name 'Spooler' -ErrorAction Stop
} catch {
    Write-Output "ERROR: queue files removed ($removed) but the Print Spooler failed to start: $($_.Exception.Message)"
    exit 1
}

if ($failed -gt 0) {
    Write-Output "WARNING: removed $removed print job file(s), $failed could not be removed; spooler restarted"
    exit 2
}
if ($removed -eq 0) {
    Write-Output 'OK: print queues were already empty; spooler restarted'
} else {
    Write-Output "OK: removed $removed print job file(s); spooler restarted"
}
exit 0
