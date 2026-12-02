# Fansjoy FJ-S2 verification record

This file records the current verified state on this machine. Historical test
notes that claimed X `0..16800`, identity calibration, or 90/180-degree
orientation are obsolete and must not be used as acceptance criteria.

## Current verified snapshot

Verified on 2026-12-02:

- Kernel: `7.0.0-44-generic`
- DKMS: `fans-joy-s2/1.0.0 installed`
- USB ID: `2d80:3013`
- Effective hardware ranges:
  - X: `0..4704`, resolution `11`
  - Y: `0..10500`, resolution `39`
  - pressure: `0..8191`
  - tilt X/Y: `-9000..9000`
- The HID descriptor's X maximum `16800` is incorrect.
- The current event node is `event23`; event numbers are not stable.
- udev calibration matrix: `0 1 0 -1 0 1`
- KDE/KWin calibration matrix:
  `0,1,0,0,-1,0,1,0,0,0,1,0,0,0,0,1`
- KWin orientation: `0` (Default)
- Mapping mode: workspace-wide, `MapToWorkspace=true`
- Output area: `0,0,1,1`
- Legacy `fansjoy-orientation.service`: absent

## Automated verification

Configuration invariants:

```bash
./verify_mapping.sh
```

Expected:

```text
RESULT: PASS - driver, udev, KDE and KWin mapping are consistent
```

Physical hardware coverage:

```bash
python3 verify_tablet.py
```

Expected after sweeping the complete tablet:

```text
PASS: both axes expose the complete physical tablet range
```

## Required behavior

- The complete physical tablet area reaches the complete workspace.
- Direction remains `纵向（翻转）`, encoded only by
  `0 1 0 -1 0 1`.
- KWin Orientation remains Default.
- Unplug/replug does not require changing KDE settings.
- A kernel update rebuilds the module through DKMS.
- Mouse, keyboard and touchpad remain unaffected.

See `TROUBLESHOOTING.md` for the historical failures and layered diagnosis.
See `CONTEXT.md` for the compact handoff summary.
