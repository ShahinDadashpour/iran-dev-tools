#!/usr/bin/env bash

# =============================================================================
# Iran network helper for Debian/Ubuntu machines (DNS features work on most
# Linux distros; APT mirror switching is Debian/Ubuntu only).
#  - DNS switching across anti-sanction, ISP, national, and international
#    providers, with restore options.
#  - Grouped DNS benchmark with reachability testing.
#  - Iranian APT mirrors, with restore options.
#  - Connectivity test against common services.
#  - Handles systemd-resolved and /etc/resolv.conf, deb822 (Ubuntu 24.04+) and
#    classic sources.list formats.
#
# Notes:
#  - DNS benchmark (option 6) requires dig, installed automatically when
#    possible; disabled rather than misleading if installation fails.
#  - If DHCP or NetworkManager also supplies DNS for an interface, the global
#    systemd-resolved setting this script writes may only act as a fallback,
#    so re-check with option 5 after switching.
#
# Usage: sudo bash iran-network-helper.sh
# =============================================================================

set -euo pipefail

RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
CYAN=$'\033[0;36m'
BOLD=$'\033[1m'
NC=$'\033[0m'

BACKUP_DIR="/root/.network-fixer-backups"
TIMESTAMP=$(date +%Y%m%d-%H%M%S)
SLOW_THRESHOLD_MS=1800

if [ "$(id -u)" -ne 0 ]; then
  echo "This script must be run as root. Please use sudo."
  exit 1
fi

if [ ! -r /dev/tty ]; then
  echo "No terminal (/dev/tty) available for interactive input. Run this script"
  echo "in an interactive shell (not via a non-interactive automation tool)."
  exit 1
fi

mkdir -p "${BACKUP_DIR}"

HAVE_DIG=1
if ! command -v dig &>/dev/null; then
  echo "Installing dnsutils (provides dig)..."
  if command -v apt-get &>/dev/null; then
    apt-get update -y && apt-get install -y dnsutils || true
  elif command -v dnf &>/dev/null; then
    dnf install -y bind-utils || true
  elif command -v yum &>/dev/null; then
    yum install -y bind-utils || true
  fi
  if ! command -v dig &>/dev/null; then
    HAVE_DIG=0
    echo -e "${YELLOW}Warning: could not install dig. DNS provider benchmarking (option 6) will be disabled; install dnsutils (or bind-utils) manually to enable it.${NC}"
  fi
fi

PROVIDER_NAMES=()
PROVIDER_DNS1=()
PROVIDER_DNS2=()
PROVIDER_GROUP=()

add_provider() {
  PROVIDER_NAMES+=("$1")
  PROVIDER_DNS1+=("$2")
  PROVIDER_DNS2+=("$3")
  PROVIDER_GROUP+=("$4")
}

add_provider "Shecan"            "178.22.122.100"  "185.51.200.2"    "antisanction"
add_provider "Begzar"            "185.55.226.26"   "185.55.225.25"   "antisanction"
add_provider "Electro"           "78.157.42.100"   "78.157.42.101"   "antisanction"
add_provider "Bertina"           "193.186.32.32"   ""                "antisanction"
add_provider "Radar"             "10.202.10.10"    "10.202.10.11"    "antisanction"
add_provider "Shelter"           "94.103.125.157"  "94.103.125.158"  "antisanction"
add_provider "Parspack-Tehran2"  "45.159.149.19"   "185.164.72.97"   "antisanction"
add_provider "Parspack-Tehran3"  "185.8.174.140"   "130.185.77.69"   "antisanction"
add_provider "Parspack-Tehran11" "195.177.255.170" "178.239.151.228" "antisanction"
add_provider "Shatel"            "85.15.1.14"      "85.15.1.15"      "isp"
add_provider "Pishgaman"         "5.202.100.100"   "5.202.100.101"   "isp"
add_provider "Mobin-net"         "10.104.88.8"     "10.104.88.9"     "isp"
add_provider "TCI"               "217.218.155.155" "217.218.127.127" "isp"
add_provider "DNS-Pro"           "87.107.110.109"  "87.107.110.110"  "national"
add_provider "NIC"               "194.225.152.10"  ""                "national"
add_provider "Cloudflare"        "1.1.1.1"         "1.0.0.1"         "international"
add_provider "Google"            "8.8.8.8"         "8.8.4.4"         "international"

group_label() {
  case "$1" in
    antisanction)  echo "Anti-Sanction" ;;
    isp)           echo "ISP" ;;
    national)      echo "National / Other" ;;
    international) echo "International" ;;
    *)             echo "$1" ;;
  esac
}

apt_url_label() {
  local url="$1"
  local host
  host=$(printf "%s" "${url}" | sed -E 's|https?://([^/]+).*|\1|')
  case "${host}" in
    *archive.ubuntu.com)   echo "Ubuntu Official Archive" ;;
    *security.ubuntu.com)  echo "Ubuntu Official Security" ;;
    *deb.debian.org)       echo "Debian Official Archive" ;;
    *arvancloud.ir)        echo "ArvanCloud Mirror" ;;
    *iranserver.com)       echo "IranServer Mirror" ;;
    *aminidc.com)          echo "Amin IDC Mirror" ;;
    *abrha.net)            echo "Parspack Mirror" ;;
    *runflare.com)         echo "Runflare Mirror" ;;
    *liara.ir)             echo "Liara Mirror" ;;
    *pishgaman*)           echo "Pishgaman Mirror" ;;
    *)                     echo "${host}" ;;
  esac
}

uses_systemd_resolved() {
  systemctl is-active --quiet systemd-resolved 2>/dev/null
}

print_current_dns() {
  echo ""
  echo -e "${CYAN}─── Current DNS ─────────────────────────────────────${NC}"
  if uses_systemd_resolved; then
    local dns_servers
    dns_servers=$(resolvectl status 2>/dev/null | awk '
      /^Global/        { iface = "Global"; next }
      /^Link [0-9]+/   { iface = $0; sub(/^Link [0-9]+ \(/, "", iface); sub(/\)[[:space:]]*$/, "", iface); next }
      /Current DNS Server:|DNS Servers:/ {
        line = $0
        sub(/^[[:space:]]+/, "", line)
        print "  [" iface "] " line
      }
    ' || true)
    if [ -n "${dns_servers}" ]; then
      echo "${dns_servers}"
    else
      echo "  systemd-resolved active but no DNS servers reported."
    fi
  else
    local entries
    entries=$(grep '^nameserver' /etc/resolv.conf 2>/dev/null | awk '{print "  " $2}' || true)
    if [ -n "${entries}" ]; then
      echo "${entries}"
    else
      echo "  /etc/resolv.conf has no nameserver entries."
    fi
  fi
}

set_dns() {
  local dns1="$1"
  local dns2="${2:-}"
  local name="$3"
  local dns_line="${dns1}"
  [ -n "${dns2}" ] && dns_line="${dns1} ${dns2}"

  if uses_systemd_resolved; then
    cp /etc/systemd/resolved.conf "${BACKUP_DIR}/resolved.conf.${TIMESTAMP}" 2>/dev/null || true
    sed -i '/^DNS=/d;/^FallbackDNS=/d' /etc/systemd/resolved.conf
    if grep -q '^\[Resolve\]' /etc/systemd/resolved.conf; then
      sed -i "/^\[Resolve\]/a DNS=${dns_line}" /etc/systemd/resolved.conf
    else
      printf '\n[Resolve]\nDNS=%s\n' "${dns_line}" >> /etc/systemd/resolved.conf
    fi
    systemctl restart systemd-resolved
    echo -e "${GREEN}DNS set to ${name} (${dns_line}) via systemd-resolved.${NC}"
    echo -e "${YELLOW}If DHCP or NetworkManager also supplies DNS for an interface, it may take priority over this global setting — verify below.${NC}"
  else
    cp /etc/resolv.conf "${BACKUP_DIR}/resolv.conf.${TIMESTAMP}" 2>/dev/null || true
    printf 'nameserver %s\n' "${dns1}" > /etc/resolv.conf
    [ -n "${dns2}" ] && printf 'nameserver %s\n' "${dns2}" >> /etc/resolv.conf
    echo -e "${GREEN}DNS set to ${name} (${dns_line}) via /etc/resolv.conf.${NC}"
    echo -e "${YELLOW}Note: NetworkManager or cloud-init may overwrite this on reboot.${NC}"
  fi
  print_current_dns
}

restore_dns() {
  echo ""
  echo -e "${BOLD}Restore DNS to:${NC}"
  echo "1) Previous backup   [default]"
  echo "2) System default    (remove custom DNS, use DHCP)"
  echo "0) Back"
  printf '%s' "${YELLOW}Your choice [0-2, default=1]: ${NC}"
  read -r RESTORE_DNS_CHOICE < /dev/tty
  RESTORE_DNS_CHOICE=${RESTORE_DNS_CHOICE:-1}
  [ "${RESTORE_DNS_CHOICE}" = "0" ] && return

  case "${RESTORE_DNS_CHOICE}" in
    1)
      if uses_systemd_resolved; then
        local latest
        latest=$(ls -t "${BACKUP_DIR}"/resolved.conf.* 2>/dev/null | head -n1 || true)
        if [ -n "${latest}" ]; then
          cp "${latest}" /etc/systemd/resolved.conf
          systemctl restart systemd-resolved
          echo -e "${GREEN}Restored systemd-resolved config from ${latest}.${NC}"
        else
          echo "No backup found. Use option 2 to reset to system default."
        fi
      else
        local latest
        latest=$(ls -t "${BACKUP_DIR}"/resolv.conf.* 2>/dev/null | head -n1 || true)
        if [ -n "${latest}" ]; then
          cp "${latest}" /etc/resolv.conf
          echo -e "${GREEN}Restored /etc/resolv.conf from ${latest}.${NC}"
        else
          echo "No backup found. Use option 2 to reset to system default."
        fi
      fi
      ;;
    2)
      if uses_systemd_resolved; then
        cp /etc/systemd/resolved.conf "${BACKUP_DIR}/resolved.conf.${TIMESTAMP}" 2>/dev/null || true
        sed -i '/^DNS=/d;/^FallbackDNS=/d' /etc/systemd/resolved.conf
        systemctl restart systemd-resolved
        echo -e "${GREEN}Custom DNS removed. systemd-resolved will use DHCP-provided DNS.${NC}"
      else
        cp /etc/resolv.conf "${BACKUP_DIR}/resolv.conf.${TIMESTAMP}" 2>/dev/null || true
        printf 'nameserver 127.0.0.53\noptions edns0 trust-ad\n' > /etc/resolv.conf
        echo -e "${GREEN}Restored default /etc/resolv.conf (127.0.0.53 stub resolver).${NC}"
      fi
      ;;
    *)
      echo "Invalid choice."
      ;;
  esac
  print_current_dns
}

change_dns() {
  echo ""
  echo -e "${BOLD}Available DNS providers:${NC}"
  local last_group=""
  local i
  for i in "${!PROVIDER_NAMES[@]}"; do
    local grp="${PROVIDER_GROUP[$i]}"
    if [ "${grp}" != "${last_group}" ]; then
      echo ""
      echo -e "${CYAN}── $(group_label "${grp}") ──${NC}"
      last_group="${grp}"
    fi
    local d1="${PROVIDER_DNS1[$i]}"
    local d2="${PROVIDER_DNS2[$i]}"
    local dns_show="${d1}"
    [ -n "${d2}" ] && dns_show="${d1}, ${d2}"
    printf "%2d) %-22s %s\n" "$((i + 1))" "${PROVIDER_NAMES[$i]}" "${dns_show}"
  done
  echo ""
  echo " 0) Back"
  printf '%s' "${YELLOW}Your choice [0-${#PROVIDER_NAMES[@]}, default=1]: ${NC}"
  read -r DNS_CHOICE < /dev/tty
  DNS_CHOICE=${DNS_CHOICE:-1}
  [ "${DNS_CHOICE}" = "0" ] && return
  if ! [[ "${DNS_CHOICE}" =~ ^[0-9]+$ ]]; then
    echo "Invalid choice. No changes made."
    return
  fi
  local idx=$((DNS_CHOICE - 1))
  if [ "${idx}" -ge 0 ] && [ "${idx}" -lt "${#PROVIDER_NAMES[@]}" ]; then
    set_dns "${PROVIDER_DNS1[$idx]}" "${PROVIDER_DNS2[$idx]}" "${PROVIDER_NAMES[$idx]}"
  else
    echo "Invalid choice. No changes made."
  fi
}

BENCH_RESOLVED=0
BENCH_REACHABLE=0
BENCH_AVG=""
BENCH_AVG_MS=0

bench_one() {
  local server="$1"
  local total="$2"
  shift 2
  local targets=("$@")
  local total_ms=0 resolved=0 reachable=0

  for target in "${targets[@]}"; do
    local ip="" elapsed=0 code dig_out

    if [ -n "${server}" ]; then
      dig_out=$(timeout 3 dig +time=2 +tries=1 +notcp \
        +noall +answer +stats \
        "@${server}" "${target}" 2>&1 || true)
      ip=$(printf "%s" "${dig_out}" \
        | awk '{print $NF}' \
        | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | paste -sd, - || true)
      elapsed=$(printf "%s" "${dig_out}" \
        | grep "Query time" \
        | grep -oE '[0-9]+' | head -n1 || true)
      elapsed=${elapsed:-0}
    else
      local start end
      start=$(date +%s%N)
      ip=$(timeout 3 getent hosts "${target}" 2>/dev/null \
        | awk '{print $1}' | paste -sd, - || true)
      end=$(date +%s%N)
      elapsed=$(( (end - start) / 1000000 ))
    fi

    if [ -n "${ip}" ]; then
      resolved=$((resolved + 1))
      total_ms=$((total_ms + elapsed))
      if [ -n "${server}" ]; then
        code=$(timeout 12 curl -s -o /dev/null -w '%{http_code}' \
          -L --resolve "${target}:443:${ip}" \
          --connect-timeout 8 --max-time 10 \
          "https://${target}" 2>/dev/null) || code="000"
      else
        code=$(timeout 12 curl -s -o /dev/null -w '%{http_code}' \
          -L --connect-timeout 8 --max-time 10 \
          "https://${target}" 2>/dev/null) || code="000"
      fi
      if [ "${code}" != "000" ] && [ "${code}" != "403" ] && [ "${code}" != "451" ]; then
        reachable=$((reachable + 1))
      fi
    fi
  done

  BENCH_RESOLVED=${resolved}
  BENCH_REACHABLE=${reachable}
  if [ "${resolved}" -gt 0 ]; then
    BENCH_AVG_MS=$((total_ms / resolved))
    BENCH_AVG="${BENCH_AVG_MS}ms"
  else
    BENCH_AVG_MS=999999
    BENCH_AVG="-"
  fi
}

benchmark_dns() {
  if [ "${HAVE_DIG}" -ne 1 ]; then
    echo ""
    echo -e "${RED}dig is not available, so per-provider DNS benchmarking cannot run accurately.${NC}"
    echo "Install dnsutils (Debian/Ubuntu) or bind-utils (RHEL/Fedora), then re-run this script."
    return
  fi
  echo ""
  echo -e "${BOLD}Which group to benchmark?${NC}"
  echo "1) Anti-Sanction   [default]"
  echo "2) ISP"
  echo "3) National / Other"
  echo "4) International"
  echo "5) All"
  echo "0) Back"
  printf '%s' "${YELLOW}Your choice [0-5, default=1]: ${NC}"
  read -r SCOPE < /dev/tty
  SCOPE=${SCOPE:-1}
  [ "${SCOPE}" = "0" ] && return
  local scope_filter scope_label
  case "${SCOPE}" in
    1) scope_filter="antisanction"  ; scope_label="Anti-Sanction" ;;
    2) scope_filter="isp"           ; scope_label="ISP" ;;
    3) scope_filter="national"      ; scope_label="National / Other" ;;
    4) scope_filter="international" ; scope_label="International" ;;
    5) scope_filter="all"           ; scope_label="All" ;;
    *) scope_filter="antisanction"  ; scope_label="Anti-Sanction" ;;
  esac

  echo ""
  echo -e "${CYAN}Default targets: github.com  registry-1.docker.io  pypi.org  registry.npmjs.org${NC}"
  printf '%s' "${YELLOW}Enter custom domains (space-separated) or press Enter for defaults: ${NC}"
  read -r CUSTOM_INPUT < /dev/tty
  local targets
  if [ -n "${CUSTOM_INPUT}" ]; then
    read -ra targets <<< "${CUSTOM_INPUT}"
  else
    targets=("github.com" "registry-1.docker.io" "pypi.org" "registry.npmjs.org")
  fi
  local total=${#targets[@]}

  echo ""
  echo -e "${BOLD}Benchmarking [${scope_label}] — ${total} target(s).${NC}"
  echo -e "${YELLOW}Each provider tests up to ${total} targets. This may take a few minutes.${NC}"
  echo ""
  printf "%-22s %-9s %s\n" "PROVIDER" "RESOLVE" "STATUS"
  printf "%-22s %-9s %s\n" "----------------------" "---------" "------------------------------"

  local best_name="" best_idx=-1 best_score=-1 best_time=999999
  local i

  for i in "${!PROVIDER_NAMES[@]}"; do
    local grp="${PROVIDER_GROUP[$i]}"
    if [ "${scope_filter}" != "all" ] && [ "${grp}" != "${scope_filter}" ]; then
      continue
    fi

    bench_one "${PROVIDER_DNS1[$i]}" "${total}" "${targets[@]}"

    local slow_tag=""
    [ "${BENCH_AVG_MS}" -ge "${SLOW_THRESHOLD_MS}" ] && [ "${BENCH_RESOLVED}" -gt 0 ] && slow_tag=" [SLOW]"

    local status_text status_color
    if [ "${BENCH_RESOLVED}" -eq 0 ]; then
      status_color="${RED}"
      status_text="UNREACHABLE"
    elif [ "${BENCH_REACHABLE}" -eq "${total}" ]; then
      status_color="${GREEN}"
      status_text="OK (${total}/${total})${slow_tag}"
    elif [ "${BENCH_REACHABLE}" -eq 0 ]; then
      status_color="${RED}"
      status_text="blocked (0/${total})${slow_tag}"
    else
      status_color="${YELLOW}"
      status_text="partial (${BENCH_REACHABLE}/${total})${slow_tag}"
    fi

    printf "%-22s %-9s " "${PROVIDER_NAMES[$i]}" "${BENCH_AVG}"
    echo -e "${status_color}${status_text}${NC}"

    if [ "${BENCH_REACHABLE}" -gt 0 ] && [ "${BENCH_AVG_MS}" -lt "${SLOW_THRESHOLD_MS}" ]; then
      if [ "${BENCH_REACHABLE}" -gt "${best_score}" ] \
         || { [ "${BENCH_REACHABLE}" -eq "${best_score}" ] && [ "${BENCH_AVG_MS}" -lt "${best_time}" ]; }; then
        best_score="${BENCH_REACHABLE}"
        best_time="${BENCH_AVG_MS}"
        best_name="${PROVIDER_NAMES[$i]}"
        best_idx="${i}"
      fi
    fi
  done

  bench_one "" "${total}" "${targets[@]}"
  local sys_reachable="${BENCH_REACHABLE}" sys_avg_ms="${BENCH_AVG_MS}"
  local sys_color sys_status
  if [ "${BENCH_RESOLVED}" -eq 0 ]; then
    sys_color="${RED}"; sys_status="UNREACHABLE"
  elif [ "${BENCH_REACHABLE}" -eq "${total}" ]; then
    sys_color="${GREEN}"; sys_status="OK (${total}/${total})"
  elif [ "${BENCH_REACHABLE}" -eq 0 ]; then
    sys_color="${RED}"; sys_status="blocked (0/${total})"
  else
    sys_color="${YELLOW}"; sys_status="partial (${BENCH_REACHABLE}/${total})"
  fi
  printf "%-22s %-9s " "System (current)" "${BENCH_AVG}"
  echo -e "${sys_color}${sys_status}${NC}"

  echo ""
  if [ -n "${best_name}" ]; then
    if [ "${sys_reachable}" -gt "${best_score}" ] \
       || { [ "${sys_reachable}" -eq "${best_score}" ] && [ "${sys_avg_ms}" -le "${best_time}" ]; }; then
      echo -e "${GREEN}>>> Your current DNS is already the best option.${NC}"
    else
      echo -e "${GREEN}${BOLD}>>> Recommended: ${best_name} — ${best_score}/${total} reachable at ${best_time}ms${NC}"
      printf '%s' "${YELLOW}Apply ${best_name} as your DNS now? [y/N]: ${NC}"
      read -r APPLY_BEST < /dev/tty
      APPLY_BEST=${APPLY_BEST:-N}
      if [[ "${APPLY_BEST}" =~ ^[Yy]$ ]]; then
        set_dns "${PROVIDER_DNS1[${best_idx}]}" "${PROVIDER_DNS2[${best_idx}]}" "${best_name}"
      fi
    fi
  else
    echo -e "${YELLOW}>>> No provider produced results. Try another group.${NC}"
  fi
}

detect_apt_sources_file() {
  if [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then
    echo "/etc/apt/sources.list.d/ubuntu.sources"
  elif [ -f /etc/apt/sources.list.d/debian.sources ]; then
    echo "/etc/apt/sources.list.d/debian.sources"
  elif [ -f /etc/apt/sources.list ]; then
    echo "/etc/apt/sources.list"
  else
    echo ""
  fi
}

detect_distro_id() {
  local distro_id=""
  if [ -f /etc/os-release ]; then
    distro_id=$(. /etc/os-release; echo "${ID:-}")
  fi
  echo "${distro_id}"
}

detect_codename() {
  local codename=""
  if [ -f /etc/os-release ]; then
    codename=$(. /etc/os-release; echo "${VERSION_CODENAME:-}")
  fi
  if [ -z "${codename}" ] && command -v lsb_release &>/dev/null; then
    codename=$(lsb_release -cs 2>/dev/null || true)
  fi
  echo "${codename}"
}

set_apt_mirror() {
  local mirror_host="$1"
  local name="$2"

  if ! command -v apt-get &>/dev/null; then
    echo "This option is only for Debian/Ubuntu systems."
    return
  fi

  local sources_file
  sources_file=$(detect_apt_sources_file)
  if [ -z "${sources_file}" ]; then
    echo "Could not find APT sources file."
    return
  fi

  local codename
  codename=$(detect_codename)
  if [ -z "${codename}" ]; then
    echo "Could not detect the OS codename. Aborting mirror switch."
    return
  fi

  cp "${sources_file}" "${BACKUP_DIR}/$(basename "${sources_file}").${TIMESTAMP}"

  if [ "$(detect_distro_id)" = "ubuntu" ]; then
    if [[ "${sources_file}" == *.sources ]]; then
      cat > "${sources_file}" << EOF
Types: deb
URIs: http://${mirror_host}/ubuntu
Suites: ${codename} ${codename}-updates ${codename}-backports
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Types: deb
URIs: http://${mirror_host}/ubuntu
Suites: ${codename}-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF
    else
      cat > "${sources_file}" << EOF
deb http://${mirror_host}/ubuntu ${codename} main restricted universe multiverse
deb http://${mirror_host}/ubuntu ${codename}-updates main restricted universe multiverse
deb http://${mirror_host}/ubuntu ${codename}-backports main restricted universe multiverse
deb http://${mirror_host}/ubuntu ${codename}-security main restricted universe multiverse
EOF
    fi
  else
    sed -i -E "s|https?://[a-z0-9.-]*deb\.debian\.org|http://${mirror_host}|g" "${sources_file}"
    sed -i -E "s|https?://security\.debian\.org[^ ]*|http://${mirror_host}/debian-security|g" "${sources_file}"
  fi

  echo "APT sources switched to ${name} (${mirror_host})."
  echo "Running apt-get update to verify..."
  if apt-get update -y; then
    echo -e "${GREEN}Mirror ${name} is working.${NC}"
  else
    echo -e "${YELLOW}Warning: apt-get update failed. Restore with option 4.${NC}"
  fi
}

set_liara_mirror() {
  if ! command -v apt-get &>/dev/null; then
    echo "This option is only for Debian/Ubuntu systems."
    return
  fi

  if [ "$(detect_distro_id)" != "ubuntu" ]; then
    echo "Liara's mirror is Ubuntu-specific and is not available on this distribution."
    return
  fi

  local codename
  codename=$(detect_codename)
  if [ -z "${codename}" ]; then
    echo "Could not detect the Ubuntu codename. Aborting mirror switch."
    return
  fi

  local sources_file
  sources_file=$(detect_apt_sources_file)
  if [ -z "${sources_file}" ]; then
    echo "Could not find APT sources file."
    return
  fi

  cp "${sources_file}" "${BACKUP_DIR}/$(basename "${sources_file}").${TIMESTAMP}"

  if [[ "${sources_file}" == *.sources ]]; then
    cat > "${sources_file}" << EOF
Types: deb
URIs: http://linux-mirror.liara.ir/repository/ubuntu
Suites: ${codename} ${codename}-updates ${codename}-backports
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Types: deb
URIs: http://linux-mirror.liara.ir/repository/ubuntu-security
Suites: ${codename}-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF
  else
    cat > "${sources_file}" << EOF
deb http://linux-mirror.liara.ir/repository/ubuntu ${codename} main restricted universe multiverse
deb http://linux-mirror.liara.ir/repository/ubuntu ${codename}-updates main restricted universe multiverse
deb http://linux-mirror.liara.ir/repository/ubuntu ${codename}-backports main restricted universe multiverse
deb http://linux-mirror.liara.ir/repository/ubuntu-security ${codename}-security main restricted universe multiverse
EOF
  fi

  echo "APT sources switched to Liara (linux-mirror.liara.ir) for ${codename}."
  echo "Running apt-get update to verify..."
  if apt-get update -y; then
    echo -e "${GREEN}Mirror Liara is working.${NC}"
  else
    echo -e "${YELLOW}Warning: apt-get update failed. Restore with option 4.${NC}"
  fi
}

select_apt_mirror() {
  echo ""
  echo -e "${BOLD}Choose Iranian APT mirror:${NC}"
  echo "1) ArvanCloud  (mirror.arvancloud.ir)    [default]"
  echo "2) Liara       (linux-mirror.liara.ir)"
  echo "3) IranServer  (mirror.iranserver.com)"
  echo "4) Amin IDC    (mirror.aminidc.com)"
  echo "5) Parspack    (repo.abrha.net)"
  echo "6) Runflare    (mirror-linux.runflare.com)"
  echo "0) Back"
  printf '%s' "${YELLOW}Your choice [0-6, default=1]: ${NC}"
  read -r MIRROR_CHOICE < /dev/tty
  MIRROR_CHOICE=${MIRROR_CHOICE:-1}
  [ "${MIRROR_CHOICE}" = "0" ] && return
  case "${MIRROR_CHOICE}" in
    1) set_apt_mirror "mirror.arvancloud.ir" "ArvanCloud" ;;
    2) set_liara_mirror ;;
    3) set_apt_mirror "mirror.iranserver.com" "IranServer" ;;
    4) set_apt_mirror "mirror.aminidc.com" "Amin IDC" ;;
    5) set_apt_mirror "repo.abrha.net" "Parspack" ;;
    6) set_apt_mirror "mirror-linux.runflare.com" "Runflare" ;;
    *) echo "Invalid choice. No changes made." ;;
  esac
}

restore_apt_sources() {
  echo ""
  echo -e "${BOLD}Restore APT sources to:${NC}"
  echo "1) Previous backup          [default]"
  echo "2) Official Ubuntu/Debian archive"
  echo "0) Back"
  printf '%s' "${YELLOW}Your choice [0-2, default=1]: ${NC}"
  read -r RESTORE_APT_CHOICE < /dev/tty
  RESTORE_APT_CHOICE=${RESTORE_APT_CHOICE:-1}
  [ "${RESTORE_APT_CHOICE}" = "0" ] && return

  local sources_file
  sources_file=$(detect_apt_sources_file)
  if [ -z "${sources_file}" ]; then
    echo "Could not find APT sources file."
    return
  fi

  case "${RESTORE_APT_CHOICE}" in
    1)
      local latest
      latest=$(ls -t "${BACKUP_DIR}/$(basename "${sources_file}")".* 2>/dev/null | head -n1 || true)
      if [ -n "${latest}" ]; then
        cp "${latest}" "${sources_file}"
        echo -e "${GREEN}Restored ${sources_file} from ${latest}.${NC}"
        apt-get update -y || true
      else
        echo "No backup found. Use option 2 to reset to the official archive."
      fi
      ;;
    2)
      local codename
      codename=$(detect_codename)
      if [ -z "${codename}" ]; then
        echo "Could not detect the OS codename. Aborting."
        return
      fi
      cp "${sources_file}" "${BACKUP_DIR}/$(basename "${sources_file}").${TIMESTAMP}" 2>/dev/null || true
      if [ "$(detect_distro_id)" = "ubuntu" ]; then
        if [[ "${sources_file}" == *.sources ]]; then
          cat > "${sources_file}" << EOF
Types: deb
URIs: http://archive.ubuntu.com/ubuntu
Suites: ${codename} ${codename}-updates ${codename}-backports
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Types: deb
URIs: http://security.ubuntu.com/ubuntu
Suites: ${codename}-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF
        else
          cat > "${sources_file}" << EOF
deb http://archive.ubuntu.com/ubuntu ${codename} main restricted universe multiverse
deb http://archive.ubuntu.com/ubuntu ${codename}-updates main restricted universe multiverse
deb http://archive.ubuntu.com/ubuntu ${codename}-backports main restricted universe multiverse
deb http://security.ubuntu.com/ubuntu ${codename}-security main restricted universe multiverse
EOF
        fi
        echo -e "${GREEN}Restored to official Ubuntu archive for ${codename}.${NC}"
      else
        if [[ "${sources_file}" == *.sources ]]; then
          cat > "${sources_file}" << EOF
Types: deb
URIs: http://deb.debian.org/debian
Suites: ${codename} ${codename}-updates
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

Types: deb
URIs: http://security.debian.org/debian-security
Suites: ${codename}-security
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
        else
          cat > "${sources_file}" << EOF
deb http://deb.debian.org/debian ${codename} main contrib non-free
deb http://deb.debian.org/debian ${codename}-updates main contrib non-free
deb http://security.debian.org/debian-security ${codename}-security main contrib non-free
EOF
        fi
        echo -e "${GREEN}Restored to official Debian archive for ${codename}.${NC}"
      fi
      apt-get update -y || true
      ;;
    *)
      echo "Invalid choice."
      ;;
  esac
}

test_connectivity() {
  print_current_dns

  echo ""
  echo -e "${BOLD}Testing connectivity from this machine:${NC}"
  echo -e "${CYAN}Default targets: github.com  registry-1.docker.io  pypi.org  registry.npmjs.org${NC}"
  printf '%s' "${YELLOW}Enter custom domains (space-separated) or press Enter for defaults: ${NC}"
  read -r CUSTOM_TEST_INPUT < /dev/tty
  local targets
  if [ -n "${CUSTOM_TEST_INPUT}" ]; then
    read -ra targets <<< "${CUSTOM_TEST_INPUT}"
  else
    targets=("github.com" "registry-1.docker.io" "pypi.org" "registry.npmjs.org")
  fi
  echo ""
  for target in "${targets[@]}"; do
    if timeout 3 getent hosts "${target}" >/dev/null 2>&1; then
      local http_code
      http_code=$(timeout 12 curl -s -o /dev/null -w '%{http_code}' \
        --connect-timeout 8 --max-time 10 \
        "https://${target}" 2>/dev/null) || http_code="000"
      case "${http_code}" in
        000)
          echo -e "  ${RED}[FILTERED]${NC}   ${target} (connection dropped by Iran-side filtering)"
          ;;
        403|451)
          echo -e "  ${YELLOW}[REFUSED]${NC}    ${target} (HTTP ${http_code} — site rejects this server's IP)"
          ;;
        *)
          echo -e "  ${GREEN}[OK]${NC}         ${target} (HTTP ${http_code})"
          ;;
      esac
    else
      echo -e "  ${RED}[NO-DNS]${NC}     ${target} (DNS resolution failed)"
    fi
  done
  echo ""
  echo "FILTERED = connection cut before reaching the site."
  echo "REFUSED  = site reachable but rejects your IP."
  echo "Both may be fixable with a different anti-sanction DNS (option 6 to benchmark)."
}

show_current_status() {
  print_current_dns

  echo ""
  echo -e "${CYAN}─── Current APT Sources ─────────────────────────────${NC}"
  if ! command -v apt-get &>/dev/null; then
    echo "  Not a Debian/Ubuntu system — APT not available."
  else
    local sources_file
    sources_file=$(detect_apt_sources_file)
    if [ -z "${sources_file}" ]; then
      echo "  No APT sources file found."
    else
      echo "  File: ${sources_file}"
      local urls=()
      if grep -q '^URIs:' "${sources_file}" 2>/dev/null; then
        while IFS= read -r url; do
          urls+=("${url}")
        done < <(grep '^URIs:' "${sources_file}" \
          | sed 's/^URIs:[[:space:]]*//' | sort -u)
      else
        while IFS= read -r url; do
          urls+=("${url}")
        done < <(grep -E '^deb(-src)?[[:space:]]' "${sources_file}" 2>/dev/null \
          | awk '{print $2}' | sort -u)
      fi
      for url in "${urls[@]}"; do
        local label
        label=$(apt_url_label "${url}")
        echo "  ${label}: ${url}"
      done
      [ "${#urls[@]}" -eq 0 ] && echo "  (no URLs found)"
    fi
  fi
  echo -e "${CYAN}─────────────────────────────────────────────────────${NC}"
}

show_current_status

while true; do
  echo ""
  echo -e "${BOLD}${CYAN}Iran Network Helper${NC}"
  echo -e "${CYAN}===================${NC}"
  echo "1) Set DNS provider"
  echo "2) Restore DNS"
  echo "3) Switch APT mirror"
  echo "4) Restore APT sources"
  echo "5) Test connectivity"
  echo "6) Benchmark DNS"
  echo "0) Exit"
  printf '%s' "${YELLOW}Your choice [0-6]: ${NC}"
  read -r MAIN_CHOICE < /dev/tty

  case "${MAIN_CHOICE}" in
    1) change_dns ;;
    2) restore_dns ;;
    3) select_apt_mirror ;;
    4) restore_apt_sources ;;
    5) test_connectivity ;;
    6) benchmark_dns ;;
    0) echo -e "Backups stored in ${BACKUP_DIR}. Bye."; exit 0 ;;
    *) echo -e "${RED}Invalid choice.${NC}" ;;
  esac
done
