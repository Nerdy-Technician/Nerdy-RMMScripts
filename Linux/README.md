![Linux Logo](/Images/Linux/Tux.png)

# Linux scripts

Bash scripts for Debian/Ubuntu (and RHEL-family where noted). They run as root under the RMM agent.

<!-- catalog:start -->
| Folder | Scripts | What's inside |
|---|---|---|
| [Audit](Audit/) | 1 | Inventory and audit reports for hypervisors and hosts. |
| [Backup](Backup/) | 3 | Backup freshness and storage-health checks. |
| [Collector Tasks](Collector%20Tasks/) | 15 | Single-value scripts for RMM collector tasks and custom fields. |
| [Crontab](Crontab/) | 4 | Idempotently add scheduled maintenance jobs to root's crontab. |
| [Customization](Customization/) | 1 | Shell and profile customisation. |
| [Maintenance](Maintenance/) | 7 | Cleanup and housekeeping tasks. |
| [Monitoring](Monitoring/) | 31 | Health, resource and agent checks with tiered exit codes. |
| [Network](Network/) | 16 | Network diagnostics and configuration. |
| [OS Scripts](OS%20Scripts/) | 2 | Operating-system updates and configuration. |
| [Security](Security/) | 16 | Security audits, access reviews and firewall provisioning. |
| [Software Management](Software%20Management/) | 11 | Package health checks and software installs. |
| [Storage](Storage/) | 4 | Disk, RAID and filesystem health. |
| [TRMM Agent](TRMM%20Agent/) | 2 | Tactical RMM agent version and updates. |
| [Wazuh Agent](Wazuh%20Agent/) | 5 | Wazuh agent install, update and configuration. |
<!-- catalog:end -->

## Using them in TacticalRMM

1. **Settings → Script Manager → New Script**, type **Shell**, and paste the script.
2. Set the timeout from the script's `TIMEOUT` header, and any settings from its `ENV` header lines
   in *Environment vars* (e.g. `DISK_WARN=80 DISK_ALERT=95`).
3. For script checks, add `2` to the *Warning* return codes.

See the [script standard](/NAMING-CONVENTION.md) for exit codes and output format.
Found a problem? [Open an issue](https://github.com/Nerdy-Technician/Nerdy-RMMScripts/issues/new/choose) with your distro and version.
