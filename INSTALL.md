# Build, install and verify Fansjoy FJ-S2

All work is done in `/home/dlc/work`.

## Quick automatic install

```bash
cd /home/dlc/work
sudo ./install-fans-joy-s2.sh
```

This installs the build toolchain and kernel headers, builds the module,
installs it under `/lib/modules/$(uname -r)/extra/`, enables loading at boot
through `/etc/modules-load.d/fans-joy-s2.conf`, and installs the single
libinput matrix needed for full-area mapping and vertical flip. KDE orientation
stays at Default to avoid applying the rotation twice.

The explicit equivalent of the recommended `direct` install is:

```bash
sudo ./install-fans-joy-s2.sh libinput "0 1 0 -1 0 1"
```

To remove it:

```bash
sudo ./install-fans-joy-s2.sh uninstall
```

## 1. Install the build toolchain (one time)

```bash
sudo apt update
sudo apt install build-essential linux-headers-$(uname -r) git python3-usb
```

Confirm the kernel build directory exists:

```bash
ls -ld /lib/modules/$(uname -r)/build
```

## 2. Capture raw reports before finalizing the calibration

```bash
cd /home/dlc/work
sudo python3 probe_tablet.py --outfile raw_tablet.log --mark
```

Move the pen to the four corners and press Enter after each hold:

1. top-left, Enter
2. top-right, Enter
3. bottom-right, Enter
4. bottom-left, Enter
5. Ctrl-C

Then generate/update calibration data:

```bash
python3 analyze_tablet.py --log raw_tablet.log
```

Read `fans_joy_s2_calibration.md`.  For the FJ-S2, the X descriptor range is
incorrect: the driver must expose the measured `0..4704` X range.

## 3. libinput calibration (vertical flip)

The driver reports corrected raw coordinates. The shipped udev rule applies
the single libinput matrix needed for vertical flip and full-screen mapping:

```bash
sudo cp /home/dlc/work/99-fans-joy-s2-calibration.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules
sudo udevadm trigger
```

The default matrix is:

```text
0 1 0 -1 0 1
```

Keep KDE Orientation at Default. The rotation is already contained in the
matrix; enabling a second KWin orientation would apply it twice.

## 4. Build the module

```bash
cd /home/dlc/work
make
```

This creates `fans_joy_s2.ko`.

## 5. Test-load without touching boot configuration

First verify the matching VID/PID:

```bash
lsusb | grep -i fansjoy
```

During testing, the tablet interface can be freed from the generic driver:

```bash
sudo rmmod hid-generic
sudo rmmod usbhid
sudo insmod /home/dlc/work/fans_joy_s2.ko
sudo dmesg | tail -30
```

> `rmmod hid-generic` can affect other HID devices.  If you are concerned,
> keep an SSH session open or use a text console.  The final install below is
> safer because the custom driver's id_table only matches `2d80:3013`.

Verify input devices:

```bash
ls /dev/input/event*
sudo evtest
```

Check that:

- pen movement changes `ABS_X` and `ABS_Y`
- pressure changes `ABS_PRESSURE`
- side switches produce `BTN_STYLUS` / `BTN_STYLUS2`
- the keyboard/pad input still reports its keys
- mouse, keyboard and touchpad are unaffected

Unload the test module and restore the generic stack:

```bash
sudo rmmod fans_joy_s2
sudo modprobe usbhid
sudo modprobe hid-generic
```

## 6. Install and enable automatic loading

```bash
cd /home/dlc/work
sudo make install
sudo modprobe fans_joy_s2
```

Enable load at boot:

```bash
echo "fans_joy_s2" | sudo tee /etc/modules-load.d/fans-joy-s2.conf
```

If you are installing on an already-booted system and the tablet is currently
bound to `hid-generic`, the new driver is not automatically forced onto the
existing device.  Either unplug/replug the tablet after running
`sudo modprobe fans_joy_s2`, or use the test sequence in section 4 to unbind
and rebind the HID stack.

Verify:

```bash
lsmod | grep fans_joy_s2
modinfo fans_joy_s2
dmesg | grep fans-joy
```

`modinfo` must report the module at:

```text
/lib/modules/$(uname -r)/extra/fans_joy_s2.ko
```

## 7. After a kernel upgrade

The recommended installer registers the driver with DKMS, so normal kernel
updates rebuild and install it automatically.  Verify the new kernel build:

```bash
dkms status fans-joy-s2
modinfo fans_joy_s2
```

If the module is missing after an update, run the installer again:

```bash
cd /home/dlc/fansjoy-fj-s2-linux-driver
sudo ./install-fans-joy-s2.sh libinput "0 1 0 -1 0 1"
```
