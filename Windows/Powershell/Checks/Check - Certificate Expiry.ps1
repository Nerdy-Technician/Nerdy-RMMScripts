<#
.SYNOPSIS
    Check - Certificate Expiry
.DESCRIPTION
    Reports certificates in the configured stores that are expired or expiring soon; renewed certificates are ignored.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        CERT_STORES=LocalMachine\My  Comma-separated certificate stores to scan
    Env:        CERT_WARN_DAYS=30            Warning when a certificate expires within this many days
    Env:        CERT_ALERT_DAYS=7            Alert when a certificate expires within this many days
    Env:        CERT_IGNORE_EXPIRED_DAYS=90  Ignore certificates that expired more than this many days ago (0 = never ignore)
    Exit Codes: 0 OK | 1 Alert | 2 Warning
#>
$Stores        = if ($env:CERT_STORES) { $env:CERT_STORES } else { 'LocalMachine\My' }
$WarnDays      = if ($env:CERT_WARN_DAYS) { [int]$env:CERT_WARN_DAYS } else { 30 }
$AlertDays     = if ($env:CERT_ALERT_DAYS) { [int]$env:CERT_ALERT_DAYS } else { 7 }
$IgnoreExpired = if ($env:CERT_IGNORE_EXPIRED_DAYS) { [int]$env:CERT_IGNORE_EXPIRED_DAYS } else { 90 }

$now    = Get-Date
$certs  = New-Object System.Collections.Generic.List[object]
foreach ($store in ($Stores -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
    try {
        $items = Get-ChildItem -Path "Cert:\$store" -ErrorAction Stop | Where-Object { $_ -is [System.Security.Cryptography.X509Certificates.X509Certificate2] }
    } catch {
        Write-Output "ERROR: could not read certificate store '$store': $($_.Exception.Message)"
        exit 1
    }
    foreach ($item in $items) { $certs.Add([PSCustomObject]@{ Store = $store; Cert = $item }) }
}

$status = 0
$rows = foreach ($entry in $certs) {
    $cert     = $entry.Cert
    $daysLeft = [math]::Floor(($cert.NotAfter - $now).TotalDays)
    if ($daysLeft -gt $WarnDays) { continue }
    if ($daysLeft -lt 0 -and $IgnoreExpired -gt 0 -and (-$daysLeft) -gt $IgnoreExpired) { continue }

    # Skip a certificate that has already been renewed: same subject, same store, valid beyond the warning window
    $renewed = $certs | Where-Object {
        $_.Store -eq $entry.Store -and $_.Cert.Subject -eq $cert.Subject -and
        $_.Cert.Thumbprint -ne $cert.Thumbprint -and $_.Cert.NotAfter -gt $now.AddDays($WarnDays)
    }
    if ($renewed) { continue }

    if ($daysLeft -le $AlertDays) { $level = 'ALERT'; $status = 1 }
    else { $level = 'WARNING'; if ($status -eq 0) { $status = 2 } }

    $name = $cert.FriendlyName
    if (-not $name) { $name = $cert.GetNameInfo([System.Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $false) }
    [PSCustomObject]@{
        Level      = $level
        DaysLeft   = $daysLeft
        Expires    = $cert.NotAfter.ToString('yyyy-MM-dd')
        Name       = $name
        Issuer     = $cert.GetNameInfo([System.Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $true)
        Store      = $entry.Store
        Thumbprint = $cert.Thumbprint
    }
}

$rows = @($rows | Sort-Object -Property DaysLeft)
switch ($status) {
    1 { Write-Output "ALERT: $(@($rows | Where-Object { $_.Level -eq 'ALERT' }).Count) certificate(s) expired or expiring within $AlertDays days" }
    2 { Write-Output "WARNING: $($rows.Count) certificate(s) expiring within $WarnDays days" }
    default { Write-Output "OK: no certificates expiring within $WarnDays days ($($certs.Count) checked in $Stores)" }
}
if ($rows.Count -gt 0) {
    $rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
}
exit $status
