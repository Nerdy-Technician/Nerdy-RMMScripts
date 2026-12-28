<#
.SYNOPSIS
    Security - Disable Guest Account
.DESCRIPTION
    Fix for Checks/Security - Guest Account Status: disables the built-in Guest account (RID 501, even if renamed) and verifies it.
.NOTES
    Modifies:   Yes
    Timeout:    30
    Exit Codes: 0 Disabled or already disabled | 1 Failed
#>
try {
    $guest = Get-LocalUser -ErrorAction Stop | Where-Object { $_.SID.Value -like 'S-1-5-21-*-501' } | Select-Object -First 1
} catch {
    Write-Output "ERROR: could not read local accounts (domain controllers have no local Guest): $($_.Exception.Message)"
    exit 1
}

if (-not $guest) {
    Write-Output "OK: no built-in Guest account found; nothing to do"
    exit 0
}
if (-not $guest.Enabled) {
    Write-Output "OK: Guest account '$($guest.Name)' is already disabled"
    exit 0
}

try {
    Disable-LocalUser -SID $guest.SID -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not disable Guest account '$($guest.Name)': $($_.Exception.Message)"
    exit 1
}

$verify = Get-LocalUser -SID $guest.SID -ErrorAction SilentlyContinue
if ($verify -and -not $verify.Enabled) {
    Write-Output "OK: Guest account '$($guest.Name)' disabled"
    exit 0
}
Write-Output "ERROR: Guest account '$($guest.Name)' is still enabled after the change (a policy may be re-enabling it)"
exit 1
