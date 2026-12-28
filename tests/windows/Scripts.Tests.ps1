#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
<#
    Pester tests for every PowerShell script.

    Static tests run anywhere. Runtime tests execute each script whose header says
    "Modifies: No" under Windows PowerShell 5.1 (powershell.exe) - the shell TacticalRMM
    uses - and check that it keeps the exit-code contract from NAMING-CONVENTION.md.

    Invoke-Pester -Path tests/windows -Output Detailed
#>

BeforeDiscovery {
    $root = Resolve-Path (Join-Path $PSScriptRoot '../..')
    $script:Scripts = Get-ChildItem -Path (Join-Path $root 'Windows') -Recurse -Filter '*.ps1' | ForEach-Object {
        $text = Get-Content -LiteralPath $_.FullName -Raw
        $modifies = if ($text -match '(?im)^\s*Modifies:\s*(Yes|No)') { $Matches[1] } else { '' }
        @{
            Name     = $_.BaseName
            Path     = $_.FullName
            Modifies = $modifies
            Category = ($_.BaseName -split ' - ', 2)[0]
        }
    }
    $script:CanRun = $IsWindows -or ($PSVersionTable.PSEdition -eq 'Desktop')
    # Slow, network-heavy or environment-specific scripts: static checks only.
    $script:SkipRun = @(
        'Check - Windows Update Status'
        'Check - Pending Third Party Updates'
    )
}

Describe '<Name>' -ForEach $Scripts {
    It 'parses without errors' {
        $tokens = $null; $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
        $errors | Should -BeNullOrEmpty
    }

    It 'has comment-based help whose synopsis matches the file name' {
        $help = Get-Help -Name $Path -ErrorAction SilentlyContinue
        $help.Synopsis.Trim() | Should -Be $Name
    }

    It 'declares whether it modifies the system' {
        $Modifies | Should -BeIn @('Yes', 'No')
    }

    It 'does not use Write-Host' {
        (Get-Content -LiteralPath $Path -Raw) | Should -Not -Match '(?im)^\s*[^#\r\n]*\bWrite-Host\b'
    }

    It 'runs under Windows PowerShell 5.1 and exits 0, 1 or 2' -Skip:(-not $CanRun -or $Modifies -ne 'No' -or $SkipRun -contains $Name) {
        $out = Join-Path $env:TEMP ([guid]::NewGuid().ToString() + '.txt')
        $proc = Start-Process -FilePath 'powershell.exe' -PassThru -NoNewWindow `
            -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', "`"$Path`"") `
            -RedirectStandardOutput $out
        if (-not $proc.WaitForExit(180000)) {
            $proc.Kill()
            throw 'timed out after 180 seconds'
        }
        $output = Get-Content -LiteralPath $out -Raw -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $out -ErrorAction SilentlyContinue
        Write-Information "exit=$($proc.ExitCode)`n$output" -InformationAction Continue

        $proc.ExitCode | Should -BeIn @(0, 1, 2)
        $output | Should -Not -BeNullOrEmpty
        if ($Category -ne 'Collect') {
            ($output.TrimStart() -split "`r?`n")[0] | Should -Match '^(OK|WARNING|ALERT|ERROR|SKIP|INFO):'
        }
    }
}
