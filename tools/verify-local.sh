#!/usr/bin/env bash
# Runs the same linters CI uses, inside Docker, against the given files (default: all scripts).
# Usage: tools/verify-local.sh [file ...]
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
files=("$@")
if [ ${#files[@]} -eq 0 ]; then mapfile -t files < <(git ls-files '*.sh' '*.ps1'; git ls-files --others --exclude-standard '*.sh' '*.ps1'); fi
sh=(); ps=()
for f in "${files[@]}"; do case "$f" in *.sh) sh+=("$f");; *.ps1) ps+=("$f");; esac; done
rc=0
if [ ${#sh[@]} -gt 0 ]; then
  docker run --rm -v "$PWD:/mnt" -w /mnt koalaman/shellcheck:v0.10.0 --severity=warning "${sh[@]}" || rc=1
fi
if [ ${#ps[@]} -gt 0 ]; then
  printf '%s\n' "${ps[@]}" > .verify-ps.txt
  docker run --rm -v "$PWD:/mnt" -v pssa-cache:/root/.local/share/powershell/Modules -w /mnt mcr.microsoft.com/powershell:7.4-ubuntu-22.04 pwsh -NoProfile -Command '
    $ErrorActionPreference = "Stop"
    if (-not (Get-Module -ListAvailable PSScriptAnalyzer)) { Set-PSRepository PSGallery -InstallationPolicy Trusted; Install-Module PSScriptAnalyzer -Scope CurrentUser -Force -RequiredVersion 1.23.0 }
    $bad = 0
    foreach ($f in Get-Content .verify-ps.txt) {
      $t = $null; $e = $null
      [void][System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $f), [ref]$t, [ref]$e)
      foreach ($x in $e) { $bad++; "{0}:{1}: PARSE {2}" -f $f, $x.Extent.StartLineNumber, $x.Message }
      foreach ($r in Invoke-ScriptAnalyzer -Path $f -Settings ./PSScriptAnalyzerSettings.psd1) { $bad++; "{0}:{1}: [{2}] {3}" -f $f, $r.Line, $r.RuleName, $r.Message }
    }
    "PowerShell: $bad problem(s)"; if ($bad) { exit 1 }' || rc=1
  rm -f .verify-ps.txt
fi
python3 tools/catalog.py lint >/tmp/.catalog-lint.$$ 2>&1
# only show lint lines for the requested files
for f in "${files[@]}"; do grep -F "$f:" /tmp/.catalog-lint.$$ && rc=1; done
rm -f /tmp/.catalog-lint.$$
exit $rc
