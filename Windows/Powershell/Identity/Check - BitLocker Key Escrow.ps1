<#
.SYNOPSIS
    Check - BitLocker Key Escrow
.DESCRIPTION
    Checks the BitLocker Management event log for a successful Entra ID or AD DS backup of each volume's recovery password and alerts if any is missing.
.NOTES
    Modifies:   No
    Timeout:    90
    Exit Codes: 0 OK or no BitLocker volumes | 1 Alert (recovery password with no escrow evidence)
    Requires:   BitLocker
#>
# Event IDs in Microsoft-Windows-BitLocker/BitLocker Management:
#   845 = recovery information backed up to Microsoft Entra ID, 846 = Entra ID backup failed
#   784 = recovery information backed up to AD DS,               785 = AD DS backup failed
# The AD DS IDs (784/785) are less consistently documented than 845/846, so any event in the set whose
# data contains the protector ID is shown. Old events can roll out of the log: a key escrowed long ago
# with no surviving event is reported as missing evidence - re-run BackupToAAD-BitLockerKeyProtector or
# Backup-BitLockerKeyProtector to create fresh evidence.
$LogName    = 'Microsoft-Windows-BitLocker/BitLocker Management'
$SuccessIds = @{ 845 = 'Entra ID'; 784 = 'AD DS' }
$FailureIds = @{ 846 = 'Entra ID'; 785 = 'AD DS' }

try {
    $volumes = @(Get-BitLockerVolume -ErrorAction Stop)
} catch {
    Write-Output "SKIP: BitLocker is not available on this device: $($_.Exception.Message)"
    exit 0
}

$targets = foreach ($volume in $volumes) {
    if ($volume.VolumeStatus -eq 'FullyDecrypted') { continue }
    foreach ($protector in @($volume.KeyProtector | Where-Object { [string]$_.KeyProtectorType -eq 'RecoveryPassword' })) {
        [PSCustomObject]@{ Mount = $volume.MountPoint; Protection = [string]$volume.ProtectionStatus; Id = $protector.KeyProtectorId }
    }
}
$targets = @($targets)

$encrypted = @($volumes | Where-Object { $_.VolumeStatus -ne 'FullyDecrypted' })
if ($encrypted.Count -eq 0) {
    Write-Output "SKIP: no BitLocker-encrypted volumes"
    exit 0
}
if ($targets.Count -eq 0) {
    Write-Output "SKIP: $($encrypted.Count) BitLocker volume(s) but none has a recovery password protector to escrow"
    exit 0
}

try {
    $events = @(Get-WinEvent -FilterHashtable @{ LogName = $LogName; Id = @($SuccessIds.Keys) + @($FailureIds.Keys) } -ErrorAction Stop)
} catch {
    if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') {
        $events = @()
    } else {
        Write-Output "ERROR: could not read the '$LogName' event log: $($_.Exception.Message)"
        exit 1
    }
}
# Event XML contains the protector ID with braces, e.g. {1234ABCD-...}; match case-insensitively
$eventData = foreach ($evt in $events) {
    [PSCustomObject]@{ Id = $evt.Id; Time = $evt.TimeCreated; Xml = ([string]$evt.ToXml()).ToUpperInvariant() }
}

$status = 0
$rows = foreach ($target in $targets) {
    $needle  = $target.Id.ToUpperInvariant()
    $related = @($eventData | Where-Object { $_.Xml.Contains($needle) } | Sort-Object -Property Time -Descending)
    $success = $related | Where-Object { $SuccessIds.ContainsKey($_.Id) } | Select-Object -First 1
    $failure = $related | Where-Object { $FailureIds.ContainsKey($_.Id) } | Select-Object -First 1

    if ($success) {
        $result = 'Escrowed'
        $detail = "$($SuccessIds[$success.Id]) backup $($success.Time.ToString('yyyy-MM-dd HH:mm')) (event $($success.Id))"
    } else {
        $status = 1
        $result = 'MISSING'
        if ($failure) { $detail = "$($FailureIds[$failure.Id]) backup FAILED $($failure.Time.ToString('yyyy-MM-dd HH:mm')) (event $($failure.Id))" }
        else { $detail = 'No backup event found for this protector' }
    }
    [PSCustomObject]@{
        Volume      = $target.Mount
        Protection  = $target.Protection
        Result      = $result
        Detail      = $detail
        ProtectorId = $target.Id
    }
}

$missing = @($rows | Where-Object { $_.Result -eq 'MISSING' })
if ($status -eq 1) {
    Write-Output "ALERT: no escrow evidence for $($missing.Count) recovery password(s) on $(($missing | ForEach-Object { $_.Volume } | Select-Object -Unique) -join ', ')"
} else {
    Write-Output "OK: all $($rows.Count) recovery password(s) have escrow evidence"
}
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
