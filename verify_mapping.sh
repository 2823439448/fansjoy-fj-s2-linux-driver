#!/usr/bin/env bash

set -u

expected_matrix_udev="1 0 0 0 1 0"
expected_matrix_kwin="1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1"
failed=0

fail() {
    echo "FAIL: $*"
    failed=1
}

event_path="$(readlink -f /dev/input/by-id/usb-Fansjoy_FJ-S2_*-event-mouse 2>/dev/null)"
if [[ -z "${event_path}" || ! -e "${event_path}" ]]; then
    echo "FAIL: Fansjoy event device not found"
    exit 1
fi
event="$(basename "${event_path}")"
echo "event:              ${event}"

if ! [[ -r "${event_path}" ]]; then
    fail "current user cannot read ${event_path}"
fi

read -r x_max y_max < <(
    python3 -c '
import fcntl, os, struct, sys
fd = os.open(sys.argv[1], os.O_RDONLY | os.O_CLOEXEC)
def axis(code):
    req = (2 << 30) | (24 << 16) | (ord("E") << 8) | (0x40 + code)
    buf = bytearray(24)
    fcntl.ioctl(fd, req, buf, True)
    return struct.unpack("iiiiii", buf)[2]
print(axis(0), axis(1))
os.close(fd)
' "${event_path}"
)

[[ "${x_max:-}" == 16800 ]] || fail "ABS_X max is ${x_max:-unknown}, expected 16800"
[[ "${y_max:-}" == 10500 ]] || fail "ABS_Y max is ${y_max:-unknown}, expected 10500"
echo "ABS ranges:          X=0..${x_max:-?} Y=0..${y_max:-?}"

udev_matrix="$(
    udevadm info --query=property --name="${event_path}" |
    sed -n 's/^LIBINPUT_CALIBRATION_MATRIX=//p'
)"
[[ "${udev_matrix}" == "${expected_matrix_udev}" ]] ||
    fail "udev matrix is '${udev_matrix:-missing}', expected '${expected_matrix_udev}'"
echo "udev matrix:         ${udev_matrix:-missing}"

object_path="/org/kde/KWin/InputDevice/${event}"
get_property() {
    gdbus call --session --dest org.kde.KWin \
        --object-path "${object_path}" \
        --method org.freedesktop.DBus.Properties.Get \
        org.kde.KWin.InputDevice "$1" 2>/dev/null
}

orientation="$(get_property orientationDBus)"
kwin_matrix="$(get_property calibrationMatrix)"
workspace="$(get_property mapToWorkspace)"
area="$(get_property outputArea)"

[[ "${orientation}" == "(<0>,)" ]] ||
    fail "KWin orientation is '${orientation:-missing}', expected 0"
[[ "${kwin_matrix}" == *"${expected_matrix_kwin}"* ]] ||
    fail "KWin matrix is '${kwin_matrix:-missing}', expected the udev matrix"
[[ "${workspace}" == "(<true>,)" ]] ||
    fail "MapToWorkspace is '${workspace:-missing}', expected true"
[[ "${area}" == "(<(0.0, 0.0, 1.0, 1.0)>,)" ]] ||
    fail "OutputArea is '${area:-missing}', expected full workspace"

echo "KWin orientation:    ${orientation:-missing}"
echo "KWin matrix:         ${kwin_matrix:-missing}"
echo "Map to workspace:    ${workspace:-missing}"
echo "Output area:         ${area:-missing}"

if ! grep -q '^fans_joy_s2 ' /proc/modules; then
    fail "fans_joy_s2 module is not loaded"
fi

if systemctl --user show fansjoy-orientation.service -p LoadState --value 2>/dev/null |
    grep -qv '^not-found$'; then
    fail "legacy fansjoy-orientation.service is still installed"
fi
echo "legacy service:      absent"

if (( failed )); then
    echo "RESULT: FAIL"
    exit 1
fi

echo "RESULT: PASS - driver, udev, KDE and KWin mapping are consistent"
