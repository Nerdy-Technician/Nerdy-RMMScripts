<#
.SYNOPSIS
    Audit - Scheduled Tasks
.DESCRIPTION
    Lists enabled scheduled tasks outside the \Microsoft\ folder and warns about any not on the allow-list.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        TASK_ALLOW=MicrosoftEdgeUpdate*,GoogleUpdate*,OneDrive*,TacticalRMM*   Comma-separated task names (wildcards allowed) that are expected
    Exit Codes: 0 OK | 1 Error | 2 Warning
    Requires:   Windows 8 / Server 2012+
#>
$TaskAllowRaw = if ($env:TASK_ALLOW) { $env:TASK_ALLOW } else { 'MicrosoftEdgeUpdate*,GoogleUpdate*,OneDrive*,TacticalRMM*' }
$TaskAllow = @($TaskAllowRaw -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })

if (-not (Get-Command -Name Get-ScheduledTask -ErrorAction SilentlyContinue)) {
    Write-Output 'SKIP: Get-ScheduledTask is not available on this system'
    exit 0
}

try {
    $tasks = @(Get-ScheduledTask -ErrorAction Stop | Where-Object {
        $_.State -ne 'Disabled' -and $_.TaskPath -notlike '\Microsoft\*'
    })
} catch {
    Write-Output "ERROR: could not list scheduled tasks: $($_.Exception.Message)"
    exit 1
}

$rows = foreach ($task in $tasks) {
    $allowed = $false
    foreach ($pattern in $TaskAllow) {
        if ($task.TaskName -like $pattern) { $allowed = $true }
    }
    $actions = @($task.Actions | ForEach-Object {
        if ($_.Execute) { ('{0} {1}' -f $_.Execute, $_.Arguments).Trim() } else { $_.CimClass.CimClassName }
    }) -join '; '
    [PSCustomObject]@{
        Allowed = $allowed
        Task    = $task.TaskPath + $task.TaskName
        State   = "$($task.State)"
        RunAs   = $task.Principal.UserId
        Action  = $actions
    }
}
$rows = @($rows)
$unexpected = @($rows | Where-Object { -not $_.Allowed })

$status = 0
if ($unexpected.Count -gt 0) {
    Write-Output "WARNING: $($unexpected.Count) enabled non-Microsoft scheduled task(s) not on the allow-list"
    $status = 2
} else {
    Write-Output "OK: $($rows.Count) enabled non-Microsoft scheduled task(s), all on the allow-list"
}
if ($rows.Count -gt 0) {
    $rows | Sort-Object -Property Allowed, Task | Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Output
}
exit $status
