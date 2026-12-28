## What this changes

<!-- New script, fix, or improvement? Which scripts? -->

## Checklist

- [ ] Named `<Category> - <Descriptive Title>.<ext>` and placed in the right folder
- [ ] Header follows [NAMING-CONVENTION.md](../NAMING-CONVENTION.md) (SYNOPSIS, DESCRIPTION, MODIFIES, TIMEOUT, ENV, EXIT CODES)
- [ ] Settings come from environment variables with defaults; no secrets in the script
- [ ] Exit codes: 0 OK, 1 alert/failed, 2 warning
- [ ] `python3 tools/catalog.py lint` passes and `python3 tools/catalog.py build` output is committed
- [ ] Tested on: <!-- e.g. Windows 11 23H2, Ubuntu 24.04 -->
