<#
.SYNOPSIS
    Check - LAPS Status
.DESCRIPTION
    Detects Windows LAPS or legacy Microsoft LAPS policy, reports the backup directory and last password rotation, and alerts if none applies.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        LAPS_MAX_AGE_DAYS=35  Warning when the managed password was last rotated more than this many days ago
    Exit Codes: 0 OK | 1 Alert (no LAPS policy) | 2 Warning (rotation overdue or unknown)
#>
$MaxAgeDays = if ($env:LAPS_MAX_AGE_DAYS) { [int]$env:LAPS_MAX_AGE_DAYS } else { 35 }

# Windows LAPS policy roots in precedence order: CSP (Intune), then Group Policy
$windowsLapsRoots = @(
    @{ Source = 'CSP (Intune)'; Path = 'HKLM:\SOFTWARE\Microsoft\Policies\LAPS' },
    @{ Source = 'Group Policy'; Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\LAPS' }
)
$legacyPolicyPath = 'HKLM:\SOFTWARE\Policies\Microsoft Services\AdmPwd'
$legacyCse        = Join-Path -Path $env:ProgramFiles -ChildPath 'LAPS\CSE\AdmPwd.dll'
$windowsLapsDll   = Join-Path -Path $env:SystemRoot -ChildPath 'System32\laps.dll'

$hasWindowsLaps = Test-Path -Path $windowsLapsDll
$hasLegacyCse   = Test-Path -Path $legacyCse

$mode = $null; $source = $null; $backup = $null; $accountName = $null; $policyAge = $null; $namePrefix = $false

if ($hasWindowsLaps) {
    foreach ($root in $windowsLapsRoots) {
        $policy = Get-ItemProperty -Path $root.Path -ErrorAction SilentlyContinue
        if ($policy -and $null -ne $policy.BackupDirectory) {
            # BackupDirectory: 0 = disabled, 1 = Microsoft Entra ID, 2 = Active Directory
            switch ([int]$policy.BackupDirectory) {
                1 { $backup = 'Entra ID' }
                2 { $backup = 'Active Directory' }
                default { $backup = 'Disabled' }
            }
            $mode = 'Windows LAPS'; $source = $root.Source
            $accountName = $policy.AdministratorAccountName
            if ($policy.AutomaticAccountManagementEnabled -eq 1) {
                # Automatic account management (24H2+): Target 1 = new account (default WLapsAdmin), 0 = built-in Administrator
                if ([int]$policy.AutomaticAccountManagementTarget -eq 1) {
                    $accountName = if ($policy.AutomaticAccountManagementNameOrPrefix) { $policy.AutomaticAccountManagementNameOrPrefix } else { 'WLapsAdmin' }
                    $namePrefix = [int]$policy.AutomaticAccountManagementRandomizeName -eq 1
                } else {
                    $accountName = $null
                }
            }
            $policyAge = $policy.PasswordAgeDays
            break
        }
    }
}

$legacy = Get-ItemProperty -Path $legacyPolicyPath -ErrorAction SilentlyContinue
if (-not $mode -and $legacy -and $legacy.AdmPwdEnabled -eq 1) {
    if ($hasLegacyCse) {
        $mode = 'Legacy Microsoft LAPS'
    } elseif ($hasWindowsLaps) {
        # Windows LAPS honours the legacy policy (emulation mode) when the legacy CSE is not installed
        $mode = 'Windows LAPS (legacy emulation)'
    } else {
        Write-Output "ALERT: legacy LAPS policy is set but the AdmPwd CSE is not installed and Windows LAPS is unavailable"
        exit 1
    }
    $source = 'Group Policy (AdmPwd)'; $backup = 'Active Directory'
    $accountName = $legacy.AdminAccountName
    $policyAge = $legacy.PasswordAgeDays
}

if (-not $mode) {
    Write-Output "ALERT: no LAPS policy applied (Windows LAPS available: $hasWindowsLaps, legacy CSE installed: $hasLegacyCse)"
    exit 1
}
if ($backup -eq 'Disabled') {
    Write-Output "ALERT: Windows LAPS policy found ($source) but BackupDirectory is 0 (disabled)"
    exit 1
}

# Last rotation evidence: newest of event log, Windows LAPS state and managed account PasswordLastSet
$evidence = New-Object System.Collections.Generic.List[object]

if ($mode -like 'Windows LAPS*') {
    # 10018 = password backed up to AD, 10029 = backed up to Entra ID, 10020 = local account password updated.
    # These IDs come from Microsoft's Windows LAPS event list; the account PasswordLastSet below is the fallback.
    try {
        $evt = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-LAPS/Operational'; Id = 10018, 10020, 10029 } -MaxEvents 1 -ErrorAction Stop
        if ($evt) { $evidence.Add([PSCustomObject]@{ Source = "Event $($evt.Id)"; Time = $evt.TimeCreated }) }
    } catch {
        $null = $_  # no matching events or log not present
    }
    # Defensive: LastPasswordUpdateTime under the LAPS State key is treated as a FILETIME if present
    $lapsState = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\LAPS\State' -ErrorAction SilentlyContinue
    if ($lapsState -and $lapsState.LastPasswordUpdateTime) {
        try {
            $stateTime = [datetime]::FromFileTime([int64]$lapsState.LastPasswordUpdateTime)
            if ($stateTime.Year -gt 2000 -and $stateTime -le (Get-Date).AddDays(1)) {
                $evidence.Add([PSCustomObject]@{ Source = 'LAPS State registry'; Time = $stateTime })
            }
        } catch {
            $null = $_  # value not in the expected format
        }
    }
}

# Managed account: named account if configured, otherwise the built-in Administrator (RID 500)
try {
    $localUsers = @(Get-LocalUser -ErrorAction Stop)
    $managed = $null
    if ($accountName) { $managed = $localUsers | Where-Object { $_.Name -eq $accountName -or ($namePrefix -and $_.Name -like "$accountName*") } | Select-Object -First 1 }
    if (-not $managed -and -not $accountName) { $managed = $localUsers | Where-Object { $_.SID.Value -like 'S-1-5-21-*-500' } | Select-Object -First 1 }
    if ($managed -and $managed.PasswordLastSet) {
        $evidence.Add([PSCustomObject]@{ Source = "PasswordLastSet ($($managed.Name))"; Time = $managed.PasswordLastSet })
    }
    $accountLabel = if ($managed) { $managed.Name } elseif ($accountName) { "$accountName (not found)" } else { 'built-in Administrator' }
} catch {
    $accountLabel = if ($accountName) { $accountName } else { 'built-in Administrator' }
    Write-Output "NOTE: could not read local accounts: $($_.Exception.Message)"
}

$last = $evidence | Sort-Object -Property Time -Descending | Select-Object -First 1
$summary = "$mode | Backup: $backup | Policy: $source | Account: $accountLabel"
if ($policyAge) { $summary += " | PasswordAgeDays: $policyAge" }

if (-not $last) {
    Write-Output "WARNING: LAPS policy applied but last password rotation could not be determined"
    $status = 2
} else {
    $ageDays = [math]::Round(((Get-Date) - $last.Time).TotalDays, 1)
    if ($ageDays -gt $MaxAgeDays) {
        Write-Output "WARNING: LAPS password last rotated $ageDays days ago (threshold $MaxAgeDays)"
        $status = 2
    } else {
        Write-Output "OK: LAPS password rotated $ageDays days ago"
        $status = 0
    }
}
Write-Output $summary
if ($evidence.Count -gt 0) {
    $evidence | Sort-Object -Property Time -Descending | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
}
exit $status
