<#
.SYNOPSIS
    Collect - OS Build
.DESCRIPTION
    Prints the Windows feature version and full build as a single value, e.g. "22H2 (19045.4291)".
.NOTES
    Modifies:   No
    Timeout:    30
    Exit Codes: 0 Collected | 1 Could not read version information
#>
try {
    $cv = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read Windows version: $($_.Exception.Message)"
    exit 1
}

# DisplayVersion exists from 20H2; older builds only have ReleaseId (e.g. 1909).
$feature = $cv.DisplayVersion
if (-not $feature) { $feature = $cv.ReleaseId }

$build = "$($cv.CurrentBuildNumber)"
if ($null -ne $cv.UBR) { $build = "$build.$($cv.UBR)" }

if ($feature) {
    Write-Output "$feature ($build)"
} else {
    Write-Output $build
}
exit 0
