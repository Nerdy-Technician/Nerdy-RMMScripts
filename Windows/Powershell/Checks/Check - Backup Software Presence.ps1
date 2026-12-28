<#
.SYNOPSIS
    Check - Backup Software Presence
.DESCRIPTION
    Looks for backup software in installed programs and services and alerts when none matching the pattern is found.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        BACKUP_PATTERN=Backup|Veeam|Acronis|ShadowProtect|Datto|Macrium|Carbonite|Altaro|Axcient|Unitrends|Nakivo   Regex matched against program and service names
    Exit Codes: 0 OK | 1 Alert
#>
$BackupPattern = if ($env:BACKUP_PATTERN) { $env:BACKUP_PATTERN } else { 'Backup|Veeam|Acronis|ShadowProtect|Datto|Macrium|Carbonite|Altaro|Axcient|Unitrends|Nakivo' }

# Registry uninstall keys instead of Win32_Product, which is slow and triggers MSI self-repair.
$uninstallPaths = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
)

try {
    $programs = @(Get-ItemProperty -Path $uninstallPaths -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -and $_.DisplayName -match $BackupPattern } |
        Sort-Object -Property DisplayName -Unique |
        ForEach-Object {
            [PSCustomObject]@{ Type = 'Program'; Name = $_.DisplayName; Detail = $_.DisplayVersion }
        })
    $services = @(Get-CimInstance -ClassName Win32_Service -ErrorAction Stop |
        Where-Object { $_.DisplayName -match $BackupPattern -or $_.Name -match $BackupPattern } |
        ForEach-Object {
            [PSCustomObject]@{ Type = 'Service'; Name = $_.DisplayName; Detail = "$($_.State) / $($_.StartMode)" }
        })
} catch {
    Write-Output "ERROR: could not read installed software or services: $($_.Exception.Message)"
    exit 1
}

$found = @($programs) + @($services)
if ($found.Count -eq 0) {
    Write-Output "ALERT: no backup software found matching '$BackupPattern'"
    exit 1
}
Write-Output "OK: found $($programs.Count) backup program(s) and $($services.Count) backup service(s)"
$found | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit 0
