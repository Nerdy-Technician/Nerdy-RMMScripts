<#
.SYNOPSIS
    Check - Domain Connection
.DESCRIPTION
    Verifies the computer's secure channel to its Active Directory domain and reports the domain controller in use.
.NOTES
    Modifies:   No
    Timeout:    60
    Exit Codes: 0 OK | 1 Alert
    Requires:   Domain-joined member computer
#>
try {
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read computer information: $($_.Exception.Message)"
    exit 1
}

if (-not $cs.PartOfDomain) {
    Write-Output "SKIP: computer is not joined to an Active Directory domain (workgroup $($cs.Domain))"
    exit 0
}
# DomainRole 4/5 = backup/primary domain controller
if ($cs.DomainRole -ge 4) {
    Write-Output "SKIP: this computer is a domain controller for $($cs.Domain)"
    exit 0
}

$domain = $cs.Domain
try {
    $secure = Test-ComputerSecureChannel -ErrorAction Stop
} catch {
    Write-Output "ALERT: could not verify the secure channel to $domain : $($_.Exception.Message)"
    exit 1
}

$dcLines = @(& nltest.exe "/dsgetdc:$domain" 2>&1 | ForEach-Object { "$_" })
$dcExit = $LASTEXITCODE
$dcName = 'unknown'
$dcLine = $dcLines | Where-Object { $_ -match '^\s*DC:\s*' } | Select-Object -First 1
if ($dcLine) { $dcName = ($dcLine -replace '^\s*DC:\s*\\*', '').Trim() }

if (-not $secure) {
    Write-Output "ALERT: secure channel to domain $domain is broken (trust relationship failed)"
    $status = 1
} elseif ($dcExit -ne 0) {
    Write-Output "ALERT: secure channel to $domain is valid but no domain controller could be located"
    $status = 1
} else {
    Write-Output "OK: secure channel to domain $domain is healthy (DC: $dcName)"
    $status = 0
}
$dcLines | Where-Object { $_.Trim() } | Write-Output
exit $status
