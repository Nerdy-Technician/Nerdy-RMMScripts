<#
.SYNOPSIS
    Collect - Startup Programs
.DESCRIPTION
    Lists programs started at logon from machine and per-user Run/RunOnce registry keys and Startup folders.
.NOTES
    Modifies:   No
    Timeout:    60
    Exit Codes: 0 Collected | 1 Could not read startup locations
#>
$items = New-Object -TypeName System.Collections.Generic.List[object]

function Add-RunKeyItem {
    param([string]$Path, [string]$Scope)
    try {
        $key = Get-Item -LiteralPath $Path -ErrorAction Stop
    } catch {
        return
    }
    foreach ($valueName in $key.GetValueNames()) {
        if ([string]::IsNullOrEmpty($valueName)) { continue }
        $items.Add([PSCustomObject]@{
            Scope    = $Scope
            Location = ($Path -replace '^Registry::', '')
            Name     = $valueName
            Command  = "$($key.GetValue($valueName))"
        })
    }
}

function Add-FolderItem {
    param([string]$Path, [string]$Scope)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    foreach ($file in Get-ChildItem -LiteralPath $Path -File -Force -ErrorAction SilentlyContinue) {
        if ($file.Name -eq 'desktop.ini') { continue }
        $items.Add([PSCustomObject]@{
            Scope    = $Scope
            Location = $Path
            Name     = $file.Name
            Command  = $file.FullName
        })
    }
}

try {
    $runSubKeys = @('Run', 'RunOnce')

    # Machine-wide keys, including the 32-bit view on 64-bit Windows.
    foreach ($sub in $runSubKeys) {
        Add-RunKeyItem -Path "Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\$sub" -Scope 'All users'
        Add-RunKeyItem -Path "Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\$sub" -Scope 'All users (32-bit)'
    }

    # Per-user keys for every user hive currently loaded (logged-on users).
    $userHives = Get-ChildItem -Path 'Registry::HKEY_USERS' -ErrorAction Stop |
        Where-Object { $_.PSChildName -match '^S-1-5-21-[\d-]+$' }
    foreach ($hive in $userHives) {
        $sid = $hive.PSChildName
        $userName = $sid
        try {
            $userName = (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList $sid).Translate([System.Security.Principal.NTAccount]).Value
        } catch {
            Write-Verbose "Could not resolve SID $sid"
        }
        foreach ($sub in $runSubKeys) {
            Add-RunKeyItem -Path "Registry::HKEY_USERS\$sid\Software\Microsoft\Windows\CurrentVersion\$sub" -Scope $userName
        }
    }

    # Common and per-user Startup folders.
    Add-FolderItem -Path "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup" -Scope 'All users'
    $profileRoot = Split-Path -Path $env:PUBLIC -Parent
    foreach ($userDir in Get-ChildItem -LiteralPath $profileRoot -Directory -Force -ErrorAction SilentlyContinue) {
        Add-FolderItem -Path (Join-Path -Path $userDir.FullName -ChildPath 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup') -Scope $userDir.Name
    }
} catch {
    Write-Output "ERROR: could not read startup locations: $($_.Exception.Message)"
    exit 1
}

Write-Output "$($items.Count) startup item(s) found (per-user registry keys only for logged-on users)"
if ($items.Count -gt 0) {
    $items | Sort-Object -Property Scope, Name |
        Format-Table -Property Scope, Name, Command, Location -AutoSize |
        Out-String -Width 200 | Write-Output
}
exit 0
