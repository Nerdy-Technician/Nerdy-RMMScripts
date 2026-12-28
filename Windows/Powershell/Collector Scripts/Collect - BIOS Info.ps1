<#
.SYNOPSIS
    Collect - BIOS Info
.DESCRIPTION
    Prints BIOS manufacturer, version, release date and serial number as a single value for a custom field.
.NOTES
    Modifies:   No
    Timeout:    30
    Exit Codes: 0 Collected | 1 Could not read BIOS information
#>
try {
    $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop | Select-Object -First 1
} catch {
    Write-Output "ERROR: could not read BIOS information: $($_.Exception.Message)"
    exit 1
}

if (-not $bios) {
    Write-Output 'ERROR: no BIOS information returned'
    exit 1
}

$parts = @("$($bios.Manufacturer)".Trim(), "$($bios.SMBIOSBIOSVersion)".Trim()) | Where-Object { $_ }
$value = $parts -join ' '
if ($bios.ReleaseDate) { $value += " ($($bios.ReleaseDate.ToString('yyyy-MM-dd')))" }
$serial = "$($bios.SerialNumber)".Trim()
if ($serial) { $value += ", SN $serial" }

Write-Output $value
exit 0
