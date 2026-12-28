<#
.SYNOPSIS
    Collect - Installed Software
.DESCRIPTION
    Lists machine-wide installed software from the 64-bit and 32-bit (WOW6432Node) uninstall registry keys.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        SOFTWARE_FILTER=   Only list programs whose name contains this text (wildcards allowed)
    Exit Codes: 0 Collected | 1 Could not read the registry
#>
$SoftwareFilter = if ($env:SOFTWARE_FILTER) { $env:SOFTWARE_FILTER } else { '' }

$uninstallKeys = @(
    @{ Path = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall';             Arch = 'x64' },
    @{ Path = 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'; Arch = 'x86' }
)

# Open the 64-bit registry view explicitly so the result is the same from 32-bit PowerShell.
try {
    $hklm = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
} catch {
    Write-Output "ERROR: could not open HKLM: $($_.Exception.Message)"
    exit 1
}

$software = New-Object -TypeName System.Collections.Generic.List[object]
try {
    foreach ($entry in $uninstallKeys) {
        $root = $hklm.OpenSubKey($entry.Path)
        if ($null -eq $root) { continue }   # WOW6432Node does not exist on 32-bit Windows
        foreach ($subName in $root.GetSubKeyNames()) {
            $sub = $root.OpenSubKey($subName)
            if ($null -eq $sub) { continue }
            $name = "$($sub.GetValue('DisplayName'))".Trim()
            if ($name) {
                $installDate = "$($sub.GetValue('InstallDate'))"
                if ($installDate -match '^(\d{4})(\d{2})(\d{2})$') {
                    $installDate = '{0}-{1}-{2}' -f $Matches[1], $Matches[2], $Matches[3]
                }
                $software.Add([PSCustomObject]@{
                    Name        = $name
                    Version     = "$($sub.GetValue('DisplayVersion'))"
                    Publisher   = "$($sub.GetValue('Publisher'))".Trim()
                    InstallDate = $installDate
                    Arch        = $entry.Arch
                })
            }
            $sub.Close()
        }
        $root.Close()
    }
} catch {
    Write-Output "ERROR: could not read the uninstall registry keys: $($_.Exception.Message)"
    exit 1
} finally {
    $hklm.Close()
}

# Some products register the same name and version more than once.
$list = @($software | Sort-Object -Property Name, Version, Arch -Unique)
if ($SoftwareFilter) {
    $pattern = $SoftwareFilter
    if ($pattern -notmatch '[\*\?]') { $pattern = "*$pattern*" }
    $list = @($list | Where-Object { $_.Name -like $pattern })
    Write-Output "$($list.Count) installed program(s) matching '$SoftwareFilter'"
} else {
    Write-Output "$($list.Count) installed program(s)"
}

if ($list.Count -gt 0) {
    $list | Format-Table -Property Name, Version, Publisher, InstallDate, Arch -AutoSize | Out-String -Width 200 | Write-Output
}
exit 0
