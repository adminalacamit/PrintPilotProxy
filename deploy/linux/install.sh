#!/usr/bin/env bash
# Installs or upgrades PrintPilotProxy on Linux (systemd).
#
#   sudo ./install.sh            install or upgrade, enable and start the service
#   sudo ./install.sh --no-start install or upgrade, do not start (e.g. to edit the configuration first)
#
# Run it from the extracted release archive (the folder that holds service/, cli/ and printpilotproxy.service).
# Safe to run again: existing configuration (/etc/printpilotproxy), state (/var/lib/printpilotproxy) and logs
# (/var/log/printpilotproxy) are kept; only the program files in /opt/printpilotproxy are replaced.
set -euo pipefail

readonly SERVICE_USER="printpilotproxy"
readonly SERVICE_GROUP="printpilotproxy"
readonly PREFIX="/opt/printpilotproxy"
readonly UNIT_NAME="printpilotproxy.service"
readonly UNIT_PATH="/etc/systemd/system/${UNIT_NAME}"
readonly CLI_LINK="/usr/local/bin/printpilotproxy"
readonly CONFIG_DIR="/etc/printpilotproxy"
readonly STATE_DIR="/var/lib/printpilotproxy"
readonly LOG_DIR="/var/log/printpilotproxy"
readonly DESKTOP_BINARY="${PREFIX}/desktop/PrintPilotProxy.Desktop"
readonly MENU_ENTRY="/usr/share/applications/printpilotproxy.desktop"
# Users who got a desktop icon, one per line; uninstall.sh reads it.
readonly ICON_USERS="${PREFIX}/desktop-icon-users"

start_service=1

usage() {
    sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
}

die() {
    echo "install.sh: $*" >&2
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

# Run as the user, with the entry on stdin; $1 is the Exec line that marks a file as ours.
# Exit status: 0 done, 10 no desktop folder, 11 the name is taken by something else, 12 done but not marked trusted.
# shellcheck disable=SC2016 # expanded by the user's sh, not here
readonly PLACE_ICON='
desktop="$(xdg-user-dir DESKTOP)" || desktop=""
[ -n "$desktop" ] || desktop="$HOME/Desktop"
[ -d "$desktop" ] || exit 10
if [ "$desktop" -ef "$HOME" ]; then exit 10; fi
target="$desktop/printpilotproxy.desktop"
if [ -e "$target" ] || [ -L "$target" ]; then
    [ -f "$target" ] && [ ! -L "$target" ] && grep -qxF "$1" "$target" || exit 11
fi
new="$(mktemp "$desktop/.printpilotproxy.XXXXXX")" || exit 1
if ! { cat > "$new" && chmod 0755 "$new" && mv -fT "$new" "$target"; }; then
    rm -f "$new"
    exit 1
fi
gio set "$target" metadata::trusted true || exit 12
touch "$target"
exit 0
'

# Application menu entry, and an icon on the desktop of the user who ran sudo. Never fails the installation.
create_shortcuts() {
    local entry="${source_dir}/printpilotproxy.desktop" account user uid home status=0
    if ! { install -d -m 0755 "${MENU_ENTRY%/*}" && install -m 0644 -o root -g root "${entry}" "${MENU_ENTRY}"; } 2> /dev/null; then
        echo "Note: the application menu entry could not be created."
        return 0
    fi
    [ -n "${SUDO_USER:-}" ] || return 0
    account="$(getent passwd "${SUDO_USER}")" || return 0
    IFS=: read -r user _ uid _ _ home _ <<< "${account}"
    if [ "${uid}" = 0 ] || [ -z "${home}" ]; then
        return 0
    fi
    run_as_user "${user}" "${home}" "${PLACE_ICON}" "Exec=${DESKTOP_BINARY}" < "${MENU_ENTRY}" || status=$?
    case "${status}" in
        0) echo "Added a PrintPilotProxy icon to the desktop of ${user}." ;;
        10) echo "Note: ${user} has no desktop folder, so no desktop icon was added; use the application menu."; return 0 ;;
        11) echo "Note: the desktop of ${user} already has another printpilotproxy.desktop; it was left unchanged."; return 0 ;;
        12) echo "Added a PrintPilotProxy icon to the desktop of ${user}. If it does not open: right-click > Allow Launching." ;;
        *) echo "Note: the desktop icon for ${user} could not be created; use the application menu."; return 0 ;;
    esac
    if ! grep -qxF -- "${user}" "${ICON_USERS}" 2> /dev/null; then
        echo "${user}" >> "${ICON_USERS}" || echo "Note: ${ICON_USERS} could not be written; uninstall will leave the desktop icon."
    fi
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --no-start) start_service=0 ;;
        -h | --help) usage; exit 0 ;;
        *) usage >&2; die "unknown option: $1" ;;
    esac
    shift
done

[ "$(id -u)" -eq 0 ] || die "run as root (sudo ./install.sh)."

source_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
for required in service/PrintPilotProxy.Service cli/printpilotproxy printpilotproxy.service uninstall.sh; do
    [ -e "${source_dir}/${required}" ] || die "${required} is missing next to install.sh; run it from the extracted release archive."
done

have_systemd=0
if command -v systemctl > /dev/null 2>&1 && [ -d /run/systemd/system ]; then
    have_systemd=1
fi

# 1. Account: a system user without a login shell or home, and its group (management permission).
if ! getent group "${SERVICE_GROUP}" > /dev/null; then
    groupadd --system "${SERVICE_GROUP}"
    echo "Created group ${SERVICE_GROUP}."
fi
if ! id -u "${SERVICE_USER}" > /dev/null 2>&1; then
    nologin="$(command -v nologin || echo /usr/sbin/nologin)"
    useradd --system --gid "${SERVICE_GROUP}" --no-create-home --home-dir "${STATE_DIR}" --shell "${nologin}" "${SERVICE_USER}"
    echo "Created user ${SERVICE_USER}."
fi

# 2. Stop a running instance for the upgrade (the unit restarts below).
was_active=0
if [ "${have_systemd}" -eq 1 ] && systemctl is-active --quiet "${UNIT_NAME}"; then
    was_active=1
    systemctl stop "${UNIT_NAME}"
fi

# 3. Program files: copied next to the old ones, then swapped, so a failed copy leaves the old version in place.
install -d -m 0755 "${PREFIX}"
staging="$(mktemp -d "${PREFIX}/.install.XXXXXX")"
trap 'rm -rf "${staging}"' EXIT
cp -R "${source_dir}/service" "${source_dir}/cli" "${staging}/"
parts=(service cli docs)
has_desktop=0
if [ -f "${source_dir}/desktop/PrintPilotProxy.Desktop" ]; then
    cp -R "${source_dir}/desktop" "${staging}/"
    chmod 0755 "${staging}/desktop/PrintPilotProxy.Desktop"
    parts+=(desktop)
    has_desktop=1
fi
install -d -m 0755 "${staging}/docs"
for doc in docs/LINUX.md docs/CLI.md README.md LICENSE THIRD-PARTY-NOTICES.md; do
    if [ -e "${source_dir}/${doc}" ]; then
        cp "${source_dir}/${doc}" "${staging}/docs/"
    fi
done
chmod 0755 "${staging}/service/PrintPilotProxy.Service" "${staging}/cli/printpilotproxy"
chown -R root:root "${staging}"
for part in "${parts[@]}"; do
    rm -rf "${PREFIX:?}/${part}.old"
    if [ -e "${PREFIX}/${part}" ]; then
        mv "${PREFIX}/${part}" "${PREFIX}/${part}.old"
    fi
    mv "${staging}/${part}" "${PREFIX}/${part}"
    rm -rf "${PREFIX:?}/${part}.old"
done
install -m 0755 "${source_dir}/uninstall.sh" "${PREFIX}/uninstall.sh"
ln -sfn "${PREFIX}/cli/printpilotproxy" "${CLI_LINK}"

# 4. Data folders. systemd creates state/log/runtime folders itself; the configuration folder must be writable by the
#    service (it saves config.json), which ConfigurationDirectory= alone does not arrange.
install -d -o "${SERVICE_USER}" -g "${SERVICE_GROUP}" -m 0750 "${CONFIG_DIR}" "${STATE_DIR}" "${LOG_DIR}"
chown "${SERVICE_USER}:${SERVICE_GROUP}" "${CONFIG_DIR}" "${STATE_DIR}" "${LOG_DIR}"
chmod 0750 "${CONFIG_DIR}" "${STATE_DIR}" "${LOG_DIR}"

# 5. The unit.
install -m 0644 "${source_dir}/printpilotproxy.service" "${UNIT_PATH}"
if [ "${have_systemd}" -eq 1 ]; then
    systemctl daemon-reload
    systemctl enable "${UNIT_NAME}" > /dev/null
    if [ "${start_service}" -eq 1 ] || [ "${was_active}" -eq 1 ]; then
        systemctl restart "${UNIT_NAME}"
        echo "Service ${UNIT_NAME} is enabled and started."
    else
        echo "Service ${UNIT_NAME} is enabled; start it with: systemctl start printpilotproxy"
    fi
else
    # Without systemd nobody creates RuntimeDirectory=; the service user could not create it under /run itself.
    install -d -o "${SERVICE_USER}" -g "${SERVICE_GROUP}" -m 0750 /run/printpilotproxy
    echo "systemd is not running on this system: the unit was copied to ${UNIT_PATH} but not enabled."
    echo "Start the service by hand as ${SERVICE_USER}: ${PREFIX}/service/PrintPilotProxy.Service"
fi

# 6. Menu entry and desktop icon, only from an archive with the desktop app.
if [ "${has_desktop}" -eq 1 ]; then
    create_shortcuts || true
fi

cat <<EOF

PrintPilotProxy is installed in ${PREFIX}.
Next steps:
  1. Let an administrator manage it without sudo:  usermod -aG ${SERVICE_GROUP} <user>   (then log in again)
  2. Allow a client:                               printpilotproxy clients add 192.168.10.25 --name "Front desk"
  3. Check:                                        printpilotproxy status
  4. Open the firewall for TCP 3128 and UDP 37421 (not done by this script): see ${PREFIX}/docs/LINUX.md
EOF
if [ -x "${PREFIX}/desktop/PrintPilotProxy.Desktop" ]; then
    echo "Open the desktop app from a graphical session: ${PREFIX}/desktop/PrintPilotProxy.Desktop"
fi
