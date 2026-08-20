#!/usr/bin/env bash

# =============================================================================
# Remote Desktop — set up remote access to a Linux box, from Iran.
#
# It starts by looking at what the machine actually is:
#   - Is a desktop environment installed at all?
#   - Is the active session X11, Wayland, or a plain text console?
#   - Which display manager is in charge?
#
# If a desktop is already running, the default is to *mirror the existing
# screen* — you see the same session the person at the keyboard sees, and
# nothing about their desktop changes. On X11 that means x11vnc attached to
# the live display; on Wayland it means GNOME Remote Desktop / KRFB, because
# x11vnc cannot see a Wayland session at all (a fact most guides skip).
#
# If there is no desktop, it offers a choice of desktop environments — from
# a ~150 MB XFCE up to a full GNOME — installs the one you pick, and only
# then sets up the remote access tool.
#
# Tools: x11vnc, TigerVNC (virtual desktop), GNOME Remote Desktop (RDP),
#        KRFB (KDE), AnyDesk, RustDesk, DorsaDesk.
#
# Usage:
#   sudo bash remote-desktop.sh              # interactive
#   bash remote-desktop.sh --detect          # print what was detected, no changes
#   sudo bash remote-desktop.sh --install rustdesk
#   sudo bash remote-desktop.sh --desktop xfce
#   sudo bash remote-desktop.sh --status
# =============================================================================

set -uo pipefail

RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
CYAN=$'\033[0;36m'
BOLD=$'\033[1m'
NC=$'\033[0m'

MODE_DETECT=0
MODE_STATUS=0
INSTALL_TOOL=""
INSTALL_DE=""
ASSUME_YES=0
REMOTE_PASS=""

usage() {
  cat << 'USAGE'
Remote Desktop — remote access setup for Linux, tuned for Iranian networks.

  --detect             Print the detected desktop/session state and exit.
  --status             Show which remote-access services are running.
  --install TOOL       x11vnc | tigervnc | grd | krfb | anydesk | rustdesk | dorsadesk
  --desktop NAME       xfce | mate | lxqt | kde | gnome | cinnamon | minimal
  --password PASS      Password for VNC/RDP, for unattended setup.
  -y, --yes            Answer yes to confirmations.
  -h, --help           This text.
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    --detect)     MODE_DETECT=1 ;;
    --status)     MODE_STATUS=1 ;;
    --install)    INSTALL_TOOL="${2:-}"; shift ;;
    --install=*)  INSTALL_TOOL="${1#*=}" ;;
    --desktop)    INSTALL_DE="${2:-}"; shift ;;
    --desktop=*)  INSTALL_DE="${1#*=}" ;;
    --password)   REMOTE_PASS="${2:-}"; shift ;;
    --password=*) REMOTE_PASS="${1#*=}" ;;
    -y|--yes)     ASSUME_YES=1 ;;
    -h|--help)    usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
  shift
done

INTERACTIVE=1
if ! { exec 3< /dev/tty; } 2>/dev/null; then
  INTERACTIVE=0
else
  exec 3<&-
fi

ask() {
  local prompt="$1" default="${2:-}" reply
  if [ "${INTERACTIVE}" -ne 1 ] || [ "${ASSUME_YES}" -eq 1 ]; then
    echo "${default}"
    return
  fi
  printf '%s' "${prompt}" > /dev/tty
  read -r reply < /dev/tty
  echo "${reply:-${default}}"
}

confirm() {
  [ "${ASSUME_YES}" -eq 1 ] && return 0
  local r; r=$(ask "${YELLOW}$1 [y/N]: ${NC}" "N")
  [[ "${r}" =~ ^[Yy]$ ]]
}

SUDO=""
need_root() {
  if [ "$(id -u)" -eq 0 ]; then SUDO=""; return 0; fi
  if command -v sudo &>/dev/null; then SUDO="sudo"; return 0; fi
  echo -e "${RED}This action needs root and sudo is not available.${NC}"
  return 1
}

# Run a command as another user. Works whether we are already that user, root,
# or a sudo-capable user — "${SUDO} -u name" breaks when SUDO is empty.
run_as() {
  local u="$1"; shift
  if [ "$(id -un)" = "${u}" ]; then
    "$@"
  elif command -v sudo &>/dev/null; then
    sudo -u "${u}" "$@"
  else
    su - "${u}" -c "$(printf '%q ' "$@")"
  fi
}

# --- detection --------------------------------------------------------------
PKG=""; DISTRO_ID=""; VERSION_ID=""; ARCH_DEB=""; ARCH_RPM=""
DE_INSTALLED=""; SESSION_TYPE=""; SESSION_USER=""; SESSION_DISPLAY=""
DISPLAY_MANAGER=""; GRAPHICAL_TARGET=""; HEADLESS=1

detect_pkg() {
  if   command -v apt-get &>/dev/null; then PKG="apt"
  elif command -v dnf     &>/dev/null; then PKG="dnf"
  elif command -v yum     &>/dev/null; then PKG="yum"
  elif command -v pacman  &>/dev/null; then PKG="pacman"
  elif command -v zypper  &>/dev/null; then PKG="zypper"
  elif command -v apk     &>/dev/null; then PKG="apk"
  else PKG="unknown"
  fi
  [ -r /etc/os-release ] && {
    DISTRO_ID=$(. /etc/os-release; echo "${ID:-}")
    VERSION_ID=$(. /etc/os-release; echo "${VERSION_ID:-}")
  }
  case "$(uname -m)" in
    x86_64)  ARCH_DEB="amd64"; ARCH_RPM="x86_64" ;;
    aarch64) ARCH_DEB="arm64"; ARCH_RPM="aarch64" ;;
    armv7l)  ARCH_DEB="armhf"; ARCH_RPM="armv7hl" ;;
    *)       ARCH_DEB="$(dpkg --print-architecture 2>/dev/null || uname -m)"; ARCH_RPM="$(uname -m)" ;;
  esac
}

detect_desktop() {
  DE_INSTALLED=""
  command -v gnome-shell     &>/dev/null && DE_INSTALLED="${DE_INSTALLED}gnome "
  command -v plasmashell     &>/dev/null && DE_INSTALLED="${DE_INSTALLED}kde "
  command -v xfce4-session   &>/dev/null && DE_INSTALLED="${DE_INSTALLED}xfce "
  command -v mate-session    &>/dev/null && DE_INSTALLED="${DE_INSTALLED}mate "
  command -v lxqt-session    &>/dev/null && DE_INSTALLED="${DE_INSTALLED}lxqt "
  command -v cinnamon        &>/dev/null && DE_INSTALLED="${DE_INSTALLED}cinnamon "
  command -v budgie-desktop  &>/dev/null && DE_INSTALLED="${DE_INSTALLED}budgie "
  command -v openbox         &>/dev/null && DE_INSTALLED="${DE_INSTALLED}openbox "
  DE_INSTALLED="${DE_INSTALLED% }"

  for dm in gdm3 gdm sddm lightdm lxdm xdm; do
    if systemctl is-active --quiet "${dm}" 2>/dev/null; then DISPLAY_MANAGER="${dm}"; break; fi
  done
  GRAPHICAL_TARGET=$(systemctl get-default 2>/dev/null)

  # The session that owns a seat is the one a remote viewer would mirror.
  SESSION_TYPE=""; SESSION_USER=""; SESSION_DISPLAY=""
  if command -v loginctl &>/dev/null; then
    local sid
    while read -r sid; do
      [ -z "${sid}" ] && continue
      local t seat act
      t=$(loginctl show-session "${sid}" -p Type --value 2>/dev/null)
      seat=$(loginctl show-session "${sid}" -p Seat --value 2>/dev/null)
      act=$(loginctl show-session "${sid}" -p Active --value 2>/dev/null)
      if [ -n "${seat}" ] && [ "${act}" = "yes" ] && { [ "${t}" = "x11" ] || [ "${t}" = "wayland" ]; }; then
        SESSION_TYPE="${t}"
        SESSION_USER=$(loginctl show-session "${sid}" -p Name --value 2>/dev/null)
        SESSION_DISPLAY=$(loginctl show-session "${sid}" -p Display --value 2>/dev/null)
        break
      fi
    done < <(loginctl list-sessions --no-legend 2>/dev/null | awk '{print $1}')
  fi
  [ -z "${SESSION_TYPE}" ] && [ -n "${DISPLAY:-}" ] && SESSION_TYPE="x11"
  [ -z "${SESSION_TYPE}" ] && [ -n "${WAYLAND_DISPLAY:-}" ] && SESSION_TYPE="wayland"

  if [ -n "${DE_INSTALLED}" ] || [ -n "${DISPLAY_MANAGER}" ] || [ "${GRAPHICAL_TARGET}" = "graphical.target" ]; then
    HEADLESS=0
  else
    HEADLESS=1
  fi
}

print_detection() {
  echo ""
  echo -e "${CYAN}─── This machine ────────────────────────────────────${NC}"
  echo "  Distro          : ${DISTRO_ID} ${VERSION_ID} (${PKG})"
  echo "  Desktop(s)      : ${DE_INSTALLED:-none installed}"
  echo "  Display manager : ${DISPLAY_MANAGER:-none running}"
  echo "  systemd target  : ${GRAPHICAL_TARGET:-unknown}"
  if [ -n "${SESSION_TYPE}" ]; then
    echo "  Active session  : ${SESSION_TYPE} (user ${SESSION_USER:-?}${SESSION_DISPLAY:+, display ${SESSION_DISPLAY}})"
  else
    echo "  Active session  : none graphical (console only)"
  fi
  echo -e "${CYAN}─────────────────────────────────────────────────────${NC}"

  if [ "${HEADLESS}" -eq 1 ]; then
    echo -e "${YELLOW}No desktop environment found. Pick one before setting up remote access.${NC}"
  elif [ "${SESSION_TYPE}" = "wayland" ]; then
    echo -e "${YELLOW}The live session is Wayland.${NC}"
    echo -e "${YELLOW}x11vnc cannot capture a Wayland session — it will connect and show a black${NC}"
    echo -e "${YELLOW}screen. Use GNOME Remote Desktop / KRFB, or RustDesk (PipeWire capture),${NC}"
    echo -e "${YELLOW}or switch the login screen back to Xorg (this script can do that).${NC}"
  elif [ "${SESSION_TYPE}" = "x11" ]; then
    echo -e "${GREEN}The live session is X11 — x11vnc can mirror it exactly as it is.${NC}"
  else
    echo -e "${YELLOW}A desktop is installed but nobody is logged in graphically.${NC}"
    echo -e "${YELLOW}A virtual desktop (TigerVNC) gives you a session of your own; x11vnc only${NC}"
    echo -e "${YELLOW}works once someone is logged in at the physical screen.${NC}"
  fi
}

# --- helpers ----------------------------------------------------------------
pkg_install() {
  need_root || return 1
  case "${PKG}" in
    apt)    ${SUDO} env DEBIAN_FRONTEND=noninteractive apt-get install -y "$@" ;;
    dnf)    ${SUDO} dnf install -y "$@" ;;
    yum)    ${SUDO} yum install -y "$@" ;;
    pacman) ${SUDO} pacman -S --noconfirm --needed "$@" ;;
    zypper) ${SUDO} zypper --non-interactive install "$@" ;;
    apk)    ${SUDO} apk add --no-cache "$@" ;;
    *) echo -e "${RED}Unknown package manager.${NC}"; return 1 ;;
  esac
}

pkg_refresh() {
  need_root || return 1
  case "${PKG}" in
    apt)    ${SUDO} apt-get update -y ;;
    dnf)    ${SUDO} dnf -y makecache ;;
    yum)    ${SUDO} yum -y makecache ;;
    pacman) ${SUDO} pacman -Sy --noconfirm ;;
    zypper) ${SUDO} zypper --non-interactive refresh ;;
    apk)    ${SUDO} apk update ;;
  esac
}

open_firewall() {
  # open_firewall proto port [port...]
  local proto="$1"; shift
  need_root || return 0
  local p
  if command -v ufw &>/dev/null && ${SUDO} ufw status 2>/dev/null | grep -q "Status: active"; then
    for p in "$@"; do ${SUDO} ufw allow "${p}/${proto}" >/dev/null 2>&1; done
    echo -e "${GREEN}Opened ${*} /${proto} in ufw.${NC}"
  elif command -v firewall-cmd &>/dev/null && ${SUDO} firewall-cmd --state &>/dev/null; then
    for p in "$@"; do ${SUDO} firewall-cmd --permanent --add-port="${p}/${proto}" >/dev/null 2>&1; done
    ${SUDO} firewall-cmd --reload >/dev/null 2>&1
    echo -e "${GREEN}Opened ${*} /${proto} in firewalld.${NC}"
  fi
}

local_ips() {
  ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d'/' -f1
}

show_connect_info() {
  local what="$1" port="$2"
  echo ""
  echo -e "${GREEN}${BOLD}Connect to ${what} at:${NC}"
  local ip
  for ip in $(local_ips); do
    echo -e "  ${CYAN}${ip}${port:+:${port}}${NC}"
  done
  echo -e "${YELLOW}Only reachable from outside your LAN if the port is forwarded on the router.${NC}"
  echo -e "${YELLOW}Safer alternative: keep the port closed and tunnel over SSH:${NC}"
  echo -e "${CYAN}  ssh -L ${port:-5900}:localhost:${port:-5900} ${USER:-user}@$(local_ips | head -1)${NC}"
}

# --- desktop environments ---------------------------------------------------
DE_CHOICES=(
  "xfce|XFCE|lightest full desktop, X11 by default — best match for VNC|~400 MB"
  "mate|MATE|classic GNOME 2 layout, X11, light|~500 MB"
  "lxqt|LXQt|very light Qt desktop, X11|~350 MB"
  "cinnamon|Cinnamon|modern, X11, mid-weight|~700 MB"
  "kde|KDE Plasma|full featured, Wayland or X11, has KRFB built in|~1.2 GB"
  "gnome|GNOME|Ubuntu's default, Wayland-first, has GNOME Remote Desktop|~1.5 GB"
  "minimal|Minimal X + Openbox|no desktop, just a window manager for VNC|~80 MB"
)

de_packages() {
  local de="$1"
  case "${PKG}:${de}" in
    apt:xfce)      echo "xfce4 xfce4-goodies dbus-x11 x11-xserver-utils" ;;
    apt:mate)      echo "mate-desktop-environment dbus-x11" ;;
    apt:lxqt)      echo "lxqt-core openbox dbus-x11" ;;
    apt:cinnamon)  echo "cinnamon-desktop-environment dbus-x11" ;;
    apt:kde)       echo "kde-plasma-desktop" ;;
    apt:gnome)     echo "ubuntu-desktop-minimal" ;;
    apt:minimal)   echo "xserver-xorg xinit openbox xterm dbus-x11" ;;
    dnf:xfce|yum:xfce)     echo "@xfce-desktop-environment" ;;
    dnf:mate|yum:mate)     echo "@mate-desktop-environment" ;;
    dnf:lxqt|yum:lxqt)     echo "@lxqt-desktop-environment" ;;
    dnf:cinnamon|yum:cinnamon) echo "@cinnamon-desktop-environment" ;;
    dnf:kde|yum:kde)       echo "@kde-desktop-environment" ;;
    dnf:gnome|yum:gnome)   echo "@gnome-desktop-environment" ;;
    dnf:minimal|yum:minimal) echo "xorg-x11-server-Xorg xorg-x11-xinit openbox xterm" ;;
    pacman:xfce)     echo "xfce4 xfce4-goodies xorg" ;;
    pacman:mate)     echo "mate mate-extra xorg" ;;
    pacman:lxqt)     echo "lxqt openbox xorg" ;;
    pacman:cinnamon) echo "cinnamon xorg" ;;
    pacman:kde)      echo "plasma-meta" ;;
    pacman:gnome)    echo "gnome" ;;
    pacman:minimal)  echo "xorg-server xorg-xinit openbox xterm" ;;
    zypper:xfce)     echo "patterns-xfce-xfce" ;;
    zypper:kde)      echo "patterns-kde-kde_plasma" ;;
    zypper:gnome)    echo "patterns-gnome-gnome_basic" ;;
    zypper:*)        echo "xorg-x11-server openbox xterm" ;;
    apk:*)           echo "xfce4 xfce4-terminal xorg-server" ;;
    *) echo "" ;;
  esac
}

install_desktop() {
  local de="$1"
  local pkgs; pkgs=$(de_packages "${de}")
  if [ -z "${pkgs}" ]; then
    echo -e "${RED}No package set known for '${de}' on ${PKG}.${NC}"
    return 1
  fi
  echo -e "${YELLOW}Installing ${de}: ${pkgs}${NC}"
  confirm "This downloads a lot of packages. Continue?" || return 1
  pkg_refresh
  # shellcheck disable=SC2086
  pkg_install ${pkgs} || return 1

  if [ "${PKG}" = "apt" ] && [ "${de}" != "minimal" ]; then
    pkg_install lightdm >/dev/null 2>&1 || true
  fi
  need_root && ${SUDO} systemctl set-default graphical.target >/dev/null 2>&1
  echo -e "${GREEN}${de} installed. Reboot (or 'systemctl isolate graphical.target') to start it.${NC}"
  detect_desktop
}

choose_desktop() {
  echo ""
  echo -e "${BOLD}No desktop is installed. Pick one to install:${NC}"
  echo ""
  local i=1 e
  for e in "${DE_CHOICES[@]}"; do
    IFS='|' read -r key name desc size <<< "${e}"
    printf "%2d) ${BOLD}%-18s${NC} %-8s %s\n" "${i}" "${name}" "${size}" "${desc}"
    i=$((i + 1))
  done
  echo " 0) Back"
  echo ""
  echo -e "${CYAN}For remote access over a slow link, XFCE or LXQt on X11 is by far the${NC}"
  echo -e "${CYAN}smoothest — they redraw less, and every VNC server can capture them.${NC}"
  local pick; pick=$(ask "${YELLOW}Your choice [0-${#DE_CHOICES[@]}]: ${NC}" "0")
  [ "${pick}" = "0" ] && return 1
  if [[ "${pick}" =~ ^[0-9]+$ ]] && [ "${pick}" -ge 1 ] && [ "${pick}" -le "${#DE_CHOICES[@]}" ]; then
    local key; key=$(echo "${DE_CHOICES[$((pick - 1))]}" | cut -d'|' -f1)
    install_desktop "${key}"
  else
    echo -e "${RED}Invalid choice.${NC}"
    return 1
  fi
}

# --- remote access tools ----------------------------------------------------
install_x11vnc() {
  if [ "${SESSION_TYPE}" = "wayland" ]; then
    echo -e "${RED}The active session is Wayland; x11vnc would show a black screen.${NC}"
    confirm "Install it anyway (for a future Xorg session)?" || return 1
  fi
  pkg_install x11vnc || return 1

  local pass="${REMOTE_PASS}"
  [ -z "${pass}" ] && pass=$(ask "${YELLOW}VNC password (leave empty to be prompted by x11vnc later): ${NC}" "")
  need_root || return 1
  ${SUDO} mkdir -p /etc/x11vnc
  if [ -n "${pass}" ]; then
    ${SUDO} x11vnc -storepasswd "${pass}" /etc/x11vnc/passwd >/dev/null 2>&1
    ${SUDO} chmod 600 /etc/x11vnc/passwd
  fi

  local target_user="${SESSION_USER:-${SUDO_USER:-${USER}}}"
  local auth_opt="-auth guess"
  ${SUDO} tee /etc/systemd/system/x11vnc.service >/dev/null << EOF
[Unit]
Description=x11vnc — mirror the live X session
After=display-manager.service network-online.target
Wants=display-manager.service

[Service]
Type=simple
ExecStart=/usr/bin/x11vnc -display :0 ${auth_opt} -forever -loop -noxdamage -repeat -shared -rfbport 5900 $([ -f /etc/x11vnc/passwd ] && echo "-rfbauth /etc/x11vnc/passwd" || echo "-nopw")
Restart=on-failure
RestartSec=5
User=root

[Install]
WantedBy=multi-user.target
EOF
  ${SUDO} systemctl daemon-reload
  ${SUDO} systemctl enable --now x11vnc.service
  open_firewall tcp 5900
  echo -e "${GREEN}x11vnc is running and mirrors the session on display :0 (user ${target_user}).${NC}"
  show_connect_info "VNC" 5900
}

install_tigervnc() {
  case "${PKG}" in
    apt)    pkg_install tigervnc-standalone-server tigervnc-common ;;
    dnf|yum) pkg_install tigervnc-server ;;
    pacman) pkg_install tigervnc ;;
    zypper) pkg_install tigervnc ;;
    *) echo -e "${RED}TigerVNC packages unknown for ${PKG}.${NC}"; return 1 ;;
  esac || return 1

  local target_user="${SUDO_USER:-${USER}}"
  echo -e "${YELLOW}Set the VNC password for ${target_user} (runs vncpasswd as that user):${NC}"
  if [ "${INTERACTIVE}" -eq 1 ]; then
    run_as "${target_user}" vncpasswd < /dev/tty || true
  else
    echo -e "${YELLOW}Non-interactive: run 'vncpasswd' as ${target_user} before starting the server.${NC}"
  fi

  local de_cmd="startxfce4"
  case "${DE_INSTALLED}" in
    *xfce*)     de_cmd="startxfce4" ;;
    *mate*)     de_cmd="mate-session" ;;
    *lxqt*)     de_cmd="startlxqt" ;;
    *kde*)      de_cmd="startplasma-x11" ;;
    *cinnamon*) de_cmd="cinnamon-session" ;;
    *gnome*)    de_cmd="gnome-session" ;;
    *openbox*)  de_cmd="openbox-session" ;;
  esac
  run_as "${target_user}" mkdir -p "/home/${target_user}/.vnc"
  run_as "${target_user}" tee "/home/${target_user}/.vnc/xstartup" >/dev/null << EOF
#!/bin/sh
unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS
exec ${de_cmd}
EOF
  ${SUDO} chmod +x "/home/${target_user}/.vnc/xstartup"

  ${SUDO} tee /etc/systemd/system/vncserver@.service >/dev/null << EOF
[Unit]
Description=TigerVNC virtual desktop on display %i
After=network-online.target

[Service]
Type=forking
User=${target_user}
WorkingDirectory=/home/${target_user}
ExecStartPre=-/usr/bin/vncserver -kill :%i
ExecStart=/usr/bin/vncserver :%i -geometry 1600x900 -depth 24 -localhost no
ExecStop=/usr/bin/vncserver -kill :%i

[Install]
WantedBy=multi-user.target
EOF
  ${SUDO} systemctl daemon-reload
  ${SUDO} systemctl enable --now vncserver@1.service
  open_firewall tcp 5901
  echo -e "${GREEN}TigerVNC is serving a virtual desktop (${de_cmd}) on :1.${NC}"
  echo -e "${YELLOW}This is a session of its own — it does not mirror the physical screen.${NC}"
  show_connect_info "VNC" 5901
}

install_grd() {
  # GNOME Remote Desktop: the correct answer for a Wayland GNOME session.
  if ! command -v gnome-shell &>/dev/null; then
    echo -e "${RED}GNOME is not installed, so GNOME Remote Desktop does not apply.${NC}"
    return 1
  fi
  case "${PKG}" in
    apt)     pkg_install gnome-remote-desktop ;;
    dnf|yum) pkg_install gnome-remote-desktop ;;
    pacman)  pkg_install gnome-remote-desktop ;;
    zypper)  pkg_install gnome-remote-desktop ;;
    *) echo -e "${RED}Unknown package for ${PKG}.${NC}"; return 1 ;;
  esac || return 1

  if ! command -v grdctl &>/dev/null; then
    echo -e "${YELLOW}grdctl is not available; enable screen sharing from Settings → Sharing instead.${NC}"
    return 1
  fi

  local target_user="${SESSION_USER:-${SUDO_USER:-${USER}}}"
  local rdp_user rdp_pass
  rdp_user=$(ask "${YELLOW}RDP username [${target_user}]: ${NC}" "${target_user}")
  rdp_pass="${REMOTE_PASS}"
  [ -z "${rdp_pass}" ] && rdp_pass=$(ask "${YELLOW}RDP password: ${NC}" "")
  if [ -z "${rdp_pass}" ]; then
    echo -e "${RED}A password is required for RDP.${NC}"
    return 1
  fi

  # grdctl must run inside the target user's session bus.
  local uid; uid=$(id -u "${target_user}")
  local certdir="/home/${target_user}/.local/share/gnome-remote-desktop"
  run_as "${target_user}" mkdir -p "${certdir}"
  if [ ! -f "${certdir}/rdp-tls.crt" ]; then
    echo -e "${YELLOW}Generating a self-signed TLS certificate for RDP...${NC}"
    run_as "${target_user}" openssl req -new -newkey rsa:4096 -days 3650 -nodes -x509 \
      -subj "/C=IR/ST=Tehran/L=Tehran/O=iran-dev-tools/CN=$(hostname)" \
      -out "${certdir}/rdp-tls.crt" -keyout "${certdir}/rdp-tls.key" >/dev/null 2>&1
  fi

  # grdctl talks to the user's session daemon, so it needs that user's bus.
  in_session() {
    run_as "${target_user}" env \
      XDG_RUNTIME_DIR="/run/user/${uid}" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${uid}/bus" \
      "$@"
  }

  local failed=0
  # Key first: grdctl validates the pair, and setting the cert alone warns.
  in_session grdctl rdp set-tls-key  "${certdir}/rdp-tls.key" 2>/dev/null || failed=1
  in_session grdctl rdp set-tls-cert "${certdir}/rdp-tls.crt" || failed=1
  if ! in_session grdctl rdp set-credentials "${rdp_user}" "${rdp_pass}"; then
    failed=1
    echo -e "${YELLOW}Could not store the RDP credentials. Run this inside the desktop session:${NC}"
    echo -e "${CYAN}  grdctl rdp set-credentials ${rdp_user} <password>${NC}"
  fi
  in_session grdctl rdp disable-view-only 2>/dev/null || true
  in_session grdctl rdp enable || failed=1
  in_session systemctl --user enable --now gnome-remote-desktop.service >/dev/null 2>&1 || true

  open_firewall tcp 3389
  echo ""
  in_session grdctl status 2>/dev/null | sed 's/^/  /'
  if in_session grdctl status 2>/dev/null | grep -q "Status: enabled"; then
    echo -e "${GREEN}GNOME Remote Desktop (RDP) is enabled — it shares the live session, Wayland included.${NC}"
    echo -e "${CYAN}Connect with any RDP client (Remmina, mstsc.exe, Microsoft Remote Desktop).${NC}"
    show_connect_info "RDP" 3389
  else
    echo -e "${RED}RDP is still not enabled — see the status above.${NC}"
    return 1
  fi
  [ "${failed}" -eq 1 ] && echo -e "${YELLOW}Some steps needed the desktop session; re-run them while logged in.${NC}"
  return 0
}

install_krfb() {
  case "${PKG}" in
    apt)     pkg_install krfb ;;
    dnf|yum) pkg_install krfb ;;
    pacman)  pkg_install krfb ;;
    zypper)  pkg_install krfb ;;
    *) return 1 ;;
  esac || return 1
  open_firewall tcp 5900
  echo -e "${GREEN}KRFB installed — start it from the KDE menu ('Desktop Sharing') to share the live session.${NC}"
  show_connect_info "VNC" 5900
}

install_anydesk() {
  echo -e "${YELLOW}Installing AnyDesk...${NC}"
  need_root || return 1
  case "${PKG}" in
    apt)
      ${SUDO} install -m 0755 -d /etc/apt/keyrings
      if curl -fsSL https://keys.anydesk.com/repos/DEB-GPG-KEY -o /tmp/anydesk.key 2>/dev/null; then
        ${SUDO} gpg --dearmor --yes -o /etc/apt/keyrings/anydesk.gpg /tmp/anydesk.key
        ${SUDO} chmod a+r /etc/apt/keyrings/anydesk.gpg
        echo "deb [signed-by=/etc/apt/keyrings/anydesk.gpg] http://deb.anydesk.com/ all main" \
          | ${SUDO} tee /etc/apt/sources.list.d/anydesk.list >/dev/null
        ${SUDO} apt-get update -y && pkg_install anydesk
      else
        echo -e "${RED}Could not fetch the AnyDesk signing key (keys.anydesk.com unreachable).${NC}"
        echo -e "${YELLOW}Download the .deb on a machine that can reach it and install with 'sudo apt install ./anydesk_*.deb'.${NC}"
        return 1
      fi ;;
    dnf|yum)
      ${SUDO} tee /etc/yum.repos.d/AnyDesk-CentOS.repo >/dev/null << 'EOF'
[anydesk]
name=AnyDesk CentOS - stable
baseurl=http://rpm.anydesk.com/centos/$basearch/
gpgcheck=1
repo_gpgcheck=1
gpgkey=https://keys.anydesk.com/repos/RPM-GPG-KEY
EOF
      pkg_install anydesk ;;
    pacman)
      echo -e "${YELLOW}AnyDesk lives in the AUR — install with an AUR helper: yay -S anydesk-bin${NC}"
      return 1 ;;
    *) echo -e "${RED}No AnyDesk package path for ${PKG}.${NC}"; return 1 ;;
  esac || return 1

  ${SUDO} systemctl enable --now anydesk >/dev/null 2>&1 || true
  open_firewall tcp 7070
  echo -e "${GREEN}AnyDesk installed.${NC}"
  if [ "${SESSION_TYPE}" = "wayland" ]; then
    echo -e "${YELLOW}Note: AnyDesk's Linux client does not capture Wayland sessions reliably.${NC}"
    echo -e "${YELLOW}Either log in with an Xorg session, or use RustDesk / GNOME Remote Desktop.${NC}"
  fi
  local id; id=$(${SUDO} anydesk --get-id 2>/dev/null)
  [ -n "${id}" ] && echo -e "${GREEN}AnyDesk ID: ${BOLD}${id}${NC}"
  echo -e "${CYAN}Set an unattended password with: sudo anydesk --set-password${NC}"
}

install_rustdesk() {
  echo -e "${YELLOW}Resolving the latest RustDesk release...${NC}"
  local api="https://api.github.com/repos/rustdesk/rustdesk/releases/latest"
  local json; json=$(curl -fsSL --max-time 20 "${api}" 2>/dev/null)
  local url=""
  if [ -n "${json}" ]; then
    local assets
    assets=$(echo "${json}" | grep -oE '"browser_download_url": *"[^"]+' | cut -d'"' -f4)
    # RustDesk names its assets by CPU (x86_64/aarch64), not by dpkg arch, and
    # ships a legacy "-sciter" build next to the current one — skip that.
    case "${PKG}" in
      apt)     url=$(echo "${assets}" | grep -E "(${ARCH_DEB}|${ARCH_RPM})\.deb$" | grep -v sciter | head -1) ;;
      dnf|yum) url=$(echo "${assets}" | grep -E "${ARCH_RPM}\.rpm$" | grep -v suse | head -1) ;;
      zypper)  url=$(echo "${assets}" | grep -E "${ARCH_RPM}-suse\.rpm$" | head -1) ;;
      pacman)  url=$(echo "${assets}" | grep -E "${ARCH_RPM}\.pkg\.tar\.zst$" | head -1) ;;
      *)       url=$(echo "${assets}" | grep -E "${ARCH_RPM}\.AppImage$" | head -1) ;;
    esac
  fi
  if [ -z "${url}" ]; then
    echo -e "${RED}Could not resolve a RustDesk asset from GitHub (blocked or rate-limited).${NC}"
    url=$(ask "${YELLOW}Paste a download URL, or a local file path, or press Enter to abort: ${NC}" "")
    [ -z "${url}" ] && return 1
  fi

  local file="/tmp/rustdesk-download"
  if [ -f "${url}" ]; then
    file="${url}"
  else
    echo -e "${CYAN}Downloading ${url}${NC}"
    case "${url}" in
      *.deb) file="/tmp/rustdesk.deb" ;;
      *.rpm) file="/tmp/rustdesk.rpm" ;;
      *.zst) file="/tmp/rustdesk.pkg.tar.zst" ;;
      *)     file="/tmp/rustdesk.AppImage" ;;
    esac
    curl -fL --progress-bar -o "${file}" "${url}" || {
      echo -e "${RED}Download failed. GitHub release assets are often blocked from Iran —${NC}"
      echo -e "${YELLOW}turn on your proxy (see the Proxy Switch tool) and try again.${NC}"
      return 1
    }
  fi

  need_root || return 1
  case "${file}" in
    *.deb) ${SUDO} apt-get install -y "${file}" ;;
    *.rpm) pkg_install "${file}" ;;
    *.zst) ${SUDO} pacman -U --noconfirm "${file}" ;;
    *.AppImage) ${SUDO} install -m 0755 "${file}" /usr/local/bin/rustdesk
                echo -e "${GREEN}Installed as /usr/local/bin/rustdesk (AppImage).${NC}" ;;
  esac || return 1

  ${SUDO} systemctl enable --now rustdesk >/dev/null 2>&1 || true
  open_firewall tcp 21115 21116 21117 21118 21119
  open_firewall udp 21116
  echo -e "${GREEN}RustDesk installed.${NC}"
  echo -e "${CYAN}RustDesk captures Wayland through PipeWire, so it works on this session type.${NC}"
  echo -e "${CYAN}Its default relay is outside Iran; for a fully local setup point it at your own${NC}"
  echo -e "${CYAN}hbbs/hbbr server (Settings → Network → ID/Relay server).${NC}"
  local id; id=$(${SUDO} rustdesk --get-id 2>/dev/null)
  [ -n "${id}" ] && echo -e "${GREEN}RustDesk ID: ${BOLD}${id}${NC}"
}

install_dorsadesk() {
  echo -e "${YELLOW}Looking for a DorsaDesk download...${NC}"
  local candidates=(
    "https://dorsadesk.ir/download/linux"
    "https://www.dorsadesk.ir/download/linux"
    "https://dl.dorsadesk.ir/linux"
  )
  local found="" c
  for c in "${candidates[@]}"; do
    local code
    code=$(curl -s -o /dev/null -w '%{http_code}' -L --max-time 8 "${c}" 2>/dev/null)
    if [ "${code}" = "200" ]; then found="${c}"; break; fi
  done

  if [ -z "${found}" ]; then
    echo -e "${RED}No DorsaDesk endpoint answered from this connection.${NC}"
    echo -e "${YELLOW}Their site was unreachable when this tool was written; the project may have${NC}"
    echo -e "${YELLOW}moved or be down. Download the package yourself and point this at it.${NC}"
    found=$(ask "${YELLOW}Local .deb/.rpm path or a download URL (Enter to abort): ${NC}" "")
    [ -z "${found}" ] && return 1
  fi

  local file
  if [ -f "${found}" ]; then
    file="${found}"
  else
    case "${found}" in
      *.rpm) file="/tmp/dorsadesk.rpm" ;;
      *)     file="/tmp/dorsadesk.deb" ;;
    esac
    curl -fL --progress-bar -o "${file}" "${found}" || {
      echo -e "${RED}Download failed.${NC}"
      return 1
    }
  fi

  need_root || return 1
  case "${file}" in
    *.deb) ${SUDO} apt-get install -y "${file}" ;;
    *.rpm) pkg_install "${file}" ;;
    *)     echo -e "${RED}Unrecognised package type: ${file}${NC}"; return 1 ;;
  esac || return 1
  echo -e "${GREEN}DorsaDesk installed. Launch it from the applications menu.${NC}"
}

switch_to_xorg() {
  # Only useful when the user really wants x11vnc/AnyDesk on a GNOME box.
  need_root || return 1
  if [ -f /etc/gdm3/custom.conf ]; then
    ${SUDO} cp /etc/gdm3/custom.conf "/etc/gdm3/custom.conf.bak.$(date +%Y%m%d-%H%M%S)"
    if grep -q '^#*WaylandEnable' /etc/gdm3/custom.conf; then
      ${SUDO} sed -i 's/^#*WaylandEnable=.*/WaylandEnable=false/' /etc/gdm3/custom.conf
    else
      ${SUDO} sed -i '/^\[daemon\]/a WaylandEnable=false' /etc/gdm3/custom.conf
    fi
    echo -e "${GREEN}Wayland disabled in GDM. Log out and back in (or reboot) for an Xorg session.${NC}"
    echo -e "${YELLOW}Undo: set WaylandEnable=true, or restore the .bak file next to it.${NC}"
  elif [ -f /etc/gdm/custom.conf ]; then
    ${SUDO} sed -i 's/^#*WaylandEnable=.*/WaylandEnable=false/' /etc/gdm/custom.conf
    echo -e "${GREEN}Wayland disabled in GDM.${NC}"
  else
    echo -e "${YELLOW}No GDM config found. On SDDM, pick 'Plasma (X11)' at the login screen instead.${NC}"
  fi
}

show_status() {
  echo ""
  echo -e "${CYAN}─── Remote access services ──────────────────────────${NC}"
  local svc
  for svc in x11vnc vncserver@1 gnome-remote-desktop anydesk rustdesk; do
    local bin="${svc%@*}" present=0
    command -v "${bin}" &>/dev/null && present=1
    systemctl list-unit-files "${svc%@*}*" 2>/dev/null | grep -q "${svc%@*}" && present=1
    [ "${present}" -eq 0 ] && { printf "  %-24s not installed\n" "${svc}"; continue; }
    case "$(systemctl is-active "${svc}" 2>/dev/null)" in
      active) printf "  ${GREEN}%-24s running${NC}\n" "${svc}" ;;
      *)      printf "  %-24s installed, stopped\n" "${svc}" ;;
    esac
  done
  if command -v grdctl &>/dev/null; then
    echo "  grdctl status:"
    grdctl status 2>/dev/null | sed 's/^/    /' | head -12
  fi
  echo ""
  echo "  Listening ports:"
  ss -tlnp 2>/dev/null | awk 'NR>1 {print "    " $4}' | grep -E ':(5900|5901|3389|7070|2111[5-9])$' || echo "    none of the usual remote ports are open"
  echo -e "${CYAN}─────────────────────────────────────────────────────${NC}"
}

tool_menu() {
  echo ""
  echo -e "${BOLD}Remote access tools${NC}"
  echo ""
  if [ "${SESSION_TYPE}" = "x11" ]; then
    echo -e "1) ${BOLD}x11vnc${NC}              ${GREEN}mirrors the live screen — recommended here${NC}"
  elif [ "${SESSION_TYPE}" = "wayland" ]; then
    echo -e "1) ${BOLD}x11vnc${NC}              ${RED}will not work on this Wayland session${NC}"
  else
    echo -e "1) ${BOLD}x11vnc${NC}              needs someone logged in at the screen"
  fi
  echo    "2) TigerVNC             a separate virtual desktop (works headless)"
  if [ "${SESSION_TYPE}" = "wayland" ] && [[ "${DE_INSTALLED}" == *gnome* ]]; then
    echo -e "3) ${BOLD}GNOME Remote Desktop${NC} ${GREEN}RDP, shares the live Wayland session — recommended here${NC}"
  else
    echo    "3) GNOME Remote Desktop RDP, shares the live GNOME session"
  fi
  echo    "4) KRFB                 KDE's desktop sharing"
  echo    "5) AnyDesk              cross-platform, needs its own servers"
  echo    "6) RustDesk             open source, captures Wayland via PipeWire"
  echo    "7) DorsaDesk            Iranian remote desktop"
  echo    "8) Switch the login screen from Wayland to Xorg"
  echo    "0) Back"
  local pick; pick=$(ask "${YELLOW}Your choice [0-8]: ${NC}" "0")
  case "${pick}" in
    1) install_x11vnc ;;
    2) install_tigervnc ;;
    3) install_grd ;;
    4) install_krfb ;;
    5) install_anydesk ;;
    6) install_rustdesk ;;
    7) install_dorsadesk ;;
    8) switch_to_xorg ;;
    0) return 0 ;;
    *) echo -e "${RED}Invalid choice.${NC}" ;;
  esac
}

# --- entry points -----------------------------------------------------------
detect_pkg
detect_desktop

if [ "${MODE_DETECT}" -eq 1 ]; then print_detection; exit 0; fi
if [ "${MODE_STATUS}" -eq 1 ]; then print_detection; show_status; exit 0; fi

if [ -n "${INSTALL_DE}" ]; then
  install_desktop "${INSTALL_DE}"
  exit $?
fi

if [ -n "${INSTALL_TOOL}" ]; then
  case "${INSTALL_TOOL}" in
    x11vnc)    install_x11vnc ;;
    tigervnc)  install_tigervnc ;;
    grd)       install_grd ;;
    krfb)      install_krfb ;;
    anydesk)   install_anydesk ;;
    rustdesk)  install_rustdesk ;;
    dorsadesk) install_dorsadesk ;;
    *) echo "Unknown tool '${INSTALL_TOOL}'." >&2; exit 1 ;;
  esac
  exit $?
fi

if [ "${INTERACTIVE}" -ne 1 ]; then
  print_detection
  show_status
  exit 0
fi

print_detection

while true; do
  echo ""
  echo -e "${BOLD}${CYAN}Remote Desktop${NC}"
  echo -e "${CYAN}==============${NC}"
  if [ "${HEADLESS}" -eq 1 ]; then
    echo "1) Install a desktop environment  ${YELLOW}(needed first — none found)${NC}"
  else
    echo "1) Install another desktop environment"
  fi
  echo "2) Install / configure a remote access tool"
  echo "3) Re-detect this machine"
  echo "4) Status of remote access services"
  echo "0) Exit"
  CHOICE=$(ask "${YELLOW}Your choice [0-4]: ${NC}" "0")
  case "${CHOICE}" in
    1) choose_desktop ;;
    2)
      if [ "${HEADLESS}" -eq 1 ]; then
        echo -e "${YELLOW}There is no desktop to share yet.${NC}"
        if confirm "Install a desktop environment first?"; then
          choose_desktop || continue
        fi
      fi
      tool_menu ;;
    3) detect_desktop; print_detection ;;
    4) show_status ;;
    0) echo "Bye."; exit 0 ;;
    *) echo -e "${RED}Invalid choice.${NC}" ;;
  esac
done
