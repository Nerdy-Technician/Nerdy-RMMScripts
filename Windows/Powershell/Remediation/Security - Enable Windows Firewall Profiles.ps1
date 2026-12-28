<#
.SYNOPSIS
    Security - Enable Windows Firewall Profiles
.DESCRIPTION
    Fix for Checks/Security - Windows Firewall Status: starts the firewall service, enables the Domain, Private and Public profiles and verifies the result.
.NOTES
    Modifies:   Yes
    Timeout:    60
    Exit Codes: 0 All profiles enabled or already enabled | 1 Failed | 2 Partly enabled (e.g. a Group Policy keeps a profile off)
#>
$ServiceName = 'MpsSvc'

try {
    $service = Get-Service -Name $ServiceName -ErrorAction Stop
} catch {
    Write-Output "ERROR: Windows Defender Firewall service ($ServiceName) not found: $($_.Exception.Message)"
    exit 1
}
$actions = New-Object System.Collections.Generic.List[string]
if ($service.Status -ne 'Running') {
    try {
        Start-Service -Name $ServiceName -ErrorAction Stop
        $actions.Add("started $ServiceName")
    } catch {
        Write-Output "ERROR: could not start $ServiceName (start type $($service.StartType)): $($_.Exception.Message)"
        exit 1
    }
}

try {
    $disabled = @(Get-NetFirewallProfile -PolicyStore PersistentStore -ErrorAction Stop | Where-Object { $_.Enabled -ne 'True' })
    if ($disabled.Count -gt 0) {
        $names = @($disabled | ForEach-Object { [string]$_.Name })
        Set-NetFirewallProfile -Profile $names -Enabled True -ErrorAction Stop
        $actions.Add("enabled local profile(s): $($names -join ', ')")
    }
} catch {
    Write-Output "ERROR: could not enable firewall profiles: $($_.Exception.Message)"
    exit 1
}

# Verify the effective state, which includes Group Policy / Intune settings
try {
    $effective = @(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop)
} catch {
    Write-Output "ERROR: could not verify firewall state: $($_.Exception.Message)"
    exit 1
}
$rows = foreach ($fwProfile in $effective) {
    [PSCustomObject]@{
        Profile       = $fwProfile.Name
        Enabled       = $fwProfile.Enabled
        InboundAction = $fwProfile.DefaultInboundAction
    }
}
$stillOff = @($effective | Where-Object { $_.Enabled -ne 'True' })
$changed = if ($actions.Count -gt 0) { $actions -join '; ' } else { 'no changes needed' }

if ($stillOff.Count -eq 0) {
    Write-Output "OK: all firewall profiles enabled ($changed)"
    $status = 0
} else {
    Write-Output "WARNING: profile(s) still disabled after the change: $(($stillOff | ForEach-Object { $_.Name }) -join ', ') - check Group Policy or Intune firewall settings"
    $status = 2
}
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
