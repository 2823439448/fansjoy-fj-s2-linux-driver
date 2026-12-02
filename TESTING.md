# Fansjoy FJ-S2 regression test

Run this test after every driver, libinput, KDE or kernel update.

## 1. Check module and DKMS

```bash
modinfo fans_joy_s2
dkms status fans-joy-s2
lsmod | grep fans_joy_s2
```

`modinfo` must resolve to the currently running kernel and DKMS must report
`installed`.

## 2. Verify the complete raw hardware range

```bash
cd /home/dlc/fansjoy-fj-s2-linux-driver
python3 verify_tablet.py
```

When prompted, move the pen left-to-right, top-to-bottom and to all four
corners. The test uses a temporary identity calibration matrix, so it is not
affected by KDE rotation settings.

Expected result:

```text
PASS: both axes expose the complete physical tablet range
```

If either axis has less than 90% coverage, do not adjust KDE first. The
problem is below the desktop layer: inspect the driver's HID report parsing,
`ABS_X`/`ABS_Y` limits, or the device report descriptor.

## 3. Verify the desktop mapping

Open KDE System Settings -> Drawing Tablet -> Display and verify:

- Map to screen: All Screens
- Orientation: Default
- Mapped Area: Stretch and Fill

The driver uses one libinput calibration matrix for the required physical
rotation. Do not also enable a KWin orientation rotation: that applies a
second transform and can move the usable area to only half of the screen.

Verify all mapping invariants together:

```bash
cd /home/dlc/fansjoy-fj-s2-linux-driver
./verify_mapping.sh
```

Expected result:

```text
RESULT: PASS - driver, udev, KDE and KWin mapping are consistent
```

## 4. Verify hotplug persistence

Unplug and reconnect the tablet, then run:

```bash
TABLET_EVENT="$(readlink -f /dev/input/by-id/usb-Fansjoy_FJ-S2_*-event-mouse)"
getfacl -p "${TABLET_EVENT}"
udevadm info --query=property --name="${TABLET_EVENT}" |
    grep LIBINPUT_CALIBRATION_MATRIX
```

The active user must have `rw` access to the event node, and the udev matrix
must remain `0 1 0 -1 0 1`. There is intentionally no orientation recovery
service: KDE and udev carry the same matrix, while KWin Orientation stays at
Default. This removes the event-number race that previously applied a second
transform after hotplug.
