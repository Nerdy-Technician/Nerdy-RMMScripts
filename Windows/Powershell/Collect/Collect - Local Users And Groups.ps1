<#
.SYNOPSIS
    Collect - Local Users And Groups
.DESCRIPTION
    Lists local user accounts with status and last logon, and the members of every non-empty local group.
.NOTES
    Modifies:   No
    Timeout:    90
    Exit Codes: 0 Collected | 1 Could not read local accounts
    Requires:   64-bit PowerShell (Microsoft.PowerShell.LocalAccounts)
#>

# Get-LocalGroupMember throws on groups containing orphaned SIDs or Entra ID members,
# so fall back to the WinNT ADSI provider for those groups.
function Get-GroupMemberName {
    param([string]$GroupName)
    try {
        return @(Get-LocalGroupMember -Group $GroupName -ErrorAction Stop | ForEach-Object { "$($_.Name) ($($_.ObjectClass))" })
    } catch {
        $group = [ADSI]"WinNT://$env:COMPUTERNAME/$GroupName,group"
        return @($group.Invoke('Members') | ForEach-Object {
            $member = [ADSI]$_
            $path = "$($member.Path)" -replace '^WinNT://', '' -replace '/', '\'
            "$path ($($member.SchemaClassName))"
        })
    }
}

try {
    $users  = @(Get-LocalUser -ErrorAction Stop | Sort-Object -Property Name)
    $groups = @(Get-LocalGroup -ErrorAction Stop | Sort-Object -Property Name)
} catch {
    Write-Output "ERROR: could not read local users and groups: $($_.Exception.Message)"
    exit 1
}

$enabled = @($users | Where-Object { $_.Enabled }).Count
Write-Output "$($users.Count) local user(s) ($enabled enabled), $($groups.Count) local group(s)"
Write-Output ''
Write-Output '=== Local Users ==='
$users |
    Select-Object -Property Name, Enabled,
        @{ Name = 'LastLogon'; Expression = { if ($_.LastLogon) { $_.LastLogon.ToString('yyyy-MM-dd HH:mm') } else { 'never' } } },
        @{ Name = 'PasswordLastSet'; Expression = { if ($_.PasswordLastSet) { $_.PasswordLastSet.ToString('yyyy-MM-dd') } else { '' } } },
        PasswordRequired, Description |
    Format-Table -AutoSize | Out-String -Width 200 | Write-Output

$memberRows = foreach ($group in $groups) {
    try {
        $members = @(Get-GroupMemberName -GroupName $group.Name)
    } catch {
        $members = @("<could not read members: $($_.Exception.Message)>")
    }
    if ($members.Count -gt 0) {
        [PSCustomObject]@{
            Group   = $group.Name
            Members = ($members -join ', ')
        }
    }
}

Write-Output '=== Group Memberships (non-empty groups) ==='
if ($memberRows) {
    $memberRows | Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Output
} else {
    Write-Output 'No local group has members'
}
exit 0
