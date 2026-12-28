<#
.SYNOPSIS
    Software Management - Uninstall Bitdefender GravityZone
.DESCRIPTION
    Removes Bitdefender GravityZone Endpoint Security with the official uninstall tool and the uninstall password from REMOVEKEY.
.NOTES
    Modifies:   Yes
    Timeout:    1200
    Env:        REMOVEKEY=   GravityZone uninstall password (required, never printed)
    Env:        BITDEFENDER_SIGNER=*Bitdefender*   Wildcard the uninstall tool's Authenticode signer subject must match
    Exit Codes: 0 Removed or not installed | 1 Failed | 2 Removal started, reboot required to finish
    Requires:   Windows 10+ / Server 2016+
#>
$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'
$SignerPattern = if ($env:BITDEFENDER_SIGNER) { $env:BITDEFENDER_SIGNER } else { '*Bitdefender*' }
$ToolUrl = 'https://download.bitdefender.com/SMB/Hydra/release/bst_win/uninstallTool/BEST_uninstallTool.exe'

function Test-GravityZoneInstalled {
    $uninstallKeys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $product = Get-ItemProperty -Path $uninstallKeys -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -like '*Endpoint Security by Bitdefender*' -or $_.DisplayName -like 'Bitdefender Endpoint Security Tools*' }
    $service = Get-Service -Name 'EPSecurityService' -ErrorAction SilentlyContinue
    return [bool]($product -or $service)
}

if (-not (Test-GravityZoneInstalled)) {
    Write-Output 'OK: Bitdefender GravityZone is not installed'
    exit 0
}

if ([string]::IsNullOrWhiteSpace($env:REMOVEKEY)) {
    Write-Output 'ERROR: REMOVEKEY environment variable is not set'
    exit 1
}

$workDir = $null
try {
    # Private work directory (SYSTEM and Administrators only) so unprivileged users cannot swap the tool
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetSecurityDescriptorSddlForm('O:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)')
    $workDir = Join-Path -Path $env:ProgramData -ChildPath ('NerdyRMM-' + [guid]::NewGuid().ToString('N'))
    [void][System.IO.Directory]::CreateDirectory($workDir, $acl)
    $toolPath = Join-Path -Path $workDir -ChildPath 'BEST_uninstallTool.exe'

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $ToolUrl -OutFile $toolPath -UseBasicParsing
    } catch {
        Write-Output "ERROR: could not download the Bitdefender uninstall tool: $($_.Exception.Message)"
        exit 1
    }

    $signature = Get-AuthenticodeSignature -FilePath $toolPath
    $signer = if ($signature.SignerCertificate) { $signature.SignerCertificate.Subject } else { '' }
    if ($signature.Status -ne 'Valid' -or $signer -notlike $SignerPattern) {
        Write-Output "ERROR: uninstall tool signature check failed (status: $($signature.Status), signer: '$signer', expected: '$SignerPattern')"
        exit 1
    }

    $toolArgs = @('/bdparams', '/noWait', "/password=$($env:REMOVEKEY)")
    $process = Start-Process -FilePath $toolPath -ArgumentList $toolArgs -Wait -PassThru -NoNewWindow
    $exitCode = $process.ExitCode
} catch {
    Write-Output "ERROR: could not run the Bitdefender uninstall tool: $($_.Exception.Message)"
    exit 1
} finally {
    if ($workDir) { Remove-Item -Path $workDir -Recurse -Force -ErrorAction SilentlyContinue }
}

if ($exitCode -ne 0) {
    Write-Output "ERROR: Bitdefender uninstall tool failed with exit code $exitCode (check the uninstall password)"
    exit 1
}

if (Test-GravityZoneInstalled) {
    Write-Output 'WARNING: Bitdefender uninstall tool finished, a reboot is required to complete the removal'
    exit 2
}

Write-Output 'OK: Bitdefender GravityZone removed'
exit 0
