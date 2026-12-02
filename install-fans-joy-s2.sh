#!/usr/bin/env bash
#
# Fansjoy FJ-S2 driver installer.
#
# Usage:
#   sudo ./install-fans-joy-s2.sh                    # interactive choice
#   sudo ./install-fans-joy-s2.sh direct             # recommended: full mapping + vertical flip
#   sudo ./install-fans-joy-s2.sh libinput "0 1 0 -1 0 1"  # same rotation, explicit matrix
#   sudo ./install-fans-joy-s2.sh uninstall          # unload and remove files
#
# The script uses the directory containing this script as its source
# directory, so you can copy these files to another machine:
#   fans_joy_s2.c
#   Makefile
#   99-fans-joy-s2-calibration.rules
#   install-fans-joy-s2.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODULE_NAME="fans_joy_s2"
KVER="$(uname -r)"
DKMS_PACKAGE="fans-joy-s2"
DKMS_VERSION="1.0.0"
DKMS_SOURCE_DIR="/usr/src/${DKMS_PACKAGE}-${DKMS_VERSION}"
LEGACY_MODULE_DEST="/lib/modules/${KVER}/extra/${MODULE_NAME}.ko"
DEFAULT_MATRIX="0 1 0 -1 0 1"
MODULES_LOAD_CONF="/etc/modules-load.d/fans-joy-s2.conf"
UDEV_RULES_DEST="/etc/udev/rules.d/99-fans-joy-s2-calibration.rules"

if [[ "${EUID}" -ne 0 ]]; then
    echo "Please run as root: sudo $0" >&2
    exit 1
fi

print_usage() {
    cat >&2 <<EOF
Usage:
  sudo $0 direct
      Recommended install: full-area mapping with vertical flip.
  sudo $0 libinput "0 1 0 -1 0 1"
      Install the same vertical flip using the explicit libinput matrix.
  sudo $0 uninstall
      Unload the driver and remove installed files.

Libinput matrix examples:
  identity:     1 0 0 0 1 0
  vertical flip: 0 1 0 -1 0 1   # 270 deg clockwise, used by this installer
  90 deg CW:    0 -1 1 1 0 0
  180 deg:      -1 0 1 0 -1 1

For FJ-S2, keep KDE Orientation at Default. The matrix already contains the
required rotation; selecting Orientation as well would apply it twice.
EOF
}

choose_mode() {
    local answer
    if [[ ! -t 0 ]]; then
        echo "direct"
        return
    fi

    echo "Choose install mode:"
    echo "  1) Direct install: full mapping + vertical flip (recommended)"
    echo "  2) Install with explicit matrix [0 1 0 -1 0 1]"
    read -rp "Choice [1]: " answer || true
    case "${answer:-1}" in
        2) echo "libinput" ;;
        *) echo "direct" ;;
    esac
}

matrix_to_kwin() {
    local -a v=(${1:-${DEFAULT_MATRIX}})
    printf '%s,%s,%s,0,%s,%s,%s,0,0,0,1,0,0,0,0,1' \
        "${v[0]}" "${v[1]}" "${v[2]}" "${v[3]}" "${v[4]}" "${v[5]}"
}

install_libinput_rule() {
    local matrix="${1:-${DEFAULT_MATRIX}}"

    echo "==> Installing libinput calibration rule: ${matrix}"
    mkdir -p "$(dirname "${UDEV_RULES_DEST}")"
    cat > "${UDEV_RULES_DEST}" <<EOF
# Fansjoy FJ-S2 libinput calibration matrix.
# Grant the active seat access so KWin can reopen the input node after hotplug.
ACTION=="add|change", SUBSYSTEM=="input", ATTRS{idVendor}=="2d80", ATTRS{idProduct}=="3013", ENV{ID_INPUT_TABLET}=="1", ENV{LIBINPUT_CALIBRATION_MATRIX}="${matrix}", TAG+="uaccess", RUN{builtin}+="uaccess"
EOF
    udevadm control --reload-rules
    udevadm trigger
}

install_module_dkms() {
    echo "==> Installing DKMS package ${DKMS_PACKAGE}/${DKMS_VERSION}"
    apt-get install -y dkms

    if [[ ! -f "${SCRIPT_DIR}/fans_joy_s2.c" ||
          ! -f "${SCRIPT_DIR}/Makefile" ||
          ! -f "${SCRIPT_DIR}/dkms.conf" ]]; then
        echo "Missing fans_joy_s2.c, Makefile or dkms.conf in ${SCRIPT_DIR}" >&2
        exit 1
    fi

    dkms remove -m "${DKMS_PACKAGE}" -v "${DKMS_VERSION}" --all >/dev/null 2>&1 || true

    install -d "${DKMS_SOURCE_DIR}"
    install -m 0644 "${SCRIPT_DIR}/fans_joy_s2.c" "${DKMS_SOURCE_DIR}/fans_joy_s2.c"
    install -m 0644 "${SCRIPT_DIR}/Makefile" "${DKMS_SOURCE_DIR}/Makefile"
    install -m 0644 "${SCRIPT_DIR}/dkms.conf" "${DKMS_SOURCE_DIR}/dkms.conf"

    dkms add -m "${DKMS_PACKAGE}" -v "${DKMS_VERSION}"
    dkms build -m "${DKMS_PACKAGE}" -v "${DKMS_VERSION}" -k "${KVER}" --force
    dkms install -m "${DKMS_PACKAGE}" -v "${DKMS_VERSION}" -k "${KVER}" --force

    # Remove the old one-kernel-only copy so it cannot shadow the DKMS build.
    rm -f "${LEGACY_MODULE_DEST}"
    depmod -a
}

configure_kde_tablet_defaults() {
    local matrix="${1:-${DEFAULT_MATRIX}}"
    local kwin_matrix
    local config_user="${SUDO_USER:-}"

    if [[ -z "${config_user}" ]]; then
        echo "Warning: cannot determine desktop user; skipping KDE orientation default." >&2
        return
    fi

    kwin_matrix="$(matrix_to_kwin "${matrix}")"

    echo "==> Setting KDE tablet defaults (orientation=0, workspace stretch, matrix=${matrix})"
    sudo -H -u "${config_user}" -- kwriteconfig6 \
        --file kcminputrc \
        --group Libinput \
        --group 11648 \
        --group 12307 \
        --group 'Fansjoy FJ-S2' \
        --key Orientation \
        0

    sudo -H -u "${config_user}" -- kwriteconfig6 \
        --file kcminputrc \
        --group Libinput \
        --group 11648 \
        --group 12307 \
        --group 'Fansjoy FJ-S2' \
        --key OutputArea \
        '0,0,1,1'

    sudo -H -u "${config_user}" -- kwriteconfig6 \
        --file kcminputrc \
        --group Libinput \
        --group 11648 \
        --group 12307 \
        --group 'Fansjoy FJ-S2' \
        --key MapToWorkspace \
        --type bool \
        true

    sudo -H -u "${config_user}" -- kwriteconfig6 \
        --file kcminputrc \
        --group Libinput \
        --group 11648 \
        --group 12307 \
        --group 'Fansjoy FJ-S2' \
        --key CalibrationMatrix \
        "${kwin_matrix}"
}

disable_legacy_orientation_service() {
    local config_user="${SUDO_USER:-}"
    local user_id
    local user_home
    local user_service_dir

    [[ -n "${config_user}" ]] || return 0
    user_id="$(id -u "${config_user}")"
    user_home="$(getent passwd "${config_user}" | cut -d: -f6)"
    user_service_dir="${user_home}/.config/systemd/user"

    sudo -H -u "${config_user}" env \
        XDG_RUNTIME_DIR="/run/user/${user_id}" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${user_id}/bus" \
        systemctl --user disable --now fansjoy-orientation.service 2>/dev/null || true

    rm -f "${user_service_dir}/fansjoy-orientation.service"
    sudo -H -u "${config_user}" env \
        XDG_RUNTIME_DIR="/run/user/${user_id}" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${user_id}/bus" \
        systemctl --user daemon-reload 2>/dev/null || true
}

do_install() {
    local mode="${1:-direct}"
    local matrix="${2:-}"

    if [[ -z "${matrix}" ]]; then
        matrix="${DEFAULT_MATRIX}"
    fi

    echo "==> Unloading any previously loaded ${MODULE_NAME}"
    rmmod "${MODULE_NAME}" 2>/dev/null || true

    echo "==> Installing build dependencies, DKMS and kernel headers for ${KVER}"
    apt-get update
    apt-get install -y build-essential dkms libinput-tools python3-usb
    if ! apt-get install -y "linux-headers-${KVER}"; then
        echo "Warning: exact linux-headers-${KVER} package was not found." >&2
        echo "Trying linux-headers-generic as a fallback." >&2
        apt-get install -y linux-headers-generic
    fi

    install_module_dkms

    install_libinput_rule "${matrix}"
    configure_kde_tablet_defaults "${matrix}"
    disable_legacy_orientation_service

    echo "==> Enabling automatic load at boot"
    printf '%s\n' "${MODULE_NAME}" > "${MODULES_LOAD_CONF}"

    echo "==> Loading module now"
    modprobe "${MODULE_NAME}"

    echo
    echo "Installation complete."
    echo "Boot loader config: ${MODULES_LOAD_CONF}"
    echo "Module file:        $(modinfo -n "${MODULE_NAME}")"
    echo "DKMS package:       ${DKMS_PACKAGE}/${DKMS_VERSION}"
    echo "Libinput rule:      ${UDEV_RULES_DEST}"
    echo "Calibration matrix: ${matrix}"
    echo "Desktop direction:  Default (rotation is already in the matrix)"
    echo
    echo "Verify with:"
    echo "  lsmod | grep ${MODULE_NAME}"
    echo "  modinfo ${MODULE_NAME}"
    echo "  dmesg | grep fans-joy"
}

do_uninstall() {
    echo "==> Unloading module"
    rmmod "${MODULE_NAME}" 2>/dev/null || true

    echo "==> Removing installed files"
    dkms remove -m "${DKMS_PACKAGE}" -v "${DKMS_VERSION}" --all >/dev/null 2>&1 || true
    rm -rf "${DKMS_SOURCE_DIR}"
    rm -f "${MODULES_LOAD_CONF}"
    rm -f "${UDEV_RULES_DEST}"
    rm -f "${LEGACY_MODULE_DEST}"
    depmod -a

    echo "==> Reloading udev rules"
    udevadm control --reload-rules
    udevadm trigger

    echo "Uninstall complete. Replug the tablet or reboot to restore hid-generic."
}

mode="${1:-}"
if [[ -z "${mode}" ]]; then
    mode="$(choose_mode)"
fi

case "${mode}" in
    direct|install)
        do_install direct
        ;;
    libinput|calibration)
        matrix="${2:-}"
        if [[ -z "${matrix}" && -t 0 ]]; then
            read -rp "Libinput matrix [${DEFAULT_MATRIX}]: " matrix || true
        fi
        matrix="${matrix:-${DEFAULT_MATRIX}}"
        do_install libinput "${matrix}"
        ;;
    uninstall)
        do_uninstall
        ;;
    *)
        print_usage
        exit 2
        ;;
esac
