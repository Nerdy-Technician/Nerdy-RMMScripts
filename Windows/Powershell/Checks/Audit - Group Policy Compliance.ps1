<#
.SYNOPSIS
    Audit - Group Policy Compliance
.DESCRIPTION
    Reports when computer Group Policy last applied, the applied GPOs and any client-side extensions that failed.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        GPO_MAX_AGE_HOURS=24   Alert when computer policy has not applied for this many hours
    Exit Codes: 0 OK | 1 Alert | 2 Warning
    Requires:   Domain-joined computer
#>
$MaxAgeHours = if ($env:GPO_MAX_AGE_HOURS) { [int]$env:GPO_MAX_AGE_HOURS } else { 24 }

function ConvertTo-UInt32 {
    param([object]$Value)
    [BitConverter]::ToUInt32([BitConverter]::GetBytes([int32]$Value), 0)
}

function ConvertFrom-GpTime {
    param([object]$High, [object]$Low)
    if ($null -eq $High -or $null -eq $Low) { return $null }
    $fileTime = ([int64](ConvertTo-UInt32 $High) * 4294967296) + [int64](ConvertTo-UInt32 $Low)
    if ($fileTime -le 0) { return $null }
    [DateTime]::FromFileTime($fileTime)
}

try {
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read computer information: $($_.Exception.Message)"
    exit 1
}
if (-not $cs.PartOfDomain) {
    Write-Output 'SKIP: computer is not joined to an Active Directory domain'
    exit 0
}

$stateKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Group Policy\State\Machine'
$extKey   = Join-Path $stateKey 'Extension-List'
$coreKey  = Join-Path $extKey '{00000000-0000-0000-0000-000000000000}'
if (-not (Test-Path -Path $coreKey)) {
    Write-Output "ALERT: no computer Group Policy processing has been recorded on this machine (domain $($cs.Domain))"
    exit 1
}

try {
    $core = Get-ItemProperty -Path $coreKey -ErrorAction Stop
    $lastApplied = ConvertFrom-GpTime -High $core.EndTimeHi -Low $core.EndTimeLo

    $gpos = @(Get-ChildItem -Path (Join-Path $stateKey 'GPO-List') -ErrorAction SilentlyContinue | ForEach-Object {
        $gpo = Get-ItemProperty -Path $_.PSPath
        [PSCustomObject]@{ GPO = $gpo.DisplayName; Id = $gpo.GPOName }
    })

    $failed = @(Get-ChildItem -Path $extKey -ErrorAction Stop | ForEach-Object {
        $ext = Get-ItemProperty -Path $_.PSPath
        if ($null -ne $ext.Status -and [int]$ext.Status -ne 0) {
            [PSCustomObject]@{
                Extension = $_.PSChildName
                Status    = '0x{0:X8}' -f (ConvertTo-UInt32 $ext.Status)
                LastRun   = ConvertFrom-GpTime -High $ext.EndTimeHi -Low $ext.EndTimeLo
            }
        }
    })
} catch {
    Write-Output "ERROR: could not read Group Policy state: $($_.Exception.Message)"
    exit 1
}

$status = 0
if ($null -eq $lastApplied) {
    Write-Output 'WARNING: could not determine when computer Group Policy last applied'
    $status = 2
} else {
    $ageHours = [math]::Round(((Get-Date) - $lastApplied).TotalHours, 1)
    if ($ageHours -ge $MaxAgeHours) {
        Write-Output "ALERT: computer Group Policy last applied $ageHours h ago ($lastApplied), limit $MaxAgeHours h"
        $status = 1
    } elseif ($failed.Count -gt 0) {
        Write-Output "WARNING: $($failed.Count) Group Policy extension(s) reported errors on the last run"
        $status = 2
    } else {
        Write-Output "OK: computer Group Policy applied $ageHours h ago with no extension errors ($($gpos.Count) GPOs)"
    }
}

Write-Output "Domain: $($cs.Domain) | Last applied: $lastApplied"
if ($failed.Count -gt 0) {
    Write-Output 'Failed client-side extensions:'
    $failed | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
}
Write-Output 'Applied computer GPOs:'
$gpos | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
