#!/usr/bin/env bash

# =============================================================================
# Pkg Pack — bundles packages on a connected machine and installs them on an
# offline one. Three targets: APT (full recursive dependency tree via
# apt-cache depends + apt-get download, so the bundle installs on a target
# with nothing pre-downloaded — already-installed packages are reused without
# touching the network, either from APT's own cache or, when that's empty,
# rebuilt straight from the installed files via dpkg-repack if available) and
# Docker images (docker save / docker load), and Docker Engine itself (the
# five packages from download.docker.com — this one can target a distro,
# release and architecture other than this machine's, since it bypasses the
# local package manager entirely). Each pack run produces one
# self-contained .tar.gz in your home directory with a manifest recording the
# source distro, release, and architecture; unpack compares them against the
# target and asks before installing on a mismatch. Failed APT downloads and
# Docker pulls can each be retried before the bundle is created; Docker
# images already present locally are reused instead of re-pulled. Packing is
# read-only. Unpacking uses sudo only to install (dpkg -i, or dnf/yum/rpm for
# an rpm Docker Engine bundle); docker commands fall back to sudo
# automatically when the daemon needs it.
# Usage: bash pkg-pack.sh
# =============================================================================

set -euo pipefail

RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
CYAN=$'\033[0;36m'
BOLD=$'\033[1m'
NC=$'\033[0m'

if [ ! -r /dev/tty ]; then
  echo "No terminal (/dev/tty) available for interactive input. Run this script"
  echo "in an interactive shell."
  exit 1
fi

command -v tar &>/dev/null || { echo -e "${RED}tar is required but not installed.${NC}"; exit 1; }

TIMESTAMP=$(date +%Y%m%d-%H%M%S)
OUT_DIR="${HOME}"

HAVE_APT=0
command -v apt-get &>/dev/null && command -v apt-cache &>/dev/null && HAVE_APT=1

DOCKER_CMD=""
if command -v docker &>/dev/null; then
  if docker info &>/dev/null; then
    DOCKER_CMD="docker"
  else
    DOCKER_CMD="sudo docker"
  fi
fi

os_id() {
  local id="" ver=""
  if [ -r /etc/os-release ]; then
    id=$(. /etc/os-release && echo "${ID:-}")
    ver=$(. /etc/os-release && echo "${VERSION_ID:-}")
  fi
  echo "${id:-unknown} ${ver:-unknown}"
}

mget() {
  grep -m1 "^$2=" "$1" 2>/dev/null | cut -d= -f2- || true
}

confirm() {
  local answer
  printf '%s' "${YELLOW}$1 [y/N]: ${NC}"
  read -r answer < /dev/tty
  case "${answer}" in
    y|Y) return 0 ;;
    *) return 1 ;;
  esac
}

resolve_apt_deps() {
  local pkg="$1"
  apt-cache depends --recurse --no-recommends --no-suggests --no-conflicts \
    --no-breaks --no-replaces --no-enhances "${pkg}" 2>/dev/null \
    | grep '^[a-z0-9]' || true
}

# Matching .deb already sitting in APT's own cache from when it was installed —
# same bytes apt-get download would fetch, just skipping the network.
find_cached_deb() {
  local pkg="$1" ver="$2" arch="$3" f fver farch
  for f in /var/cache/apt/archives/"${pkg}"_*.deb; do
    [ -e "${f}" ] || continue
    fver=$(dpkg-deb -f "${f}" Version 2>/dev/null) || continue
    farch=$(dpkg-deb -f "${f}" Architecture 2>/dev/null) || continue
    if [ "${fver}" = "${ver}" ] && { [ "${farch}" = "${arch}" ] || [ "${farch}" = "all" ]; }; then
      printf '%s' "${f}"
      return 0
    fi
  done
  return 1
}

# Rebuilds a .deb directly from an already-installed package's on-disk files
# via dpkg-repack — for the common case where it's installed but was never
# cached (base-image packages, or anything after apt-get clean). Needs
# dpkg-repack already present; never auto-installed.
try_dpkg_repack() {
  local pkg="$1" dest="$2" tmp file rc=1
  command -v dpkg-repack &>/dev/null || return 1
  tmp=$(mktemp -d)
  if command -v fakeroot &>/dev/null; then
    (cd "${tmp}" && fakeroot dpkg-repack "${pkg}") &>/dev/null
  else
    (cd "${tmp}" && dpkg-repack "${pkg}") &>/dev/null
  fi
  file=$(find "${tmp}" -maxdepth 1 -name '*.deb' 2>/dev/null | head -1)
  if [ -n "${file}" ] && cp "${file}" "${dest}/" 2>/dev/null; then
    rc=0
  fi
  rm -rf "${tmp}"
  return "${rc}"
}

# Fetches one package's .deb into $2, preferring local reuse over the network:
# 1) matching .deb still in APT's cache, 2) rebuilt from the installed files
# via dpkg-repack, 3) apt-get download. Prints its own status line. Returns 1
# on failure (caller tracks retries).
fetch_one_apt() {
  local pkg="$1" dest="$2" ver arch cached
  printf '  %-45s' "${pkg}"
  if dpkg -s "${pkg}" &>/dev/null; then
    ver=$(dpkg-query -W -f='${Version}' "${pkg}" 2>/dev/null)
    arch=$(dpkg-query -W -f='${Architecture}' "${pkg}" 2>/dev/null)
    if cached=$(find_cached_deb "${pkg}" "${ver}" "${arch}") && cp "${cached}" "${dest}/" 2>/dev/null; then
      echo -e "${GREEN}local (installed, no download)${NC}"
      return 0
    fi
    if try_dpkg_repack "${pkg}" "${dest}"; then
      echo -e "${GREEN}local (repacked from installed, no download)${NC}"
      return 0
    fi
  fi
  if (cd "${dest}" && apt-get download "${pkg}") &>/dev/null; then
    echo -e "${GREEN}downloaded${NC}"
    return 0
  fi
  echo -e "${RED}failed${NC}"
  return 1
}

pack_apt() {
  if [ "${HAVE_APT}" != "1" ]; then
    echo -e "${RED}apt-get/apt-cache not found — APT packing needs a Debian/Ubuntu system.${NC}"
    return 0
  fi
  if ! command -v dpkg-repack &>/dev/null; then
    echo -e "${YELLOW}Tip: 'sudo apt-get install dpkg-repack fakeroot' lets already-installed${NC}"
    echo -e "${YELLOW}packages be reused straight from disk when they aren't in APT's cache${NC}"
    echo -e "${YELLOW}(e.g. base-image packages) — without it, those still get re-downloaded.${NC}"
  fi
  echo ""
  printf '%s' "${YELLOW}Package names to bundle (space-separated): ${NC}"
  local input
  read -r input < /dev/tty
  [ -z "${input}" ] && return 0

  echo ""
  echo -e "${BOLD}Resolving full dependency trees (this can take a moment)...${NC}"
  local pkg all=() unresolved=()
  for pkg in ${input}; do
    local deps
    deps=$(resolve_apt_deps "${pkg}")
    if [ -z "${deps}" ]; then
      unresolved+=("${pkg}")
      continue
    fi
    while IFS= read -r dep; do
      all+=("${dep}")
    done <<<"${deps}"
  done
  if [ ${#unresolved[@]} -gt 0 ]; then
    echo -e "${RED}Could not resolve: ${unresolved[*]}${NC}"
    echo -e "${RED}Check the names, or refresh the package lists first (sudo apt-get update).${NC}"
  fi
  [ ${#all[@]} -eq 0 ] && return 0

  local uniq=()
  while IFS= read -r pkg; do
    uniq+=("${pkg}")
  done < <(printf '%s\n' "${all[@]}" | sort -u)

  echo -e "Requested packages plus their entire dependency trees: ${BOLD}${#uniq[@]} package(s)${NC}."
  echo "The full tree (including things already installed here) is bundled on purpose,"
  echo "so the target machine needs nothing pre-installed."
  confirm "Download ${#uniq[@]} .deb file(s) now?" || { echo "Skipped."; return 0; }

  local staging bundle
  staging=$(mktemp -d)
  bundle="${staging}/pkg-pack"
  mkdir -p "${bundle}/apt"

  local ok=0 failed=()
  for pkg in "${uniq[@]}"; do
    fetch_one_apt "${pkg}" "${bundle}/apt" || failed+=("${pkg}")
  done

  while [ ${#failed[@]} -gt 0 ]; do
    echo -e "${YELLOW}${#failed[@]} package(s) failed: ${failed[*]}${NC}"
    echo -e "${YELLOW}Stale package lists are the usual cause (404 on a superseded version) —${NC}"
    echo -e "${YELLOW}'sudo apt-get update' in another terminal fixes that, then retry here.${NC}"
    confirm "Retry these ${#failed[@]} package(s)?" || break
    local retry=("${failed[@]}")
    failed=()
    for pkg in "${retry[@]}"; do
      fetch_one_apt "${pkg}" "${bundle}/apt" || failed+=("${pkg}")
    done
  done

  ok=$(find "${bundle}/apt" -name '*.deb' | wc -l)
  if [ "${ok}" -eq 0 ]; then
    echo -e "${RED}Nothing was downloaded — bundle not created.${NC}"
    rm -rf "${staging}"
    return 0
  fi
  if [ ${#failed[@]} -gt 0 ]; then
    echo -e "${YELLOW}Still missing: ${failed[*]}${NC}"
    echo -e "${YELLOW}The bundle may not install cleanly on a bare target without these.${NC}"
    confirm "Create the bundle anyway, without them?" || { rm -rf "${staging}"; echo "Skipped."; return 0; }
  fi

  {
    echo "created=${TIMESTAMP}"
    echo "type=apt"
    echo "requested=${input}"
    echo "distro=$(os_id)"
    echo "arch=$(dpkg --print-architecture 2>/dev/null || echo unknown)"
    echo "deb_count=${ok}"
  } > "${bundle}/manifest"

  local out="${OUT_DIR}/pkg-pack-apt-${TIMESTAMP}.tar.gz"
  tar czf "${out}" -C "${staging}" pkg-pack
  rm -rf "${staging}"
  echo ""
  echo -e "${GREEN}>>> Bundle written to ${out} ($(du -h "${out}" | cut -f1)) — ${ok} .deb file(s).${NC}"
  echo "Move it to the offline machine and run this script there (Unpack a bundle)."
}

# Uses the image already on this machine if present, otherwise pulls it.
fetch_one_docker_img() {
  local img="$1"
  if ${DOCKER_CMD} image inspect "${img}" &>/dev/null; then
    echo -e "  ${img}: ${GREEN}already local${NC}"
    return 0
  fi
  echo -e "  ${img}: pulling..."
  if ${DOCKER_CMD} pull "${img}"; then
    return 0
  fi
  echo -e "  ${img}: ${RED}pull failed${NC}"
  return 1
}

pack_docker() {
  if [ -z "${DOCKER_CMD}" ]; then
    echo -e "${RED}docker not found — Docker packing needs Docker installed.${NC}"
    return 0
  fi
  echo ""
  printf '%s' "${YELLOW}Image names to bundle (space-separated, e.g. nginx:1.27 redis:7): ${NC}"
  local input
  read -r input < /dev/tty
  [ -z "${input}" ] && return 0

  local img ok=() failed=()
  for img in ${input}; do
    if fetch_one_docker_img "${img}"; then ok+=("${img}"); else failed+=("${img}"); fi
  done

  while [ ${#failed[@]} -gt 0 ]; do
    echo -e "${YELLOW}${#failed[@]} image(s) failed to pull: ${failed[*]}${NC}"
    confirm "Retry pulling these ${#failed[@]} image(s)?" || break
    local retry=("${failed[@]}")
    failed=()
    for img in "${retry[@]}"; do
      if fetch_one_docker_img "${img}"; then ok+=("${img}"); else failed+=("${img}"); fi
    done
  done

  if [ ${#ok[@]} -eq 0 ]; then
    echo -e "${RED}No image available locally — bundle not created.${NC}"
    return 0
  fi
  if [ ${#failed[@]} -gt 0 ]; then
    echo -e "${YELLOW}Still missing: ${failed[*]}${NC}"
    confirm "Continue with ${#ok[@]} image(s), without them?" || { echo "Skipped."; return 0; }
  fi

  local staging bundle
  staging=$(mktemp -d)
  bundle="${staging}/pkg-pack"
  mkdir -p "${bundle}/docker"

  echo -e "${BOLD}Saving ${#ok[@]} image(s) (this can take a while)...${NC}"
  if ! ${DOCKER_CMD} save "${ok[@]}" -o "${bundle}/docker/images.tar"; then
    echo -e "${RED}docker save failed — bundle not created.${NC}"
    rm -rf "${staging}"
    return 0
  fi

  {
    echo "created=${TIMESTAMP}"
    echo "type=docker"
    echo "images=${ok[*]}"
    echo "distro=$(os_id)"
    echo "arch=$(uname -m)"
  } > "${bundle}/manifest"

  local out="${OUT_DIR}/pkg-pack-docker-${TIMESTAMP}.tar.gz"
  tar czf "${out}" -C "${staging}" pkg-pack
  rm -rf "${staging}"
  echo ""
  echo -e "${GREEN}>>> Bundle written to ${out} ($(du -h "${out}" | cut -f1)) — images: ${ok[*]}${NC}"
  echo "Move it to the offline machine and run this script there (Unpack a bundle)."
}

# ---------------------------------------------------------------------------
# Docker Engine packages target: containerd.io + docker-ce{,-cli} + the buildx
# and compose plugins, straight from download.docker.com. Unlike the APT
# target this doesn't go through the local package manager at all, so you can
# pack for a distro/release/arch that isn't this machine's — which is the
# point when the offline box runs something different.
# ---------------------------------------------------------------------------

# Codename -> release number, only so the picker can show "noble (24.04)".
# An unknown codename still works, it just displays without the number.
declare -A DE_UBUNTU_VERSIONS=(
  [stonking]="26.10" [resolute]="26.04" [questing]="25.10" [plucky]="25.04"
  [oracular]="24.10" [noble]="24.04" [mantic]="23.10" [lunar]="23.04"
  [kinetic]="22.10" [jammy]="22.04" [impish]="21.10" [hirsute]="21.04"
  [groovy]="20.10" [focal]="20.04" [eoan]="19.10" [disco]="19.04"
  [cosmic]="18.10" [bionic]="18.04" [artful]="17.10" [zesty]="17.04"
  [xenial]="16.04" [trusty]="14.04"
)
declare -A DE_DEBIAN_VERSIONS=(
  [forky]="14" [trixie]="13" [bookworm]="12" [bullseye]="11"
  [buster]="10" [stretch]="9" [jessie]="8" [wheezy]="7"
)

DE_DISTRO=""; DE_PKGTYPE=""; DE_CODENAME=""; DE_MAJOR=""; DE_ARCH=""; DE_LABEL=""

de_raw_version() {
  case "$1" in
    ubuntu) printf '%s' "${DE_UBUNTU_VERSIONS[$2]:-}" ;;
    debian) printf '%s' "${DE_DEBIAN_VERSIONS[$2]:-}" ;;
  esac
}

de_version_label() {
  local v
  v=$(de_raw_version "$1" "$2")
  if [ -n "${v}" ]; then printf '%s (%s)' "$2" "${v}"; else printf '%s' "$2"; fi
}

# Directory listings on download.docker.com, parsed out of the index HTML.
de_fetch_codenames() {
  curl -fsSL -m 30 "https://download.docker.com/linux/$1/dists/" 2>/dev/null \
    | grep -oE 'href="[^"]+/"' | sed -E 's/href="//; s#/"$##' \
    | grep -vE '^(\.\.|stable|edge|test|nightly)$' || true
}

de_fetch_versions() {
  curl -fsSL -m 30 "https://download.docker.com/linux/$1/" 2>/dev/null \
    | grep -oE 'href="[^"]+/"' | sed -E 's/href="//; s#/"$##' \
    | grep -E '^[0-9]+$' | sort -Vr || true
}

de_print_columns() {
  local items=("$@") item max=0 width line="" padded i=0
  for item in "${items[@]}"; do [ "${#item}" -gt "${max}" ] && max=${#item}; done
  width=$((max + 2))
  for item in "${items[@]}"; do
    printf -v padded "%-${width}s" "${item}"
    line+="${padded}"
    i=$((i + 1))
    if [ $((i % 4)) -eq 0 ]; then echo "  ${line}"; line=""; fi
  done
  [ -n "${line}" ] && echo "  ${line}"
  return 0
}

# Prompts on stderr, echoes the chosen value on stdout. Entries are
# "value|display" so the display can carry the release number.
de_select() {
  local label="$1"; shift
  local entries=("$@") values=() displays=() entry input i
  for entry in "${entries[@]}"; do
    values+=("${entry%%|*}")
    displays+=("${entry#*|}")
  done
  {
    echo ""
    echo -e "${CYAN}--- Available ${label}s (from download.docker.com) ---${NC}"
    de_print_columns "${displays[@]}"
    echo -e "${YELLOW}Type the ${label} exactly as shown (without the part in parentheses),${NC}"
    echo -e "${YELLOW}or leave it empty to go back.${NC}"
  } >&2
  while true; do
    printf '%s' "${YELLOW}${label}: ${NC}" >&2
    read -r input < /dev/tty
    [ -z "${input}" ] && return 1
    for i in "${!values[@]}"; do
      if [ "${values[$i]}" = "${input}" ]; then
        printf '%s\n' "${input}"
        return 0
      fi
    done
    echo -e "${RED}Not in the list. Try again, or press Enter to go back.${NC}" >&2
  done
}

de_autodetect() {
  local id="" like=""
  [ -r /etc/os-release ] || { echo -e "${RED}No /etc/os-release — use manual mode.${NC}"; return 1; }
  id=$(. /etc/os-release && echo "${ID:-}")
  like=$(. /etc/os-release && echo "${ID_LIKE:-}")
  case "${id}" in
    ubuntu|linuxmint|pop|elementary|zorin) DE_PKGTYPE=deb; DE_DISTRO=ubuntu ;;
    debian|raspbian|kali)                  DE_PKGTYPE=deb; DE_DISTRO=debian ;;
    centos|rhel|rocky|almalinux)           DE_PKGTYPE=rpm; DE_DISTRO=centos ;;
    fedora)                                DE_PKGTYPE=rpm; DE_DISTRO=fedora ;;
    *)
      case "${like}" in
        *ubuntu*)              DE_PKGTYPE=deb; DE_DISTRO=ubuntu ;;
        *debian*)              DE_PKGTYPE=deb; DE_DISTRO=debian ;;
        *rhel*|*centos*|*fedora*) DE_PKGTYPE=rpm; DE_DISTRO=centos ;;
        *)
          echo -e "${RED}Unrecognized distro '${id}' — use manual mode.${NC}"
          return 1 ;;
      esac ;;
  esac
  if [ "${DE_PKGTYPE}" = "deb" ]; then
    DE_CODENAME=$(. /etc/os-release && echo "${VERSION_CODENAME:-}")
    [ -n "${DE_CODENAME}" ] || DE_CODENAME=$(lsb_release -cs 2>/dev/null || true)
    [ -n "${DE_CODENAME}" ] || { echo -e "${RED}Could not detect the codename — use manual mode.${NC}"; return 1; }
    DE_ARCH=$(dpkg --print-architecture 2>/dev/null || echo amd64)
    DE_LABEL="${DE_CODENAME}"
  else
    DE_MAJOR=$(. /etc/os-release && echo "${VERSION_ID:-}"); DE_MAJOR="${DE_MAJOR%%.*}"
    [ -n "${DE_MAJOR}" ] || { echo -e "${RED}Could not detect the release — use manual mode.${NC}"; return 1; }
    DE_ARCH=$(uname -m)
    DE_LABEL="${DE_MAJOR}"
  fi
  echo -e "${GREEN}Detected: ${DE_DISTRO} ${DE_LABEL} (${DE_ARCH})${NC}"
  return 0
}

de_manual() {
  local choice list=() entries=() cn v raw
  echo ""
  echo -e "${BOLD}Target OS family:${NC}"
  echo "  1) Ubuntu"
  echo "  2) Debian"
  echo "  3) CentOS / RHEL / Rocky / AlmaLinux"
  echo "  4) Fedora"
  printf '%s' "${YELLOW}Your choice [1-4]: ${NC}"
  read -r choice < /dev/tty
  case "${choice}" in
    1) DE_PKGTYPE=deb; DE_DISTRO=ubuntu ;;
    2) DE_PKGTYPE=deb; DE_DISTRO=debian ;;
    3) DE_PKGTYPE=rpm; DE_DISTRO=centos ;;
    4) DE_PKGTYPE=rpm; DE_DISTRO=fedora ;;
    *) echo -e "${RED}Invalid choice.${NC}"; return 1 ;;
  esac

  if [ "${DE_PKGTYPE}" = "deb" ]; then
    echo "Fetching available codenames for ${DE_DISTRO}..."
    while IFS= read -r cn; do [ -n "${cn}" ] && list+=("${cn}"); done < <(de_fetch_codenames "${DE_DISTRO}")
    if [ ${#list[@]} -eq 0 ]; then
      echo -e "${RED}Could not reach download.docker.com (try 't' to check, or enable a proxy).${NC}"
      return 1
    fi
    # Newest first, by the release number where we know it.
    while IFS= read -r cn; do
      entries+=("${cn}|$(de_version_label "${DE_DISTRO}" "${cn}")")
    done < <(
      for cn in "${list[@]}"; do
        printf '%s\t%s\n' "$(de_raw_version "${DE_DISTRO}" "${cn}")0" "${cn}"
      done | sort -k1,1 -Vr | cut -f2
    )
    DE_CODENAME=$(de_select "codename" "${entries[@]}") || return 1
    raw=$(de_raw_version "${DE_DISTRO}" "${DE_CODENAME}")
    DE_LABEL="${DE_CODENAME}${raw:+-${raw}}"
    echo ""
    echo -e "${BOLD}Architecture:${NC}  1) amd64   2) arm64   3) armhf"
    printf '%s' "${YELLOW}Your choice [1-3]: ${NC}"
    read -r choice < /dev/tty
    case "${choice}" in
      1) DE_ARCH=amd64 ;; 2) DE_ARCH=arm64 ;; 3) DE_ARCH=armhf ;;
      *) echo -e "${RED}Invalid choice.${NC}"; return 1 ;;
    esac
  else
    echo "Fetching available versions for ${DE_DISTRO}..."
    while IFS= read -r v; do [ -n "${v}" ] && entries+=("${v}|${v}"); done < <(de_fetch_versions "${DE_DISTRO}")
    if [ ${#entries[@]} -eq 0 ]; then
      echo -e "${RED}Could not reach download.docker.com (try 't' to check, or enable a proxy).${NC}"
      return 1
    fi
    DE_MAJOR=$(de_select "version" "${entries[@]}") || return 1
    DE_LABEL="${DE_MAJOR}"
    echo ""
    echo -e "${BOLD}Architecture:${NC}  1) x86_64   2) aarch64"
    printf '%s' "${YELLOW}Your choice [1-2]: ${NC}"
    read -r choice < /dev/tty
    case "${choice}" in
      1) DE_ARCH=x86_64 ;; 2) DE_ARCH=aarch64 ;;
      *) echo -e "${RED}Invalid choice.${NC}"; return 1 ;;
    esac
  fi
  return 0
}

# Newest build of each of the five packages, parsed from the pool index.
de_pick_newest() {
  printf '%s' "$1" | grep -oE "$2" | sort -V | tail -1 || true
}

pack_docker_engine() {
  local choice base index files=() f name url ok=0 failed=()
  DE_DISTRO=""; DE_PKGTYPE=""; DE_CODENAME=""; DE_MAJOR=""; DE_ARCH=""; DE_LABEL=""

  echo ""
  echo "Which target should the packages be for?"
  echo "  1) This machine (auto-detect)   [default]"
  echo "  2) Choose OS, release and architecture manually"
  printf '%s' "${YELLOW}Your choice [1-2, default 1]: ${NC}"
  read -r choice < /dev/tty
  case "${choice:-1}" in
    1) de_autodetect || return 0 ;;
    2) de_manual || return 0 ;;
    *) echo -e "${RED}Invalid choice.${NC}"; return 0 ;;
  esac

  if [ "${DE_PKGTYPE}" = "deb" ]; then
    base="https://download.docker.com/linux/${DE_DISTRO}/dists/${DE_CODENAME}/pool/stable/${DE_ARCH}"
  else
    base="https://download.docker.com/linux/${DE_DISTRO}/${DE_MAJOR}/${DE_ARCH}/stable/Packages"
  fi

  echo ""
  echo -e "${BOLD}Fetching the package index...${NC}"
  index=$(curl -fsSL -m 60 "${base}/" 2>/dev/null) || index=""
  if [ -z "${index}" ]; then
    echo -e "${RED}Could not read ${base}/${NC}"
    echo -e "${RED}That combination may not exist on download.docker.com (wrong codename or arch),${NC}"
    echo -e "${RED}or the host is unreachable — 't' checks that.${NC}"
    return 0
  fi

  if [ "${DE_PKGTYPE}" = "deb" ]; then
    files=(
      "$(de_pick_newest "${index}" 'containerd\.io_[^"]*\.deb')"
      "$(de_pick_newest "${index}" 'docker-ce-cli_[^"]*\.deb')"
      "$(de_pick_newest "${index}" 'docker-ce_[^"]*\.deb')"
      "$(de_pick_newest "${index}" 'docker-buildx-plugin_[^"]*\.deb')"
      "$(de_pick_newest "${index}" 'docker-compose-plugin_[^"]*\.deb')"
    )
  else
    files=(
      "$(de_pick_newest "${index}" 'containerd\.io-[^"]*\.rpm')"
      "$(de_pick_newest "${index}" 'docker-ce-cli-[^"]*\.rpm')"
      "$(de_pick_newest "${index}" 'docker-ce-[0-9][^"]*\.rpm')"
      "$(de_pick_newest "${index}" 'docker-buildx-plugin-[^"]*\.rpm')"
      "$(de_pick_newest "${index}" 'docker-compose-plugin-[^"]*\.rpm')"
    )
  fi
  for f in "${files[@]}"; do
    if [ -z "${f}" ]; then
      echo -e "${RED}The index is missing one of the five required packages — not packing a${NC}"
      echo -e "${RED}bundle that would fail to install. Found: ${files[*]}${NC}"
      return 0
    fi
  done

  echo -e "Target: ${BOLD}${DE_DISTRO} ${DE_LABEL} ${DE_ARCH}${NC} (${DE_PKGTYPE})"
  local pretty
  for f in "${files[@]}"; do pretty+="  ${f}"$'\n'; done
  printf '%s' "${pretty}"
  confirm "Download these 5 package(s) now?" || { echo "Skipped."; return 0; }

  local staging bundle
  staging=$(mktemp -d)
  bundle="${staging}/pkg-pack"
  mkdir -p "${bundle}/docker-engine"

  for name in "${files[@]}"; do
    printf '  %-64s ' "${name}"
    if curl -fL -m 600 --retry 2 --retry-delay 2 -s "${base}/${name}" -o "${bundle}/docker-engine/${name}"; then
      echo -e "${GREEN}ok${NC}"
      ok=$((ok + 1))
    else
      echo -e "${RED}failed${NC}"
      rm -f "${bundle}/docker-engine/${name}"
      failed+=("${name}")
    fi
  done

  while [ ${#failed[@]} -gt 0 ]; do
    echo -e "${YELLOW}${#failed[@]} package(s) failed to download: ${failed[*]}${NC}"
    confirm "Retry these ${#failed[@]}?" || break
    local retry=("${failed[@]}")
    failed=()
    for name in "${retry[@]}"; do
      printf '  %-64s ' "${name}"
      if curl -fL -m 600 --retry 2 --retry-delay 2 -s "${base}/${name}" -o "${bundle}/docker-engine/${name}"; then
        echo -e "${GREEN}ok${NC}"
        ok=$((ok + 1))
      else
        echo -e "${RED}failed${NC}"
        rm -f "${bundle}/docker-engine/${name}"
        failed+=("${name}")
      fi
    done
  done

  if [ ${#failed[@]} -gt 0 ]; then
    echo -e "${YELLOW}Docker needs all five packages; a partial bundle won't install.${NC}"
    rm -rf "${staging}"
    echo "Skipped."
    return 0
  fi

  {
    echo "created=${TIMESTAMP}"
    echo "type=docker-engine"
    echo "distro=${DE_DISTRO} ${DE_LABEL}"
    echo "pkgtype=${DE_PKGTYPE}"
    echo "arch=${DE_ARCH}"
    echo "pkg_count=${ok}"
  } > "${bundle}/manifest"

  local out="${OUT_DIR}/pkg-pack-docker-engine-${DE_DISTRO}-${DE_LABEL}-${DE_ARCH}-${TIMESTAMP}.tar.gz"
  tar czf "${out}" -C "${staging}" pkg-pack
  rm -rf "${staging}"
  echo ""
  echo -e "${GREEN}>>> Bundle written to ${out} ($(du -h "${out}" | cut -f1)) — ${ok} package(s).${NC}"
  echo "Move it to the offline machine and run this script there (Unpack a bundle)."
}

read_bundle_path() {
  local path
  printf '%s' "${YELLOW}Path to the bundle (.tar.gz): ${NC}" >&2
  read -r path < /dev/tty
  path="${path/#\~/${HOME}}"
  if [ -z "${path}" ] || [ ! -f "${path}" ]; then
    echo -e "${RED}File not found.${NC}" >&2
    return 1
  fi
  echo "${path}"
}

show_manifest() {
  local mf="$1"
  echo ""
  echo -e "${CYAN}─── Bundle Manifest ─────────────────────────────────${NC}"
  sed 's/^/  /' "${mf}"
  echo -e "${CYAN}─────────────────────────────────────────────────────${NC}"
}

inspect_bundle() {
  local path tmp
  path=$(read_bundle_path) || return 0
  tmp=$(mktemp -d)
  if ! tar xzf "${path}" -C "${tmp}" pkg-pack/manifest 2>/dev/null; then
    echo -e "${RED}Not a pkg-pack bundle (no manifest inside).${NC}"
    rm -rf "${tmp}"
    return 0
  fi
  show_manifest "${tmp}/pkg-pack/manifest"
  rm -rf "${tmp}"
}

unpack_bundle() {
  local path tmp mf btype
  path=$(read_bundle_path) || return 0
  tmp=$(mktemp -d)
  echo -e "${BOLD}Extracting...${NC}"
  if ! tar xzf "${path}" -C "${tmp}" || [ ! -f "${tmp}/pkg-pack/manifest" ]; then
    echo -e "${RED}Not a pkg-pack bundle (no manifest inside).${NC}"
    rm -rf "${tmp}"
    return 0
  fi
  mf="${tmp}/pkg-pack/manifest"
  show_manifest "${mf}"
  btype=$(mget "${mf}" type)

  case "${btype}" in
    apt)
      # dpkg alone is enough to install: the bundle carries every .deb, so
      # nothing here needs apt-get/apt-cache (those are only for packing).
      if ! command -v dpkg &>/dev/null; then
        echo -e "${RED}This is an APT bundle but this machine has no dpkg.${NC}"
        rm -rf "${tmp}"
        return 0
      fi
      local src_distro src_arch cur_distro cur_arch
      src_distro=$(mget "${mf}" distro)
      src_arch=$(mget "${mf}" arch)
      cur_distro=$(os_id)
      cur_arch=$(dpkg --print-architecture 2>/dev/null || echo unknown)
      if [ "${src_distro}" != "${cur_distro}" ] || [ "${src_arch}" != "${cur_arch}" ]; then
        echo -e "${YELLOW}Source:  ${src_distro} / ${src_arch}${NC}"
        echo -e "${YELLOW}Target:  ${cur_distro} / ${cur_arch}${NC}"
        echo -e "${YELLOW}Distro/release/arch mismatch — installation may fail or break packages.${NC}"
        confirm "Install anyway?" || { rm -rf "${tmp}"; echo "Skipped."; return 0; }
      fi
      local count
      count=$(find "${tmp}/pkg-pack/apt" -name '*.deb' 2>/dev/null | wc -l)
      if [ "${count}" -eq 0 ]; then
        echo -e "${RED}No .deb files inside the bundle.${NC}"
        rm -rf "${tmp}"
        return 0
      fi
      confirm "Install ${count} .deb file(s) with sudo dpkg -i?" || { rm -rf "${tmp}"; echo "Skipped."; return 0; }
      if sudo dpkg -i "${tmp}"/pkg-pack/apt/*.deb; then
        echo -e "${GREEN}>>> APT bundle installed.${NC}"
      else
        echo -e "${YELLOW}dpkg reported errors. Re-running it once often resolves ordering issues:${NC}"
        echo "  sudo dpkg -i ${tmp}/pkg-pack/apt/*.deb"
        echo "Temp files kept at ${tmp} for that reason — remove it manually when done."
        return 0
      fi
      ;;
    docker-engine)
      local de_type de_arch de_distro count
      de_type=$(mget "${mf}" pkgtype)
      de_arch=$(mget "${mf}" arch)
      de_distro=$(mget "${mf}" distro)
      count=$(find "${tmp}/pkg-pack/docker-engine" -name '*.deb' -o -name '*.rpm' 2>/dev/null | wc -l)
      if [ "${count}" -eq 0 ]; then
        echo -e "${RED}No packages inside the bundle.${NC}"
        rm -rf "${tmp}"
        return 0
      fi
      echo -e "${YELLOW}These packages were built for ${de_distro} / ${de_arch}. Installing them on a${NC}"
      echo -e "${YELLOW}different release or architecture will fail — check the manifest above.${NC}"
      if [ "${de_type}" = "deb" ]; then
        if ! command -v dpkg &>/dev/null; then
          echo -e "${RED}This is a .deb bundle but this machine has no dpkg.${NC}"
          rm -rf "${tmp}"
          return 0
        fi
        confirm "Install ${count} .deb file(s) with sudo dpkg -i?" || { rm -rf "${tmp}"; echo "Skipped."; return 0; }
        if sudo dpkg -i "${tmp}"/pkg-pack/docker-engine/*.deb; then
          echo -e "${GREEN}>>> Docker Engine installed. Try: sudo docker run hello-world${NC}"
        else
          echo -e "${YELLOW}dpkg reported errors. Re-running it once often resolves ordering issues:${NC}"
          echo "  sudo dpkg -i ${tmp}/pkg-pack/docker-engine/*.deb"
          echo "Temp files kept at ${tmp} for that reason — remove it manually when done."
          return 0
        fi
      else
        # dnf/yum resolve install order themselves; rpm is the last resort.
        local rpm_cmd=""
        for c in dnf yum; do command -v "${c}" &>/dev/null && { rpm_cmd="${c}"; break; }; done
        if [ -z "${rpm_cmd}" ] && command -v rpm &>/dev/null; then rpm_cmd="rpm"; fi
        if [ -z "${rpm_cmd}" ]; then
          echo -e "${RED}This is an .rpm bundle but this machine has no dnf/yum/rpm.${NC}"
          rm -rf "${tmp}"
          return 0
        fi
        confirm "Install ${count} .rpm file(s) with sudo ${rpm_cmd}?" || { rm -rf "${tmp}"; echo "Skipped."; return 0; }
        local rc=0
        if [ "${rpm_cmd}" = "rpm" ]; then
          sudo rpm -Uvh "${tmp}"/pkg-pack/docker-engine/*.rpm || rc=$?
        else
          sudo "${rpm_cmd}" install -y --disablerepo='*' "${tmp}"/pkg-pack/docker-engine/*.rpm || rc=$?
        fi
        if [ "${rc}" -eq 0 ]; then
          echo -e "${GREEN}>>> Docker Engine installed. Try: sudo docker run hello-world${NC}"
        else
          echo -e "${YELLOW}Install reported errors — temp files kept at ${tmp} so you can retry:${NC}"
          echo "  sudo ${rpm_cmd} install ${tmp}/pkg-pack/docker-engine/*.rpm"
          return 0
        fi
      fi
      ;;
    docker)
      if [ -z "${DOCKER_CMD}" ]; then
        echo -e "${RED}This is a Docker bundle but docker is not installed here.${NC}"
        rm -rf "${tmp}"
        return 0
      fi
      if [ ! -f "${tmp}/pkg-pack/docker/images.tar" ]; then
        echo -e "${RED}No images.tar inside the bundle.${NC}"
        rm -rf "${tmp}"
        return 0
      fi
      local src_arch cur_arch
      src_arch=$(mget "${mf}" arch)
      cur_arch=$(uname -m)
      if [ -n "${src_arch}" ] && [ "${src_arch}" != "unknown" ] && [ "${src_arch}" != "${cur_arch}" ]; then
        echo -e "${YELLOW}Images were saved on ${src_arch}, this machine is ${cur_arch} — containers may not run.${NC}"
        confirm "Load anyway?" || { rm -rf "${tmp}"; echo "Skipped."; return 0; }
      fi
      confirm "Load the images into Docker now?" || { rm -rf "${tmp}"; echo "Skipped."; return 0; }
      if ${DOCKER_CMD} load -i "${tmp}/pkg-pack/docker/images.tar"; then
        echo -e "${GREEN}>>> Docker images loaded.${NC}"
      else
        echo -e "${RED}docker load failed.${NC}"
      fi
      ;;
    *)
      echo -e "${RED}Unknown bundle type '${btype}'.${NC}"
      ;;
  esac
  rm -rf "${tmp}"
}

# Unique scheme://host base URLs of the APT mirrors this machine is configured
# with, from both classic sources.list(.d/*.list) and deb822 (*.sources) formats.
apt_mirror_bases() {
  {
    grep -hE '^[[:space:]]*deb(-src)?[[:space:]]' \
      /etc/apt/sources.list /etc/apt/sources.list.d/*.list 2>/dev/null \
      | grep -oE 'https?://[^ ]+'
    grep -hE '^[[:space:]]*URIs:' \
      /etc/apt/sources.list.d/*.sources 2>/dev/null \
      | grep -oE 'https?://[^ ]+'
  } | sed -E 's#(https?://[^/]+).*#\1#' | sort -u
}

probe() {
  local url="$1" res code t
  res=$(curl -sS -m 10 -o /dev/null -w '%{http_code} %{time_total}' "${url}" 2>/dev/null) || res=""
  code="${res%% *}"
  t="${res##* }"
  if [ -n "${code}" ] && [ "${code}" != "000" ]; then
    printf '  %b%-45s reachable%b   %ss  (HTTP %s)\n' "${GREEN}" "${url}" "${NC}" "${t}" "${code}"
  else
    printf '  %b%-45s unreachable%b\n' "${RED}" "${url}" "${NC}"
  fi
}

test_menu() {
  echo -e "${BOLD}Testing the sources the pack steps download from (proxy env vars honored, if set)...${NC}"
  echo -e "${CYAN}Docker registry (for 'Pack Docker images'):${NC}"
  probe "https://registry-1.docker.io/v2/"
  probe "https://auth.docker.io/"
  echo -e "${CYAN}Docker package repo (for 'Pack Docker Engine packages'):${NC}"
  probe "https://download.docker.com/linux/"
  echo -e "${CYAN}APT mirrors from your sources (for 'Pack APT packages'):${NC}"
  local m found=0
  while IFS= read -r m; do
    [ -n "${m}" ] || continue
    found=1
    probe "${m}"
  done < <(apt_mirror_bases)
  [ "${found}" = 0 ] && echo "  (no APT sources configured on this machine)"
}

while true; do
  echo ""
  echo -e "${BOLD}${CYAN}Pkg Pack${NC}"
  echo -e "${CYAN}========${NC}"
  echo "1) Pack APT packages           (connected machine)"
  echo "2) Pack Docker images          (connected machine)"
  echo "3) Pack Docker Engine packages (connected machine)"
  echo "4) Unpack a bundle             (offline machine)"
  echo "5) Inspect a bundle"
  echo "t) Test source reachability"
  echo "0) Exit"
  printf '%s' "${YELLOW}Your choice [0-5, t]: ${NC}"
  read -r MAIN_CHOICE < /dev/tty

  case "${MAIN_CHOICE}" in
    1) pack_apt || true ;;
    2) pack_docker || true ;;
    3) pack_docker_engine || true ;;
    4) unpack_bundle || true ;;
    5) inspect_bundle || true ;;
    t|T) test_menu || true ;;
    0) echo "Bye."; exit 0 ;;
    *) echo -e "${RED}Invalid choice.${NC}" ;;
  esac
done
