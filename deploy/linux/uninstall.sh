#!/usr/bin/env bash
# Removes PrintPilotProxy from a Linux (systemd) system.
#
#   sudo /opt/printpilotproxy/uninstall.sh          remove the program; keep configuration, state and logs
#   sudo /opt/printpilotproxy/uninstall.sh --purge  also delete /etc, /var/lib and /var/log folders and the account
#
# Safe to run again. Firewall openings you added by hand are not touched.
set -euo pipefail

readonly SERVICE_USER="printpilotproxy"
readonly SERVICE_GROUP="printpilotproxy"
readonly PREFIX="/opt/printpilotproxy"
readonly UNIT_NAME="printpilotproxy.service"
readonly UNIT_PATH="/etc/systemd/system/${UNIT_NAME}"
readonly CLI_LINK="/usr/local/bin/printpilotproxy"
readonly DESKTOP_BINARY="${PREFIX}/desktop/PrintPilotProxy.Desktop"
readonly MENU_ENTRY="/usr/share/applications/printpilotproxy.desktop"
readonly ICON_USERS="${PREFIX}/desktop-icon-users"

purge=0

usage() {
    sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
}

die() {
    echo "uninstall.sh: $*" >&2
    exit 1
}

# Runs a fixed sh script as another user: $1 user, $2 home, $3 script, then its arguments. The home folder belongs to
# that user, so root must never read, write or delete there itself (a planted symlink would redirect it). The user's
# process gets a clean environment, no terminal and a time limit; callers only use its exit status.
run_as_user() {
    local user="$1" home="$2" script="$3" uid bus
    local -a as_user
    shift 3
    if command -v runuser > /dev/null 2>&1; then
        as_user=(runuser -u "${user}" --)
    else
        as_user=(sudo -u "${user}" --)
    fi
    uid="$(id -u "${user}")" || return 1
    bus="/run/user/${uid}/bus"
    [ -S "${bus}" ] || bus=""
    (cd / && setsid -w "${as_user[@]}" env -i HOME="${home}" USER="${user}" LOGNAME="${user}" \
        PATH=/usr/local/bin:/usr/bin:/bin ${bus:+"DBUS_SESSION_BUS_ADDRESS=unix:path=${bus}"} \
        timeout 30 sh -c "${script}" sh "$@") > /dev/null 2>&1
}

# Run as the user; deletes the icon only if it is a regular file with our Exec line ($1).
# shellcheck disable=SC2016 # expanded by the user's sh, not here
readonly REMOVE_ICON='
desktop="$(xdg-user-dir DESKTOP)" || desktop=""
for folder in "$desktop" "$HOME/Desktop"; do
    target="$folder/printpilotproxy.desktop"
    if [ -n "$folder" ] && [ -f "$target" ] && [ ! -L "$target" ] && grep -qxF "$1" "$target"; then
        rm -f "$target" || exit 1
    fi
done
exit 0
'

# Removes the desktop icons install.sh recorded. Never fails the removal.
remove_desktop_icons() {
    local recorded account user home
    [ -f "${ICON_USERS}" ] || return 0
    while IFS= read -r recorded; do
        [ -n "${recorded}" ] || continue
        account="$(getent passwd "${recorded}")" || continue
        IFS=: read -r user _ _ _ _ home _ <<< "${account}"
        run_as_user "${user}" "${home}" "${REMOVE_ICON}" "Exec=${DESKTOP_BINARY}" < /dev/null \
            || echo "Note: the desktop icon of ${user} could not be removed."
    done < "${ICON_USERS}"
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --purge) purge=1 ;;
        -h | --help) usage; exit 0 ;;
        *) usage >&2; die "unknown option: $1" ;;
    esac
    shift
done

[ "$(id -u)" -eq 0 ] || die "run as root (sudo $0)."

if command -v systemctl > /dev/null 2>&1 && [ -d /run/systemd/system ]; then
    systemctl disable --now "${UNIT_NAME}" > /dev/null 2>&1 || true
fi
rm -f "${UNIT_PATH}"
if command -v systemctl > /dev/null 2>&1 && [ -d /run/systemd/system ]; then
    systemctl daemon-reload
fi

if [ -L "${CLI_LINK}" ]; then
    rm -f "${CLI_LINK}"
fi

rm -f "${MENU_ENTRY}" || true
remove_desktop_icons || true

# The script itself lives in ${PREFIX}; bash has already read it, so removing the folder is safe.
rm -rf "${PREFIX:?}"
echo "PrintPilotProxy program files removed."

if [ "${purge}" -eq 1 ]; then
    rm -rf /etc/printpilotproxy /var/lib/printpilotproxy /var/log/printpilotproxy /run/printpilotproxy
    if id -u "${SERVICE_USER}" > /dev/null 2>&1; then
        userdel "${SERVICE_USER}" || true
    fi
    if getent group "${SERVICE_GROUP}" > /dev/null; then
        groupdel "${SERVICE_GROUP}" || true
    fi
    echo "Configuration, state, logs and the ${SERVICE_USER} account removed."
else
    echo "Kept: /etc/printpilotproxy (configuration), /var/lib/printpilotproxy (state, backups, secret key), /var/log/printpilotproxy."
    echo "Run with --purge to delete them."
fi
