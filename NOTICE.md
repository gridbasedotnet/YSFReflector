# Attribution & third-party notices

This project is a packaging/automation wrapper around an existing GPL-3.0 reflector.

## Bundled: pYSFReflector

`vendor/pYSFReflector/` is a **verbatim copy** of:

- **Project:** pYSFReflector
- **Author:** Antonio Matraia (**IU5JAE**)
- **Upstream:** https://github.com/iu5jae/pYSFReflector
- **License:** GNU General Public License v3.0 (see `vendor/pYSFReflector/LICENSE`,
  reproduced at the repo root as `LICENSE`)
- **Pinned commit:** `54db5d9a187917a16ec8085e1d5281c2a58300ee`
  (recorded in `vendor/pYSFReflector.COMMIT`)

pYSFReflector is itself a Python 3 reimplementation of the original **YSFReflector** by
Jonathan Naylor (**G4KLX**), https://github.com/g4klx/YSFClients (GPL v2). The GPL-3.0
license of pYSFReflector is IU5JAE's own declaration for the Python port; this repository
faithfully carries that upstream license and adds only attribution.

### Modifications to the bundled code

The vendored copy is **unmodified**. One change is applied **at install time only**, to
the *installed* copy under `/opt/ysf-reflector/` (never committed back into `vendor/`):

- On hosts running **Python < 3.11**, `install.sh` rewrites the four occurrences of
  `datetime.UTC` to `datetime.timezone.utc` (the pre-3.11 spelling of the same value), so
  the daemon runs on older interpreters. On Python ≥ 3.11 nothing is changed.

To update the bundled reflector, re-copy the upstream tree into `vendor/pYSFReflector/`,
update `vendor/pYSFReflector.COMMIT`, and note it here.

## This wrapper

Everything outside `vendor/` (installer, uninstaller, config/service templates, scripts,
and `docs/`) is original to this repository and licensed **GPL-3.0** to remain compatible
with the bundled daemon. See `LICENSE`.

## Trademarks

"System Fusion", "C4FM", "WIRES-X", and "Yaesu" are trademarks of their respective
owners. This project is not affiliated with, sponsored by, or endorsed by Yaesu, G4KLX,
or IU5JAE.
