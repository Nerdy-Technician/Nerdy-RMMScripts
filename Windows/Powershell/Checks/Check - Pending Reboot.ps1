<#
.SYNOPSIS
    Check - Pending Reboot
.DESCRIPTION
    Detects a pending reboot (CBS, Windows Update, file renames, computer rename, domain join, ConfigMgr) and lists the reasons.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        PENDING_REBOOT_ALERT_DAYS=0  Escalate to Alert when a reboot is pending and uptime exceeds this many days (0 = never)
    Env:        PENDING_REBOOT_IGNORE_RENAMES=0  Set to 1 to ignore PendingFileRenameOperations (often noisy)
    Exit Codes: 0 OK | 1 Alert (pending and uptime over limit) | 2 Warning (reboot pending)
#>
$AlertDays     = if ($env:PENDING_REBOOT_ALERT_DAYS) { [int]$env:PENDING_REBOOT_ALERT_DAYS } else { 0 }
$IgnoreRenames = $env:PENDING_REBOOT_IGNORE_RENAMES -eq '1'

try {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read operating system information: $($_.Exception.Message)"
    exit 1
}
$uptime     = (Get-Date) - $os.LastBootUpTime
$uptimeDays = [math]::Round($uptime.TotalDays, 1)

$reasons = New-Object System.Collections.Generic.List[string]

if (Test-Path -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') {
    $reasons.Add('Component Based Servicing: RebootPending')
}
if (Test-Path -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\PackagesPending') {
    $reasons.Add('Component Based Servicing: PackagesPending')
}
if (Test-Path -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') {
    $reasons.Add('Windows Update: RebootRequired')
}

if (-not $IgnoreRenames) {
    $sessionMgr = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -ErrorAction SilentlyContinue
    foreach ($valueName in 'PendingFileRenameOperations', 'PendingFileRenameOperations2') {
        $entries = @($sessionMgr.$valueName | Where-Object { $_ })
        if ($entries.Count -gt 0) {
            $reasons.Add("Session Manager: $valueName ($($entries.Count) entries)")
        }
    }
}

$activeName  = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ActiveComputerName' -Name ComputerName -ErrorAction SilentlyContinue).ComputerName
$pendingName = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName' -Name ComputerName -ErrorAction SilentlyContinue).ComputerName
if ($activeName -and $pendingName -and ($activeName -ne $pendingName)) {
    $reasons.Add("Computer rename pending: $activeName -> $pendingName")
}

$netlogon = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Netlogon' -ErrorAction SilentlyContinue
if ($netlogon -and ($null -ne $netlogon.JoinDomain -or $null -ne $netlogon.AvoidSpnSet)) {
    $reasons.Add('Domain join pending (Netlogon JoinDomain/AvoidSpnSet)')
}

# ConfigMgr client: only query when the client SDK namespace exists
$ccmNamespace = Get-CimInstance -Namespace 'root/ccm' -ClassName __NAMESPACE -Filter "Name = 'ClientSDK'" -ErrorAction SilentlyContinue
if ($ccmNamespace) {
    try {
        $ccm = Invoke-CimMethod -Namespace 'root/ccm/ClientSDK' -ClassName CCM_ClientUtilities -MethodName DetermineIfRebootPending -ErrorAction Stop
        if ($ccm.RebootPending -or $ccm.IsHardRebootPending) {
            $reasons.Add("ConfigMgr client: reboot pending (hard=$($ccm.IsHardRebootPending))")
        }
    } catch {
        Write-Output "NOTE: ConfigMgr client present but reboot state could not be read: $($_.Exception.Message)"
    }
}

if ($reasons.Count -eq 0) {
    Write-Output "OK: no reboot pending (uptime $uptimeDays days)"
    exit 0
}

if ($AlertDays -gt 0 -and $uptime.TotalDays -gt $AlertDays) {
    Write-Output "ALERT: reboot pending and uptime $uptimeDays days exceeds $AlertDays days"
    $status = 1
} else {
    Write-Output "WARNING: reboot pending (uptime $uptimeDays days)"
    $status = 2
}
Write-Output "Last boot: $($os.LastBootUpTime.ToString('yyyy-MM-dd HH:mm'))"
Write-Output 'Reasons:'
foreach ($reason in $reasons) { Write-Output "  - $reason" }
exit $status
