<#
.SYNOPSIS
    Security - Audit Policy
.DESCRIPTION
    Lists the effective Windows advanced audit policy for every category and subcategory using auditpol.
.NOTES
    Modifies:   No
    Timeout:    60
    Exit Codes: 0 Policy listed | 1 Could not read the audit policy
#>
$AuditPol = Join-Path -Path $env:SystemRoot -ChildPath 'System32\auditpol.exe'

try {
    $output = & $AuditPol /get /category:* 2>&1
    $exitCode = $LASTEXITCODE
} catch {
    Write-Output "ERROR: could not run auditpol: $($_.Exception.Message)"
    exit 1
}

if ($exitCode -ne 0) {
    Write-Output "ERROR: auditpol exited with code ${exitCode}"
    $output | Out-String -Width 200 | Write-Output
    exit 1
}

$noAuditing = @($output | Where-Object { $_ -match '\s{2,}No Auditing\s*$' }).Count
Write-Output "OK: audit policy listed ($noAuditing subcategories set to No Auditing)"
$output | Out-String -Width 200 | Write-Output
exit 0
