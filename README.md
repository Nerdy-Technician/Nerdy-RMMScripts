![REPO LOGO](Images/RepoLogo.png)

<p align="center">
  <a href="https://discord.gg/FhwKMgupxB"><img src="https://raw.githubusercontent.com/Nerdy-Technician/NerdyStore/main/.github/discord-button.svg" alt="Join the Discord" height="56"></a>
</p>

[![CI](https://github.com/Nerdy-Technician/Nerdy-RMMScripts/actions/workflows/ci.yml/badge.svg)](https://github.com/Nerdy-Technician/Nerdy-RMMScripts/actions/workflows/ci.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/Nerdy-Technician/Nerdy-RMMScripts/badge)](https://scorecard.dev/viewer/?uri=github.com/Nerdy-Technician/Nerdy-RMMScripts)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Production-ready Windows and Linux scripts for **TacticalRMM** and any other RMM.
Every script uses the same header, exit codes and environment-variable settings, and CI runs each one on real
Windows and Linux runners.

**[Browse the searchable catalog →](https://nerdy-technician.github.io/Nerdy-RMMScripts/)**

<!-- catalog:start -->
**217 scripts** (99 Windows, 118 Linux) across 29 folders.

### Windows

| Folder | Scripts | What's inside |
|---|---|---|
| [Batch](Windows/Batch/) | 14 | Classic batch scripts for common admin tasks. |
| [AV](Windows/Powershell/AV/) | 2 | Antivirus install and removal. |
| [Apps](Windows/Powershell/Apps/) | 2 | Software inventory and generic installers. |
| [Checks](Windows/Powershell/Checks/) | 32 | Health, security and compliance checks with tiered exit codes. |
| [Collect](Windows/Powershell/Collect/) | 6 | Inventory and diagnostic reports. |
| [Collector Scripts](Windows/Powershell/Collector%20Scripts/) | 7 | Single-value scripts for RMM collector tasks and custom fields. |
| [Identity](Windows/Powershell/Identity/) | 4 | Entra ID, Intune, LAPS and BitLocker key-escrow checks. |
| [Maintain](Windows/Powershell/Maintain/) | 3 | Cleanup and housekeeping tasks. |
| [Network](Windows/Powershell/Network/) | 9 | Network diagnostics and configuration. |
| [Quick Fixes](Windows/Powershell/Quick%20Fixes/) | 2 | One-shot remediations for common problems. |
| [Remediation](Windows/Powershell/Remediation/) | 5 | Fix scripts paired with the checks that detect each problem. |
| [Security](Windows/Powershell/Security/) | 4 | Apply and report Windows security settings. |
| [Settings](Windows/Powershell/Settings/) | 4 | Change Windows settings. |
| [TRMM Agent](Windows/Powershell/TRMM%20Agent/) | 1 | Tactical RMM agent information. |
| [Wazuh Agent](Windows/Powershell/Wazuh%20Agent/) | 4 | Wazuh agent install and configuration. |

### Linux

| Folder | Scripts | What's inside |
|---|---|---|
| [Audit](Linux/Audit/) | 1 | Inventory and audit reports for hypervisors and hosts. |
| [Backup](Linux/Backup/) | 3 | Backup freshness and storage-health checks. |
| [Collector Tasks](Linux/Collector%20Tasks/) | 15 | Single-value scripts for RMM collector tasks and custom fields. |
| [Crontab](Linux/Crontab/) | 4 | Idempotently add scheduled maintenance jobs to root's crontab. |
| [Customization](Linux/Customization/) | 1 | Shell and profile customisation. |
| [Maintenance](Linux/Maintenance/) | 7 | Cleanup and housekeeping tasks. |
| [Monitoring](Linux/Monitoring/) | 31 | Health, resource and agent checks with tiered exit codes. |
| [Network](Linux/Network/) | 16 | Network diagnostics and configuration. |
| [OS Scripts](Linux/OS%20Scripts/) | 2 | Operating-system updates and configuration. |
| [Security](Linux/Security/) | 16 | Security audits, access reviews and firewall provisioning. |
| [Software Management](Linux/Software%20Management/) | 11 | Package health checks and software installs. |
| [Storage](Linux/Storage/) | 4 | Disk, RAID and filesystem health. |
| [TRMM Agent](Linux/TRMM%20Agent/) | 2 | Tactical RMM agent version and updates. |
| [Wazuh Agent](Linux/Wazuh%20Agent/) | 5 | Wazuh agent install, update and configuration. |
<!-- catalog:end -->

## 🚀 Quick start

1. Find a script in the [catalog](https://nerdy-technician.github.io/Nerdy-RMMScripts/) or the folders above.
2. In TacticalRMM go to **Settings → Script Manager → New Script** (or **Upload Script**) and paste or upload it.
   - **Type:** PowerShell for `.ps1`, Batch for `.bat`, Shell for `.sh`
   - **Timeout:** the `TIMEOUT` value in the script header
   - **Environment vars:** the `ENV` lines in the header, e.g. `DISK_WARN=80 DISK_ALERT=95`
3. Using it as a **script check**? Add `2` to the check's *Warning* return codes.

**Sync everything automatically:** [`tools/trmm-sync.py`](tools/trmm-sync.py) pushes the whole library (or a
filtered part of it) into your TacticalRMM server through its API, from your computer or a GitHub Action.
See [TRMM-SYNC.md](TRMM-SYNC.md).

Prefer files? [`catalog/trmm-community-scripts.json`](catalog/trmm-community-scripts.json) describes every
script in the [community-scripts](https://github.com/amidaware/community-scripts) format (name, description, shell,
category, timeout, environment variables), and [`catalog/scripts.json`](catalog/scripts.json) is the full machine-readable catalog.

## 🚦 Exit codes

| Code | Checks & monitors | Actions |
|------|-------------------|---------|
| `0` | OK, or not applicable (`SKIP:`) | Success / already in the desired state |
| `1` | Alert | Failed |
| `2` | Warning | Partly succeeded, or a reboot is required |

The first line of output is always a one-line summary (`OK:`, `WARNING:`, `ALERT:`, `ERROR:`, `SKIP:`).
`Collect` scripts print just the value, so they can feed custom fields straight from collector tasks.

## 📋 Script standard

All scripts are named `<Category> - <Descriptive Title>.<ext>` and start with a metadata header that declares
what they do, whether they change the system, their timeout, their settings and their exit codes.
See [NAMING-CONVENTION.md](NAMING-CONVENTION.md) for the full standard.

## ✅ Quality checks

Every pull request runs:

- **Standard lint**: names, headers and duplicates (`tools/catalog.py lint`), and checks the generated catalog and READMEs are current
- **ShellCheck** and **PSScriptAnalyzer** at warning level
- **Runtime tests**: every read-only script runs on `ubuntu-latest` (bats, as root) and `windows-latest`
  (Pester, under Windows PowerShell 5.1) and must keep the exit-code contract
- **actionlint**, **gitleaks**, dependency review, CodeQL and OpenSSF Scorecard

## 🤝 Contributing

1. Copy the header from [NAMING-CONVENTION.md](NAMING-CONVENTION.md) and follow its rules.
2. Put the script in the matching folder.
3. Run the checks locally:
   ```bash
   python3 tools/catalog.py lint
   python3 tools/catalog.py build
   tools/verify-local.sh path/to/your/script.sh   # ShellCheck / PSScriptAnalyzer via Docker
   ```
4. Commit the script together with the regenerated `catalog/` and README files, then open a PR.

## 📄 License & disclaimer

Licensed under the [MIT License](LICENSE). Scripts are provided as-is. **Always test in a non-production environment
first**, and review a script before running it. See [SECURITY.md](SECURITY.md) to report a vulnerability.

## 🔗 Links

- [TacticalRMM](https://github.com/amidaware/tacticalrmm) · [TacticalRMM docs](https://docs.tacticalrmm.com/) · [Scripting docs](https://docs.tacticalrmm.com/functions/scripting/)
