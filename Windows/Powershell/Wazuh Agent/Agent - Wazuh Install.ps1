<#
.SYNOPSIS
    Agent - Wazuh Install
.DESCRIPTION
    Installs the Wazuh agent registered to WAZUH_MANAGER in WAZUH_GROUP; if already installed, ensures it runs and checks the group.
.NOTES
    Modifies:   Yes
    Timeout:    900
    Env:        WAZUH_MANAGER=   Wazuh manager address (required; legacy WazuhManager / wazuh_url also accepted)
    Env:        WAZUH_GROUP=default   Agent group (legacy WazuhGroup also accepted)
    Env:        WAZUH_VERSION=4.14.1-1   Agent package version to install
    Env:        WAZUH_SIGNER=*Wazuh*   Wildcard the installer's Authenticode signer subject must match
    Exit Codes: 0 Installed or already installed in the right group | 1 Failed or existing agent in another group | 2 Installed but reboot required or group differs
#>
$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'

# Windows environment variables are case-insensitive, so WAZUHMANAGER also matches WazuhManager.
$WazuhManager = $env:WAZUH_MANAGER
if (-not $WazuhManager) { $WazuhManager = $env:WAZUHMANAGER }
if (-not $WazuhManager) { $WazuhManager = $env:wazuh_url }
$WazuhGroup = $env:WAZUH_GROUP
if (-not $WazuhGroup) { $WazuhGroup = $env:WAZUHGROUP }
if (-not $WazuhGroup) { $WazuhGroup = 'default' }
$WazuhVersion  = if ($env:WAZUH_VERSION) { $env:WAZUH_VERSION } else { '4.14.1-1' }
$SignerPattern = if ($env:WAZUH_SIGNER) { $env:WAZUH_SIGNER } else { '*Wazuh*' }

$ServiceName  = 'WazuhSvc'
$ConfigFile   = Join-Path -Path ${env:ProgramFiles(x86)} -ChildPath 'ossec-agent\ossec.conf'
$InstallerUrl = "https://packages.wazuh.com/4.x/windows/wazuh-agent-$WazuhVersion.msi"

function Get-ConfiguredGroup {
    if (-not (Test-Path -Path $ConfigFile)) { return $null }
    $content = Get-Content -Path $ConfigFile -Raw -ErrorAction SilentlyContinue
    $found = [regex]::Match([string]$content, '<groups>\s*(.*?)\s*</groups>', 'IgnoreCase, Singleline')
    if ($found.Success) { return $found.Groups[1].Value.Trim() }
    return $null
}

function Start-WazuhService {
    $svc = Get-Service -Name $ServiceName
    if ($svc.Status -ne 'Running') {
        Start-Service -Name $ServiceName
        return $true
    }
    return $false
}

# ---- Already installed: make sure it runs and is in the expected group ----
if (Get-Service -Name $ServiceName -ErrorAction SilentlyContinue) {
    try {
        $started = Start-WazuhService
    } catch {
        Write-Output "ERROR: Wazuh agent is installed but the service could not be started: $($_.Exception.Message)"
        exit 1
    }
    $currentGroup = Get-ConfiguredGroup
    if ($currentGroup -and $currentGroup -ne $WazuhGroup) {
        Write-Output "ERROR: Wazuh agent is installed but in group '$currentGroup', expected '$WazuhGroup'"
        exit 1
    }
    if ($started) {
        Write-Output "OK: Wazuh agent already installed; service was stopped and has been started (group '$WazuhGroup')"
    } else {
        Write-Output "OK: Wazuh agent already installed and running (group '$WazuhGroup')"
    }
    exit 0
}

# ---- Validate settings ----
if ([string]::IsNullOrWhiteSpace($WazuhManager)) {
    Write-Output 'ERROR: WAZUH_MANAGER is not set (e.g. WAZUH_MANAGER={{client.WazuhManager}})'
    exit 1
}
if ($WazuhManager -notmatch '^[A-Za-z0-9.\-:]+$') {
    Write-Output "ERROR: WAZUH_MANAGER '$WazuhManager' is not a valid host name or IP address"
    exit 1
}
if ($WazuhGroup -notmatch '^[A-Za-z0-9_.\-,]+$') {
    Write-Output "ERROR: WAZUH_GROUP '$WazuhGroup' contains invalid characters"
    exit 1
}
if ($WazuhVersion -notmatch '^\d+\.\d+\.\d+-\d+$') {
    Write-Output "ERROR: WAZUH_VERSION '$WazuhVersion' must look like 4.14.1-1"
    exit 1
}

# ---- Download, verify and install ----
$workDir = $null
try {
    # Private work directory (SYSTEM and Administrators only) so unprivileged users cannot swap the installer
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetSecurityDescriptorSddlForm('O:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)')
    $workDir = Join-Path -Path $env:ProgramData -ChildPath ('NerdyRMM-' + [guid]::NewGuid().ToString('N'))
    [void][System.IO.Directory]::CreateDirectory($workDir, $acl)
    $installerPath = Join-Path -Path $workDir -ChildPath "wazuh-agent-$WazuhVersion.msi"

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $InstallerUrl -OutFile $installerPath -UseBasicParsing
    } catch {
        Write-Output "ERROR: could not download $($InstallerUrl): $($_.Exception.Message)"
        exit 1
    }

    $signature = Get-AuthenticodeSignature -FilePath $installerPath
    $signer = if ($signature.SignerCertificate) { $signature.SignerCertificate.Subject } else { '' }
    if ($signature.Status -ne 'Valid' -or $signer -notlike $SignerPattern) {
        Write-Output "ERROR: installer signature check failed (status: $($signature.Status), signer: '$signer', expected: '$SignerPattern')"
        exit 1
    }

    $msiArgs = "/i `"$installerPath`" /qn /norestart WAZUH_MANAGER=`"$WazuhManager`" WAZUH_AGENT_GROUP=`"$WazuhGroup`""
    $process = Start-Process -FilePath 'msiexec.exe' -ArgumentList $msiArgs -Wait -PassThru -NoNewWindow
    $exitCode = $process.ExitCode
} catch {
    Write-Output "ERROR: Wazuh agent installation failed: $($_.Exception.Message)"
    exit 1
} finally {
    if ($workDir) { Remove-Item -Path $workDir -Recurse -Force -ErrorAction SilentlyContinue }
}

if ($exitCode -ne 0 -and $exitCode -ne 3010) {
    Write-Output "ERROR: Wazuh agent installation failed, msiexec exit code $exitCode"
    exit 1
}

try {
    [void](Start-WazuhService)
} catch {
    Write-Output "ERROR: Wazuh agent $WazuhVersion installed but the service failed to start: $($_.Exception.Message)"
    exit 1
}

$currentGroup = Get-ConfiguredGroup
if ($currentGroup -and $currentGroup -ne $WazuhGroup) {
    Write-Output "WARNING: Wazuh agent $WazuhVersion installed but ossec.conf has group '$currentGroup', expected '$WazuhGroup'"
    exit 2
}

if ($exitCode -eq 3010) {
    Write-Output "WARNING: Wazuh agent $WazuhVersion installed for manager $WazuhManager (group '$WazuhGroup'); a reboot is required"
    exit 2
}

Write-Output "OK: Wazuh agent $WazuhVersion installed for manager $WazuhManager (group '$WazuhGroup') and running"
exit 0
