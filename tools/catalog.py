#!/usr/bin/env python3
"""Lint script headers and generate the catalog, TacticalRMM import file and folder READMEs.

Usage:
    python3 tools/catalog.py lint            # check every script against NAMING-CONVENTION.md
    python3 tools/catalog.py build           # regenerate catalog/ and the folder READMEs
    python3 tools/catalog.py build --check   # fail if the generated files are out of date
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import uuid
from dataclasses import dataclass, field
from pathlib import Path
from urllib.parse import quote

ROOT = Path(__file__).resolve().parent.parent
REPO = "Nerdy-Technician/Nerdy-RMMScripts"
RAW_BASE = f"https://raw.githubusercontent.com/{REPO}/main/"
BLOB_BASE = f"https://github.com/{REPO}/blob/main/"
GUID_NAMESPACE = uuid.uuid5(uuid.NAMESPACE_URL, f"https://github.com/{REPO}")

CATEGORIES = [
    "Check", "Monitor", "Collect", "Audit", "Agent", "Maintain", "Security",
    "Settings", "Network", "Software Management", "Cron", "Customize",
]
EXTENSIONS = {".sh": ("linux", "shell"), ".ps1": ("windows", "powershell"), ".bat": ("windows", "cmd")}
SCRIPT_ROOTS = ["Linux", "Windows"]
NAME_RE = re.compile(
    r"^(?P<category>" + "|".join(re.escape(c) for c in CATEGORIES) + r") - (?P<title>[A-Z0-9][^_]*)$"
)
ENV_RE = re.compile(r'^(?P<name>[A-Z_][A-Z0-9_]*)=(?:"(?P<quoted>[^"]*)"|(?P<default>\S*))\s*(?P<description>.*)$')
REQUIRED = ["synopsis", "description", "modifies", "timeout", "exit codes"]
OPTIONAL = ["env", "requires", "fix"]
MARKER_START = "<!-- catalog:start -->"
MARKER_END = "<!-- catalog:end -->"

# One README per section: Linux/<X>, Windows/Powershell/<X> or Windows/Batch.
SECTIONS = {
    "Linux/Audit": ("Audit", "Inventory and audit reports for hypervisors and hosts."),
    "Linux/Backup": ("Backup", "Backup freshness and storage-health checks."),
    "Linux/Collector Tasks": ("Collector Tasks", "Single-value scripts for RMM collector tasks and custom fields."),
    "Linux/Crontab": ("Crontab", "Idempotently add scheduled maintenance jobs to root's crontab."),
    "Linux/Customization": ("Customization", "Shell and profile customisation."),
    "Linux/Maintenance": ("Maintenance", "Cleanup and housekeeping tasks."),
    "Linux/Monitoring": ("Monitoring", "Health, resource and agent checks with tiered exit codes."),
    "Linux/Network": ("Network", "Network diagnostics and configuration."),
    "Linux/OS Scripts": ("OS Scripts", "Operating-system updates and configuration."),
    "Linux/Security": ("Security", "Security audits, access reviews and firewall provisioning."),
    "Linux/Software Management": ("Software Management", "Package health checks and software installs."),
    "Linux/Storage": ("Storage", "Disk, RAID and filesystem health."),
    "Linux/TRMM Agent": ("TRMM Agent", "Tactical RMM agent version and updates."),
    "Linux/Wazuh Agent": ("Wazuh Agent", "Wazuh agent install, update and configuration."),
    "Windows/Batch": ("Batch", "Classic batch scripts for common admin tasks."),
    "Windows/Powershell/Apps": ("Apps", "Software inventory and generic installers."),
    "Windows/Powershell/AV": ("AV", "Antivirus install and removal."),
    "Windows/Powershell/Checks": ("Checks", "Health, security and compliance checks with tiered exit codes."),
    "Windows/Powershell/Collect": ("Collect", "Inventory and diagnostic reports."),
    "Windows/Powershell/Collector Scripts": ("Collector Scripts", "Single-value scripts for RMM collector tasks and custom fields."),
    "Windows/Powershell/Identity": ("Identity", "Entra ID, Intune, LAPS and BitLocker key-escrow checks."),
    "Windows/Powershell/Maintain": ("Maintain", "Cleanup and housekeeping tasks."),
    "Windows/Powershell/Network": ("Network", "Network diagnostics and configuration."),
    "Windows/Powershell/Quick Fixes": ("Quick Fixes", "One-shot remediations for common problems."),
    "Windows/Powershell/Remediation": ("Remediation", "Fix scripts paired with the checks that detect each problem."),
    "Windows/Powershell/Security": ("Security", "Apply and report Windows security settings."),
    "Windows/Powershell/Settings": ("Settings", "Change Windows settings."),
    "Windows/Powershell/TRMM Agent": ("TRMM Agent", "Tactical RMM agent information."),
    "Windows/Powershell/Wazuh Agent": ("Wazuh Agent", "Wazuh agent install and configuration."),
}


@dataclass
class Script:
    path: Path
    fields: dict = field(default_factory=dict)
    env: list = field(default_factory=list)

    @property
    def rel(self) -> str:
        return self.path.relative_to(ROOT).as_posix()

    @property
    def stem(self) -> str:
        return self.path.stem

    @property
    def platform(self) -> str:
        return EXTENSIONS[self.path.suffix][0]

    @property
    def shell(self) -> str:
        return EXTENSIONS[self.path.suffix][1]

    @property
    def category(self) -> str:
        m = NAME_RE.match(self.stem)
        return m.group("category") if m else ""

    @property
    def section(self) -> str:
        parts = self.path.relative_to(ROOT).parts
        depth = 3 if parts[0] == "Windows" and parts[1] == "Powershell" else 2
        return "/".join(parts[:depth]) if len(parts) > depth else "/".join(parts[:-1])

    @property
    def modifies(self) -> bool:
        return self.fields.get("modifies", "").lower() == "yes"

    @property
    def timeout(self) -> int:
        try:
            return int(self.fields.get("timeout", "90"))
        except ValueError:
            return 90


def find_scripts() -> list[Script]:
    scripts = []
    for root in SCRIPT_ROOTS:
        for p in sorted((ROOT / root).rglob("*")):
            if p.is_file() and p.suffix.lower() in EXTENSIONS:
                s = Script(p)
                parse_header(s)
                scripts.append(s)
    return scripts


def _add_field(s: Script, key: str, value: str) -> None:
    key = key.strip().lower()
    value = value.strip()
    if key == "env":
        s.env.append(value)
    elif key in s.fields:
        s.fields[key] += " " + value
    else:
        s.fields[key] = value


def parse_header(s: Script) -> None:
    text = s.path.read_text(encoding="utf-8-sig", errors="replace")
    lines = text.splitlines()[:60]
    if s.path.suffix == ".ps1":
        _parse_powershell(s, lines)
    else:
        prefix = r"(?:#|REM\b|::)" if s.path.suffix == ".bat" else r"#"
        line_re = re.compile(r"^\s*" + prefix + r"\s*([A-Z][A-Z ]*[A-Z]):\s?(.*)$", re.IGNORECASE)
        for line in lines:
            m = line_re.match(line)
            if m and m.group(1).lower() in REQUIRED + OPTIONAL:
                _add_field(s, m.group(1), m.group(2))


def _parse_powershell(s: Script, lines: list[str]) -> None:
    try:
        start = next(i for i, l in enumerate(lines) if l.strip().startswith("<#"))
        end = next(i for i, l in enumerate(lines) if i >= start and l.strip().endswith("#>"))
    except StopIteration:
        return
    keyword = None
    for line in lines[start:end + 1]:
        stripped = line.strip().removeprefix("<#").removesuffix("#>").strip()
        m = re.match(r"^\.([A-Z]+)\b", stripped, re.IGNORECASE)
        if m:
            keyword = m.group(1).lower()
            continue
        if not stripped or keyword is None:
            continue
        if keyword in ("synopsis", "description"):
            _add_field(s, keyword, stripped)
        elif keyword == "notes":
            nm = re.match(r"^([A-Za-z][A-Za-z ]*[A-Za-z]):\s*(.*)$", stripped)
            if nm and nm.group(1).lower() in REQUIRED + OPTIONAL:
                _add_field(s, nm.group(1), nm.group(2))


def lint(scripts: list[Script]) -> list[str]:
    errors = []
    seen: dict[tuple[str, str], str] = {}
    names = {x.stem.lower() for x in scripts}
    for s in scripts:
        rel = s.rel
        if s.path.suffix != s.path.suffix.lower():
            errors.append(f"{rel}: extension must be lowercase")
        if not NAME_RE.match(s.stem):
            errors.append(f"{rel}: name must be '<Category> - <Title>' with Category in: {', '.join(CATEGORIES)}")
        for key in REQUIRED:
            if not s.fields.get(key):
                errors.append(f"{rel}: header is missing {key.upper()}")
        if s.fields.get("synopsis") and s.fields["synopsis"] != s.stem:
            errors.append(f"{rel}: SYNOPSIS '{s.fields['synopsis']}' must match the file name '{s.stem}'")
        if s.fields.get("modifies") and s.fields["modifies"].lower() not in ("yes", "no"):
            errors.append(f"{rel}: MODIFIES must be Yes or No")
        if s.fields.get("timeout") and not (s.fields["timeout"].isdigit() and 5 <= int(s.fields["timeout"]) <= 86400):
            errors.append(f"{rel}: TIMEOUT must be a number of seconds between 5 and 86400")
        if len(s.fields.get("description", "")) > 250:
            errors.append(f"{rel}: DESCRIPTION is longer than 250 characters")
        for e in s.env:
            if not ENV_RE.match(e):
                errors.append(f"{rel}: ENV '{e}' must look like 'NAME=default  Description'")
        raw = s.path.read_bytes()
        if s.path.suffix == ".sh":
            first = raw.split(b"\n", 1)[0]
            if first not in (b"#!/usr/bin/env bash", b"#!/bin/bash"):
                errors.append(f"{rel}: first line must be '#!/usr/bin/env bash'")
            if b"\r\n" in raw:
                errors.append(f"{rel}: must use LF line endings")
        key = (s.platform, s.stem.lower())
        if key in seen:
            errors.append(f"{rel}: duplicate script name (also {seen[key]})")
        seen[key] = rel
        if s.fields.get("fix") and s.fields["fix"].lower() not in names:
            errors.append(f"{rel}: FIX '{s.fields['fix']}' does not name an existing script")
        if s.section not in SECTIONS:
            errors.append(f"{rel}: folder '{s.section}' is not listed in SECTIONS in tools/catalog.py")
    return errors


def env_entries(s: Script) -> list[dict]:
    out = []
    for e in s.env:
        m = ENV_RE.match(e)
        if m:
            d = m.groupdict()
            default = d["quoted"] if d["quoted"] is not None else d["default"]
            out.append({"name": d["name"], "default": default, "description": d["description"]})
    return out


def catalog_json(scripts: list[Script]) -> dict:
    return {
        "repository": f"https://github.com/{REPO}",
        "count": len(scripts),
        "scripts": [
            {
                "name": s.stem,
                "category": s.category,
                "platform": s.platform,
                "shell": s.shell,
                "folder": s.section,
                "path": s.rel,
                "url": RAW_BASE + quote(s.rel),
                "description": s.fields.get("description", ""),
                "modifies": s.modifies,
                "timeout": s.timeout,
                "requires": s.fields.get("requires", ""),
                "exit_codes": s.fields.get("exit codes", ""),
                "env": env_entries(s),
                "fix": s.fields.get("fix", ""),
            }
            for s in scripts
        ],
    }


def trmm_json(scripts: list[Script]) -> list[dict]:
    """Entries in the amidaware/community-scripts `community_scripts.json` format."""
    out = []
    for s in scripts:
        platform_label = "Win" if s.platform == "windows" else "Linux"
        env = env_entries(s)
        entry = {
            "guid": str(uuid.uuid5(GUID_NAMESPACE, s.rel)),
            "filename": s.rel,
            "submittedBy": f"https://github.com/{REPO.split('/')[0]}",
            "name": s.stem,
            "description": s.fields.get("description", ""),
            "shell": s.shell,
            "supported_platforms": [s.platform],
            "category": f"Nerdy ({platform_label}):{s.category}",
            "default_timeout": str(s.timeout),
        }
        if env:
            entry["syntax"] = "\n".join(
                f"Environment: {e['name']}={e['default']}  {e['description']}".rstrip() for e in env
            )
            entry["env_vars"] = [f"{e['name']}={e['default']}" for e in env]
        out.append(entry)
    return out


def md_escape(text: str) -> str:
    return text.replace("|", "\\|")


def section_readme(section: str, scripts: list[Script]) -> str:
    title, blurb = SECTIONS[section]
    rows = []
    for s in sorted(scripts, key=lambda x: (x.category, x.stem)):
        link = quote(s.path.relative_to(ROOT / section).as_posix())
        env = ", ".join(f"`{e['name']}`" for e in env_entries(s)) or "—"
        desc = md_escape(s.fields.get("description", ""))
        if s.fields.get("fix"):
            desc += f" **Fix:** {md_escape(s.fields['fix'])}"
        rows.append(
            f"| [{md_escape(s.stem)}]({link}) | {desc} "
            f"| {'Yes' if s.modifies else 'No'} | {env} |"
        )
    return "\n".join([
        f"# {title}",
        "",
        blurb,
        "",
        "> Generated by `tools/catalog.py` from the script headers. Edit the scripts, not this table.",
        "> Settings are environment variables; see [the standard](/NAMING-CONVENTION.md#settings).",
        "",
        f"| Script ({len(scripts)}) | Description | Changes system | Settings |",
        "|---|---|---|---|",
        *rows,
        "",
    ])


def index_table(sections: dict[str, list[Script]], under: str, base: Path) -> str:
    rows = ["| Folder | Scripts | What's inside |", "|---|---|---|"]
    for section in sorted(sections):
        if not section.startswith(under):
            continue
        title, blurb = SECTIONS[section]
        link = quote((ROOT / section).relative_to(base).as_posix())
        rows.append(f"| [{title}]({link}/) | {len(sections[section])} | {blurb} |")
    return "\n".join(rows)


def replace_marked(text: str, content: str) -> str:
    pattern = re.compile(re.escape(MARKER_START) + r".*?" + re.escape(MARKER_END), re.DOTALL)
    if not pattern.search(text):
        raise SystemExit(f"catalog markers not found; add {MARKER_START} ... {MARKER_END}")
    return pattern.sub(lambda _: f"{MARKER_START}\n{content}\n{MARKER_END}", text)


def build(scripts: list[Script]) -> dict[Path, str]:
    outputs: dict[Path, str] = {}
    outputs[ROOT / "catalog/scripts.json"] = json.dumps(catalog_json(scripts), indent=2) + "\n"
    outputs[ROOT / "catalog/trmm-community-scripts.json"] = json.dumps(trmm_json(scripts), indent=2) + "\n"

    sections: dict[str, list[Script]] = {}
    for s in scripts:
        sections.setdefault(s.section, []).append(s)
    for section, items in sections.items():
        outputs[ROOT / section / "README.md"] = section_readme(section, items)

    linux = [s for s in scripts if s.platform == "linux"]
    windows = [s for s in scripts if s.platform == "windows"]
    summary = (
        f"**{len(scripts)} scripts** ({len(windows)} Windows, {len(linux)} Linux) "
        f"across {len(sections)} folders."
    )
    indexes = {
        ROOT / "README.md": summary + "\n\n### Windows\n\n" + index_table(sections, "Windows/", ROOT)
        + "\n\n### Linux\n\n" + index_table(sections, "Linux/", ROOT),
        ROOT / "Linux/README.md": index_table(sections, "Linux/", ROOT / "Linux"),
        ROOT / "Windows/README.md": index_table(sections, "Windows/", ROOT / "Windows"),
        ROOT / "Windows/Powershell/README.md": index_table(sections, "Windows/Powershell/", ROOT / "Windows/Powershell"),
    }
    for path, content in indexes.items():
        outputs[path] = replace_marked(path.read_text(encoding="utf-8"), content)
    return outputs


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=["lint", "build"])
    parser.add_argument("--check", action="store_true", help="with build: fail if generated files are stale")
    args = parser.parse_args()

    scripts = find_scripts()
    if args.command == "lint":
        errors = lint(scripts)
        for e in errors:
            print(f"::error::{e}" if "GITHUB_ACTIONS" in __import__("os").environ else e)
        print(f"Linted {len(scripts)} scripts, {len(errors)} problem(s).")
        return 1 if errors else 0

    stale = []
    for path, content in build(scripts).items():
        current = path.read_text(encoding="utf-8") if path.exists() else None
        if current == content:
            continue
        if args.check:
            stale.append(path.relative_to(ROOT).as_posix())
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content, encoding="utf-8")
            print(f"wrote {path.relative_to(ROOT)}")
    if stale:
        print("Generated files are out of date. Run: python3 tools/catalog.py build")
        for p in stale:
            print(f"  {p}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
