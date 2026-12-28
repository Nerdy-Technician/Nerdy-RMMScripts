# Sync scripts into TacticalRMM

[`tools/trmm-sync.py`](tools/trmm-sync.py) pushes the scripts in this repository into your TacticalRMM
server through its REST API. It creates scripts that are missing and updates ones that changed, setting the
code, description, category, shell, platform, timeout and environment-variable defaults from each script's header.

It needs only Python 3.9+ (standard library) and works for anyone: use it with this repo as-is, from a fork,
or with your own scripts.

## What it touches (and what it doesn't)

- It manages only scripts in its own categories: `Nerdy (Win):<Category>` and `Nerdy (Linux):<Category>`.
  Change the prefix with `--category-prefix` (e.g. `Acme`) to keep several libraries apart.
- Your own scripts and the built-in community scripts are never changed. If one of your scripts has the same
  name, it is skipped unless you pass `--adopt`.
- On updates, **timeouts and environment-variable values you changed in TacticalRMM are kept**. New settings are
  added with their defaults, and settings a script no longer reads are dropped. `--reset-settings` puts the
  catalog defaults back.
- Nothing is deleted unless you pass `--prune`, and a filtered sync only prunes within its filters.
- Script checks, tasks and policies that use a script keep working: the script is updated in place.

## 1. Create an API key

1. In TacticalRMM, create a dedicated user (e.g. `script-sync`) with a role that can **manage scripts** and
   nothing else.
2. **Settings → Global Settings → API Keys → Add key**, and pick that user.

> API keys bypass 2FA. Keep the key in a secret store, give it the narrowest role, and set an expiry.

## 2. Run it from your computer

```bash
git clone https://github.com/Nerdy-Technician/Nerdy-RMMScripts.git
cd Nerdy-RMMScripts
export TRMM_API_URL=https://api.example.com     # your API URL, not the web UI URL
read -rs TRMM_API_KEY && export TRMM_API_KEY     # paste the key; it isn't echoed or saved in history

python3 tools/trmm-sync.py --dry-run             # show what would change
python3 tools/trmm-sync.py                       # apply
```

No clone? Download just the tool and let it read everything from GitHub. Pin a tag or commit:

```bash
curl -fsSLO https://raw.githubusercontent.com/Nerdy-Technician/Nerdy-RMMScripts/main/tools/trmm-sync.py
python3 trmm-sync.py --remote --ref main --dry-run   # pin a release tag or commit for production
```

### Options

| Option | What it does |
|---|---|
| `--dry-run` | Show the plan without changing anything (exit code 2 if there are changes) |
| `--platform windows\|linux` | Only one platform (repeatable) |
| `--category Check` | Only these script categories (repeatable) |
| `--name '*BitLocker*'` | Only names matching a glob (repeatable) |
| `--read-only` | Skip scripts whose header says they change the system |
| `--category-prefix Acme` | Manage `Acme (Win):…` / `Acme (Linux):…` instead of `Nerdy` (also `$TRMM_CATEGORY_PREFIX`) |
| `--prune` | Delete managed scripts that are no longer in the catalog (asks first; `--yes` to skip) |
| `--adopt` | Take over same-named scripts that are outside the managed categories |
| `--reset-settings` | Overwrite server-side timeouts and env values with the catalog defaults |
| `--remote --repo owner/name --ref TAG` | Read the catalog and scripts from GitHub instead of disk |
| `--path DIR` | Read from another local checkout |

`TRMM_CA_BUNDLE=/path/to/ca.pem` trusts a private certificate authority. Plain `http://` is refused.

## 3. Sync automatically with GitHub Actions

The [`Sync to TacticalRMM`](.github/workflows/trmm-sync.yml) workflow runs the same tool.

**In this repository or a fork:**

1. **Settings → Environments → New environment** named `tacticalrmm`. Add yourself as a *required reviewer*
   so every sync waits for your approval.
2. In that environment add the secrets `TRMM_API_URL` and `TRMM_API_KEY`.
3. Optional repository variables: `TRMM_CATEGORY_PREFIX`, and `TRMM_RUNNER` (a self-hosted runner label if
   your API isn't reachable from GitHub).
4. Publishing a release syncs that release. **Actions → Sync to TacticalRMM → Run workflow** runs it by hand
   (dry run by default), with platform, category, read-only and prune options.

Without the secrets the workflow does nothing, so forks and pull requests are safe.

**From your own repository (reusable workflow):**

```yaml
# .github/workflows/sync-nerdy-scripts.yml in your repo
name: Sync Nerdy scripts
on:
  workflow_dispatch:
  schedule:
    - cron: '0 6 * * 1'
jobs:
  sync:
    uses: Nerdy-Technician/Nerdy-RMMScripts/.github/workflows/trmm-sync.yml@main   # or a release tag
    with:
      source_ref: main            # pin a release tag or commit you reviewed
      dry_run: false
      read_only: true             # e.g. only checks and collectors
      category_prefix: Nerdy
    secrets:
      TRMM_API_URL: ${{ secrets.TRMM_API_URL }}
      TRMM_API_KEY: ${{ secrets.TRMM_API_KEY }}
```

Create the `tacticalrmm` environment in **your** repository for the approval gate.

## Using it with your own scripts

The tool reads `catalog/scripts.json`. To sync your own library, fork this repo (or copy `tools/` into yours),
put your scripts under `Windows/` and `Linux/` with the [standard header](NAMING-CONVENTION.md), run
`python3 tools/catalog.py build`, and sync with your own `--category-prefix`.

## Security notes

- Anything merged into the source repository can end up running as SYSTEM/root on every agent. Sync reviewed
  releases or pinned commits, keep the environment approval on, and protect your default branch.
- Review a script before you attach it to a check, task or policy; syncing only adds it to the Script Manager.
