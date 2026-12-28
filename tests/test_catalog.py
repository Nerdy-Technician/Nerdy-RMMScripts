"""Unit tests for tools/catalog.py header parsing and linting."""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "tools"))
import catalog  # noqa: E402

BASH = """#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Example
# DESCRIPTION: Example check.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         EX_WARN=80   Warning threshold (%)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
echo "OK: fine"
"""

POWERSHELL = """<#
.SYNOPSIS
    Collect - Example
.DESCRIPTION
    Example collector.
.NOTES
    Modifies:   No
    Timeout:    45
    Env:        EX_NAME=value   A setting
    Exit Codes: 0 OK | 1 Error
#>
Write-Output 'x'
"""

BATCH = """@echo off
REM SYNOPSIS:    Maintain - Example
REM DESCRIPTION: Example action.
REM MODIFIES:    Yes
REM TIMEOUT:     60
REM EXIT CODES:  0 Success | 1 Failed
"""


class CatalogTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self._orig_root = catalog.ROOT
        catalog.ROOT = self.root

    def tearDown(self):
        catalog.ROOT = self._orig_root
        self.tmp.cleanup()

    def write(self, rel, text):
        p = self.root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8")
        s = catalog.Script(p)
        catalog.parse_header(s)
        return s

    def test_parses_all_three_header_styles(self):
        sh = self.write("Linux/Monitoring/Check - Example.sh", BASH)
        ps = self.write("Windows/Powershell/Collect/Collect - Example.ps1", POWERSHELL)
        bat = self.write("Windows/Batch/Maintain - Example.bat", BATCH)
        self.assertEqual(sh.fields["synopsis"], "Check - Example")
        self.assertEqual(sh.env, ["EX_WARN=80   Warning threshold (%)"])
        self.assertEqual(ps.fields["description"], "Example collector.")
        self.assertEqual(ps.timeout, 45)
        self.assertTrue(bat.modifies)
        self.assertEqual(catalog.lint([sh, ps, bat]), [])

    def test_lint_flags_bad_names_and_mismatched_synopsis(self):
        s = self.write("Linux/Monitoring/check_example.sh", BASH)
        errors = catalog.lint([s])
        self.assertTrue(any("name must be" in e for e in errors))
        self.assertTrue(any("SYNOPSIS" in e for e in errors))

    def test_lint_flags_missing_fields_and_duplicates(self):
        a = self.write("Linux/Monitoring/Check - Example.sh", BASH)
        b = self.write("Linux/Network/Check - Example.sh", "#!/usr/bin/env bash\necho hi\n")
        errors = catalog.lint([a, b])
        self.assertTrue(any("missing TIMEOUT" in e for e in errors))
        self.assertTrue(any("duplicate script name" in e for e in errors))

    def test_trmm_entry_uses_community_format(self):
        s = self.write("Linux/Monitoring/Check - Example.sh", BASH)
        entry = catalog.trmm_json([s])[0]
        self.assertEqual(entry["shell"], "shell")
        self.assertEqual(entry["supported_platforms"], ["linux"])
        self.assertEqual(entry["category"], "Nerdy (Linux):Check")
        self.assertEqual(entry["default_timeout"], "30")
        self.assertEqual(entry["env_vars"], ["EX_WARN=80"])


if __name__ == "__main__":
    unittest.main()
