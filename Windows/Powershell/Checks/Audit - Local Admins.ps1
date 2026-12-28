<#
.SYNOPSIS
    Audit - Local Admins
.DESCRIPTION
    Lists members of the local Administrators group and warns about any member that is not on the allow-list.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        ADMIN_ALLOW=   Comma-separated names or SIDs (wildcards allowed) that may be admins; built-in Administrator and Domain Admins are always allowed
    Exit Codes: 0 OK | 1 Error | 2 Warning
#>
$AdminAllow = @()
if ($env:ADMIN_ALLOW) {
    $AdminAllow = @($env:ADMIN_ALLOW -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

$adminsSid = 'S-1-5-32-544'
$members = $null

# Get-LocalGroupMember fails on groups containing orphaned or some Azure AD SIDs, so fall back to ADSI.
if (Get-Command -Name Get-LocalGroupMember -ErrorAction SilentlyContinue) {
    try {
        $members = @(Get-LocalGroupMember -SID $adminsSid -ErrorAction Stop | ForEach-Object {
            [PSCustomObject]@{
                Name   = $_.Name
                SID    = "$($_.SID)"
                Class  = "$($_.ObjectClass)"
                Source = "$($_.PrincipalSource)"
            }
        })
    } catch {
        $members = $null
    }
}

if ($null -eq $members) {
    try {
        $groupName = ([System.Security.Principal.SecurityIdentifier]$adminsSid).Translate([System.Security.Principal.NTAccount]).Value.Split('\')[-1]
        $group = [ADSI]"WinNT://$env:COMPUTERNAME/$groupName,group"
        $members = @($group.psbase.Invoke('Members') | ForEach-Object {
            $path = $_.GetType().InvokeMember('ADsPath', 'GetProperty', $null, $_, $null)
            $class = $_.GetType().InvokeMember('Class', 'GetProperty', $null, $_, $null)
            $sidBytes = $_.GetType().InvokeMember('objectSid', 'GetProperty', $null, $_, $null)
            $sid = ''
            if ($sidBytes) { $sid = (New-Object System.Security.Principal.SecurityIdentifier($sidBytes, 0)).Value }
            $parts = ($path -replace '^WinNT://', '') -split '/'
            $name = $parts[-1]
            if ($parts.Count -ge 2) { $name = '{0}\{1}' -f $parts[-2], $parts[-1] }
            [PSCustomObject]@{ Name = $name; SID = $sid; Class = $class; Source = 'ADSI' }
        })
    } catch {
        Write-Output "ERROR: could not enumerate the local Administrators group: $($_.Exception.Message)"
        exit 1
    }
}

$rows = foreach ($member in $members) {
    $allowed = $false
    if ($member.SID -match '^S-1-5-21-.+-(500|512)$') { $allowed = $true }
    foreach ($pattern in $AdminAllow) {
        $shortName = $member.Name.Split('\')[-1]
        if ($member.Name -like $pattern -or $shortName -like $pattern -or $member.SID -like $pattern) { $allowed = $true }
    }
    [PSCustomObject]@{
        Allowed = $allowed
        Name    = $member.Name
        Class   = $member.Class
        Source  = $member.Source
        SID     = $member.SID
    }
}
$rows = @($rows)
$unexpected = @($rows | Where-Object { -not $_.Allowed })

$status = 0
if ($unexpected.Count -gt 0) {
    Write-Output "WARNING: $($unexpected.Count) of $($rows.Count) local Administrators member(s) are not on the allow-list"
    $status = 2
} else {
    Write-Output "OK: all $($rows.Count) local Administrators member(s) are allowed"
}
$rows | Sort-Object -Property Allowed, Name | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
