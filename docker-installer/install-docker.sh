#!/usr/bin/env bash

# =============================================================================
# Docker installation script for Debian/Ubuntu/CentOS/Fedora and derivatives.
# Features: multi-distro support, wget fallback for restricted networks,
# Iranian registry mirrors, log rotation, live-restore, and docker group setup.
# Usage: sudo bash install-docker.sh
# =============================================================================

set -euo pipefail

REQUIRED_PACKAGES_DEBIAN=(ca-certificates curl gnupg lsb-release git wget)
REQUIRED_PACKAGES_CENTOS=(yum-utils curl git)
REQUIRED_PACKAGES_FEDORA=(dnf-plugins-core curl git)
MIRROR_URL=""
MIRROR_IS_ARVAN=false
APPLY_ADVANCED="N"
TARGET_USER=""
DOCKER_INSTALLED=false

if [ "$(id -u)" -ne 0 ]; then
  echo "This script must be run as root. Please use sudo."
  exit 1
fi

if command -v docker &>/dev/null; then
  DOCKER_INSTALLED=true
  echo "Docker is already installed: $(docker --version)."
  read -rp "Skip installation and just (re)configure a registry mirror? [Y/n]: " RECONFIG < /dev/tty
  RECONFIG=${RECONFIG:-Y}
  if [[ ! "${RECONFIG}" =~ ^[Yy]$ ]]; then
    echo "Nothing to do. Exiting."
    exit 0
  fi
fi

if [ -f /etc/os-release ]; then
  . /etc/os-release
  DISTRO_ID=${ID,,}
else
  echo "Unable to detect operating system."
  exit 1
fi

echo "Detected OS: ${NAME} (${DISTRO_ID})"

install_docker_with_wget() {
  echo "Installing Docker by downloading .deb packages directly from the official repository..."
  ARCH=$(dpkg --print-architecture)
  BASE_URL="https://download.docker.com/linux/${DOCKER_REPO_DISTRO}/dists/${CODENAME}/pool/stable/${ARCH}"
  rm -rf /tmp/docker-install
  mkdir -p /tmp/docker-install
  cd /tmp/docker-install
  echo "Fetching package list from ${BASE_URL} ..."
  INDEX_HTML=$(wget -qO- "$BASE_URL/" || true)
  if [ -z "$INDEX_HTML" ]; then
    echo "Failed to fetch package list from $BASE_URL."
    exit 1
  fi
  containerd=$(printf "%s" "$INDEX_HTML" | grep -o 'containerd.io_[^"]*\.deb' | sort -V | tail -n1 || true)
  cli=$(printf "%s" "$INDEX_HTML" | grep -o 'docker-ce-cli_[^"]*\.deb' | sort -V | tail -n1 || true)
  engine=$(printf "%s" "$INDEX_HTML" | grep -o 'docker-ce_[^"]*\.deb' | sort -V | tail -n1 || true)
  buildx=$(printf "%s" "$INDEX_HTML" | grep -o 'docker-buildx-plugin_[^"]*\.deb' | sort -V | tail -n1 || true)
  compose=$(printf "%s" "$INDEX_HTML" | grep -o 'docker-compose-plugin_[^"]*\.deb' | sort -V | tail -n1 || true)
  if [ -z "$containerd" ] || [ -z "$cli" ] || [ -z "$engine" ] || [ -z "$buildx" ] || [ -z "$compose" ]; then
    echo "Failed to find one or more required packages."
    echo "containerd: $containerd"
    echo "docker-ce-cli: $cli"
    echo "docker-ce: $engine"
    echo "docker-buildx-plugin: $buildx"
    echo "docker-compose-plugin: $compose"
    exit 1
  fi
  echo "Downloading packages from $BASE_URL ..."
  wget -q "$BASE_URL/$containerd"
  wget -q "$BASE_URL/$cli"
  wget -q "$BASE_URL/$engine"
  wget -q "$BASE_URL/$buildx"
  wget -q "$BASE_URL/$compose"
  echo "Installing packages with dpkg ..."
  dpkg -i ./*.deb
  systemctl enable --now docker
}

install_on_debian() {
  echo "Installing on ${NAME}..."
  apt-get update -y
  apt-get install -y "${REQUIRED_PACKAGES_DEBIAN[@]}"
  mkdir -p /etc/apt/keyrings
  case "${DISTRO_ID}" in
    ubuntu|linuxmint|pop|elementary|zorin)
      DOCKER_REPO_DISTRO="ubuntu"
      ;;
    debian|raspbian|kali)
      DOCKER_REPO_DISTRO="debian"
      ;;
    *)
      if [[ "${ID_LIKE:-}" =~ ubuntu ]]; then
        DOCKER_REPO_DISTRO="ubuntu"
      elif [[ "${ID_LIKE:-}" =~ debian ]]; then
        DOCKER_REPO_DISTRO="debian"
      else
        echo "Unknown Debian/Ubuntu derivative: ${DISTRO_ID}"
        exit 1
      fi
      ;;
  esac
  ARCH=$(dpkg --print-architecture)
  CODENAME="${VERSION_CODENAME:-$(lsb_release -cs)}"
  echo ""
  echo "Choose Docker installation method:"
  echo "1) Install from official Docker APT repository using apt (standard method)"
  echo "2) Download .deb packages directly via wget from download.docker.com (for restricted networks or TLS issues)"
  read -rp "Your choice [1-2]: " INSTALL_METHOD < /dev/tty
  if [ "${INSTALL_METHOD}" = "1" ]; then
    echo "Installing Docker via apt from official Docker repository..."
    curl -fsSL "https://download.docker.com/linux/${DOCKER_REPO_DISTRO}/gpg" \
      | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    echo "deb [arch=${ARCH} signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/${DOCKER_REPO_DISTRO} ${CODENAME} stable" \
      > /etc/apt/sources.list.d/docker.list
    apt-get update -y
    apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    systemctl enable --now docker
  elif [ "${INSTALL_METHOD}" = "2" ]; then
    echo "Selected wget method for Docker installation (downloading .deb directly from official repository)..."
    install_docker_with_wget
  else
    echo "Invalid choice. Please enter 1 or 2 only."
    exit 1
  fi
}

install_on_centos() {
  echo "Installing on CentOS/RHEL..."
  yum install -y "${REQUIRED_PACKAGES_CENTOS[@]}"
  yum-config-manager --add-repo https://download.docker.com/linux/centos/docker-ce.repo
  yum makecache
  yum install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  systemctl enable --now docker
}

install_on_fedora() {
  echo "Installing on Fedora..."
  dnf install -y "${REQUIRED_PACKAGES_FEDORA[@]}"
  dnf config-manager --add-repo https://download.docker.com/linux/fedora/docker-ce.repo
  dnf makecache
  dnf install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  systemctl enable --now docker
}

select_mirror() {
  echo ""
  local current
  current=$(grep -o 'https\?://[^"]*' /etc/docker/daemon.json 2>/dev/null | head -n1 || true)
  if [ -n "${current}" ]; then
    echo "Current registry mirror: ${current}"
  else
    echo "Current registry mirror: none"
  fi
  echo "Choose registry mirror:"
  echo "1) arvan      (https://docker.arvancloud.ir)      [default]"
  echo "2) docker.ir  (https://registry.docker.ir)"
  echo "3) liara      (https://docker-mirror.liara.ir)"
  echo "4) runflare   (https://mirror-docker.runflare.com)"
  echo "5) parspack   (https://docker.abrha.net)"
  echo "6) hamdocker  (https://hub.hamdocker.ir)"
  read -rp "Your choice [1-6, default=1]: " MIRROR_CHOICE < /dev/tty
  MIRROR_CHOICE=${MIRROR_CHOICE:-1}
  case "${MIRROR_CHOICE}" in
    1) MIRROR_IS_ARVAN=true ; docker logout || true     ; echo "Selected Arvan." ;;
    2) MIRROR_URL="https://registry.docker.ir"         ; echo "Selected docker.ir." ;;
    3) MIRROR_URL="https://docker-mirror.liara.ir"     ; echo "Selected Liara." ;;
    4) MIRROR_URL="https://mirror-docker.runflare.com" ; echo "Selected runflare." ;;
    5) MIRROR_URL="https://docker.abrha.net"           ; echo "Selected parspack." ;;
    6) MIRROR_URL="https://hub.hamdocker.ir"           ; echo "Selected hamdocker." ;;
    *) echo "Invalid choice. No mirror will be configured." ;;
  esac
}

write_daemon_json() {
  local advanced_block=""
  local mirror_block=""
  mkdir -p /etc/docker

  if [[ "${APPLY_ADVANCED}" =~ ^[Yy]$ ]]; then
    advanced_block=',
  "mtu": 1450,
  "live-restore": true,
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  }'
  fi

  if [ "${MIRROR_IS_ARVAN}" = true ]; then
    mirror_block=',
  "insecure-registries": ["https://docker.arvancloud.ir"],
  "registry-mirrors": ["https://docker.arvancloud.ir"]'
  elif [ -n "${MIRROR_URL}" ]; then
    mirror_block=',
  "registry-mirrors": ["'"${MIRROR_URL}"'"]'
  fi

  tee /etc/docker/daemon.json > /dev/null <<EOF
{
  "ipv6": false${advanced_block}${mirror_block}
}
EOF
}

if [ "${DOCKER_INSTALLED}" = false ]; then
  case "${DISTRO_ID}" in
    ubuntu|debian|linuxmint|pop|elementary|zorin|raspbian|kali)
      install_on_debian
      ;;
    centos|rhel)
      install_on_centos
      ;;
    fedora)
      install_on_fedora
      ;;
    *)
      if [[ "${ID_LIKE:-}" =~ (ubuntu|debian) ]]; then
        install_on_debian
      elif [[ "${ID_LIKE:-}" =~ (rhel|centos|fedora) ]]; then
        install_on_centos
      else
        echo "Distribution ${DISTRO_ID} is not supported by this automatic script."
        exit 1
      fi
      ;;
  esac
  echo ">>> Docker Engine and Compose plugin installation completed."
fi

if [ "${DOCKER_INSTALLED}" = false ]; then
  if [ -n "${SUDO_USER:-}" ] && [ "${SUDO_USER}" != "root" ]; then
    TARGET_USER="${SUDO_USER}"
  else
    echo ""
    read -rp "Enter username to add to the docker group (leave blank to skip): " INPUT_USER < /dev/tty
    if [ -n "${INPUT_USER:-}" ]; then
      if id "${INPUT_USER}" &>/dev/null; then
        TARGET_USER="${INPUT_USER}"
      else
        echo "Warning: user '${INPUT_USER}' does not exist. Skipping docker group assignment."
      fi
    fi
  fi

  if [ -n "${TARGET_USER}" ]; then
    echo "Adding ${TARGET_USER} to the docker group..."
    usermod -aG docker "${TARGET_USER}"
    echo "Note: ${TARGET_USER} must log out and back in, or run 'newgrp docker' in the current session."
  fi
fi

if [ "${DOCKER_INSTALLED}" = true ]; then
  select_mirror
else
  echo ""
  read -rp "Configure a registry mirror? [y/N]: " CONFIG_MIRROR < /dev/tty
  CONFIG_MIRROR=${CONFIG_MIRROR:-N}
  if [[ "${CONFIG_MIRROR}" =~ ^[Yy]$ ]]; then
    select_mirror
  fi
fi

echo ""
echo "Settings include:"
echo "  - MTU           : 1450"
echo "  - IPv6          : disabled"
echo "  - Live-restore  : containers survive daemon restarts"
echo "  - Log driver    : json-file"
echo "  - Log rotation  : max 10m per file, 3 files kept"
read -rp "Enter y to apply ALL settings above; default N configures the registry mirror only [y/N]: " APPLY_ADVANCED < /dev/tty
APPLY_ADVANCED=${APPLY_ADVANCED:-N}

write_daemon_json
systemctl restart docker

echo ""
echo "Verifying Docker..."
if docker info >/dev/null 2>&1; then
  echo "Docker is running. Version: $(docker version --format '{{.Server.Version}}')"
else
  echo "Warning: Docker daemon is not responding. Check: systemctl status docker"
fi

echo ""
echo "======================================================="
echo ">>> Docker installation successfully completed."
echo "  - Docker Engine, Compose Plugin, and Buildx installed."
if [ -n "${TARGET_USER}" ]; then
  echo "  - User ${TARGET_USER} added to docker group."
fi
if [[ "${APPLY_ADVANCED}" =~ ^[Yy]$ ]]; then
  echo "  - Settings applied (MTU, log rotation, live-restore)."
fi
if [ "${MIRROR_IS_ARVAN}" = true ]; then
  echo "  - Registry mirror: Arvan (https://docker.arvancloud.ir)"
elif [ -n "${MIRROR_URL}" ]; then
  echo "  - Registry mirror: ${MIRROR_URL}"
fi
echo "======================================================="
echo ""
