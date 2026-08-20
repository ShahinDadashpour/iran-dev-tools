#!/usr/bin/env bash

# =============================================================================
# Iran Dev Tools Plus — unified dispatcher for the tools in this repo.
# Fetches each tool fresh from GitHub and runs it with the right privileges:
# the machine-level tools get sudo when needed; every other tool
# runs as the regular (non-root) user so it writes per-user config, not root's
# (Pkg Pack still escalates internally with sudo only for the install step).
# Bash/Linux only. Usage:
#   curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/run.sh | bash
# =============================================================================

set -euo pipefail

RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
CYAN=$'\033[0;36m'
BOLD=$'\033[1m'
NC=$'\033[0m'

BASE_URL="https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main"

if [ ! -r /dev/tty ]; then
  echo "No terminal (/dev/tty) available for interactive input. Run this script"
  echo "in an interactive shell."
  exit 1
fi

if ! command -v curl &>/dev/null; then
  echo -e "${RED}curl is required but not installed.${NC}"
  exit 1
fi

fetch() {
  local rel="$1" tmp
  tmp=$(mktemp) || return 1
  if ! curl -fsSL "${BASE_URL}/${rel}" -o "${tmp}"; then
    rm -f "${tmp}"
    return 1
  fi
  if [ ! -s "${tmp}" ]; then
    rm -f "${tmp}"
    return 1
  fi
  chmod 0644 "${tmp}"
  echo "${tmp}"
}

run_root_tool() {
  local name="$1" rel="$2" tmp
  if ! tmp=$(fetch "${rel}"); then
    echo -e "${RED}Failed to download ${name}. Check your connection, or that the repo and branch are public.${NC}"
    return
  fi
  if [ "$(id -u)" -eq 0 ]; then
    bash "${tmp}" || true
  else
    echo -e "${YELLOW}${name} needs root privileges; re-running with sudo...${NC}"
    sudo bash "${tmp}" || true
  fi
  rm -f "${tmp}"
}

run_user_tool() {
  local name="$1" rel="$2" tmp confirm
  if ! tmp=$(fetch "${rel}"); then
    echo -e "${RED}Failed to download ${name}. Check your connection, or that the repo and branch are public.${NC}"
    return
  fi
  if [ "$(id -u)" -ne 0 ]; then
    bash "${tmp}" || true
  elif [ -n "${SUDO_USER:-}" ]; then
    echo -e "${YELLOW}${name} writes per-user config; running as '${SUDO_USER}' instead of root...${NC}"
    sudo -u "${SUDO_USER}" -H bash "${tmp}" || true
  else
    echo -e "${YELLOW}Warning: you are running as root with no original user detected.${NC}"
    echo -e "${YELLOW}${name} will configure root's own per-user config — not a regular user's.${NC}"
    printf '%s' "${YELLOW}Continue anyway? [y/N]: ${NC}"
    read -r confirm < /dev/tty
    case "${confirm}" in
      y|Y) bash "${tmp}" || true ;;
      *) echo "Skipped." ;;
    esac
  fi
  rm -f "${tmp}"
}

while true; do
  echo ""
  echo -e "${BOLD}${CYAN}Iran Dev Tools Plus${NC}"
  echo -e "${CYAN}===================${NC}"
  echo " 1) Proxy Switch      (per-user, no root)"
  echo " 2) Dev Mirrors       (per-user, no root)"
  echo " 3) Android Fix       (per-user, no root)"
  echo " 4) Get               (per-user, no root)"
  echo " 5) Pkg Pack          (per-user; sudo only to install)"
  echo " 6) DNS Doctor        (test as user; sudo only to apply)"
  echo " 7) Mirror Manager    (sudo)"
  echo " 8) Remote Desktop    (sudo)"
  echo " 9) Network Helper    (sudo)"
  echo "10) Docker Installer  (sudo)"
  echo " 0) Exit"
  printf '%s' "${YELLOW}Your choice [0-10]: ${NC}"
  read -r CHOICE < /dev/tty

  case "${CHOICE}" in
    1) run_user_tool "Proxy Switch" "proxy-switcher/proxy-switch.sh" ;;
    2) run_user_tool "Dev Mirrors" "dev-mirrors/iran-dev-mirrors.sh" ;;
    3) run_user_tool "Android Fix" "android-fix/android-fix.sh" ;;
    4) run_user_tool "Get" "get/get.sh" ;;
    5) run_user_tool "Pkg Pack" "pkg-pack/pkg-pack.sh" ;;
    6) run_user_tool "DNS Doctor" "dns-doctor/dns-doctor.sh" ;;
    7) run_root_tool "Mirror Manager" "mirror-manager/mirror-manager.sh" ;;
    8) run_root_tool "Remote Desktop" "remote-desktop/remote-desktop.sh" ;;
    9) run_root_tool "Network Helper" "network-helper/iran-network-helper.sh" ;;
    10) run_root_tool "Docker Installer" "docker-installer/install-docker.sh" ;;
    0) echo "Bye."; exit 0 ;;
    *) echo -e "${RED}Invalid choice.${NC}" ;;
  esac
done
