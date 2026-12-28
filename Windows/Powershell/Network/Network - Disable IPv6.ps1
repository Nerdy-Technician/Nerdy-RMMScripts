<#
.SYNOPSIS
    Network - Disable IPv6
.DESCRIPTION
    Unbinds IPv6 (ms_tcpip6) from the matching network adapters; adapters already unbound are left unchanged.
.NOTES
    Modifies:   Yes
    Timeout:    60
    Env:        IPV6_ADAPTERS=*   Adapter name or wildcard pattern to change (e.g. Ethernet*)
    Exit Codes: 0 Disabled or already disabled | 1 Failed | 2 Disabled on some adapters only
    Requires:   Windows 8 / Server 2012 or later
#>
$AdapterPattern = if ($env:IPV6_ADAPTERS) { $env:IPV6_ADAPTERS } else { '*' }

try {
    $bindings = @(Get-NetAdapterBinding -Name $AdapterPattern -ComponentID ms_tcpip6 -ErrorAction Stop)
} catch {
    Write-Output "ERROR: could not read adapter bindings for '$AdapterPattern': $($_.Exception.Message)"
    exit 1
}

if ($bindings.Count -eq 0) {
    Write-Output "ERROR: no adapters match '$AdapterPattern'"
    exit 1
}

$changed = 0
$failed = 0
$rows = foreach ($binding in $bindings) {
    $result = 'already disabled'
    if ($binding.Enabled) {
        try {
            Disable-NetAdapterBinding -Name $binding.Name -ComponentID ms_tcpip6 -Confirm:$false -ErrorAction Stop
            $result = 'disabled'
            $changed++
        } catch {
            $result = "FAILED: $($_.Exception.Message)"
            $failed++
        }
    }
    [PSCustomObject]@{
        Adapter = $binding.Name
        Result  = $result
    }
}

if ($failed -gt 0 -and $failed -eq $bindings.Count) {
    Write-Output "ERROR: could not disable IPv6 on any of $($bindings.Count) adapter(s)"
    $status = 1
} elseif ($failed -gt 0) {
    Write-Output "WARNING: IPv6 disabled on $changed adapter(s), failed on $failed"
    $status = 2
} elseif ($changed -gt 0) {
    Write-Output "OK: IPv6 disabled on $changed adapter(s); $($bindings.Count - $changed) already disabled"
    $status = 0
} else {
    Write-Output "OK: IPv6 already disabled on all $($bindings.Count) adapter(s), no change made"
    $status = 0
}
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output
exit $status
