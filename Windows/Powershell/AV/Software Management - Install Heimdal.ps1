<#
.SYNOPSIS
    Software Management - Install Heimdal
.DESCRIPTION
    Installs the Heimdal Security agent with the licence key from HEIMDALKEY; skips if Heimdal is already installed.
.NOTES
    Modifies:   Yes
    Timeout:    900
    Env:        HEIMDALKEY=   Heimdal licence key (required, never printed)
    Env:        HEIMDAL_SIGNER=*Heimdal*   Wildcard the installer's Authenticode signer subject must match
    Exit Codes: 0 Installed or already installed | 1 Failed | 2 Installed, reboot required
    Requires:   Windows 10+ / Server 2016+
#>
$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'
$SignerPattern = if ($env:HEIMDAL_SIGNER) { $env:HEIMDAL_SIGNER } else { '*Heimdal*' }
$InstallerUrl  = 'https://prodcdn.heimdalsecurity.com/setup/HeimdalLatestVersion.msi'

function Get-HeimdalProduct {
    $uninstallKeys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    Get-ItemProperty -Path $uninstallKeys -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -like 'Heimdal*' } |
        Select-Object -First 1
}

$installed = Get-HeimdalProduct
if ($installed) {
    Write-Output "OK: $($installed.DisplayName) $($installed.DisplayVersion) is already installed"
    exit 0
}

if ([string]::IsNullOrWhiteSpace($env:HEIMDALKEY)) {
    Write-Output 'ERROR: HEIMDALKEY environment variable is not set'
    exit 1
}

$workDir = $null
try {
    # Private work directory (SYSTEM and Administrators only) so unprivileged users cannot swap the installer
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetSecurityDescriptorSddlForm('O:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)')
    $workDir = Join-Path -Path $env:ProgramData -ChildPath ('NerdyRMM-' + [guid]::NewGuid().ToString('N'))
    [void][System.IO.Directory]::CreateDirectory($workDir, $acl)
    $installerPath = Join-Path -Path $workDir -ChildPath 'HeimdalLatestVersion.msi'

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $InstallerUrl -OutFile $installerPath -UseBasicParsing
    } catch {
        Write-Output "ERROR: could not download the Heimdal installer: $($_.Exception.Message)"
        exit 1
    }

    $signature = Get-AuthenticodeSignature -FilePath $installerPath
    $signer = if ($signature.SignerCertificate) { $signature.SignerCertificate.Subject } else { '' }
    if ($signature.Status -ne 'Valid' -or $signer -notlike $SignerPattern) {
        Write-Output "ERROR: installer signature check failed (status: $($signature.Status), signer: '$signer', expected: '$SignerPattern')"
        exit 1
    }

    $msiArgs = "/i `"$installerPath`" /qn /norestart HEIMDALKEY=`"$($env:HEIMDALKEY)`""
    $process = Start-Process -FilePath 'msiexec.exe' -ArgumentList $msiArgs -Wait -PassThru -NoNewWindow
    $exitCode = $process.ExitCode
} catch {
    Write-Output "ERROR: Heimdal installation failed: $($_.Exception.Message)"
    exit 1
} finally {
    if ($workDir) { Remove-Item -Path $workDir -Recurse -Force -ErrorAction SilentlyContinue }
}

switch ($exitCode) {
    0 {
        Write-Output 'OK: Heimdal agent installed'
        exit 0
    }
    3010 {
        Write-Output 'WARNING: Heimdal agent installed, a reboot is required to complete the installation'
        exit 2
    }
    default {
        Write-Output "ERROR: Heimdal installation failed, msiexec exit code $exitCode"
        exit 1
    }
}
