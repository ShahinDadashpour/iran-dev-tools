#!/usr/bin/env bash

# =============================================================================
# Pkg Pack — bundles packages on a connected machine and installs them on an
# offline one. Two targets for now: APT (full recursive dependency tree via
# apt-cache depends + apt-get download, so the bundle installs on a target
# with nothing pre-downloaded — already-installed packages are reused without
# touching the network, either from APT's own cache or, when that's empty,
# rebuilt straight from the installed files via dpkg-repack if available) and
# Docker (docker save / docker load). Each pack run produces one
# self-contained .tar.gz in your home directory with a manifest recording the
# source distro, release, and architecture; unpack compares them against the
# target and asks before installing on a mismatch. Failed APT downloads and
# Docker pulls can each be retried before the bundle is created; Docker
# images already present locally are reused instead of re-pulled. Packing
# is read-only. Unpacking
# uses sudo only for dpkg -i; docker commands fall back to sudo automatically
# when the daemon needs it.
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
  echo "1) Pack APT packages       (connected machine)"
  echo "2) Pack Docker images      (connected machine)"
  echo "3) Unpack a bundle         (offline machine)"
  echo "4) Inspect a bundle"
  echo "t) Test source reachability"
  echo "0) Exit"
  printf '%s' "${YELLOW}Your choice [0-4, t]: ${NC}"
  read -r MAIN_CHOICE < /dev/tty

  case "${MAIN_CHOICE}" in
    1) pack_apt || true ;;
    2) pack_docker || true ;;
    3) unpack_bundle || true ;;
    4) inspect_bundle || true ;;
    t|T) test_menu || true ;;
    0) echo "Bye."; exit 0 ;;
    *) echo -e "${RED}Invalid choice.${NC}" ;;
  esac
done
