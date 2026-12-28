<#
.SYNOPSIS
    Collect - Wazuh Agent Group
.DESCRIPTION
    Prints the Wazuh agent group(s) configured in ossec.conf, suitable for a custom field.
.NOTES
    Modifies:   No
    Timeout:    30
    Exit Codes: 0 Group printed | 1 ossec.conf or group not found
#>
$ConfigFile = Join-Path -Path ${env:ProgramFiles(x86)} -ChildPath 'ossec-agent\ossec.conf'

if (-not (Test-Path -Path $ConfigFile)) {
    Write-Output "ERROR: Wazuh config not found at $ConfigFile"
    exit 1
}

try {
    $content = Get-Content -Path $ConfigFile -Raw -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read ${ConfigFile}: $($_.Exception.Message)"
    exit 1
}

$found = [regex]::Match($content, '<groups>\s*(.*?)\s*</groups>', 'IgnoreCase, Singleline')
if (-not $found.Success -or [string]::IsNullOrWhiteSpace($found.Groups[1].Value)) {
    Write-Output 'ERROR: no <groups> entry found in ossec.conf'
    exit 1
}

Write-Output $found.Groups[1].Value.Trim()
exit 0
