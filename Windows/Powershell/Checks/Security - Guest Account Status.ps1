<#
.SYNOPSIS
    Security - Guest Account Status
.DESCRIPTION
    Checks whether the built-in Guest account (RID 501, even if renamed) is enabled and alerts if it is.
.NOTES
    Modifies:   No
    Timeout:    30
    Fix:        Security - Disable Guest Account
    Exit Codes: 0 OK | 1 Alert
#>
try {
    $guest = Get-CimInstance -ClassName Win32_UserAccount -Filter "LocalAccount = TRUE AND SID LIKE 'S-1-5-21-%-501'" -ErrorAction Stop |
        Select-Object -First 1
} catch {
    Write-Output "ERROR: could not read local accounts: $($_.Exception.Message)"
    exit 1
}

if (-not $guest) {
    Write-Output 'OK: no built-in Guest account exists on this computer'
    exit 0
}

if (-not $guest.Disabled) {
    Write-Output "ALERT: built-in Guest account '$($guest.Name)' is enabled"
    $status = 1
} else {
    Write-Output "OK: built-in Guest account '$($guest.Name)' is disabled"
    $status = 0
}
Write-Output "Account: $($guest.Caption) | SID: $($guest.SID) | Disabled: $($guest.Disabled)"
exit $status
