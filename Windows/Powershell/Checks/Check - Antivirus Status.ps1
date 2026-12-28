<#
.SYNOPSIS
    Check - Antivirus Status
.DESCRIPTION
    Reads antivirus products registered in Windows Security Center and alerts when none is enabled or definitions are out of date.
.NOTES
    Modifies:   No
    Timeout:    60
    Fix:        Security - Enable Defender Protection
    Exit Codes: 0 OK | 1 Alert | 2 Warning
    Requires:   Windows client OS (Security Center is not present on Windows Server)
#>
try {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read operating system information: $($_.Exception.Message)"
    exit 1
}
if ($os.ProductType -ne 1) {
    Write-Output "SKIP: Security Center is not available on Windows Server ($($os.Caption))"
    exit 0
}

try {
    $products = @(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName AntiVirusProduct -ErrorAction Stop)
} catch {
    Write-Output "ERROR: could not query Security Center: $($_.Exception.Message)"
    exit 1
}

if ($products.Count -eq 0) {
    Write-Output 'ALERT: no antivirus product is registered in Security Center'
    exit 1
}

# productState: bit 0x1000 = real-time protection on, bit 0x10 = definitions out of date.
$rows = foreach ($product in $products) {
    $state = [int]$product.productState
    [PSCustomObject]@{
        Product  = $product.displayName
        Enabled  = (($state -band 0x1000) -ne 0)
        UpToDate = (($state -band 0x10) -eq 0)
        State    = '0x{0:X6}' -f $state
    }
}
$rows = @($rows)
$enabled = @($rows | Where-Object { $_.Enabled })
$healthy = @($enabled | Where-Object { $_.UpToDate })

$status = 0
if ($enabled.Count -eq 0) {
    Write-Output "ALERT: no registered antivirus product is enabled ($($rows.Count) registered)"
    $status = 1
} elseif ($healthy.Count -eq 0) {
    Write-Output "WARNING: enabled antivirus has out-of-date definitions: $(($enabled | ForEach-Object { $_.Product }) -join ', ')"
    $status = 2
} else {
    Write-Output "OK: antivirus enabled and up to date: $(($healthy | ForEach-Object { $_.Product }) -join ', ')"
}
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
