#!/usr/bin/env bash

# KWin 6.6 resets a tablet's calibration matrix when a newly added libinput
# device is mapped to an output. Keep the FJ-S2 matrix applied across replugs.
set -u

desired="0,1,0,0,-1,0,1,0,0,0,1,0,0,0,0,1"
desired_variant="<'${desired}'>"
kwindest="org.kde.KWin"
kwinpath="/org/kde/KWin/InputDevice"
kwiniface="org.kde.KWin.InputDevice"
kwinmgr="org.kde.KWin.InputDeviceManager"

apply_matrix() {
    local devices device name current

    devices="$(
        gdbus call --session --dest "${kwindest}" --object-path "${kwinpath}" \
            --method org.freedesktop.DBus.Properties.Get \
            "${kwinmgr}" devicesSysNames 2>/dev/null
    )" || return 0

    for device in $(printf '%s\n' "${devices}" | grep -o 'event[0-9][0-9]*'); do
        name="$(
            gdbus call --session --dest "${kwindest}" \
                --object-path "${kwinpath}/${device}" \
                --method org.freedesktop.DBus.Properties.Get \
                "${kwiniface}" name 2>/dev/null
        )" || continue

        [[ "${name}" == *"Fansjoy FJ-S2"* ]] || continue

        current="$(
            gdbus call --session --dest "${kwindest}" \
                --object-path "${kwinpath}/${device}" \
                --method org.freedesktop.DBus.Properties.Get \
                "${kwiniface}" calibrationMatrix 2>/dev/null
        )" || continue

        if [[ "${current}" != *"${desired}"* ]]; then
            if gdbus call --session --dest "${kwindest}" \
                --object-path "${kwinpath}/${device}" \
                --method org.freedesktop.DBus.Properties.Set \
                "${kwiniface}" calibrationMatrix "${desired_variant}" >/dev/null
            then
                logger -t fansjoy-orientation \
                    "applied Inverted Portrait matrix to ${device}"
            fi
        fi
    done
}

apply_matrix

gdbus monitor --session --dest "${kwindest}" --object-path "${kwinpath}" |
while IFS= read -r line; do
    case "${line}" in
        *deviceAdded*)
            # KWin applies output mapping just after announcing the device.
            sleep 1
            apply_matrix
            ;;
    esac
done
