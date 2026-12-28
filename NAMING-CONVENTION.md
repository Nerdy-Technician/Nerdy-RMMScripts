# Script Standard

Every script in this repository follows the same naming, header, settings and exit-code rules.
CI enforces them with `python3 tools/catalog.py lint`, so a pull request that breaks a rule fails.

## File names

```
<Category> - <Descriptive Title>.<ext>
```

- `ext` is `sh` (Linux), `ps1` (PowerShell) or `bat` (Batch). Always lowercase.
- Title Case, spaces around the dash, no underscores, no version suffixes (`_old`, `v2`).
- One script per job. Before adding a script, search the [catalog](catalog/scripts.json) for an existing one.

| Category | Use it for | Changes the system? |
|----------|------------|---------------------|
| `Check` | Pass/fail state check, suitable for an RMM script check | No |
| `Monitor` | Measures a metric against warning/alert thresholds | No |
| `Collect` | Prints a value or inventory (collector tasks, custom fields) | No |
| `Audit` | Reviews configuration and reports findings | No |
| `Agent` | Installs, updates or checks an RMM/security agent | Either |
| `Maintain` | Cleanup and housekeeping | Yes |
| `Security` | Applies or reports a security setting | Either |
| `Settings` | Changes an OS setting | Yes |
| `Network` | Network diagnostics or configuration | Either |
| `Software Management` | Installs, removes or updates software | Either |
| `Cron` | Adds a scheduled job | Yes |
| `Customize` | Shell/profile customisation | Yes |

## Header

Every script starts with a metadata header. `tools/catalog.py` reads it to build the
[catalog](catalog/scripts.json), the folder READMEs and the TacticalRMM import file.

| Field | Required | Meaning |
|-------|----------|---------|
| `SYNOPSIS` | Yes | Must match the file name without the extension |
| `DESCRIPTION` | Yes | One line: what the script does and what it reports |
| `MODIFIES` | Yes | `Yes` if the script changes the system, `No` if it only reads |
| `TIMEOUT` | Yes | Suggested RMM timeout in seconds |
| `EXIT CODES` | Yes | What each exit code means |
| `ENV` | No, repeatable | `NAME=default  Description` for each setting the script reads; quote defaults containing spaces (`NAME="a b"`) |
| `REQUIRES` | No | Prerequisites, e.g. `Docker`, `Windows 10+`, `systemd` |
| `FIX` | No | For checks: the name of the script that fixes what this one detects |

### Bash

```bash
#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - CPU Usage
# DESCRIPTION: Samples CPU utilisation and alerts above the configured thresholds.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         CPU_WARN=80    Warning threshold (%)
# ENV:         CPU_ALERT=90   Alert threshold (%)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

CPU_WARN="${CPU_WARN:-80}"
CPU_ALERT="${CPU_ALERT:-90}"
```

### PowerShell

```powershell
<#
.SYNOPSIS
    Monitor - Disk Space
.DESCRIPTION
    Reports usage for every fixed drive and alerts above the configured thresholds.
.NOTES
    Modifies:   No
    Timeout:    90
    Env:        DISK_WARN=75    Warning threshold (%)
    Env:        DISK_ALERT=90   Alert threshold (%)
    Exit Codes: 0 OK | 1 Alert | 2 Warning
#>
$DiskWarn  = if ($env:DISK_WARN)  { [int]$env:DISK_WARN }  else { 75 }
$DiskAlert = if ($env:DISK_ALERT) { [int]$env:DISK_ALERT } else { 90 }
```

### Batch

```bat
@echo off
REM SYNOPSIS:    Check - Disk Space
REM DESCRIPTION: Reports free space on C: and alerts below the threshold.
REM MODIFIES:    No
REM TIMEOUT:     30
REM ENV:         MIN_FREE_GB=10   Alert below this many GB free
REM EXIT CODES:  0 OK | 1 Alert
```

## Exit codes

| Code | Checks / Monitors | Actions (Maintain, Settings, installs…) |
|------|-------------------|------------------------------------------|
| `0` | OK, or not applicable (output starts with `SKIP:`) | Success, or already in the desired state |
| `1` | Alert / failing | Failed |
| `2` | Warning | Partly succeeded |

In TacticalRMM, add `2` to a script check's **Warning** return codes so warnings don't page anyone.
`Collect` scripts exit `0` unless the value could not be collected.

## Settings

Settings come from **environment variables with defaults**, never from editing the script.
In TacticalRMM, set them in the script's *Environment vars* field (`DISK_WARN=80 DISK_ALERT=95`);
they can use template values such as `{{client.WazuhManager}}`. Environment variables are not
logged, so secrets (license keys, tokens) must only ever be passed this way and never printed.

## Writing rules

- Scripts run non-interactively as **root / SYSTEM**: no `sudo`, no prompts, no `read`, no `pause`.
- Self-contained: don't depend on the working directory or on other scripts in the repo.
- First output line is a summary starting with `OK:`, `WARNING:`, `ALERT:`, `ERROR:` or `SKIP:`.
  `Collect` scripts print just the value so it can go straight into a custom field.
- Missing prerequisite (no Docker, no systemd…): print `SKIP: <reason>` and exit `0`,
  unless checking for that prerequisite is the point of the script.
- **Bash:** `#!/usr/bin/env bash`, `set -uo pipefail`, quote every expansion, LF line endings.
  Clean under `shellcheck --severity=warning`.
- **PowerShell:** must run on Windows PowerShell 5.1 (no `??`, `?.`, ternaries). Use `Write-Output`,
  not `Write-Host`. No aliases (`gcim`, `select`, `%`). Never name variables after automatic
  variables (`$host`, `$input`, `$args`, `$matches`, `$error`). Clean under
  `Invoke-ScriptAnalyzer -Settings PSScriptAnalyzerSettings.psd1`.
- **Downloads:** HTTPS only, force TLS 1.2 on PowerShell 5.1, check the installer's exit code,
  and delete temporary files afterwards.

## After adding or changing a script

```bash
python3 tools/catalog.py lint    # check the rules
python3 tools/catalog.py build   # regenerate catalog/ and the folder READMEs
```

Commit the regenerated files together with the script. CI fails if they are out of date.
