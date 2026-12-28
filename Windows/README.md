# Windows scripts

PowerShell scripts target **Windows PowerShell 5.1** (the TacticalRMM default) and run as SYSTEM.
Batch scripts cover classic admin tasks.

<!-- catalog:start -->
| Folder | Scripts | What's inside |
|---|---|---|
| [Batch](Batch/) | 14 | Classic batch scripts for common admin tasks. |
| [AV](Powershell/AV/) | 2 | Antivirus install and removal. |
| [Apps](Powershell/Apps/) | 2 | Software inventory and generic installers. |
| [Checks](Powershell/Checks/) | 32 | Health, security and compliance checks with tiered exit codes. |
| [Collect](Powershell/Collect/) | 6 | Inventory and diagnostic reports. |
| [Collector Scripts](Powershell/Collector%20Scripts/) | 7 | Single-value scripts for RMM collector tasks and custom fields. |
| [Identity](Powershell/Identity/) | 4 | Entra ID, Intune, LAPS and BitLocker key-escrow checks. |
| [Maintain](Powershell/Maintain/) | 3 | Cleanup and housekeeping tasks. |
| [Network](Powershell/Network/) | 9 | Network diagnostics and configuration. |
| [Quick Fixes](Powershell/Quick%20Fixes/) | 2 | One-shot remediations for common problems. |
| [Remediation](Powershell/Remediation/) | 5 | Fix scripts paired with the checks that detect each problem. |
| [Security](Powershell/Security/) | 4 | Apply and report Windows security settings. |
| [Settings](Powershell/Settings/) | 4 | Change Windows settings. |
| [TRMM Agent](Powershell/TRMM%20Agent/) | 1 | Tactical RMM agent information. |
| [Wazuh Agent](Powershell/Wazuh%20Agent/) | 4 | Wazuh agent install and configuration. |
<!-- catalog:end -->

## Using them in TacticalRMM

1. **Settings → Script Manager → New Script**, type **PowerShell** (or **Batch** for `.bat`), and paste the script.
2. Set the timeout from the script's `Timeout` header, and any settings from its `Env` header lines
   in *Environment vars* (e.g. `DISK_WARN=80 DISK_ALERT=95`).
3. For script checks, add `2` to the *Warning* return codes.

Check scripts in [Powershell/Checks](Powershell/Checks/) and [Powershell/Identity](Powershell/Identity/) have matching
fixes in [Powershell/Remediation](Powershell/Remediation/). See the [script standard](/NAMING-CONVENTION.md) for details.
