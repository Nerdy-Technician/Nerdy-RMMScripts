<#
.SYNOPSIS
    Maintain - Disk Cleanup
.DESCRIPTION
    Runs Windows Disk Cleanup silently with every cleanup handler enabled and reports the space freed on the system drive.
.NOTES
    Modifies:   Yes
    Timeout:    3600
    Env:        CLEANMGR_PROFILE=99   StateFlags profile number used with cleanmgr /sagerun (0-9999)
    Exit Codes: 0 Cleanup completed | 1 Failed
#>
$ProfileNumber = if ($env:CLEANMGR_PROFILE) { [int]$env:CLEANMGR_PROFILE } else { 99 }
$CleanMgr = Join-Path -Path $env:SystemRoot -ChildPath 'System32\cleanmgr.exe'
$RegPath  = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
$FlagName = 'StateFlags{0:D4}' -f $ProfileNumber

if (-not (Test-Path -Path $CleanMgr)) {
    Write-Output 'SKIP: cleanmgr.exe is not available on this system (Server Core or Desktop Experience not installed)'
    exit 0
}

function Get-SystemDriveFree {
    $disk = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID = '$($env:SystemDrive)'" -ErrorAction Stop
    return [double]$disk.FreeSpace
}

try {
    $freeBefore = Get-SystemDriveFree
    foreach ($handler in Get-ChildItem -Path $RegPath -ErrorAction Stop) {
        New-ItemProperty -Path $handler.PSPath -Name $FlagName -Value 2 -PropertyType DWord -Force -ErrorAction Stop | Out-Null
    }
} catch {
    Write-Output "ERROR: could not prepare Disk Cleanup profile ${ProfileNumber}: $($_.Exception.Message)"
    exit 1
}

try {
    $process = Start-Process -FilePath $CleanMgr -ArgumentList "/sagerun:$ProfileNumber" -Wait -PassThru -WindowStyle Hidden -ErrorAction Stop
    $freeAfter = Get-SystemDriveFree
} catch {
    Write-Output "ERROR: Disk Cleanup failed: $($_.Exception.Message)"
    exit 1
}

if ($process.ExitCode -ne 0) {
    Write-Output "ERROR: cleanmgr exited with code $($process.ExitCode)"
    exit 1
}

$freedGB = [math]::Round(($freeAfter - $freeBefore) / 1GB, 2)
if ($freedGB -lt 0) { $freedGB = 0 }
Write-Output "OK: Disk Cleanup completed on $($env:SystemDrive), freed about $freedGB GB ($([math]::Round($freeAfter / 1GB, 1)) GB free)"
exit 0
