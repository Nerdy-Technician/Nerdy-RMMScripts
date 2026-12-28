<#
.SYNOPSIS
    Agent - Wazuh Fetch Manager URL
.DESCRIPTION
    Prints the Wazuh manager address(es) configured in ossec.conf, comma-separated, suitable for a custom field.
.NOTES
    Modifies:   No
    Timeout:    30
    Exit Codes: 0 Address printed | 1 ossec.conf or address not found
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

$addresses = @(
    [regex]::Matches($content, '<address>\s*(.*?)\s*</address>', 'IgnoreCase, Singleline') |
        ForEach-Object { $_.Groups[1].Value.Trim() } |
        Where-Object { $_ } |
        Select-Object -Unique
)

if ($addresses.Count -eq 0) {
    Write-Output 'ERROR: no <address> entry found in ossec.conf'
    exit 1
}

Write-Output ($addresses -join ',')
exit 0
