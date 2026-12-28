#!/usr/bin/env python3
"""Sync scripts from this repository (or any repo with the same catalog) into TacticalRMM.

Reads catalog/scripts.json plus each script file and creates or updates the matching scripts
on a TacticalRMM server through its REST API. Only scripts in the managed categories
("<prefix> (Win):..." / "<prefix> (Linux):...") are ever changed, so your own scripts and the
built-in community scripts are left alone.

Configuration (environment variables; the API key is never accepted on the command line):
    TRMM_API_URL       API base URL, e.g. https://api.example.com
    TRMM_API_KEY       API key from Settings > Global Settings > API Keys
    TRMM_CA_BUNDLE     optional CA bundle path for a private certificate authority

Examples:
    python3 tools/trmm-sync.py --dry-run
    python3 tools/trmm-sync.py --platform linux --category Check --category Monitor
    python3 tools/trmm-sync.py --remote --ref main --dry-run       # no clone needed
    python3 tools/trmm-sync.py --prune                             # also delete removed scripts

Exit codes: 0 success (or nothing to do), 1 error, 2 dry run found changes.
"""
from __future__ import annotations

import argparse
import fnmatch
import json
import os
import ssl
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_REPO = "Nerdy-Technician/Nerdy-RMMScripts"
DEFAULT_PREFIX = "Nerdy"
PLATFORM_LABEL = {"windows": "Win", "linux": "Linux", "darwin": "Mac"}
USER_AGENT = "trmm-sync/1.0 (+https://github.com/Nerdy-Technician/Nerdy-RMMScripts)"


class SyncError(Exception):
    pass


# --------------------------------------------------------------------------- source


class Source:
    """Reads the catalog and script bodies from a local checkout or from GitHub."""

    def __init__(self, args: argparse.Namespace):
        self.remote = args.remote
        self.repo = args.repo
        self.ref = args.ref
        self.root = Path(args.path).resolve() if args.path else ROOT

    def _raw_url(self, rel: str) -> str:
        return f"https://raw.githubusercontent.com/{self.repo}/{urllib.parse.quote(self.ref)}/{urllib.parse.quote(rel)}"

    def read(self, rel: str) -> str:
        if not self.remote:
            path = self.root / rel
            if not path.is_file():
                raise SyncError(f"{rel} not found under {self.root}")
            # newline="" keeps CRLF in batch files; cmd labels can break without it.
            with path.open(encoding="utf-8-sig", newline="") as fh:
                return fh.read()
        req = urllib.request.Request(self._raw_url(rel), headers={"User-Agent": USER_AGENT})
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                return resp.read().decode("utf-8-sig")
        except urllib.error.URLError as exc:
            raise SyncError(f"could not download {rel} from {self.repo}@{self.ref}: {exc}") from exc

    def describe(self) -> str:
        return f"{self.repo}@{self.ref} (GitHub)" if self.remote else str(self.root)


# --------------------------------------------------------------------------- API client


class TrmmClient:
    def __init__(self, base_url: str, api_key: str, ca_bundle: str | None):
        if not base_url.startswith("https://"):
            raise SyncError("TRMM_API_URL must start with https://")
        self.base = base_url.rstrip("/")
        self.key = api_key
        self.ctx = ssl.create_default_context(cafile=ca_bundle) if ca_bundle else ssl.create_default_context()

    def request(self, method: str, path: str, body: dict | None = None, query: dict | None = None):
        url = f"{self.base}{path}"
        if query:
            url += "?" + urllib.parse.urlencode(query)
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(url, data=data, method=method, headers={
            "X-API-KEY": self.key,
            "Content-Type": "application/json",
            "Accept": "application/json",
            "User-Agent": USER_AGENT,
        })
        try:
            with urllib.request.urlopen(req, timeout=60, context=self.ctx) as resp:
                raw = resp.read().decode() or "null"
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode(errors="replace")[:300]
            if exc.code in (401, 403):
                raise SyncError(f"{method} {path}: HTTP {exc.code}. Check the API key and that its user can manage scripts.") from exc
            raise SyncError(f"{method} {path}: HTTP {exc.code} {detail}") from exc
        except urllib.error.URLError as exc:
            raise SyncError(f"{method} {path}: {exc.reason}") from exc
        try:
            return json.loads(raw)
        except json.JSONDecodeError:
            return raw

    def list_scripts(self) -> list[dict]:
        result = self.request("GET", "/scripts/", query={"showCommunityScripts": "false", "showHiddenScripts": "true"})
        if not isinstance(result, list):
            raise SyncError(f"unexpected response from GET /scripts/: {str(result)[:200]}")
        return result

    def get_script(self, pk: int) -> dict:
        return self.request("GET", f"/scripts/{pk}/")

    def create(self, payload: dict):
        return self.request("POST", "/scripts/", payload)

    def update(self, pk: int, payload: dict):
        return self.request("PUT", f"/scripts/{pk}/", payload)

    def delete(self, pk: int):
        return self.request("DELETE", f"/scripts/{pk}/")


# --------------------------------------------------------------------------- planning


def category_for(entry: dict, prefix: str) -> str:
    return f"{prefix} ({PLATFORM_LABEL.get(entry['platform'], entry['platform'])}):{entry['category']}"


def syntax_for(entry: dict) -> str:
    lines = [f"Environment: {e['name']}={e['default']}  {e['description']}".rstrip() for e in entry.get("env", [])]
    if entry.get("exit_codes"):
        lines.append(f"Exit codes: {entry['exit_codes']}")
    return "\n".join(lines)


def merge_env(existing: list[str], declared: list[dict], reset: bool) -> list[str]:
    """Keep values you've customised on the server; add new settings; drop ones the script no longer reads."""
    current = {}
    for item in existing or []:
        if "=" in item:
            k, v = item.split("=", 1)
            current[k] = v
    out = []
    for e in declared:
        value = e["default"] if reset or e["name"] not in current else current[e["name"]]
        out.append(f"{e['name']}={value}")
    return out


def wanted_payload(entry: dict, body: str, prefix: str) -> dict:
    return {
        "name": entry["name"],
        "description": entry.get("description", ""),
        "category": category_for(entry, prefix),
        "shell": entry["shell"],
        "script_body": body,
        "supported_platforms": [entry["platform"]],
        "syntax": syntax_for(entry),
        "filename": Path(entry["path"]).name,
        "default_timeout": int(entry.get("timeout") or 90),
        "env_vars": [f"{e['name']}={e['default']}" for e in entry.get("env", [])],
        "args": [],
        "run_as_user": False,
    }


def select(entries: list[dict], args: argparse.Namespace) -> list[dict]:
    out = []
    for e in entries:
        if args.platform and e["platform"] not in args.platform:
            continue
        if args.category and e["category"] not in args.category:
            continue
        if args.name and not any(fnmatch.fnmatch(e["name"].lower(), pat.lower()) for pat in args.name):
            continue
        if args.read_only and e.get("modifies"):
            continue
        out.append(e)
    return out


def server_platforms(script: dict, prefix: str) -> list[str]:
    """Platforms a server-side script applies to: from our category label, else supported_platforms (empty = all)."""
    cat = script.get("category") or ""
    for platform, label in PLATFORM_LABEL.items():
        if cat.startswith(f"{prefix} ({label}):"):
            return [platform]
    return list(script.get("supported_platforms") or []) or list(PLATFORM_LABEL)


def is_managed(script: dict, prefix: str) -> bool:
    cat = script.get("category") or ""
    return any(cat.startswith(f"{prefix} ({label}):") for label in PLATFORM_LABEL.values())


def plan(client: TrmmClient, source: Source, entries: list[dict], args: argparse.Namespace):
    existing = client.list_scripts()
    # Windows and Linux can share a script name, so match on name and platform.
    by_key: dict[tuple[str, str], dict] = {}
    for s in existing:
        for platform in server_platforms(s, args.category_prefix):
            by_key.setdefault((s["name"].lower(), platform), s)

    actions = []  # (verb, name, pk, payload, changed_fields)
    for entry in entries:
        body = source.read(entry["path"])
        want = wanted_payload(entry, body, args.category_prefix)
        current = by_key.get((entry["name"].lower(), entry["platform"]))
        if current is None:
            actions.append(("create", entry["name"], None, want, []))
            continue
        if not is_managed(current, args.category_prefix) and not args.adopt:
            actions.append(("skip", entry["name"], current["id"], None,
                            [f"a script with this name already exists in category '{current.get('category') or '(none)'}'; use --adopt to take it over"]))
            continue
        detail = client.get_script(current["id"])
        # Settings you tune on the server (timeout, env values) are kept unless --reset-settings.
        if not args.reset_settings:
            want["default_timeout"] = detail.get("default_timeout", want["default_timeout"])
        want["env_vars"] = merge_env(detail.get("env_vars") or [], entry.get("env", []), args.reset_settings)
        changed = [k for k, v in want.items() if (detail.get(k) if detail.get(k) is not None else ("" if isinstance(v, str) else v)) != v]
        if changed:
            actions.append(("update", entry["name"], current["id"], {k: want[k] for k in changed}, changed))
        else:
            actions.append(("unchanged", entry["name"], current["id"], None, []))

    if args.prune:
        catalog_keys = {(e["name"].lower(), e["platform"]) for e in entries}
        for s in existing:
            keys = {(s["name"].lower(), p) for p in server_platforms(s, args.category_prefix)}
            if is_managed(s, args.category_prefix) and not keys & catalog_keys and in_scope(s, args):
                actions.append(("delete", s["name"], s["id"], None, []))
    return actions


def in_scope(script: dict, args: argparse.Namespace) -> bool:
    """Prune only within the filters given, so a partial sync never deletes the rest."""
    cat = script.get("category") or ""
    platform_label = cat[len(args.category_prefix) + 2:].split(")", 1)[0] if cat.startswith(args.category_prefix + " (") else ""
    category = cat.split(":", 1)[1] if ":" in cat else ""
    if args.platform and platform_label not in {PLATFORM_LABEL[p] for p in args.platform}:
        return False
    if args.category and category not in args.category:
        return False
    if args.name and not any(fnmatch.fnmatch(script["name"].lower(), pat.lower()) for pat in args.name):
        return False
    return True


# --------------------------------------------------------------------------- main


def parse_args(argv=None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    src = p.add_argument_group("source")
    src.add_argument("--path", help="local repository root (default: the repo this tool lives in)")
    src.add_argument("--remote", action="store_true", help="read the catalog and scripts from GitHub instead of disk")
    src.add_argument("--repo", default=DEFAULT_REPO, help=f"GitHub owner/name for --remote (default: {DEFAULT_REPO})")
    src.add_argument("--ref", default="main", help="branch, tag or commit for --remote; pin a tag or commit for production")
    src.add_argument("--catalog", default="catalog/scripts.json", help="catalog path inside the repository")

    flt = p.add_argument_group("filters")
    flt.add_argument("--platform", action="append", choices=["windows", "linux"], help="only this platform (repeatable)")
    flt.add_argument("--category", action="append", help="only this script category, e.g. Check (repeatable)")
    flt.add_argument("--name", action="append", help="only names matching this glob, e.g. '*Disk*' (repeatable)")
    flt.add_argument("--read-only", action="store_true", help="skip scripts whose header says they modify the system")

    beh = p.add_argument_group("behaviour")
    beh.add_argument("--url", default=os.environ.get("TRMM_API_URL"), help="API base URL (default: $TRMM_API_URL)")
    beh.add_argument("--category-prefix", default=os.environ.get("TRMM_CATEGORY_PREFIX", DEFAULT_PREFIX),
                     help=f"prefix for managed categories (default: {DEFAULT_PREFIX})")
    beh.add_argument("--dry-run", action="store_true", help="show what would change without changing anything")
    beh.add_argument("--prune", action="store_true", help="delete managed scripts that are no longer in the catalog")
    beh.add_argument("--adopt", action="store_true", help="take over same-named scripts outside the managed categories")
    beh.add_argument("--reset-settings", action="store_true",
                     help="overwrite timeouts and env var values you changed on the server with the catalog defaults")
    beh.add_argument("--yes", action="store_true", help="don't ask for confirmation before deleting (with --prune)")
    return p.parse_args(argv)


def main(argv=None) -> int:
    args = parse_args(argv)
    api_key = os.environ.get("TRMM_API_KEY", "")
    if not args.url or not api_key:
        print("ERROR: set TRMM_API_URL (or --url) and TRMM_API_KEY", file=sys.stderr)
        return 1
    if args.category_prefix.strip() != args.category_prefix or not args.category_prefix:
        print("ERROR: --category-prefix must be a non-empty word", file=sys.stderr)
        return 1

    try:
        source = Source(args)
        catalog = json.loads(source.read(args.catalog))
        entries = select(catalog.get("scripts", []), args)
        client = TrmmClient(args.url, api_key, os.environ.get("TRMM_CA_BUNDLE"))
        print(f"Source:  {source.describe()} ({len(entries)} of {len(catalog.get('scripts', []))} scripts selected)")
        print(f"Target:  {client.base}  categories '{args.category_prefix} (Win|Linux):*'")
        actions = plan(client, source, entries, args)
    except SyncError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    counts: dict[str, int] = {}
    for verb, name, _, _, notes in actions:
        counts[verb] = counts.get(verb, 0) + 1
        if verb == "unchanged":
            continue
        extra = f"  ({', '.join(notes)})" if notes else ""
        print(f"  {verb:<9} {name}{extra}")
    print("Plan:    " + ", ".join(f"{n} {v}" for v, n in sorted(counts.items())) if counts else "Plan:    nothing selected")

    pending = [a for a in actions if a[0] in ("create", "update", "delete")]
    if args.dry_run:
        print("Dry run: no changes made.")
        return 2 if pending else 0

    deletes = [a for a in pending if a[0] == "delete"]
    if deletes and not args.yes:
        if not sys.stdin.isatty():
            print("ERROR: --prune would delete scripts; re-run with --yes to confirm", file=sys.stderr)
            return 1
        answer = input(f"Delete {len(deletes)} script(s) from TacticalRMM? Type 'delete' to confirm: ")
        if answer.strip() != "delete":
            pending = [a for a in pending if a[0] != "delete"]
            print("Skipping deletes.")

    errors = 0
    for verb, name, pk, payload, _ in pending:
        try:
            if verb == "create":
                client.create(payload)
            elif verb == "update":
                client.update(pk, payload)
            else:
                client.delete(pk)
            print(f"  done      {verb} {name}")
        except SyncError as exc:
            errors += 1
            print(f"  FAILED    {verb} {name}: {exc}", file=sys.stderr)
    print(f"Finished: {len(pending) - errors} change(s) applied, {errors} failed.")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
