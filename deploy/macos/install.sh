#!/usr/bin/env bash
# Installs, upgrades or removes PrintPilotProxy on macOS (launchd daemon).
#
#   sudo ./install.sh                      install or upgrade and start the daemon
#   sudo ./install.sh --uninstall          remove the program; keep settings and logs
#   sudo ./install.sh --uninstall --purge  also remove settings, logs and the printpilotproxy account
#
# The binaries are not signed or notarized; Gatekeeper may need "xattr -dr com.apple.quarantine <folder>" on the
# extracted archive first. A .pkg installer is not provided. See docs/LINUX.md (macOS section).
set -euo pipefail

readonly SERVICE_USER="printpilotproxy"
readonly SERVICE_GROUP="printpilotproxy"
readonly PREFIX="/opt/printpilotproxy"
readonly LABEL="com.printpilotproxy.service"
readonly PLIST="/Library/LaunchDaemons/${LABEL}.plist"
readonly CLI_LINK="/usr/local/bin/printpilotproxy"
readonly APP_DIR="/Library/Application Support/PrintPilotProxy"
readonly LOG_DIR="/Library/Logs/PrintPilotProxy"
readonly DESKTOP_APP="${PREFIX}/desktop/PrintPilotProxy.app"
# Users who got a desktop icon, one per line; --uninstall reads it.
readonly ICON_USERS="${PREFIX}/desktop-icon-users"

mode="install"
purge=0

die() {
    echo "install.sh: $*" >&2
    exit 1
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --uninstall) mode="uninstall" ;;
        --purge) purge=1 ;;
        -h | --help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option: $1" ;;
    esac
    shift
done

[ "$(id -u)" -eq 0 ] || die "run as root (sudo $0)."

# A free id below 500 (hidden system range) for the account and its group.
free_id() {
    local kind="$1" id=300
    while dscl . -list "/${kind}" "$( [ "${kind}" = Users ] && echo UniqueID || echo PrimaryGroupID )" | awk '{print $2}' | grep -qx "${id}"; do
        id=$((id + 1))
    done
    echo "${id}"
}

# Runs a fixed sh script as another user: $1 user, $2 script. The home folder belongs to that user, so root must never
# read, write or delete there itself (a planted symlink would redirect it).
run_as_user() {
    local user="$1" script="$2" home
    # dscl puts a value with spaces on its own line, indented by one space.
    home="$(dscl /Search -read "/Users/${user}" NFSHomeDirectory 2> /dev/null \
        | sed -n -e 's/^NFSHomeDirectory://' -e 's/^ //' -e '/./p')" || return 1
    home="${home%%$'\n'*}"
    [ -n "${home}" ] || return 1
    (cd / && sudo -u "${user}" /usr/bin/env -i HOME="${home}" PATH=/usr/bin:/bin \
        /bin/sh -c "${script}" sh "${DESKTOP_APP}") < /dev/null > /dev/null 2>&1
}

# The icon is a symlink, which Finder shows with the icon of the app it points to. It has no .app suffix because
# Finder labels a link with its own file name.
# Exit status: 0 done, 10 no desktop folder, 11 the name is taken by something else.
# shellcheck disable=SC2016 # expanded by the user's sh, not here
readonly PLACE_ICON='
link="$HOME/Desktop/PrintPilotProxy"
[ -d "$HOME/Desktop" ] || exit 10
if [ -L "$link" ] && [ "$(readlink "$link")" = "$1" ]; then exit 0; fi
if [ -e "$link" ] || [ -L "$link" ]; then exit 11; fi
ln -s "$1" "$link" || exit 1
'
# shellcheck disable=SC2016 # expanded by the user's sh, not here
readonly REMOVE_ICON='
link="$HOME/Desktop/PrintPilotProxy"
if [ -L "$link" ] && [ "$(readlink "$link")" = "$1" ]; then rm -f "$link" || exit 1; fi
exit 0
'

# Puts an icon on the desktop of the user who ran sudo. Never fails the installation.
create_desktop_icon() {
    local user="${SUDO_USER:-}" uid status=0
    [ -n "${user}" ] || return 0
    uid="$(id -u "${user}" 2> /dev/null)" || return 0
    [ "${uid}" -ne 0 ] || return 0
    run_as_user "${user}" "${PLACE_ICON}" || status=$?
    case "${status}" in
        0) echo "  Added a PrintPilotProxy icon to the desktop of ${user}." ;;
        10) echo "  Note: ${user} has no Desktop folder, so no desktop icon was added."; return 0 ;;
        11) echo "  Note: the desktop of ${user} already has another item named PrintPilotProxy; it was left unchanged."; return 0 ;;
        *) echo "  Note: the desktop icon for ${user} could not be created (macOS may block Terminal from the Desktop folder)."; return 0 ;;
    esac
    if ! grep -qxF -- "${user}" "${ICON_USERS}" 2> /dev/null; then
        echo "${user}" >> "${ICON_USERS}" || echo "  Note: ${ICON_USERS} could not be written; --uninstall will leave the desktop icon."
    fi
}

# Removes the desktop icons recorded above. Never fails the removal.
remove_desktop_icons() {
    local user
    [ -f "${ICON_USERS}" ] || return 0
    while IFS= read -r user; do
        if [ -z "${user}" ] || ! id -u "${user}" > /dev/null 2>&1; then
            continue
        fi
        run_as_user "${user}" "${REMOVE_ICON}" || echo "Note: the desktop icon of ${user} could not be removed."
    done < "${ICON_USERS}"
}

stop_daemon() {
    launchctl bootout "system/${LABEL}" > /dev/null 2>&1 || true
}

if [ "${mode}" = "uninstall" ]; then
    stop_daemon
    rm -f "${PLIST}"
    [ -L "${CLI_LINK}" ] && rm -f "${CLI_LINK}"
    remove_desktop_icons || true
    rm -rf "${PREFIX:?}"
    if [ "${purge}" -eq 1 ]; then
        rm -rf "${APP_DIR:?}" "${LOG_DIR:?}"
        dscl . -delete "/Users/${SERVICE_USER}" > /dev/null 2>&1 || true
        dscl . -delete "/Groups/${SERVICE_GROUP}" > /dev/null 2>&1 || true
        echo "PrintPilotProxy, its settings, logs and account were removed."
    else
        echo "PrintPilotProxy was removed; settings in ${APP_DIR} and logs in ${LOG_DIR} were kept (--purge removes them)."
    fi
    exit 0
fi

source_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
for required in service/PrintPilotProxy.Service cli/printpilotproxy "${LABEL}.plist"; do
    [ -e "${source_dir}/${required}" ] || die "${required} is missing next to install.sh; run it from the extracted release archive."
done

# 1. Group and user (hidden, no login shell).
if ! dscl . -read "/Groups/${SERVICE_GROUP}" > /dev/null 2>&1; then
    gid="$(free_id Groups)"
    dscl . -create "/Groups/${SERVICE_GROUP}"
    dscl . -create "/Groups/${SERVICE_GROUP}" PrimaryGroupID "${gid}"
    dscl . -create "/Groups/${SERVICE_GROUP}" RealName "PrintPilotProxy"
    echo "Created group ${SERVICE_GROUP} (${gid})."
fi
gid="$(dscl . -read "/Groups/${SERVICE_GROUP}" PrimaryGroupID | awk '{print $2}')"
if ! dscl . -read "/Users/${SERVICE_USER}" > /dev/null 2>&1; then
    uid="$(free_id Users)"
    dscl . -create "/Users/${SERVICE_USER}"
    dscl . -create "/Users/${SERVICE_USER}" UniqueID "${uid}"
    dscl . -create "/Users/${SERVICE_USER}" PrimaryGroupID "${gid}"
    dscl . -create "/Users/${SERVICE_USER}" UserShell /usr/bin/false
    dscl . -create "/Users/${SERVICE_USER}" NFSHomeDirectory /var/empty
    dscl . -create "/Users/${SERVICE_USER}" RealName "PrintPilotProxy service"
    dscl . -create "/Users/${SERVICE_USER}" IsHidden 1
    echo "Created user ${SERVICE_USER} (${uid})."
fi

# 2. Program files (replaced on upgrade).
stop_daemon
install -d -m 0755 "${PREFIX}"
rm -rf "${PREFIX:?}/service" "${PREFIX:?}/cli"
cp -R "${source_dir}/service" "${source_dir}/cli" "${PREFIX}/"
desktop_app="${DESKTOP_APP}"
installed_desktop=0
if [ -x "${source_dir}/desktop/PrintPilotProxy.app/Contents/MacOS/PrintPilotProxy.Desktop" ]; then
    install -d -m 0755 "${PREFIX}/desktop"
    staging="$(mktemp -d "${PREFIX}/desktop/.install.XXXXXX")"
    trap 'rm -rf "${staging}"' EXIT
    cp -R "${source_dir}/desktop/PrintPilotProxy.app" "${staging}/"
    rm -rf "${desktop_app:?}"
    mv "${staging}/PrintPilotProxy.app" "${desktop_app}"
    installed_desktop=1
fi
install -d -m 0755 "${PREFIX}/docs"
for doc in docs/LINUX.md docs/CLI.md README.md LICENSE THIRD-PARTY-NOTICES.md; do
    [ -e "${source_dir}/${doc}" ] && cp "${source_dir}/${doc}" "${PREFIX}/docs/"
done
install -m 0755 "${source_dir}/install.sh" "${PREFIX}/install.sh"
chmod 0755 "${PREFIX}/service/PrintPilotProxy.Service" "${PREFIX}/cli/printpilotproxy"
# Apple Silicon only runs signed arm64 code. An archive built on Windows or Linux cannot be signed there, so the
# binaries get an ad-hoc signature here (no identity, no notarization; it only satisfies the kernel's check).
if command -v codesign > /dev/null 2>&1; then
    codesign --force --sign - "${PREFIX}/service/PrintPilotProxy.Service" "${PREFIX}/cli/printpilotproxy" \
        || echo "install.sh: ad-hoc signing failed; on Apple Silicon the binaries may be refused." >&2
    if [ "${installed_desktop}" -eq 1 ] && ! codesign --verify --deep "${desktop_app}" 2>/dev/null; then
        codesign --force --deep --sign - "${desktop_app}" \
            || echo "install.sh: ad-hoc signing failed for the desktop app." >&2
    fi
fi
chown -R root:wheel "${PREFIX}"
install -d -m 0755 /usr/local/bin
ln -sfn "${PREFIX}/cli/printpilotproxy" "${CLI_LINK}"

# 3. Settings, state, management socket folder and logs: service user and group only.
for dir in "${APP_DIR}" "${APP_DIR}/data" "${APP_DIR}/backups" "${APP_DIR}/run" "${LOG_DIR}"; do
    install -d -o "${SERVICE_USER}" -g "${SERVICE_GROUP}" -m 0750 "${dir}"
done
chmod 0700 "${APP_DIR}/backups"

# 4. The daemon.
install -m 0644 -o root -g wheel "${source_dir}/${LABEL}.plist" "${PLIST}"
launchctl bootstrap system "${PLIST}"
launchctl kickstart "system/${LABEL}" > /dev/null 2>&1 || true

cat <<EOF
PrintPilotProxy is installed in ${PREFIX} and running as ${SERVICE_USER}.
  Manage without sudo:  sudo dseditgroup -o edit -a <user> -t user ${SERVICE_GROUP}   (then log in again)
  Status:               printpilotproxy status
  The macOS application firewall (pf / Application Firewall) is not configured by this script.
EOF
if [ -d "${desktop_app}" ]; then
    echo "  Open the desktop app: open \"${desktop_app}\""
fi
if [ "${installed_desktop}" -eq 1 ]; then
    create_desktop_icon || true
fi
