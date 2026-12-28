<#
.SYNOPSIS
    Collect - Wazuh Agent Version
.DESCRIPTION
    Prints the installed Wazuh agent version, suitable for a custom field.
.NOTES
    Modifies:   No
    Timeout:    30
    Exit Codes: 0 Version printed | 1 Agent not installed
#>
$AgentPath = Join-Path -Path ${env:ProgramFiles(x86)} -ChildPath 'ossec-agent\wazuh-agent.exe'

if (-not (Test-Path -Path $AgentPath)) {
    Write-Output 'Not installed'
    exit 1
}

try {
    $version = (Get-Item -Path $AgentPath -ErrorAction Stop).VersionInfo.FileVersion
} catch {
    Write-Output "ERROR: could not read the agent version: $($_.Exception.Message)"
    exit 1
}

if ([string]::IsNullOrWhiteSpace($version)) {
    Write-Output 'ERROR: agent executable has no version information'
    exit 1
}
Write-Output $version.Trim()
exit 0
