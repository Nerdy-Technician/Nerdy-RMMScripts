<#
.SYNOPSIS
    Collect - Recently Installed Programs
.DESCRIPTION
    Lists programs from the machine uninstall registry whose install date falls within the recent window.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        INSTALLED_DAYS=30   Look-back window (days)
    Exit Codes: 0 OK | 1 Error
#>
$InstalledDays = if ($env:INSTALLED_DAYS) { [int]$env:INSTALLED_DAYS } else { 30 }

$uninstallPaths = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
$cutoff = (Get-Date).Date.AddDays(-$InstalledDays)

try {
    $entries = @(Get-ItemProperty -Path $uninstallPaths -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName })
} catch {
    Write-Output "ERROR: could not read the uninstall registry: $($_.Exception.Message)"
    exit 1
}

$recent = foreach ($entry in $entries) {
    $installed = [datetime]::MinValue
    $parsed = [datetime]::TryParseExact("$($entry.InstallDate)", 'yyyyMMdd', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$installed)
    if ($parsed -and $installed -ge $cutoff) {
        [PSCustomObject]@{
            Installed = $installed.ToString('yyyy-MM-dd')
            Name      = $entry.DisplayName
            Version   = $entry.DisplayVersion
            Publisher = $entry.Publisher
        }
    }
}
$recent = @($recent | Sort-Object -Property Installed, Name -Unique | Sort-Object -Property Installed -Descending)

Write-Output "$($recent.Count) program(s) installed in the last $InstalledDays day(s)"
if ($recent.Count -gt 0) {
    $recent | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
}
exit 0
