# FJ-S2 compact project context

本文件是当前问题排查的压缩上下文。新会话应先读本文件，再读
`TROUBLESHOOTING.md` 和 `TESTING.md`。

## Current verified state

```text
Date:                2026-12-03
Kernel:              7.0.0-44-generic
DKMS:                fans-joy-s2/1.0.0 installed
Device:              Fansjoy FJ-S2, 2d80:3013
Event node:          event10 at last verification; not stable
Physical size:       approximately 431 x 269 mm
Driver X range:      0..16800, resolution 39
Driver Y range:      0..10500, resolution 39
Required rotation:  none (identity)
udev matrix:         1 0 0 0 1 0
KWin orientation:    0
KWin matrix:         1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1
MapToWorkspace:      true
OutputArea:          0,0,1,1
Legacy service:      removed / must stay absent
```

Last invariant result:

```text
RESULT: PASS - driver, udev, KDE and KWin mapping are consistent
```

## Decisions that must not regress

- Raw evdev confirms hardware X is `0..16800`; smaller values are incomplete captures.
- The driver must explicitly set `ABS_X`, `ABS_Y` and resolutions.
- The verified final calibration matrix is the identity.
- KWin Orientation stays `0`.
- Mapping is workspace-wide and stretched to fill.
- No event-number-specific service or daemon is used.
- `event10` is not a stable identifier; use the by-id symlink.
- Kernel rebuilds go through DKMS.
- If KDE/KWin changes mapping after an update, update code and tests rather
  than reintroducing a second rotation service.

## Commands

Invariant check:

```bash
cd /home/dlc/fansjoy-fj-s2-linux-driver
./verify_mapping.sh
```

Raw hardware coverage check:

```bash
python3 verify_tablet.py
```

Reinstall:

```bash
sudo ./install-fans-joy-s2.sh direct
```

Equivalent explicit install:

```bash
sudo ./install-fans-joy-s2.sh libinput "1 0 0 0 1 0"
```

## Compact failure history

1. Wrong descriptor maximum caused partial X coverage.
2. KWin and KDE sometimes applied orientation and matrix simultaneously.
3. A legacy service hardcoded `event10`; after reboot the node became event23.
4. The service then applied an obsolete 2x matrix to already-correct X range.
5. Missing uaccess prevented KWin from reopening hotplugged devices.
6. Missing DKMS made the custom driver disappear after kernel upgrades.
7. Historical markdown mixed identity, 270-degree and 16800/4704 values, so old
   "verified" statements are not reliable without the current tests.

## Next-session rule

Do not begin by changing KDE settings. Start with `verify_mapping.sh` and
`verify_tablet.py`, identify the failing layer, and only then modify that layer.
