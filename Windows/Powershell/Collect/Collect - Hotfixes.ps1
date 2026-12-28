<#
.SYNOPSIS
    Collect - Hotfixes
.DESCRIPTION
    Lists installed Windows hotfixes and updates, newest first, with the most recent install date.
.NOTES
    Modifies:   No
    Timeout:    90
    Exit Codes: 0 Collected | 1 Could not read hotfix information
#>
try {
    $hotfixes = @(Get-CimInstance -ClassName Win32_QuickFixEngineering -ErrorAction Stop)
} catch {
    Write-Output "ERROR: could not read installed hotfixes: $($_.Exception.Message)"
    exit 1
}

if ($hotfixes.Count -eq 0) {
    Write-Output 'No hotfixes reported'
    exit 0
}

# InstalledOn is a string in Win32_QuickFixEngineering and is sometimes empty or locale-formatted.
$rows = foreach ($fix in $hotfixes) {
    $installed = $null
    $parsed = [datetime]::MinValue
    if ($fix.InstalledOn -and [datetime]::TryParse("$($fix.InstalledOn)", [ref]$parsed)) {
        $installed = $parsed
    }
    [PSCustomObject]@{
        HotFixID    = $fix.HotFixID
        Description = $fix.Description
        InstalledOn = $installed
        InstalledBy = $fix.InstalledBy
    }
}
$rows = @($rows | Sort-Object -Property @{ Expression = { if ($_.InstalledOn) { $_.InstalledOn } else { [datetime]::MinValue } } }, HotFixID -Descending)

$latest = $rows | Where-Object { $_.InstalledOn } | Select-Object -First 1
if ($latest) {
    Write-Output "$($rows.Count) hotfix(es) installed, latest $($latest.HotFixID) on $($latest.InstalledOn.ToString('yyyy-MM-dd'))"
} else {
    Write-Output "$($rows.Count) hotfix(es) installed, install dates unknown"
}

$rows |
    Select-Object -Property HotFixID, Description,
        @{ Name = 'InstalledOn'; Expression = { if ($_.InstalledOn) { $_.InstalledOn.ToString('yyyy-MM-dd') } else { 'unknown' } } },
        InstalledBy |
    Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit 0
