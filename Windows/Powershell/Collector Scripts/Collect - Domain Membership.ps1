<#
.SYNOPSIS
    Collect - Domain Membership
.DESCRIPTION
    Prints the AD domain and machine role, or the workgroup name, as a single value for a custom field.
.NOTES
    Modifies:   No
    Timeout:    30
    Exit Codes: 0 Collected | 1 Could not read computer information
#>
try {
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read computer information: $($_.Exception.Message)"
    exit 1
}

$roles = @{
    0 = 'Standalone Workstation'
    1 = 'Member Workstation'
    2 = 'Standalone Server'
    3 = 'Member Server'
    4 = 'Backup Domain Controller'
    5 = 'Primary Domain Controller'
}
$role = $roles[[int]$cs.DomainRole]
if (-not $role) { $role = "Role $($cs.DomainRole)" }

if ($cs.PartOfDomain) {
    Write-Output "$($cs.Domain) ($role)"
} else {
    Write-Output "Workgroup: $($cs.Workgroup)"
}
exit 0
