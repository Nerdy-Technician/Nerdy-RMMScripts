<#
.SYNOPSIS
    Maintain - Force Windows Update Check
.DESCRIPTION
    Forces an immediate Windows Update scan and downloads any pending software updates so they are ready to install.
.NOTES
    Modifies:   Yes
    Timeout:    3600
    Env:        WU_DOWNLOAD=1   Set to 0 to only scan and list updates without downloading
    Exit Codes: 0 Scan (and download) succeeded | 1 Failed | 2 Some updates failed to download
#>
$Download = if ($env:WU_DOWNLOAD) { $env:WU_DOWNLOAD -ne '0' } else { $true }

try {
    $session  = New-Object -ComObject 'Microsoft.Update.Session' -ErrorAction Stop
    $searcher = $session.CreateUpdateSearcher()
    $result   = $searcher.Search("IsInstalled=0 and Type='Software' and IsHidden=0")
} catch {
    Write-Output "ERROR: Windows Update scan failed: $($_.Exception.Message)"
    exit 1
}

$updates = @($result.Updates)
if ($updates.Count -eq 0) {
    Write-Output 'OK: scan completed, no updates available'
    exit 0
}

$pending = New-Object -ComObject 'Microsoft.Update.UpdateColl'
foreach ($update in $updates) {
    if (-not $update.IsDownloaded) { [void]$pending.Add($update) }
}

if (-not $Download -or $pending.Count -eq 0) {
    if ($Download) {
        Write-Output "OK: scan completed, $($updates.Count) update(s) available and already downloaded"
    } else {
        Write-Output "OK: scan completed, $($updates.Count) update(s) available (download skipped)"
    }
    foreach ($update in $updates) { Write-Output "  $($update.Title)" }
    exit 0
}

try {
    $downloader = $session.CreateUpdateDownloader()
    $downloader.Updates = $pending
    $downloadResult = $downloader.Download()
} catch {
    Write-Output "ERROR: downloading $($pending.Count) update(s) failed: $($_.Exception.Message)"
    exit 1
}

# OperationResultCode: 2 = Succeeded, 3 = SucceededWithErrors, 4 = Failed, 5 = Aborted
$status = 0
switch ($downloadResult.ResultCode) {
    2 { Write-Output "OK: $($updates.Count) update(s) available, $($pending.Count) downloaded and queued for install" }
    3 { Write-Output "WARNING: $($updates.Count) update(s) available, some downloads failed"; $status = 2 }
    default { Write-Output "ERROR: update download failed (result code $($downloadResult.ResultCode))"; $status = 1 }
}
foreach ($update in $updates) { Write-Output "  $($update.Title)" }
exit $status
