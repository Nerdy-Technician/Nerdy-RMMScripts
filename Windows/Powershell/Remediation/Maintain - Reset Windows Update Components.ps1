<#
.SYNOPSIS
    Maintain - Reset Windows Update Components
.DESCRIPTION
    Fix for Checks/Check - Windows Update Status: stops update services, renames SoftwareDistribution and catroot2, restarts services and triggers a scan.
.NOTES
    Modifies:   Yes
    Timeout:    600
    Env:        WU_KEEP_BACKUPS=2  Number of previous .bak folders from this script to keep for each folder (older ones are deleted)
    Exit Codes: 0 Reset and scan triggered | 1 Failed | 2 Partly succeeded (service restart or scan trigger failed)
#>
# Renaming SoftwareDistribution clears the local update history shown in Settings; installed updates are not affected.
$KeepBackups = if ($env:WU_KEEP_BACKUPS) { [int]$env:WU_KEEP_BACKUPS } else { 2 }
$Services    = @('wuauserv', 'bits', 'cryptsvc', 'msiserver')
$Stamp       = Get-Date -Format 'yyyyMMddHHmmss'
$Folders     = @(
    (Join-Path -Path $env:SystemRoot -ChildPath 'SoftwareDistribution'),
    (Join-Path -Path $env:SystemRoot -ChildPath 'System32\catroot2')
)

$warnings = New-Object System.Collections.Generic.List[string]
$actions  = New-Object System.Collections.Generic.List[string]

function Stop-UpdateService {
    param([string]$Name)
    $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if (-not $svc -or $svc.Status -eq 'Stopped') { return $true }
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            Stop-Service -Name $Name -Force -ErrorAction Stop
            $svc.WaitForStatus('Stopped', [timespan]::FromSeconds(30))
            return $true
        } catch {
            Start-Sleep -Seconds 5
        }
    }
    return ((Get-Service -Name $Name -ErrorAction SilentlyContinue).Status -eq 'Stopped')
}

function Start-UpdateServices {
    # msiserver is demand-start, so it is only restarted if it was running before
    foreach ($name in $Services) {
        if ($name -eq 'msiserver' -and $wasRunning -notcontains $name) { continue }
        $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
        if (-not $svc -or $svc.Status -eq 'Running') { continue }
        if ($svc.StartType -eq 'Disabled') { $warnings.Add("$name is disabled; not started"); continue }
        try {
            Start-Service -Name $name -ErrorAction Stop
        } catch {
            $warnings.Add("could not start ${name}: $($_.Exception.Message)")
        }
    }
}

$wasRunning = @($Services | Where-Object { (Get-Service -Name $_ -ErrorAction SilentlyContinue).Status -eq 'Running' })

foreach ($name in $Services) {
    if (-not (Stop-UpdateService -Name $name)) {
        Start-UpdateServices
        Write-Output "ERROR: could not stop $name; no folders were renamed"
        exit 1
    }
}
$actions.Add("stopped $($Services -join ', ')")

foreach ($folder in $Folders) {
    if (-not (Test-Path -Path $folder)) { continue }
    $newName = "$(Split-Path -Path $folder -Leaf).bak-$Stamp"
    try {
        Rename-Item -Path $folder -NewName $newName -ErrorAction Stop
        $actions.Add("renamed $folder to $newName")
    } catch {
        Start-UpdateServices
        Write-Output "ERROR: could not rename ${folder}: $($_.Exception.Message)"
        if ($actions.Count -gt 1) { Write-Output "Done before failure: $($actions -join '; ')" }
        exit 1
    }
}

Start-UpdateServices
$actions.Add('restarted services')

# Prune older backups created by this script (pattern <name>.bak-yyyyMMddHHmmss)
foreach ($folder in $Folders) {
    $parent = Split-Path -Path $folder -Parent
    $leaf   = Split-Path -Path $folder -Leaf
    $old = @(Get-ChildItem -Path $parent -Directory -Filter "$leaf.bak-*" -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '\.bak-\d{14}$' } | Sort-Object -Property Name -Descending | Select-Object -Skip $KeepBackups)
    foreach ($dir in $old) {
        try {
            Remove-Item -Path $dir.FullName -Recurse -Force -ErrorAction Stop
            $actions.Add("removed old backup $($dir.Name)")
        } catch {
            $warnings.Add("could not remove old backup $($dir.FullName): $($_.Exception.Message)")
        }
    }
}

# Trigger a scan: UsoClient on Windows 10/Server 2016+, wuauclt on older systems
$usoClient = Join-Path -Path $env:SystemRoot -ChildPath 'System32\UsoClient.exe'
$wuauclt   = Join-Path -Path $env:SystemRoot -ChildPath 'System32\wuauclt.exe'
try {
    if (Test-Path -Path $usoClient) {
        Start-Process -FilePath $usoClient -ArgumentList 'StartScan' -WindowStyle Hidden -ErrorAction Stop
        $actions.Add('triggered scan (UsoClient StartScan)')
    } elseif (Test-Path -Path $wuauclt) {
        Start-Process -FilePath $wuauclt -ArgumentList '/resetauthorization /detectnow' -WindowStyle Hidden -ErrorAction Stop
        $actions.Add('triggered scan (wuauclt /detectnow)')
    } else {
        $warnings.Add('no scan trigger (UsoClient/wuauclt) found')
    }
} catch {
    $warnings.Add("could not trigger a scan: $($_.Exception.Message)")
}

# Verify services are running again
$rows = foreach ($name in $Services) {
    $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
    [PSCustomObject]@{
        Service   = $name
        Status    = if ($svc) { [string]$svc.Status } else { 'Missing' }
        StartType = if ($svc) { [string]$svc.StartType } else { '' }
    }
}
foreach ($required in @('wuauserv', 'cryptsvc')) {
    $alreadyReported = @($warnings | Where-Object { $_ -match $required }).Count -gt 0
    if ((Get-Service -Name $required -ErrorAction SilentlyContinue).Status -ne 'Running' -and -not $alreadyReported) {
        $warnings.Add("$required is not running")
    }
}

if ($warnings.Count -gt 0) {
    Write-Output "WARNING: Windows Update components reset with problems: $($warnings -join '; ')"
    $status = 2
} else {
    Write-Output "OK: Windows Update components reset and a scan was triggered"
    $status = 0
}
foreach ($action in $actions) { Write-Output "  - $action" }
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
