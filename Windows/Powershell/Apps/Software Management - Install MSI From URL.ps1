<#
.SYNOPSIS
    Software Management - Install MSI From URL
.DESCRIPTION
    Downloads an MSI over HTTPS to a protected folder, checks hash and signature, installs it silently with a verbose log and cleans up.
.NOTES
    Modifies:   Yes
    Timeout:    1800
    Env:        MSI_URL=      HTTPS URL of the .msi to install (required)
    Env:        MSI_ARGS="/qn /norestart"   msiexec switches passed after /i
    Env:        MSI_SHA256=   Expected SHA-256 hash of the download; install is refused on mismatch
    Env:        MSI_SIGNER=   Required Authenticode signer subject text (e.g. CN=Contoso); needs a Valid signature
    Exit Codes: 0 Installed | 1 Failed | 2 Installed, reboot required (msiexec 3010 or 1641)
#>
$MsiUrl    = if ($env:MSI_URL)    { $env:MSI_URL.Trim() }    else { '' }
$MsiArgs   = if ($env:MSI_ARGS)   { $env:MSI_ARGS }          else { '/qn /norestart' }
$MsiSha256 = if ($env:MSI_SHA256) { $env:MSI_SHA256.Trim() } else { '' }
$MsiSigner = if ($env:MSI_SIGNER) { $env:MSI_SIGNER.Trim() } else { '' }

$ProgressPreference = 'SilentlyContinue'   # the progress bar makes Invoke-WebRequest very slow on 5.1

if (-not $MsiUrl) {
    Write-Output 'ERROR: MSI_URL is not set'
    exit 1
}

$uri = $null
if (-not [System.Uri]::TryCreate($MsiUrl, [System.UriKind]::Absolute, [ref]$uri) -or $uri.Scheme -ne 'https') {
    Write-Output "ERROR: MSI_URL must be an absolute https:// URL"
    exit 1
}

# Build a safe local file name from the last path segment of the URL.
$fileName = [System.IO.Path]::GetFileName($uri.AbsolutePath)
$fileName = [System.Uri]::UnescapeDataString("$fileName") -replace '[^\w\.\-]', '_'
if (-not $fileName) { $fileName = 'installer' }
if ($fileName -notmatch '\.msi$') { $fileName = "$fileName.msi" }

$exitCode = 1
$workDir = $null
try {
    # Never stage the installer in %TEMP%: as SYSTEM that is C:\Windows\Temp, which users can write to,
    # so they could swap the MSI before msiexec runs it. Create a random folder that only SYSTEM and
    # Administrators can access, with the ACL applied atomically at creation.
    $acl = New-Object -TypeName System.Security.AccessControl.DirectorySecurity
    $acl.SetSecurityDescriptorSddlForm('O:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)')
    $workDir = Join-Path -Path $env:ProgramData -ChildPath ('NerdyRMM-' + [guid]::NewGuid().ToString('N'))
    [void][System.IO.Directory]::CreateDirectory($workDir, $acl)

    $msiPath = Join-Path -Path $workDir -ChildPath $fileName
    $logPath = Join-Path -Path $workDir -ChildPath 'msiexec.log'

    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    Write-Output "Downloading $($uri.GetLeftPart([System.UriPartial]::Path)) to $msiPath"
    Invoke-WebRequest -Uri $uri -OutFile $msiPath -UseBasicParsing -ErrorAction Stop

    $file = Get-Item -LiteralPath $msiPath -ErrorAction Stop
    if ($file.Length -eq 0) { throw 'downloaded file is empty' }

    if ($MsiSha256) {
        $actual = (Get-FileHash -LiteralPath $msiPath -Algorithm SHA256 -ErrorAction Stop).Hash
        if ($actual -ne $MsiSha256.ToUpperInvariant()) {
            throw "SHA-256 mismatch (expected $MsiSha256, got $actual)"
        }
        Write-Output 'SHA-256 verified'
    }

    $signature = Get-AuthenticodeSignature -LiteralPath $msiPath -ErrorAction Stop
    $signerSubject = if ($signature.SignerCertificate) { $signature.SignerCertificate.Subject } else { '(unsigned)' }
    Write-Output "Signature: $($signature.Status), signer: $signerSubject"
    if ($MsiSigner) {
        if ("$($signature.Status)" -ne 'Valid') {
            throw "signature status is $($signature.Status), MSI_SIGNER requires a Valid signature"
        }
        if ($signerSubject -notlike "*$MsiSigner*") {
            throw "signer '$signerSubject' does not match MSI_SIGNER '$MsiSigner'"
        }
        Write-Output 'Signer verified'
    }

    $arguments = "/i `"$msiPath`" $MsiArgs /l*v `"$logPath`""
    Write-Output "Running: msiexec.exe $arguments"
    $process = Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" -ArgumentList $arguments -Wait -PassThru -ErrorAction Stop
    $msiCode = $process.ExitCode

    switch ($msiCode) {
        0 {
            Write-Output "OK: $fileName installed successfully"
            $exitCode = 0
        }
        3010 {
            Write-Output "WARNING: $fileName installed successfully, a reboot is required to complete it (msiexec 3010)"
            $exitCode = 2
        }
        1641 {
            Write-Output "WARNING: $fileName installed successfully, the installer started a reboot (msiexec 1641)"
            $exitCode = 2
        }
        1618 {
            Write-Output 'ERROR: another installation is already in progress (msiexec 1618), try again later'
            $exitCode = 1
        }
        default {
            Write-Output "ERROR: msiexec failed with exit code $msiCode; relevant lines from the verbose log:"
            if (Test-Path -LiteralPath $logPath) {
                # MSI logs are UTF-16; Get-Content detects the BOM.
                Get-Content -LiteralPath $logPath -ErrorAction SilentlyContinue |
                    Select-String -Pattern 'Return value 3|Error \d{4}\.' |
                    Select-Object -First 10 |
                    ForEach-Object { Write-Output "  $($_.Line.Trim())" }
            }
            $exitCode = 1
        }
    }
} catch {
    Write-Output "ERROR: $($_.Exception.Message)"
    $exitCode = 1
} finally {
    # Removes the installer and the verbose log together with the protected folder.
    if ($workDir -and (Test-Path -LiteralPath $workDir)) {
        Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

exit $exitCode
