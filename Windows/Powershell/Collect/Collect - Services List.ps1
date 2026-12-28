<#
.SYNOPSIS
    Collect - Services List
.DESCRIPTION
    Lists all services with state, start mode and run-as account, and counts automatic services that are not running.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        SERVICE_STATE=All   Show All, Running or Stopped services
    Exit Codes: 0 Collected | 1 Could not read services
#>
$ServiceState = if ($env:SERVICE_STATE) { $env:SERVICE_STATE } else { 'All' }
if (@('All', 'Running', 'Stopped') -notcontains $ServiceState) {
    Write-Output "ERROR: SERVICE_STATE must be All, Running or Stopped (got '$ServiceState')"
    exit 1
}

try {
    $services = @(Get-CimInstance -ClassName Win32_Service -ErrorAction Stop | Sort-Object -Property DisplayName)
} catch {
    Write-Output "ERROR: could not read services: $($_.Exception.Message)"
    exit 1
}

$running    = @($services | Where-Object { $_.State -eq 'Running' }).Count
$autoDown   = @($services | Where-Object { $_.StartMode -eq 'Auto' -and $_.State -ne 'Running' })
Write-Output "$($services.Count) service(s): $running running, $($services.Count - $running) not running, $($autoDown.Count) automatic not running"

$shown = $services
if ($ServiceState -eq 'Running') { $shown = $services | Where-Object { $_.State -eq 'Running' } }
elseif ($ServiceState -eq 'Stopped') { $shown = $services | Where-Object { $_.State -ne 'Running' } }

$shown |
    Select-Object -Property Name, DisplayName, State, StartMode, StartName |
    Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit 0
