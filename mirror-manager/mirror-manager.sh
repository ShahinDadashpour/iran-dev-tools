#!/usr/bin/env bash

# =============================================================================
# Mirror Manager — Iranian system-repository mirrors for every major distro.
#
# Covers the package managers, not just APT:
#   apt (Ubuntu/Debian/Mint/Kali)   dnf/yum (Rocky/Alma/CentOS/Fedora/EPEL)
#   pacman (Arch/Manjaro)           apk (Alpine)            zypper (openSUSE)
#   plus Docker/OCI registry mirrors for the Docker daemon.
#
# What it actually does differently from a static mirror list:
#   1. Detects the distro, release codename/version and architecture.
#   2. Health-checks every candidate mirror by fetching the *real* repository
#      metadata file for YOUR release — not the mirror's home page. A mirror
#      that is up but does not carry your release is reported as such.
#   3. Ranks by measured response time and picks the fastest working one.
#   4. Applies it, runs the package manager's update, and on failure rolls
#      forward to the next-best mirror automatically (failover).
#   5. Backs up every file it touches and can restore, either to the previous
#      state or to the official upstream repositories.
#
# Usage:
#   sudo bash mirror-manager.sh              # interactive menu
#   sudo bash mirror-manager.sh --auto       # health-check, apply fastest, verify
#   bash mirror-manager.sh --check           # health-check only (no root needed)
#   bash mirror-manager.sh --list            # print the mirror catalog
#   sudo bash mirror-manager.sh --docker     # configure Docker registry mirrors
#   sudo bash mirror-manager.sh --restore    # restore the previous config
#   bash mirror-manager.sh --json=/tmp/m.json
# =============================================================================

set -uo pipefail

RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
CYAN=$'\033[0;36m'
BOLD=$'\033[1m'
NC=$'\033[0m'

TIMESTAMP=$(date +%Y%m%d-%H%M%S)
BACKUP_DIR="/root/.iran-dev-tools-backups/mirrors"
[ "$(id -u)" -ne 0 ] && BACKUP_DIR="${HOME}/.iran-dev-tools-backups/mirrors"

PROBE_TIMEOUT=8
PARALLEL_MAX=10

MODE_AUTO=0
MODE_CHECK=0
MODE_LIST=0
MODE_RESTORE=0
MODE_DOCKER=0
MODE_DOCKER_CHECK=0
MODE_JSON=0
JSON_FILE=""
ASSUME_YES=0

# --- mirror catalog ---------------------------------------------------------
# repo|Name|base URL|security base URL (APT only; empty = same base)
#
# Every entry was verified against live repository metadata from an Iranian
# connection. Mirrors that only served a landing page, or that 404'd on the
# metadata path, were left out on purpose — a mirror list is only useful if
# the entries are real.
MIRRORS=(
  # ---- Ubuntu ----
  "ubuntu|ArvanCloud|http://mirror.arvancloud.ir/ubuntu|"
  "ubuntu|Parspack|https://repo.abrha.net/ubuntu|"
  "ubuntu|Kargadan|https://mirror.kargadan.ir/ubuntu|"
  "ubuntu|Runflare|https://mirror-linux.runflare.com/ubuntu|"
  "ubuntu|Liara|https://linux-mirror.liara.ir/repository/ubuntu|https://linux-mirror.liara.ir/repository/ubuntu-security"
  "ubuntu|MobinHost|https://mirror.mobinhost.com/ubuntu|"
  "ubuntu|IranServer|https://mirror.iranserver.com/ubuntu|"
  "ubuntu|AminIDC|https://mirror.aminidc.com/ubuntu|"
  "ubuntu|Pardisco|https://mirrors.pardisco.co/ubuntu|"
  "ubuntu|IUT-Isfahan|http://repo.iut.ac.ir/repo/ubuntu|"
  "ubuntu|ITO|https://archive.ito.gov.ir/ubuntu|"
  "ubuntu|Chabokan|https://mirror.chabokan.net/ubuntu|"
  "ubuntu|Sindad|https://ir.ubuntu.sindad.cloud/ubuntu|"
  "ubuntu|Pishgaman|https://ubuntu.pishgaman.net/ubuntu|"
  "ubuntu|LinuxMirrors|https://linuxmirrors.ir/ubuntu|"
  "ubuntu|Ubuntu-IR-Archive|http://ir.archive.ubuntu.com/ubuntu|"

  # ---- Debian ----
  "debian|ArvanCloud|http://mirror.arvancloud.ir/debian|"
  "debian|Parspack|https://repo.abrha.net/debian|"
  "debian|Kargadan|https://mirror.kargadan.ir/debian|"
  "debian|Runflare|https://mirror-linux.runflare.com/debian|"
  "debian|Liara|https://linux-mirror.liara.ir/repository/debian|"
  "debian|MobinHost|https://mirror.mobinhost.com/debian|"
  "debian|IranServer|https://mirror.iranserver.com/debian|"
  "debian|AminIDC|https://mirror.aminidc.com/debian|"
  "debian|Pardisco|https://mirrors.pardisco.co/debian|"
  "debian|IUT-Isfahan|http://repo.iut.ac.ir/repo/debian|"
  "debian|ITO|https://archive.ito.gov.ir/debian|"
  "debian|Chabokan|https://mirror2.chabokan.net/debian|"
  "debian|Petiak|https://archive.debian.petiak.ir/debian|"
  "debian|Shatel|https://mirror.shatel.ir/debian|"

  # ---- Linux Mint ----
  "linuxmint|ITO|https://archive.ito.gov.ir/linuxmint|"
  "linuxmint|Parspack|https://mirror.abrha.net/linuxmint|"
  "linuxmint|Kargadan|https://mirror.kargadan.ir/linuxmint|"
  "linuxmint|AminIDC|https://mirror.aminidc.com/linuxmint|"

  # ---- Kali ----
  "kali|Parspack|https://mirror.abrha.net/kali|"
  "kali|Kargadan|https://mirror.kargadan.ir/kali|"
  "kali|Runflare|https://mirror-linux.runflare.com/kali|"
  "kali|IranServer|https://mirror.iranserver.com/kali|"

  # ---- Arch ----
  "archlinux|IUT-Isfahan|http://repo.iut.ac.ir/repo/archlinux|"
  "archlinux|Parspack|https://mirror.abrha.net/archlinux|"
  "archlinux|Kargadan|https://mirror.kargadan.ir/archlinux|"
  "archlinux|Runflare|https://mirror-linux.runflare.com/archlinux|"
  "archlinux|MobinHost|https://mirror.mobinhost.com/archlinux|"
  "archlinux|ITO|https://archive.ito.gov.ir/archlinux|"

  # ---- Manjaro ----
  "manjaro|ArvanCloud|http://mirror.arvancloud.ir/manjaro|"
  "manjaro|IUT-Isfahan|http://repo.iut.ac.ir/repo/manjaro|"
  "manjaro|Parspack|https://mirror.abrha.net/manjaro|"
  "manjaro|Kargadan|https://mirror.kargadan.ir/manjaro|"
  "manjaro|Runflare|https://mirror-linux.runflare.com/manjaro|"
  "manjaro|MobinHost|https://mirror.mobinhost.com/manjaro|"

  # ---- Alpine ----
  "alpine|ArvanCloud|http://mirror.arvancloud.ir/alpine|"
  "alpine|IUT-Isfahan|http://repo.iut.ac.ir/repo/alpine|"
  "alpine|Parspack|https://mirror.abrha.net/alpine|"
  "alpine|Kargadan|https://mirror.kargadan.ir/alpine|"
  "alpine|Runflare|https://mirror-linux.runflare.com/alpine|"
  "alpine|MobinHost|https://mirror.mobinhost.com/alpine|"
  "alpine|Pardisco|https://mirrors.pardisco.co/alpine|"
  "alpine|Liara|https://linux-mirror.liara.ir/repository/alpine|"

  # ---- Rocky ----
  "rocky|ITO|https://archive.ito.gov.ir/rocky|"
  "rocky|Liara|https://linux-mirror.liara.ir/repository/rocky|"
  "rocky|Parspack|https://mirror.abrha.net/rocky|"
  "rocky|Kargadan|https://mirror.kargadan.ir/rocky|"
  "rocky|AminIDC|https://mirror.aminidc.com/rocky|"

  # ---- AlmaLinux ----
  "almalinux|ITO|https://archive.ito.gov.ir/almalinux|"
  "almalinux|Liara|https://linux-mirror.liara.ir/repository/almalinux|"
  "almalinux|Parspack|https://mirror.abrha.net/almalinux|"
  "almalinux|Kargadan|https://mirror.kargadan.ir/almalinux|"
  "almalinux|AminIDC|https://mirror.aminidc.com/almalinux|"
  "almalinux|IranServer|https://mirror.iranserver.com/almalinux|"
  "almalinux|MobinHost|https://mirror.mobinhost.com/almalinux|"

  # ---- CentOS 7 / CentOS Stream ----
  "centos|Faraso|https://mirror.faraso.org/centos|"
  "centos|ITO|https://archive.ito.gov.ir/centos|"
  "centos|Parspack|https://mirror.abrha.net/centos|"
  "centos|Kargadan|https://mirror.kargadan.ir/centos|"
  "centos|Sindad|https://ir.centos.sindad.cloud|"
  "centos-stream|Parspack|https://mirror.abrha.net/centos-stream|"
  "centos-stream|Kargadan|https://mirror.kargadan.ir/centos-stream|"
  "centos-stream|Faraso|https://mirror.faraso.org/cs|"

  # ---- Fedora ----
  "fedora|Parspack|https://mirror.abrha.net/fedora|"
  "fedora|Kargadan|https://mirror.kargadan.ir/fedora|"
  "fedora|MobinHost|https://mirror.mobinhost.com/fedora|"

  # ---- EPEL ----
  "epel|Parspack|https://repo.abrha.net/epel|"
  "epel|Kargadan|https://mirror.kargadan.ir/epel|"
  "epel|Runflare|https://mirror-linux.runflare.com/epel|"
  "epel|MobinHost|https://mirror.mobinhost.com/epel|"
  "epel|IranServer|https://mirror.iranserver.com/epel|"
  "epel|AminIDC|https://mirror.aminidc.com/epel|"
  "epel|IUT-Isfahan|http://repo.iut.ac.ir/repo/epel|"
  "epel|Sindad|https://ir.epel.sindad.cloud|"

  # ---- openSUSE ----
  "opensuse|IUT-Isfahan|http://repo.iut.ac.ir/repo/opensuse|"
  "opensuse|Parspack|https://mirror.abrha.net/opensuse|"
  "opensuse|Kargadan|https://mirror.kargadan.ir/opensuse|"
)

# Docker / OCI registry mirrors. A registry that answers 200 or 401 on /v2/ is
# alive: 401 is the normal "authenticate first" reply from a real registry.
DOCKER_MIRRORS=(
  "MobinHost|https://docker.mobinhost.com"
  "Runflare|https://mirror-docker.runflare.com"
  "ArvanCloud|https://docker.arvancloud.ir"
  "Docker.ir|https://registry.docker.ir"
  "Focker|https://focker.ir"
  "HamDocker|https://hub.hamdocker.ir"
  "IranServer|https://docker.iranserver.com"
)

usage() {
  cat << 'USAGE'
Mirror Manager — Iranian system repositories for apt/dnf/pacman/apk/zypper.

  --auto            Health-check, apply the fastest mirror, verify, fail over.
  --check           Health-check only and print the table (no changes, no root).
  --list            Print the mirror catalog for the detected distro.
  --docker          Configure Docker registry mirrors.
  --docker-check    Health-check the Docker registry mirrors only (no changes).
  --restore         Restore the previous repository configuration.
  --official        Restore the official upstream repositories.
  --json[=FILE]     Machine-readable health-check report.
  --repo NAME       Force a repo family (ubuntu, debian, archlinux, alpine, ...).
  -y, --yes         Answer yes to confirmations.
  -h, --help        This text.
USAGE
}

FORCE_REPO=""
MODE_OFFICIAL=0
while [ $# -gt 0 ]; do
  case "$1" in
    --auto)      MODE_AUTO=1 ;;
    --check)     MODE_CHECK=1 ;;
    --list)      MODE_LIST=1 ;;
    --restore)   MODE_RESTORE=1 ;;
    --official)  MODE_OFFICIAL=1 ;;
    --docker)    MODE_DOCKER=1 ;;
    --docker-check) MODE_DOCKER_CHECK=1 ;;
    --json)      MODE_JSON=1; MODE_CHECK=1 ;;
    --json=*)    MODE_JSON=1; MODE_CHECK=1; JSON_FILE="${1#*=}" ;;
    --repo)      FORCE_REPO="${2:-}"; shift ;;
    --repo=*)    FORCE_REPO="${1#*=}" ;;
    -y|--yes)    ASSUME_YES=1 ;;
    -h|--help)   usage; exit 0 ;;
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
[ "${MODE_JSON}" -eq 1 ] && INTERACTIVE=0

say() { [ "${MODE_JSON}" -eq 1 ] && return 0; echo -e "$*"; }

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
  local prompt="$1"
  [ "${ASSUME_YES}" -eq 1 ] && return 0
  local r; r=$(ask "${YELLOW}${prompt} [y/N]: ${NC}" "N")
  [[ "${r}" =~ ^[Yy]$ ]]
}

SUDO=""
need_root() {
  if [ "$(id -u)" -eq 0 ]; then
    SUDO=""
    return 0
  fi
  if command -v sudo &>/dev/null; then
    SUDO="sudo"
    return 0
  fi
  say "${RED}This action needs root and sudo is not available.${NC}"
  return 1
}

# --- system detection -------------------------------------------------------
DISTRO_ID=""; DISTRO_LIKE=""; CODENAME=""; VERSION_ID=""; RELEASEVER=""
ARCH=""; PKG_FAMILY=""; REPO_KEY=""; ALPINE_BRANCH=""

detect_system() {
  if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    DISTRO_ID=$(. /etc/os-release; echo "${ID:-}")
    DISTRO_LIKE=$(. /etc/os-release; echo "${ID_LIKE:-}")
    CODENAME=$(. /etc/os-release; echo "${VERSION_CODENAME:-}")
    VERSION_ID=$(. /etc/os-release; echo "${VERSION_ID:-}")
  fi
  [ -z "${CODENAME}" ] && command -v lsb_release &>/dev/null && CODENAME=$(lsb_release -cs 2>/dev/null)

  case "$(uname -m)" in
    x86_64)  ARCH="x86_64" ;;
    aarch64) ARCH="aarch64" ;;
    armv7l)  ARCH="armv7" ;;
    *)       ARCH="$(uname -m)" ;;
  esac

  if   command -v apt-get &>/dev/null; then PKG_FAMILY="apt"
  elif command -v dnf     &>/dev/null; then PKG_FAMILY="dnf"
  elif command -v yum     &>/dev/null; then PKG_FAMILY="yum"
  elif command -v pacman  &>/dev/null; then PKG_FAMILY="pacman"
  elif command -v apk     &>/dev/null; then PKG_FAMILY="apk"
  elif command -v zypper  &>/dev/null; then PKG_FAMILY="zypper"
  else PKG_FAMILY="unknown"
  fi

  case "${DISTRO_ID}" in
    ubuntu|pop|elementary|zorin|neon|linuxmint) REPO_KEY="ubuntu" ;;
    debian|raspbian)                            REPO_KEY="debian" ;;
    kali)                                       REPO_KEY="kali" ;;
    arch|endeavouros|garuda|artix)              REPO_KEY="archlinux" ;;
    manjaro|manjaro-arm)                        REPO_KEY="manjaro" ;;
    alpine)                                     REPO_KEY="alpine" ;;
    rocky)                                      REPO_KEY="rocky" ;;
    almalinux)                                  REPO_KEY="almalinux" ;;
    fedora)                                     REPO_KEY="fedora" ;;
    centos)
      case "${VERSION_ID}" in
        7*) REPO_KEY="centos" ;;
        *)  REPO_KEY="centos-stream" ;;
      esac ;;
    opensuse*|sles|suse)                        REPO_KEY="opensuse" ;;
    *)
      case "${DISTRO_LIKE}" in
        *debian*) REPO_KEY="debian" ;;
        *ubuntu*) REPO_KEY="ubuntu" ;;
        *arch*)   REPO_KEY="archlinux" ;;
        *rhel*|*fedora*) REPO_KEY="rocky" ;;
        *suse*)   REPO_KEY="opensuse" ;;
        *)        REPO_KEY="" ;;
      esac ;;
  esac
  # Linux Mint keeps its own repo alongside the Ubuntu base.
  [ "${DISTRO_ID}" = "linuxmint" ] && REPO_KEY="ubuntu"

  RELEASEVER="${VERSION_ID%%.*}"
  if [ "${REPO_KEY}" = "alpine" ] && [ -r /etc/alpine-release ]; then
    ALPINE_BRANCH="v$(cut -d'.' -f1,2 < /etc/alpine-release)"
  fi
  [ -n "${FORCE_REPO}" ] && REPO_KEY="${FORCE_REPO}"
}

print_system() {
  say ""
  say "${CYAN}─── Detected system ─────────────────────────────────${NC}"
  say "  Distro       : ${DISTRO_ID:-unknown} ${VERSION_ID:-}"
  say "  Codename     : ${CODENAME:-n/a}"
  say "  Architecture : ${ARCH}"
  say "  Package mgr  : ${PKG_FAMILY}"
  say "  Repo family  : ${REPO_KEY:-unsupported}"
  say "${CYAN}─────────────────────────────────────────────────────${NC}"
}

# The metadata path that proves a mirror actually carries THIS release.
probe_path() {
  case "${REPO_KEY}" in
    ubuntu|debian|kali|linuxmint)
      echo "/dists/${CODENAME}/Release" ;;
    archlinux)
      echo "/core/os/${ARCH}/core.db" ;;
    manjaro)
      echo "/stable/core/${ARCH}/core.db" ;;
    alpine)
      echo "/${ALPINE_BRANCH:-v3.21}/main/${ARCH}/APKINDEX.tar.gz" ;;
    rocky|almalinux)
      echo "/${RELEASEVER}/BaseOS/${ARCH}/os/repodata/repomd.xml" ;;
    centos)
      echo "/${RELEASEVER}/os/${ARCH}/repodata/repomd.xml" ;;
    centos-stream)
      echo "/${RELEASEVER}-stream/BaseOS/${ARCH}/os/repodata/repomd.xml" ;;
    fedora)
      echo "/linux/releases/${RELEASEVER}/Everything/${ARCH}/os/repodata/repomd.xml" ;;
    epel)
      echo "/${RELEASEVER}/Everything/${ARCH}/repodata/repomd.xml" ;;
    opensuse)
      echo "/distribution/leap/${VERSION_ID}/repo/oss/repodata/repomd.xml" ;;
    *)
      echo "/" ;;
  esac
}

# --- health check -----------------------------------------------------------
RESULTS=()   # name|url|security_url|http_code|ms

catalog_for() {
  local key="$1" entry
  for entry in "${MIRRORS[@]}"; do
    [ "$(echo "${entry}" | cut -d'|' -f1)" = "${key}" ] && echo "${entry}"
  done
}

health_check() {
  local key="${1:-${REPO_KEY}}"
  local path; path=$(probe_path)
  RESULTS=()

  if [ -z "${key}" ]; then
    say "${RED}Unsupported distribution — no mirror catalog for it.${NC}"
    return 1
  fi

  local entries=(); local e
  while IFS= read -r e; do [ -n "${e}" ] && entries+=("${e}"); done < <(catalog_for "${key}")
  if [ "${#entries[@]}" -eq 0 ]; then
    say "${RED}No mirrors in the catalog for '${key}'.${NC}"
    return 1
  fi

  if [ "${MODE_JSON}" -ne 1 ]; then
    echo ""
    echo -e "${BOLD}Health-checking ${#entries[@]} mirrors for ${key} (${CODENAME:-${RELEASEVER}}, ${ARCH})${NC}"
    echo -e "${CYAN}Probe path: ${path}${NC}"
    echo ""
    printf "%-20s %-8s %-9s %s\n" "MIRROR" "HTTP" "TIME" "URL"
    printf "%-20s %-8s %-9s %s\n" "--------------------" "--------" "---------" "---"
  fi

  local tmpdir; tmpdir=$(mktemp -d)
  local idx=0
  for e in "${entries[@]}"; do
    local name url sec
    name=$(echo "${e}" | cut -d'|' -f2)
    url=$(echo "${e}" | cut -d'|' -f3)
    sec=$(echo "${e}" | cut -d'|' -f4)
    (
      local out code total ms
      out=$(curl -s -o /dev/null -w '%{http_code} %{time_total}' -L \
              --connect-timeout 5 --max-time "${PROBE_TIMEOUT}" \
              "${url}${path}" 2>/dev/null) || out="000 0"
      code=$(echo "${out}" | awk '{print $1}')
      total=$(echo "${out}" | awk '{print $2}')
      ms=$(awk -v t="${total}" 'BEGIN { printf "%d", t * 1000 }')
      printf '%s|%s|%s|%s|%s\n' "${name}" "${url}" "${sec}" "${code}" "${ms}" > "${tmpdir}/${idx}"
    ) &
    idx=$((idx + 1))
    while [ "$(jobs -rp | wc -l)" -ge "${PARALLEL_MAX}" ]; do wait -n 2>/dev/null || break; done
  done
  wait

  local f
  for f in $(ls "${tmpdir}" | sort -n); do
    local line; line=$(cat "${tmpdir}/${f}")
    RESULTS+=("${line}")
  done
  rm -rf "${tmpdir}"

  # Sort: working mirrors by response time, then the rest.
  local sorted=()
  local ok_lines; ok_lines=$(printf '%s\n' "${RESULTS[@]}" | awk -F'|' '$4 == "200" { print $5 "\t" $0 }' | sort -n | cut -f2-)
  local bad_lines; bad_lines=$(printf '%s\n' "${RESULTS[@]}" | awk -F'|' '$4 != "200" { print $0 }')
  RESULTS=()
  while IFS= read -r line; do [ -n "${line}" ] && RESULTS+=("${line}"); done <<< "${ok_lines}"
  local bad=()
  while IFS= read -r line; do [ -n "${line}" ] && bad+=("${line}"); done <<< "${bad_lines}"

  if [ "${MODE_JSON}" -ne 1 ]; then
    local l
    for l in "${RESULTS[@]}"; do
      IFS='|' read -r name url sec code ms <<< "${l}"
      printf "%-20s ${GREEN}%-8s${NC} %-9s %s\n" "${name}" "${code}" "${ms}ms" "${url}"
    done
    for l in "${bad[@]}"; do
      IFS='|' read -r name url sec code ms <<< "${l}"
      local reason="unreachable"
      [ "${code}" = "404" ] && reason="no ${CODENAME:-${RELEASEVER}}"
      [ "${code}" = "403" ] && reason="forbidden"
      [ "${code}" = "500" ] && reason="server error"
      printf "%-20s ${RED}%-8s${NC} %-9s %s ${YELLOW}(%s)${NC}\n" "${name}" "${code}" "-" "${url}" "${reason}"
    done
    echo ""
    if [ "${#RESULTS[@]}" -eq 0 ]; then
      echo -e "${RED}No mirror carries ${key} ${CODENAME:-${RELEASEVER}} right now.${NC}"
    else
      IFS='|' read -r bname burl _ _ bms <<< "${RESULTS[0]}"
      echo -e "${GREEN}${BOLD}Fastest: ${bname} — ${bms}ms — ${burl}${NC}"
    fi
  fi

  BAD_RESULTS=("${bad[@]}")
  [ "${#RESULTS[@]}" -gt 0 ]
}

emit_json() {
  local out="{\n"
  out+="  \"generated_at\": \"$(date -Iseconds)\",\n"
  out+="  \"distro\": \"${DISTRO_ID}\",\n"
  out+="  \"version\": \"${VERSION_ID}\",\n"
  out+="  \"codename\": \"${CODENAME}\",\n"
  out+="  \"arch\": \"${ARCH}\",\n"
  out+="  \"repo_family\": \"${REPO_KEY}\",\n"
  out+="  \"probe_path\": \"$(probe_path)\",\n"
  out+="  \"mirrors\": [\n"
  local i=0 l
  for l in "${RESULTS[@]}" "${BAD_RESULTS[@]:-}"; do
    [ -z "${l}" ] && continue
    IFS='|' read -r name url sec code ms <<< "${l}"
    [ "${i}" -gt 0 ] && out+=",\n"
    out+="    { \"name\": \"${name}\", \"url\": \"${url}\", \"http\": \"${code}\","
    out+=" \"ms\": ${ms:-0}, \"usable\": $([ "${code}" = "200" ] && echo true || echo false) }"
    i=$((i + 1))
  done
  out+="\n  ],\n"
  if [ "${#RESULTS[@]}" -gt 0 ]; then
    out+="  \"fastest\": \"$(echo "${RESULTS[0]}" | cut -d'|' -f1)\",\n"
    out+="  \"fastest_url\": \"$(echo "${RESULTS[0]}" | cut -d'|' -f2)\"\n"
  else
    out+="  \"fastest\": null,\n  \"fastest_url\": null\n"
  fi
  out+="}\n"
  if [ -n "${JSON_FILE}" ]; then
    printf "%b" "${out}" > "${JSON_FILE}"
    echo "JSON report written to ${JSON_FILE}"
  else
    printf "%b" "${out}"
  fi
}

# --- apply: APT -------------------------------------------------------------
apt_sources_file() {
  if   [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then echo "/etc/apt/sources.list.d/ubuntu.sources"
  elif [ -f /etc/apt/sources.list.d/debian.sources ]; then echo "/etc/apt/sources.list.d/debian.sources"
  elif [ -f /etc/apt/sources.list ];                 then echo "/etc/apt/sources.list"
  else echo ""
  fi
}

apply_apt() {
  local url="$1" sec_url="$2" name="$3"
  [ -z "${sec_url}" ] && sec_url="${url}"
  local file; file=$(apt_sources_file)
  if [ -z "${file}" ]; then
    say "${RED}No APT sources file found.${NC}"
    return 1
  fi
  if [ -z "${CODENAME}" ]; then
    say "${RED}Could not detect the release codename — refusing to rewrite APT sources.${NC}"
    return 1
  fi

  ${SUDO} mkdir -p "${BACKUP_DIR}"
  ${SUDO} cp "${file}" "${BACKUP_DIR}/$(basename "${file}").${TIMESTAMP}"

  local comps sec_suite
  if [ "${REPO_KEY}" = "ubuntu" ]; then
    comps="main restricted universe multiverse"
    sec_suite="${CODENAME}-security"
  elif [ "${REPO_KEY}" = "kali" ]; then
    comps="main contrib non-free non-free-firmware"
    sec_suite=""
  else
    comps="main contrib non-free non-free-firmware"
    sec_suite="${CODENAME}-security"
  fi

  if [[ "${file}" == *.sources ]]; then
    local keyring="/usr/share/keyrings/ubuntu-archive-keyring.gpg"
    [ "${REPO_KEY}" = "debian" ] && keyring="/usr/share/keyrings/debian-archive-keyring.gpg"
    [ "${REPO_KEY}" = "kali" ]   && keyring="/usr/share/keyrings/kali-archive-keyring.gpg"
    {
      printf 'Types: deb\nURIs: %s\nSuites: %s %s-updates %s-backports\nComponents: %s\nSigned-By: %s\n' \
        "${url}" "${CODENAME}" "${CODENAME}" "${CODENAME}" "${comps}" "${keyring}"
      if [ -n "${sec_suite}" ]; then
        printf '\nTypes: deb\nURIs: %s\nSuites: %s\nComponents: %s\nSigned-By: %s\n' \
          "${sec_url}" "${sec_suite}" "${comps}" "${keyring}"
      fi
    } | ${SUDO} tee "${file}" >/dev/null
  else
    {
      printf 'deb %s %s %s\n'           "${url}" "${CODENAME}" "${comps}"
      printf 'deb %s %s-updates %s\n'   "${url}" "${CODENAME}" "${comps}"
      printf 'deb %s %s-backports %s\n' "${url}" "${CODENAME}" "${comps}"
      [ -n "${sec_suite}" ] && printf 'deb %s %s %s\n' "${sec_url}" "${sec_suite}" "${comps}"
    } | ${SUDO} tee "${file}" >/dev/null
  fi
  say "${GREEN}APT sources rewritten to ${name} in ${file}.${NC}"
}

verify_apt() { ${SUDO} apt-get update -y >/dev/null 2>&1; }

# --- apply: pacman ----------------------------------------------------------
apply_pacman() {
  # Writes every working Iranian mirror, fastest first. pacman falls over to
  # the next Server line on its own, so this is native failover.
  local file="/etc/pacman.d/mirrorlist"
  ${SUDO} mkdir -p "${BACKUP_DIR}"
  ${SUDO} cp "${file}" "${BACKUP_DIR}/mirrorlist.${TIMESTAMP}" 2>/dev/null || true

  local body="# Iranian mirrors, ranked by Mirror Manager on ${TIMESTAMP}\n"
  local l
  for l in "${RESULTS[@]}"; do
    IFS='|' read -r name url _ _ ms <<< "${l}"
    if [ "${REPO_KEY}" = "manjaro" ]; then
      body+="# ${name} (${ms}ms)\nServer = ${url}/stable/\$repo/\$arch\n"
    else
      body+="# ${name} (${ms}ms)\nServer = ${url}/\$repo/os/\$arch\n"
    fi
  done
  printf "%b" "${body}" | ${SUDO} tee "${file}" >/dev/null
  say "${GREEN}${file} rewritten with ${#RESULTS[@]} Iranian mirror(s), fastest first.${NC}"
}

verify_pacman() { ${SUDO} pacman -Syy --noconfirm >/dev/null 2>&1; }

# --- apply: apk -------------------------------------------------------------
apply_apk() {
  local url="$1" name="$2"
  local file="/etc/apk/repositories"
  local branch="${ALPINE_BRANCH:-v3.21}"
  ${SUDO} mkdir -p "${BACKUP_DIR}"
  ${SUDO} cp "${file}" "${BACKUP_DIR}/apk-repositories.${TIMESTAMP}" 2>/dev/null || true
  {
    printf '%s/%s/main\n'      "${url}" "${branch}"
    printf '%s/%s/community\n' "${url}" "${branch}"
    # Extra mirrors as fallbacks; apk tries each line in order.
    local l first=1
    for l in "${RESULTS[@]}"; do
      IFS='|' read -r n u _ _ _ <<< "${l}"
      [ "${u}" = "${url}" ] && continue
      [ "${first}" -eq 1 ] && { printf '# fallbacks\n'; first=0; }
      printf '%s/%s/main\n'      "${u}" "${branch}"
      printf '%s/%s/community\n' "${u}" "${branch}"
    done
  } | ${SUDO} tee "${file}" >/dev/null
  say "${GREEN}${file} rewritten to ${name} with fallbacks.${NC}"
}

verify_apk() { ${SUDO} apk update >/dev/null 2>&1; }

# --- apply: dnf/yum ---------------------------------------------------------
apply_dnf() {
  local url="$1" name="$2"
  ${SUDO} mkdir -p "${BACKUP_DIR}/yum.repos.d.${TIMESTAMP}"
  ${SUDO} cp /etc/yum.repos.d/*.repo "${BACKUP_DIR}/yum.repos.d.${TIMESTAMP}/" 2>/dev/null || true

  # Disable the metalink/mirrorlist lookup (it points outside Iran) and pin a
  # baseurl on the Iranian mirror instead.
  local files
  case "${REPO_KEY}" in
    rocky)          files=(/etc/yum.repos.d/[Rr]ocky*.repo) ;;
    almalinux)      files=(/etc/yum.repos.d/almalinux*.repo) ;;
    centos|centos-stream) files=(/etc/yum.repos.d/[Cc]entOS*.repo /etc/yum.repos.d/centos*.repo) ;;
    fedora)         files=(/etc/yum.repos.d/fedora*.repo) ;;
    *)              files=(/etc/yum.repos.d/*.repo) ;;
  esac

  local f changed=0
  for f in "${files[@]}"; do
    [ -f "${f}" ] || continue
    ${SUDO} sed -i -E 's|^(mirrorlist=)|#\1|g; s|^(metalink=)|#\1|g' "${f}"
    case "${REPO_KEY}" in
      rocky)
        ${SUDO} sed -i -E "s|^#?baseurl=https?://[^/]*/\\\$contentdir|baseurl=${url}|g; s|^#?baseurl=https?://[^ ]*/rocky|baseurl=${url}|g" "${f}" ;;
      almalinux)
        ${SUDO} sed -i -E "s|^#?baseurl=https?://[^ ]*/almalinux|baseurl=${url}|g" "${f}" ;;
      centos|centos-stream)
        ${SUDO} sed -i -E "s|^#?baseurl=https?://[^/]*/\\\$contentdir|baseurl=${url}|g; s|^#?baseurl=https?://[^ ]*/centos[^/]*|baseurl=${url}|g" "${f}" ;;
      fedora)
        ${SUDO} sed -i -E "s|^#?baseurl=https?://[^ ]*/fedora|baseurl=${url}/linux|g" "${f}" ;;
    esac
    changed=1
  done
  [ "${changed}" -eq 1 ] \
    && say "${GREEN}yum/dnf repositories pinned to ${name} (${url}).${NC}" \
    || say "${YELLOW}No matching .repo files were found to rewrite.${NC}"
  say "${YELLOW}Review /etc/yum.repos.d/*.repo — RPM repo layouts vary between mirrors.${NC}"
}

verify_dnf() {
  if command -v dnf &>/dev/null; then
    ${SUDO} dnf clean all >/dev/null 2>&1
    ${SUDO} dnf -y makecache >/dev/null 2>&1
  else
    ${SUDO} yum clean all >/dev/null 2>&1
    ${SUDO} yum -y makecache >/dev/null 2>&1
  fi
}

# --- apply: zypper ----------------------------------------------------------
apply_zypper() {
  local url="$1" name="$2"
  local leap="${VERSION_ID}"
  ${SUDO} zypper --non-interactive removerepo iran-oss >/dev/null 2>&1 || true
  ${SUDO} zypper --non-interactive removerepo iran-update >/dev/null 2>&1 || true
  ${SUDO} zypper --non-interactive addrepo -fcg \
    "${url}/distribution/leap/${leap}/repo/oss/" iran-oss
  ${SUDO} zypper --non-interactive addrepo -fcg \
    "${url}/update/leap/${leap}/oss/" iran-update
  say "${GREEN}Added Iranian openSUSE repositories from ${name}.${NC}"
  say "${YELLOW}The original repositories are still present — disable them with 'zypper mr -d <alias>' if you want Iran-only.${NC}"
}

verify_zypper() { ${SUDO} zypper --non-interactive refresh >/dev/null 2>&1; }

# --- apply with failover ----------------------------------------------------
apply_mirror_entry() {
  local line="$1"
  IFS='|' read -r name url sec code ms <<< "${line}"
  case "${PKG_FAMILY}" in
    apt)        apply_apt "${url}" "${sec}" "${name}" ;;
    pacman)     apply_pacman ;;
    apk)        apply_apk "${url}" "${name}" ;;
    dnf|yum)    apply_dnf "${url}" "${name}" ;;
    zypper)     apply_zypper "${url}" "${name}" ;;
    *) say "${RED}Unsupported package manager: ${PKG_FAMILY}${NC}"; return 1 ;;
  esac
}

verify_pkg_manager() {
  case "${PKG_FAMILY}" in
    apt)     verify_apt ;;
    pacman)  verify_pacman ;;
    apk)     verify_apk ;;
    dnf|yum) verify_dnf ;;
    zypper)  verify_zypper ;;
    *) return 1 ;;
  esac
}

apply_with_failover() {
  need_root || return 1
  if [ "${#RESULTS[@]}" -eq 0 ]; then
    say "${RED}Nothing to apply — no working mirror.${NC}"
    return 1
  fi

  local attempt=0 line
  for line in "${RESULTS[@]}"; do
    attempt=$((attempt + 1))
    local name; name=$(echo "${line}" | cut -d'|' -f1)
    say ""
    say "${BOLD}[${attempt}] Applying ${name}...${NC}"
    apply_mirror_entry "${line}" || continue
    say "${YELLOW}Verifying with the package manager...${NC}"
    if verify_pkg_manager; then
      say "${GREEN}${BOLD}✓ ${name} works — repository metadata downloaded successfully.${NC}"
      return 0
    fi
    say "${RED}✗ ${name} failed verification; falling over to the next mirror.${NC}"
    # pacman/apk already wrote every mirror at once, so retrying is pointless.
    case "${PKG_FAMILY}" in pacman|apk) break ;; esac
  done
  say "${RED}Every candidate mirror failed. Restoring the previous configuration.${NC}"
  restore_previous
  return 1
}

# --- restore ----------------------------------------------------------------
restore_previous() {
  need_root || return 1
  local latest
  case "${PKG_FAMILY}" in
    apt)
      local file; file=$(apt_sources_file)
      latest=$(ls -t "${BACKUP_DIR}/$(basename "${file}")".* 2>/dev/null | head -n1)
      if [ -n "${latest}" ]; then
        ${SUDO} cp "${latest}" "${file}"
        say "${GREEN}Restored ${file} from ${latest}.${NC}"
        ${SUDO} apt-get update -y >/dev/null 2>&1 || true
      else
        say "${YELLOW}No backup found for ${file}.${NC}"
      fi ;;
    pacman)
      latest=$(ls -t "${BACKUP_DIR}"/mirrorlist.* 2>/dev/null | head -n1)
      [ -n "${latest}" ] && ${SUDO} cp "${latest}" /etc/pacman.d/mirrorlist \
        && say "${GREEN}Restored /etc/pacman.d/mirrorlist.${NC}" \
        || say "${YELLOW}No mirrorlist backup found.${NC}" ;;
    apk)
      latest=$(ls -t "${BACKUP_DIR}"/apk-repositories.* 2>/dev/null | head -n1)
      [ -n "${latest}" ] && ${SUDO} cp "${latest}" /etc/apk/repositories \
        && say "${GREEN}Restored /etc/apk/repositories.${NC}" \
        || say "${YELLOW}No apk repositories backup found.${NC}" ;;
    dnf|yum)
      latest=$(ls -dt "${BACKUP_DIR}"/yum.repos.d.* 2>/dev/null | head -n1)
      if [ -n "${latest}" ]; then
        ${SUDO} cp "${latest}"/*.repo /etc/yum.repos.d/ 2>/dev/null
        say "${GREEN}Restored /etc/yum.repos.d from ${latest}.${NC}"
      else
        say "${YELLOW}No yum.repos.d backup found.${NC}"
      fi ;;
    zypper)
      ${SUDO} zypper --non-interactive removerepo iran-oss >/dev/null 2>&1 || true
      ${SUDO} zypper --non-interactive removerepo iran-update >/dev/null 2>&1 || true
      say "${GREEN}Removed the Iranian openSUSE repositories.${NC}" ;;
  esac
}

restore_official() {
  need_root || return 1
  case "${PKG_FAMILY}" in
    apt)
      local file; file=$(apt_sources_file)
      [ -z "${file}" ] && { say "${RED}No APT sources file.${NC}"; return 1; }
      ${SUDO} mkdir -p "${BACKUP_DIR}"
      ${SUDO} cp "${file}" "${BACKUP_DIR}/$(basename "${file}").${TIMESTAMP}"
      if [ "${REPO_KEY}" = "ubuntu" ]; then
        apply_apt "http://archive.ubuntu.com/ubuntu" "http://security.ubuntu.com/ubuntu" "Ubuntu official"
      else
        apply_apt "http://deb.debian.org/debian" "http://security.debian.org/debian-security" "Debian official"
      fi
      ${SUDO} apt-get update -y >/dev/null 2>&1 || true ;;
    pacman)
      say "${YELLOW}Reflector or the pacman-mirrorlist package owns the official list:${NC}"
      say "${CYAN}  sudo pacman -S pacman-mirrorlist && sudo cp /etc/pacman.d/mirrorlist.pacnew /etc/pacman.d/mirrorlist${NC}" ;;
    apk)
      {
        printf 'https://dl-cdn.alpinelinux.org/alpine/%s/main\n'      "${ALPINE_BRANCH:-v3.21}"
        printf 'https://dl-cdn.alpinelinux.org/alpine/%s/community\n' "${ALPINE_BRANCH:-v3.21}"
      } | ${SUDO} tee /etc/apk/repositories >/dev/null
      say "${GREEN}Restored the official Alpine CDN.${NC}" ;;
    dnf|yum)
      restore_previous ;;
    zypper)
      restore_previous ;;
  esac
}

# --- Docker registry mirrors ------------------------------------------------
docker_check() {
  say ""
  say "${BOLD}Checking Docker registry mirrors${NC}"
  say ""
  printf "%-14s %-8s %-9s %s\n" "REGISTRY" "HTTP" "TIME" "URL"
  DOCKER_OK=()
  local e
  for e in "${DOCKER_MIRRORS[@]}"; do
    local name url out code total ms
    name="${e%%|*}"; url="${e##*|}"
    out=$(curl -s -o /dev/null -w '%{http_code} %{time_total}' -L \
            --connect-timeout 5 --max-time "${PROBE_TIMEOUT}" "${url}/v2/" 2>/dev/null) || out="000 0"
    code=$(echo "${out}" | awk '{print $1}')
    total=$(echo "${out}" | awk '{print $2}')
    ms=$(awk -v t="${total}" 'BEGIN { printf "%d", t * 1000 }')
    # 200 and 401 both mean "a real registry answered".
    if [ "${code}" = "200" ] || [ "${code}" = "401" ]; then
      printf "%-14s ${GREEN}%-8s${NC} %-9s %s\n" "${name}" "${code}" "${ms}ms" "${url}"
      DOCKER_OK+=("${ms}|${name}|${url}")
    else
      printf "%-14s ${RED}%-8s${NC} %-9s %s\n" "${name}" "${code}" "-" "${url}"
    fi
  done
  # fastest first
  local sorted; sorted=$(printf '%s\n' "${DOCKER_OK[@]}" | sort -n)
  DOCKER_OK=()
  while IFS= read -r l; do [ -n "${l}" ] && DOCKER_OK+=("${l}"); done <<< "${sorted}"
}

docker_apply() {
  need_root || return 1
  docker_check
  if [ "${#DOCKER_OK[@]}" -eq 0 ]; then
    say "${RED}No Docker registry mirror answered.${NC}"
    return 1
  fi
  local conf="/etc/docker/daemon.json"
  ${SUDO} mkdir -p /etc/docker "${BACKUP_DIR}"
  [ -f "${conf}" ] && ${SUDO} cp "${conf}" "${BACKUP_DIR}/daemon.json.${TIMESTAMP}"

  local list="" l
  for l in "${DOCKER_OK[@]}"; do
    local url; url=$(echo "${l}" | cut -d'|' -f3)
    [ -n "${list}" ] && list+=",\n"
    list+="    \"${url}\""
  done

  if [ -f "${conf}" ] && command -v python3 &>/dev/null; then
    # Merge into the existing daemon.json instead of clobbering other settings.
    local urls; urls=$(printf '%s\n' "${DOCKER_OK[@]}" | cut -d'|' -f3 | paste -sd',' -)
    ${SUDO} python3 - "${conf}" "${urls}" << 'PYEOF'
import json, sys
path, urls = sys.argv[1], sys.argv[2].split(',')
try:
    with open(path) as fh:
        data = json.load(fh)
except Exception:
    data = {}
data['registry-mirrors'] = urls
with open(path, 'w') as fh:
    json.dump(data, fh, indent=2)
    fh.write('\n')
PYEOF
  else
    printf '{\n  "registry-mirrors": [\n%b\n  ]\n}\n' "${list}" | ${SUDO} tee "${conf}" >/dev/null
  fi

  say "${GREEN}Wrote registry mirrors to ${conf}.${NC}"
  if systemctl is-active --quiet docker 2>/dev/null; then
    if confirm "Restart the Docker daemon now?"; then
      ${SUDO} systemctl restart docker && say "${GREEN}Docker restarted.${NC}"
      ${SUDO} docker info 2>/dev/null | grep -A5 'Registry Mirrors' || true
    else
      say "${YELLOW}Run 'sudo systemctl restart docker' to pick up the change.${NC}"
    fi
  else
    say "${YELLOW}Docker is not running; the mirrors apply the next time it starts.${NC}"
  fi
}

docker_restore() {
  need_root || return 1
  local latest; latest=$(ls -t "${BACKUP_DIR}"/daemon.json.* 2>/dev/null | head -n1)
  if [ -n "${latest}" ]; then
    ${SUDO} cp "${latest}" /etc/docker/daemon.json
    say "${GREEN}Restored /etc/docker/daemon.json from ${latest}.${NC}"
  elif [ -f /etc/docker/daemon.json ] && command -v python3 &>/dev/null; then
    ${SUDO} python3 - /etc/docker/daemon.json << 'PYEOF'
import json, sys
path = sys.argv[1]
with open(path) as fh:
    data = json.load(fh)
data.pop('registry-mirrors', None)
with open(path, 'w') as fh:
    json.dump(data, fh, indent=2)
    fh.write('\n')
PYEOF
    say "${GREEN}Removed registry-mirrors from /etc/docker/daemon.json.${NC}"
  else
    say "${YELLOW}Nothing to restore.${NC}"
  fi
  systemctl is-active --quiet docker 2>/dev/null && confirm "Restart Docker now?" && ${SUDO} systemctl restart docker
}

# --- current status ---------------------------------------------------------
show_current() {
  say ""
  say "${CYAN}─── Current repositories ────────────────────────────${NC}"
  case "${PKG_FAMILY}" in
    apt)
      local file; file=$(apt_sources_file)
      say "  File: ${file}"
      if grep -q '^URIs:' "${file}" 2>/dev/null; then
        grep '^URIs:' "${file}" | sed 's/^URIs:[[:space:]]*/  /' | sort -u
      else
        grep -E '^deb ' "${file}" 2>/dev/null | awk '{print "  " $2}' | sort -u
      fi ;;
    pacman)
      grep -E '^Server' /etc/pacman.d/mirrorlist 2>/dev/null | head -5 | sed 's/^/  /' ;;
    apk)
      sed 's/^/  /' /etc/apk/repositories 2>/dev/null | head -6 ;;
    dnf|yum)
      grep -rhE '^baseurl=|^mirrorlist=|^metalink=' /etc/yum.repos.d/ 2>/dev/null | head -8 | sed 's/^/  /' ;;
    zypper)
      zypper lr -u 2>/dev/null | head -12 ;;
  esac
  if [ -f /etc/docker/daemon.json ]; then
    say "  Docker registry mirrors:"
    grep -A5 'registry-mirrors' /etc/docker/daemon.json 2>/dev/null | sed 's/^/    /'
  fi
  say "${CYAN}─────────────────────────────────────────────────────${NC}"
}

list_catalog() {
  local key="${REPO_KEY}"
  echo ""
  echo -e "${BOLD}Mirror catalog${NC} (repo family: ${key:-all})"
  local last="" e
  for e in "${MIRRORS[@]}"; do
    local repo name url
    repo=$(echo "${e}" | cut -d'|' -f1)
    name=$(echo "${e}" | cut -d'|' -f2)
    url=$(echo "${e}" | cut -d'|' -f3)
    if [ "${repo}" != "${last}" ]; then
      echo ""
      echo -e "${CYAN}── ${repo} ──${NC}"
      last="${repo}"
    fi
    printf "  %-20s %s\n" "${name}" "${url}"
  done
  echo ""
  echo -e "${CYAN}── docker registries ──${NC}"
  for e in "${DOCKER_MIRRORS[@]}"; do
    printf "  %-20s %s\n" "${e%%|*}" "${e##*|}"
  done
  echo ""
}

# --- entry points -----------------------------------------------------------
BAD_RESULTS=()
DOCKER_OK=()
detect_system

if [ "${MODE_LIST}" -eq 1 ]; then list_catalog; exit 0; fi
if [ "${MODE_RESTORE}" -eq 1 ]; then restore_previous; exit $?; fi
if [ "${MODE_OFFICIAL}" -eq 1 ]; then restore_official; exit $?; fi
if [ "${MODE_DOCKER_CHECK}" -eq 1 ]; then docker_check; exit 0; fi
if [ "${MODE_DOCKER}" -eq 1 ]; then docker_apply; exit $?; fi

if [ "${MODE_CHECK}" -eq 1 ]; then
  [ "${MODE_JSON}" -ne 1 ] && print_system
  health_check
  [ "${MODE_JSON}" -eq 1 ] && emit_json
  exit 0
fi

if [ "${MODE_AUTO}" -eq 1 ]; then
  print_system
  health_check || exit 1
  apply_with_failover
  exit $?
fi

if [ "${INTERACTIVE}" -ne 1 ]; then
  print_system
  health_check
  exit 0
fi

print_system
show_current

while true; do
  echo ""
  echo -e "${BOLD}${CYAN}Mirror Manager${NC}"
  echo -e "${CYAN}==============${NC}"
  echo "1) Health-check the mirrors for this system"
  echo "2) Auto: pick the fastest working mirror, apply, verify, fail over"
  echo "3) Pick a mirror manually"
  echo "4) Docker registry mirrors"
  echo "5) Show the current repositories"
  echo "6) Show the whole catalog"
  echo "7) Restore the previous configuration"
  echo "8) Restore the official upstream repositories"
  echo "9) Write a JSON health report"
  echo "0) Exit"
  CHOICE=$(ask "${YELLOW}Your choice [0-9]: ${NC}" "0")

  case "${CHOICE}" in
    1) health_check ;;
    2) health_check && apply_with_failover ;;
    3)
      health_check || continue
      echo ""
      local_i=1
      for l in "${RESULTS[@]}"; do
        IFS='|' read -r n u _ _ m <<< "${l}"
        printf "%2d) %-20s %-8s %s\n" "${local_i}" "${n}" "${m}ms" "${u}"
        local_i=$((local_i + 1))
      done
      echo " 0) Back"
      PICK=$(ask "${YELLOW}Mirror number: ${NC}" "0")
      if [[ "${PICK}" =~ ^[0-9]+$ ]] && [ "${PICK}" -ge 1 ] && [ "${PICK}" -le "${#RESULTS[@]}" ]; then
        need_root && apply_mirror_entry "${RESULTS[$((PICK - 1))]}" && {
          say "${YELLOW}Verifying...${NC}"
          verify_pkg_manager && say "${GREEN}✓ Verified.${NC}" || say "${RED}✗ Verification failed — use option 7 to restore.${NC}"
        }
      fi ;;
    4) docker_apply ;;
    5) show_current ;;
    6) list_catalog ;;
    7) restore_previous ;;
    8) restore_official ;;
    9)
      OUT=$(ask "${YELLOW}Path [/tmp/mirror-manager.json]: ${NC}" "/tmp/mirror-manager.json")
      JSON_FILE="${OUT:-/tmp/mirror-manager.json}"
      health_check
      MODE_JSON=1; emit_json; MODE_JSON=0 ;;
    0) echo "Backups are in ${BACKUP_DIR}. Bye."; exit 0 ;;
    *) echo -e "${RED}Invalid choice.${NC}" ;;
  esac
done
