"""Tests for tools/trmm-sync.py using an in-memory fake TacticalRMM API."""
import importlib.util
import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stdout, redirect_stderr
from pathlib import Path
from unittest import mock

SPEC = importlib.util.spec_from_file_location("trmm_sync", Path(__file__).resolve().parent.parent / "tools" / "trmm-sync.py")
sync = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(sync)


class FakeServer:
    """Mimics the subset of the TacticalRMM scripts API the tool uses."""

    def __init__(self, scripts=None):
        self.scripts = {s["id"]: dict(s) for s in (scripts or [])}
        self.next_id = max(self.scripts, default=0) + 1
        self.calls = []

    def request(self, method, path, body=None, query=None):
        self.calls.append((method, path))
        if method == "GET" and path == "/scripts/":
            return [{k: v for k, v in s.items() if k != "script_body"} for s in self.scripts.values()]
        pk = int(path.strip("/").split("/")[1]) if path.count("/") > 2 else None
        if method == "GET":
            return dict(self.scripts[pk])
        if method == "POST":
            self.scripts[self.next_id] = {"id": self.next_id, **body}
            self.next_id += 1
            return f"{body['name']} was added!"
        if method == "PUT":
            self.scripts[pk].update(body)
            return "edited"
        if method == "DELETE":
            del self.scripts[pk]
            return "deleted"
        raise AssertionError((method, path))


def make_repo(tmp):
    root = Path(tmp)
    (root / "catalog").mkdir()
    (root / "Linux").mkdir()
    (root / "Windows").mkdir()
    (root / "Linux/Check - A.sh").write_text("#!/usr/bin/env bash\necho OK: a\n")
    (root / "Windows/Maintain - B.bat").write_bytes(b"@echo off\r\necho OK\r\n")
    catalog = {"scripts": [
        {"name": "Check - A", "category": "Check", "platform": "linux", "shell": "shell", "path": "Linux/Check - A.sh",
         "description": "A check", "modifies": False, "timeout": 30, "exit_codes": "0 OK | 1 Alert",
         "env": [{"name": "A_WARN", "default": "80", "description": "warn"}]},
        {"name": "Maintain - B", "category": "Maintain", "platform": "windows", "shell": "cmd",
         "path": "Windows/Maintain - B.bat", "description": "B action", "modifies": True, "timeout": 60,
         "exit_codes": "0 OK", "env": []},
    ]}
    (root / "catalog/scripts.json").write_text(json.dumps(catalog))
    return root


class SyncTests(unittest.TestCase):
    def run_sync(self, server, *argv):
        out, err = io.StringIO(), io.StringIO()
        env = {"TRMM_API_URL": "https://api.example.test", "TRMM_API_KEY": "test-key"}
        with mock.patch.dict("os.environ", env), \
             mock.patch.object(sync.TrmmClient, "request", lambda self, *a, **k: server.request(*a, **k)), \
             redirect_stdout(out), redirect_stderr(err):
            code = sync.main(["--path", str(self.root), *argv])
        return code, out.getvalue() + err.getvalue()

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = make_repo(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_creates_missing_scripts_with_metadata(self):
        server = FakeServer()
        code, out = self.run_sync(server)
        self.assertEqual(code, 0, out)
        created = {s["name"]: s for s in server.scripts.values()}
        a = created["Check - A"]
        self.assertEqual(a["category"], "Nerdy (Linux):Check")
        self.assertEqual(a["shell"], "shell")
        self.assertEqual(a["env_vars"], ["A_WARN=80"])
        self.assertEqual(a["default_timeout"], 30)
        self.assertEqual(a["supported_platforms"], ["linux"])
        self.assertIn("\r\n", created["Maintain - B"]["script_body"], "batch CRLF must be preserved")

    def test_dry_run_changes_nothing_and_exits_2(self):
        server = FakeServer()
        code, out = self.run_sync(server, "--dry-run")
        self.assertEqual(code, 2)
        self.assertEqual(server.scripts, {})
        self.assertIn("create", out)

    def test_second_run_is_a_no_op(self):
        server = FakeServer()
        self.run_sync(server)
        server.calls.clear()
        code, out = self.run_sync(server, "--dry-run")
        self.assertEqual(code, 0, out)
        self.assertFalse([c for c in server.calls if c[0] in ("POST", "PUT", "DELETE")])

    def test_update_keeps_server_side_settings(self):
        server = FakeServer()
        self.run_sync(server)
        pk = next(k for k, s in server.scripts.items() if s["name"] == "Check - A")
        server.scripts[pk].update({"env_vars": ["A_WARN=95"], "default_timeout": 120, "script_body": "old"})
        code, _ = self.run_sync(server)
        self.assertEqual(code, 0)
        s = server.scripts[pk]
        self.assertEqual(s["script_body"], "#!/usr/bin/env bash\necho OK: a\n")
        self.assertEqual(s["env_vars"], ["A_WARN=95"])
        self.assertEqual(s["default_timeout"], 120)
        self.run_sync(server, "--reset-settings")
        self.assertEqual(server.scripts[pk]["env_vars"], ["A_WARN=80"])
        self.assertEqual(server.scripts[pk]["default_timeout"], 30)

    def test_never_touches_unmanaged_scripts_without_adopt(self):
        server = FakeServer([{"id": 7, "name": "Check - A", "category": "My Scripts", "script_body": "mine"}])
        code, out = self.run_sync(server)
        self.assertEqual(server.scripts[7]["script_body"], "mine")
        self.assertIn("--adopt", out)
        self.run_sync(server, "--adopt")
        self.assertEqual(server.scripts[7]["category"], "Nerdy (Linux):Check")

    def test_prune_only_deletes_managed_scripts_in_scope(self):
        server = FakeServer([
            {"id": 1, "name": "Old Linux", "category": "Nerdy (Linux):Check", "script_body": ""},
            {"id": 2, "name": "Old Windows", "category": "Nerdy (Win):Check", "script_body": ""},
            {"id": 3, "name": "Mine", "category": "Other", "script_body": ""},
        ])
        code, _ = self.run_sync(server, "--prune", "--yes", "--platform", "linux")
        self.assertEqual(code, 0)
        self.assertNotIn(1, server.scripts)
        self.assertIn(2, server.scripts, "out-of-scope managed script must survive a filtered prune")
        self.assertIn(3, server.scripts)

    def test_filters_and_custom_prefix(self):
        server = FakeServer()
        self.run_sync(server, "--read-only", "--category-prefix", "Acme")
        names = {s["name"]: s["category"] for s in server.scripts.values()}
        self.assertEqual(names, {"Check - A": "Acme (Linux):Check"})

    def test_same_name_on_both_platforms_stays_separate(self):
        catalog_path = self.root / "catalog/scripts.json"
        catalog = json.loads(catalog_path.read_text())
        (self.root / "Windows/Check - A.ps1").write_text("Write-Output 'OK: a'\n")
        catalog["scripts"].append({"name": "Check - A", "category": "Check", "platform": "windows",
                                   "shell": "powershell", "path": "Windows/Check - A.ps1", "description": "A on Windows",
                                   "modifies": False, "timeout": 30, "env": []})
        catalog_path.write_text(json.dumps(catalog))
        server = FakeServer()
        self.run_sync(server)
        shells = sorted(s["shell"] for s in server.scripts.values() if s["name"] == "Check - A")
        self.assertEqual(shells, ["powershell", "shell"])
        code, _ = self.run_sync(server, "--dry-run")
        self.assertEqual(code, 0, "second run must be a no-op")

    def test_requires_https_and_credentials(self):
        with mock.patch.dict("os.environ", {"TRMM_API_URL": "http://insecure", "TRMM_API_KEY": "k"}), \
             redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertEqual(sync.main(["--path", str(self.root)]), 1)
        with mock.patch.dict("os.environ", {}, clear=True), redirect_stderr(io.StringIO()):
            self.assertEqual(sync.main(["--path", str(self.root)]), 1)


if __name__ == "__main__":
    unittest.main()
