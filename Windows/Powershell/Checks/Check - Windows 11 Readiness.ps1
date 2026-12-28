<#
.SYNOPSIS
    Check - Windows 11 Readiness
.DESCRIPTION
    Checks Windows 11 hardware requirements (TPM 2.0, Secure Boot, UEFI, RAM, system disk, CPU) and alerts if any fail.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        W11_MIN_RAM_GB=4    Minimum installed RAM (GB)
    Env:        W11_MIN_DISK_GB=64  Minimum system disk size (GB)
    Exit Codes: 0 OK or already Windows 11 | 1 Alert (a requirement fails)
    Requires:   Windows 10 workstation
#>
$MinRamGB  = if ($env:W11_MIN_RAM_GB)  { [int]$env:W11_MIN_RAM_GB }  else { 4 }
$MinDiskGB = if ($env:W11_MIN_DISK_GB) { [int]$env:W11_MIN_DISK_GB } else { 64 }

try {
    $os  = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    $cpu = @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop)
} catch {
    Write-Output "ERROR: could not read system information: $($_.Exception.Message)"
    exit 1
}

if ($os.ProductType -ne 1) {
    Write-Output "SKIP: $($os.Caption) is a server OS; Windows 11 readiness does not apply"
    exit 0
}
if ([int]$os.BuildNumber -ge 22000) {
    Write-Output "SKIP: already running $($os.Caption) (build $($os.BuildNumber))"
    exit 0
}

$results = New-Object System.Collections.Generic.List[object]
function Add-Result {
    param([string]$Criterion, [bool]$Pass, [string]$Detail)
    $results.Add([PSCustomObject]@{
        Criterion = $Criterion
        Result    = if ($Pass) { 'PASS' } else { 'FAIL' }
        Detail    = $Detail
    })
}

# UEFI boot: PEFirmwareType 1 = BIOS (legacy), 2 = UEFI
$fwType = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name PEFirmwareType -ErrorAction SilentlyContinue).PEFirmwareType
switch ($fwType) {
    2       { Add-Result 'UEFI boot' $true 'UEFI' }
    1       { Add-Result 'UEFI boot' $false 'Legacy BIOS (convert with mbr2gpt.exe)' }
    default { Add-Result 'UEFI boot' $false 'Firmware type unknown' }
}

# Secure Boot: registry state works under SYSTEM without Confirm-SecureBootUEFI's BIOS exception
$sbState = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -Name UEFISecureBootEnabled -ErrorAction SilentlyContinue).UEFISecureBootEnabled
if ($sbState -eq 1) {
    Add-Result 'Secure Boot' $true 'Enabled'
} elseif ($fwType -eq 2) {
    Add-Result 'Secure Boot' $false 'Supported firmware but Secure Boot is off'
} else {
    Add-Result 'Secure Boot' $false 'Not available (requires UEFI)'
}

# TPM 2.0 present and enabled
try {
    $tpm = Get-CimInstance -Namespace 'root/cimv2/Security/MicrosoftTpm' -ClassName Win32_Tpm -ErrorAction Stop
} catch {
    $tpm = $null
}
if (-not $tpm) {
    Add-Result 'TPM 2.0' $false 'No TPM detected (or disabled in firmware)'
} else {
    # SpecVersion looks like "2.0, 0, 1.38"; the first element is the highest supported version
    $specMajor = [double]0
    if ($tpm.SpecVersion) { [void][double]::TryParse(($tpm.SpecVersion -split ',')[0].Trim(), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$specMajor) }
    $tpmOk = ($specMajor -ge 2) -and $tpm.IsEnabled_InitialValue -and $tpm.IsActivated_InitialValue
    $detail = "Spec $(($tpm.SpecVersion -split ',')[0].Trim()), Enabled=$($tpm.IsEnabled_InitialValue), Activated=$($tpm.IsActivated_InitialValue)"
    Add-Result 'TPM 2.0' ([bool]$tpmOk) $detail
}

# RAM: sum of installed modules, falling back to visible memory
$ramBytes = (Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction SilentlyContinue | Measure-Object -Property Capacity -Sum).Sum
if (-not $ramBytes) { $ramBytes = (Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue).TotalPhysicalMemory }
$ramGB = [math]::Round($ramBytes / 1GB, 1)
Add-Result 'RAM' ($ramGB -ge $MinRamGB) "$ramGB GB (minimum $MinRamGB GB)"

# System disk: size of the physical disk that holds the system drive
$diskGB = $null
try {
    $letter = $env:SystemDrive.TrimEnd(':')
    $disk = Get-Partition -DriveLetter $letter -ErrorAction Stop | Get-Disk -ErrorAction Stop
    $diskGB = [math]::Round($disk.Size / 1GB, 1)
} catch {
    $vol = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID = '$($env:SystemDrive)'" -ErrorAction SilentlyContinue
    if ($vol) { $diskGB = [math]::Round($vol.Size / 1GB, 1) }
}
if ($null -eq $diskGB) {
    Add-Result 'System disk' $false 'Could not determine system disk size'
} else {
    Add-Result 'System disk' ($diskGB -ge $MinDiskGB) "$diskGB GB (minimum $MinDiskGB GB)"
}

# CPU: 64-bit, 2+ cores, 1 GHz+. The Microsoft supported-CPU list is not checked here.
$cores   = ($cpu | Measure-Object -Property NumberOfCores -Sum).Sum
$clock   = ($cpu | Measure-Object -Property MaxClockSpeed -Maximum).Maximum
$is64    = @($cpu | Where-Object { $_.AddressWidth -eq 64 -or $_.DataWidth -eq 64 }).Count -gt 0
$cpuName = ($cpu[0].Name -replace '\s+', ' ').Trim()
Add-Result 'CPU 64-bit' $is64 $cpuName
Add-Result 'CPU cores' ($cores -ge 2) "$cores core(s) (minimum 2)"
Add-Result 'CPU clock' ($clock -ge 1000) "$clock MHz (minimum 1000)"

$failed = @($results | Where-Object { $_.Result -eq 'FAIL' })
if ($failed.Count -gt 0) {
    Write-Output "ALERT: not Windows 11 ready - failed: $(($failed | ForEach-Object { $_.Criterion }) -join ', ')"
    $status = 1
} else {
    Write-Output "OK: meets Windows 11 hardware requirements (CPU model support list not verified)"
    $status = 0
}
Write-Output "OS: $($os.Caption) build $($os.BuildNumber)"
$results | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
