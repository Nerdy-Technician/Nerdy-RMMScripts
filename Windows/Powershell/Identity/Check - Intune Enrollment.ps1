<#
.SYNOPSIS
    Check - Intune Enrollment
.DESCRIPTION
    Checks that the device is MDM-enrolled (Intune) and warns when the last successful MDM sync is older than the threshold.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        INTUNE_SYNC_WARN_HOURS=24  Warning when the last MDM sync is older than this many hours
    Exit Codes: 0 OK | 1 Alert (not enrolled) | 2 Warning (sync overdue or unknown)
    Requires:   Windows 10+
#>
$SyncWarnHours = if ($env:INTUNE_SYNC_WARN_HOURS) { [int]$env:INTUNE_SYNC_WARN_HOURS } else { 24 }

function ConvertFrom-OmaDmTime {
    # ConnInfo times are stored as text such as 20240131T120000Z (UTC); parse defensively
    param([string]$Value)
    if (-not $Value) { return $null }
    $formats = @('yyyyMMddTHHmmssZ', 'yyyyMMddTHHmmss', 'yyyy-MM-ddTHH:mm:ssZ', 'yyyy-MM-ddTHH:mm:ss.fffZ')
    $parsed = [datetime]::MinValue
    $style = [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal
    if ([datetime]::TryParseExact($Value.Trim(), [string[]]$formats, [Globalization.CultureInfo]::InvariantCulture, $style, [ref]$parsed)) {
        return $parsed.ToLocalTime()
    }
    return $null
}

$enrollRoot = 'HKLM:\SOFTWARE\Microsoft\Enrollments'
try {
    $keys = @(Get-ChildItem -Path $enrollRoot -ErrorAction Stop)
} catch {
    Write-Output "ALERT: device is not MDM enrolled ($enrollRoot not readable: $($_.Exception.Message))"
    exit 1
}

# EnrollmentState 1 = enrolled; ProviderID 'MS DM Server' is the Windows MDM (Intune) provider
$enrollments = foreach ($key in $keys) {
    $props = Get-ItemProperty -Path $key.PSPath -ErrorAction SilentlyContinue
    if ($props.ProviderID -eq 'MS DM Server' -and [int]$props.EnrollmentState -eq 1) {
        [PSCustomObject]@{
            Id        = $key.PSChildName
            Upn       = $props.UPN
            Discovery = $props.DiscoveryServiceFullURL
            Type      = $props.EnrollmentType
        }
    }
}
$enrollments = @($enrollments)

if ($enrollments.Count -eq 0) {
    Write-Output "ALERT: device is not enrolled in Intune/MDM (no active 'MS DM Server' enrollment)"
    exit 1
}

$rows = foreach ($enrollment in $enrollments) {
    $times = New-Object System.Collections.Generic.List[datetime]

    # Enrollment client scheduled tasks (e.g. "Schedule #3 created by enrollment client" runs every 8 hours)
    $tasks = Get-ScheduledTask -TaskPath "\Microsoft\Windows\EnterpriseMgmt\$($enrollment.Id)\" -ErrorAction SilentlyContinue
    foreach ($task in $tasks) {
        $info = $task | Get-ScheduledTaskInfo -ErrorAction SilentlyContinue
        if ($info -and $info.LastTaskResult -eq 0 -and $info.LastRunTime -and $info.LastRunTime.Year -gt 2000) {
            $times.Add($info.LastRunTime)
        }
    }

    $connInfo = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Accounts\$($enrollment.Id)\Protected\ConnInfo" -ErrorAction SilentlyContinue
    $serverTime = ConvertFrom-OmaDmTime -Value ([string]$connInfo.ServerLastSuccessTime)
    if ($serverTime) { $times.Add($serverTime) }

    $lastSync = $null
    if ($times.Count -gt 0) { $lastSync = ($times | Sort-Object -Descending)[0] }

    $server = 'unknown'
    if ($enrollment.Discovery) { $server = ([uri]$enrollment.Discovery).Host }
    [PSCustomObject]@{
        Server   = $server
        Upn      = $enrollment.Upn
        LastSync = $lastSync
        AgeHours = if ($lastSync) { [math]::Round(((Get-Date) - $lastSync).TotalHours, 1) } else { $null }
        Id       = $enrollment.Id
    }
}
$rows = @($rows)

$latest = $rows | Where-Object { $_.LastSync } | Sort-Object -Property LastSync -Descending | Select-Object -First 1
$isIntune = @($rows | Where-Object { $_.Server -like '*manage.microsoft.com' }).Count -gt 0
$mdmLabel = if ($isIntune) { 'Intune' } else { 'MDM (non-Intune discovery URL)' }

if (-not $latest) {
    Write-Output "WARNING: enrolled in $mdmLabel but last sync time could not be determined"
    $status = 2
} elseif ($latest.AgeHours -gt $SyncWarnHours) {
    Write-Output "WARNING: enrolled in $mdmLabel but last sync was $($latest.AgeHours) hours ago (threshold $SyncWarnHours)"
    $status = 2
} else {
    Write-Output "OK: enrolled in $mdmLabel, last sync $($latest.LastSync.ToString('yyyy-MM-dd HH:mm')) ($($latest.AgeHours) hours ago)"
    $status = 0
}
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
