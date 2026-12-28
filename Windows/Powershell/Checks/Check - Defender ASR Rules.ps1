<#
.SYNOPSIS
    Check - Defender ASR Rules
.DESCRIPTION
    Lists each Microsoft Defender Attack Surface Reduction rule and its mode, and warns when too few or required rules are not in Block.
.NOTES
    Modifies:   No
    Timeout:    60
    Env:        ASR_MIN_BLOCK=1       Minimum number of ASR rules that must be in Block mode
    Env:        ASR_REQUIRED_GUIDS=   Comma-separated rule GUIDs that must be in Block mode (blank = none)
    Exit Codes: 0 OK or not applicable | 1 Error | 2 Warning (requirement not met)
    Requires:   Microsoft Defender Antivirus in active mode
#>
# Microsoft's "standard protection" rules are a sensible ASR_REQUIRED_GUIDS starting point:
#   9e6c4e1f-7d60-472f-ba1a-a39ef669e4b2,56a863a9-875e-4185-98a7-b882c64b5ce5,e6db77e5-3df2-4cf1-b95a-636979351e5b
$MinBlock = if ($env:ASR_MIN_BLOCK) { [int]$env:ASR_MIN_BLOCK } else { 1 }
$Required = @()
if ($env:ASR_REQUIRED_GUIDS) {
    $Required = @($env:ASR_REQUIRED_GUIDS -split ',' | ForEach-Object { $_.Trim().Trim('{}').ToLower() } | Where-Object { $_ })
}

# Rule GUIDs from Microsoft's ASR rules reference
$RuleNames = @{
    '56a863a9-875e-4185-98a7-b882c64b5ce5' = 'Block abuse of exploited vulnerable signed drivers'
    '7674ba52-37eb-4a4f-a9a1-f0f9a1619a2c' = 'Block Adobe Reader from creating child processes'
    'd4f940ab-401b-4efc-aadc-ad5f3c50688a' = 'Block all Office applications from creating child processes'
    '9e6c4e1f-7d60-472f-ba1a-a39ef669e4b2' = 'Block credential stealing from LSASS'
    'be9ba2d9-53ea-4cdc-84e5-9b1eeee46550' = 'Block executable content from email client and webmail'
    '01443614-cd74-433a-b99e-2ecdc07bfc25' = 'Block executables unless they meet prevalence, age or trusted list'
    '5beb7efe-fd9a-4556-801d-275e5ffc04cc' = 'Block execution of potentially obfuscated scripts'
    'd3e037e1-3eb8-44c8-a917-57927947596d' = 'Block JavaScript or VBScript from launching downloaded executables'
    '3b576869-a4ec-4529-8536-b80a7769e899' = 'Block Office applications from creating executable content'
    '75668c1f-73b5-4cf0-bb93-3ecf5cb7cc84' = 'Block Office applications from injecting code into other processes'
    '26190899-1602-49e8-8b27-eb1d0a1ce869' = 'Block Office communication apps from creating child processes'
    'e6db77e5-3df2-4cf1-b95a-636979351e5b' = 'Block persistence through WMI event subscription'
    'd1e49aac-8f56-4280-b9ba-993a6d77406c' = 'Block process creations from PSExec and WMI commands'
    '33ddedf1-c6e0-47cb-833e-de6133960387' = 'Block rebooting machine in Safe Mode'
    'b2b3f03d-6a65-4f7b-a9c7-1c7ef74a9ba4' = 'Block untrusted and unsigned processes that run from USB'
    'c0033c00-d16d-4114-a5a0-dc9b3a7d2ceb' = 'Block use of copied or impersonated system tools'
    'a8f5898e-1dc8-49a9-9878-85004b8a61e6' = 'Block Webshell creation for Servers'
    '92e97fa1-2edf-4476-bdd6-9dd0b4dddc7b' = 'Block Win32 API calls from Office macros'
    'c1db55ab-c21a-4637-bb3f-a12568109d35' = 'Use advanced protection against ransomware'
}
# AttackSurfaceReductionRules_Actions values
$ModeNames = @{ 0 = 'Disabled'; 1 = 'Block'; 2 = 'Audit'; 5 = 'NotConfigured'; 6 = 'Warn' }

try {
    $mpStatus = Get-MpComputerStatus -ErrorAction Stop
} catch {
    Write-Output "SKIP: Microsoft Defender is not available: $($_.Exception.Message)"
    exit 0
}
# AMRunningMode is 'Normal' when Defender is the primary AV; 'Passive Mode' / 'EDR Block Mode' mean a third-party AV is primary
$runningMode = $mpStatus.AMRunningMode
if (($runningMode -and $runningMode -ne 'Normal') -or -not $mpStatus.AntivirusEnabled) {
    $modeText = if ($runningMode) { $runningMode } else { 'antivirus disabled' }
    Write-Output "SKIP: Microsoft Defender is not the active antivirus ($modeText); ASR rules are not enforced"
    exit 0
}

try {
    $pref = Get-MpPreference -ErrorAction Stop
} catch {
    Write-Output "ERROR: could not read Defender preferences: $($_.Exception.Message)"
    exit 1
}

$configured = @{}
$ids     = @($pref.AttackSurfaceReductionRules_Ids)
$actions = @($pref.AttackSurfaceReductionRules_Actions)
for ($i = 0; $i -lt $ids.Count; $i++) {
    if (-not $ids[$i]) { continue }
    $action = 0
    if ($i -lt $actions.Count) { $action = [int]$actions[$i] }
    $configured[$ids[$i].Trim('{}').ToLower()] = $action
}

$allIds = @($RuleNames.Keys) + @($configured.Keys | Where-Object { -not $RuleNames.ContainsKey($_) }) + @($Required | Where-Object { -not $RuleNames.ContainsKey($_) -and -not $configured.ContainsKey($_) })
$rows = foreach ($id in ($allIds | Select-Object -Unique)) {
    $mode = 'NotConfigured'
    if ($configured.ContainsKey($id)) {
        $mode = $ModeNames[$configured[$id]]
        if (-not $mode) { $mode = "Unknown ($($configured[$id]))" }
    }
    $name = $RuleNames[$id]
    if (-not $name) { $name = '(unknown rule)' }
    [PSCustomObject]@{
        Mode     = $mode
        Required = if ($Required -contains $id) { 'Yes' } else { '' }
        Rule     = $name
        Guid     = $id
    }
}
$rows = @($rows | Sort-Object -Property @{ Expression = { switch ($_.Mode) { 'Block' { 0 } 'Warn' { 1 } 'Audit' { 2 } default { 3 } } } }, Rule)

$blockCount      = @($rows | Where-Object { $_.Mode -eq 'Block' }).Count
$missingRequired = @($rows | Where-Object { $_.Required -eq 'Yes' -and $_.Mode -ne 'Block' })

$problems = New-Object System.Collections.Generic.List[string]
if ($blockCount -lt $MinBlock) { $problems.Add("$blockCount rule(s) in Block, minimum $MinBlock") }
if ($missingRequired.Count -gt 0) { $problems.Add("$($missingRequired.Count) required rule(s) not in Block") }

if ($problems.Count -gt 0) {
    Write-Output "WARNING: ASR requirements not met - $($problems -join '; ')"
    $status = 2
} else {
    Write-Output "OK: $blockCount ASR rule(s) in Block mode"
    $status = 0
}
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
