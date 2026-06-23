#!/usr/bin/env bash

# =============================================================================
# Iran dev mirrors helper for npm, Composer, pip, Go, and NuGet (Linux/macOS).
# Configures each tool's own mirror setting via its native config command —
# no system files touched, no root required. Each tool has its own mirror
# list (see the *_MIRRORS arrays below); restore-to-official is always offered.
# Usage: bash iran-dev-mirrors.sh
#
# Adding a mirror: append one line "Name|URL|pip-trusted-host" to the relevant
# tool's array. The host column is only read for pip (leave empty otherwise).
# A mirror that only exists for one tool just goes in that one array.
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

PIP_CMD=""
if command -v pip3 &>/dev/null; then
  PIP_CMD="pip3"
elif command -v pip &>/dev/null; then
  PIP_CMD="pip"
fi

NPM_MIRRORS=(
  "Liara|https://package-mirror.liara.ir/repository/npm/|"
  "Runflare|https://mirror-npm.runflare.com|"
  "ParsPack|https://mirror.abrha.net/repository/npm/|"
  "PardisCo|https://mirrors.pardisco.co/npm|"
  "Chabokan|https://mirror2.chabokan.net/npm/|"
  "Kargadan|https://mirror.kargadan.ir/repository/npm-group/|"
  "ITO|https://archive.ito.gov.ir/npm/|"
)
COMPOSER_MIRRORS=(
  "Liara|https://package-mirror.liara.ir/repository/composer/|"
  "Runflare|https://mirror-composer.runflare.com/|"
  "ParsPack|https://mirror.abrha.net/repository/composer/|"
  "Chabokan|https://mirror2.chabokan.net/composer/|"
  "Kargadan|https://mirror.kargadan.ir/repository/composer-jamko/|"
  "ITO|https://archive.ito.gov.ir/composer|"
)
PIP_MIRRORS=(
  "Liara|https://package-mirror.liara.ir/repository/pypi/simple|"
  "Runflare|https://mirror-pypi.runflare.com/simple|mirror-pypi.runflare.com"
  "ParsPack|https://mirror.abrha.net/repository/pypi/simple|mirror.abrha.net"
  "PardisCo|https://mirrors.pardisco.co/pip/simple/|"
  "Chabokan|https://mirror2.chabokan.net/pypi/simple/|mirror2.chabokan.net"
  "Kargadan|https://mirror.kargadan.ir/repository/pypi-group/simple/|"
  "ITO|https://archive.ito.gov.ir/python|archive.ito.gov.ir"
)
GO_MIRRORS=(
  "Liara|https://package-mirror.liara.ir/repository/go/|"
  "Runflare|https://mirror-go.runflare.com|"
  "ParsPack|https://mirror.abrha.net/repository/go/,direct|"
  "PardisCo|https://mirrors.pardisco.co/go|"
  "Kargadan|https://mirror.kargadan.ir/repository/go-group/|"
  "ITO|https://archive.ito.gov.ir/mirror2/go|"
)
NUGET_MIRRORS=(
  "Liara|https://package-mirror.liara.ir/repository/nuget/index.json|"
  "Runflare|https://mirror-nuget.runflare.com/v3/index.json|"
  "ParsPack|https://mirror.abrha.net/repository/nuget/index.json|"
  "PardisCo|https://mirrors.pardisco.co/nugetv3/index.json|"
  "Chabokan|https://mirror2.chabokan.net/nuget/v3/index.json|"
  "Kargadan|https://mirror.kargadan.ir/repository/nuget-group/index.json|"
  "ITO|https://archive.ito.gov.ir/mirror2/nuget/index.json|"
)

NUGET_SRC="iran-dev-mirror"

set_npm() {
  local url="$1" name="$2"
  if ! npm config set registry "${url}" --global 2>/dev/null; then
    npm config set registry "${url}"
  fi
  echo -e "${GREEN}npm registry set to ${name} (${url}).${NC}"
}

restore_npm() {
  if ! npm config set registry "https://registry.npmjs.org/" --global 2>/dev/null; then
    npm config set registry "https://registry.npmjs.org/"
  fi
  echo -e "${GREEN}npm registry restored to official (https://registry.npmjs.org/).${NC}"
}

set_composer() {
  local url="$1" name="$2"
  composer config -g repos.packagist composer "${url}"
  echo -e "${GREEN}Composer mirror set to ${name} (${url}).${NC}"
}

restore_composer() {
  composer config -g --unset repos.packagist 2>/dev/null || true
  echo -e "${GREEN}Composer restored to official Packagist.${NC}"
}

set_pip() {
  local url="$1" name="$2" host="${3:-}"
  "${PIP_CMD}" config --user set global.index-url "${url}"
  if [ -n "${host}" ]; then
    "${PIP_CMD}" config --user set global.trusted-host "${host}"
  fi
  echo -e "${GREEN}pip index set to ${name} (${url}).${NC}"
}

restore_pip() {
  "${PIP_CMD}" config --user unset global.index-url 2>/dev/null || true
  "${PIP_CMD}" config --user unset global.trusted-host 2>/dev/null || true
  echo -e "${GREEN}pip restored to official PyPI.${NC}"
}

set_go() {
  local url="$1" name="$2"
  go env -w GOPROXY="${url}"
  go env -w GOSUMDB=off
  echo -e "${GREEN}Go proxy set to ${name} (${url}). GOSUMDB disabled.${NC}"
}

restore_go() {
  go env -w GOPROXY="https://proxy.golang.org,direct"
  go env -w GOSUMDB="sum.golang.org"
  echo -e "${GREEN}Go proxy restored to official, GOSUMDB re-enabled.${NC}"
}

set_nuget() {
  local url="$1" name="$2"
  dotnet nuget remove source "${NUGET_SRC}" &>/dev/null || true
  dotnet nuget add source "${url}" --name "${NUGET_SRC}" >/dev/null
  dotnet nuget disable source nuget.org &>/dev/null || true
  echo -e "${GREEN}NuGet source set to ${name} (${url}). nuget.org disabled.${NC}"
}

restore_nuget() {
  dotnet nuget remove source "${NUGET_SRC}" &>/dev/null || true
  dotnet nuget enable source nuget.org &>/dev/null || true
  echo -e "${GREEN}NuGet restored to official (nuget.org).${NC}"
}

test_one() {
  local name="$1" url="$2" out="$3"
  url="${url%%,*}"
  local res code t
  res=$(curl -sS --insecure -o /dev/null -m 8 -w '%{http_code} %{time_total}' "${url}" 2>/dev/null) || res=""
  code="${res%% *}"; t="${res##* }"
  printf -v t '%.2f' "${t}" 2>/dev/null || t="?"
  if [ -n "${code}" ] && [ "${code}" != "000" ]; then
    printf '  %b%-10s reachable%b   %ss  (HTTP %s)\n' "${GREEN}" "${name}" "${NC}" "${t}" "${code}" > "${out}"
  else
    printf '  %b%-10s unreachable%b\n' "${RED}" "${name}" "${NC}" > "${out}"
  fi
}

test_mirrors() {
  local label="$1"; shift
  local entries=("$@")
  if ! command -v curl &>/dev/null; then
    echo -e "${YELLOW}curl not found — cannot test reachability.${NC}"
    return
  fi
  echo ""
  echo -e "${BOLD}Testing ${label} reachability...${NC}"
  local tmpdir i name url host
  tmpdir=$(mktemp -d)
  for i in "${!entries[@]}"; do
    IFS='|' read -r name url host <<<"${entries[$i]}"
    test_one "${name}" "${url}" "${tmpdir}/${i}" &
  done
  wait
  for i in "${!entries[@]}"; do
    cat "${tmpdir}/${i}" 2>/dev/null
  done
  rm -rf "${tmpdir}"
}

mirror_menu() {
  local label="$1" setter="$2" restorer="$3"
  shift 3
  local entries=("$@")
  local n=${#entries[@]}
  local restore_n=$((n + 1))
  local i name url host disp choice
  while true; do
    echo ""
    echo -e "${BOLD}${label}:${NC}"
    for i in "${!entries[@]}"; do
      IFS='|' read -r name url host <<<"${entries[$i]}"
      disp="${url#*://}"; disp="${disp%%/*}"
      printf '%d) %-10s (%s)\n' "$((i + 1))" "${name}" "${disp}"
    done
    echo "${restore_n}) Restore to official"
    echo "t) Test reachability of all mirrors"
    echo "0) Back"
    printf '%s' "${YELLOW}Your choice [0-${restore_n}, t]: ${NC}"
    read -r choice < /dev/tty
    if [ "${choice}" = "0" ]; then
      return
    elif [ "${choice}" = "t" ] || [ "${choice}" = "T" ]; then
      test_mirrors "${label}" "${entries[@]}"
    elif [ "${choice}" = "${restore_n}" ]; then
      "${restorer}"; return
    elif [[ "${choice}" =~ ^[0-9]+$ ]] && [ "${choice}" -ge 1 ] && [ "${choice}" -le "${n}" ]; then
      IFS='|' read -r name url host <<<"${entries[$((choice - 1))]}"
      "${setter}" "${url}" "${name}" "${host}"
      return
    else
      echo "Invalid choice."
    fi
  done
}

npm_menu() {
  command -v npm &>/dev/null || { echo -e "${YELLOW}npm not found on this system.${NC}"; return; }
  mirror_menu "npm mirror" set_npm restore_npm "${NPM_MIRRORS[@]}"
}

composer_menu() {
  command -v composer &>/dev/null || { echo -e "${YELLOW}Composer not found on this system.${NC}"; return; }
  mirror_menu "Composer mirror" set_composer restore_composer "${COMPOSER_MIRRORS[@]}"
}

pip_menu() {
  [ -n "${PIP_CMD}" ] || { echo -e "${YELLOW}pip not found on this system.${NC}"; return; }
  mirror_menu "pip mirror" set_pip restore_pip "${PIP_MIRRORS[@]}"
}

go_menu() {
  command -v go &>/dev/null || { echo -e "${YELLOW}Go not found on this system.${NC}"; return; }
  mirror_menu "Go proxy" set_go restore_go "${GO_MIRRORS[@]}"
}

nuget_menu() {
  command -v dotnet &>/dev/null || { echo -e "${YELLOW}dotnet (NuGet) not found on this system.${NC}"; return; }
  mirror_menu "NuGet source" set_nuget restore_nuget "${NUGET_MIRRORS[@]}"
}

label_for() {
  local cur="$1" official="$2"; shift 2
  if [ -z "${cur}" ]; then
    [ -n "${official}" ] && echo "official (${official})" || echo "official"
    return
  fi
  local nc="${cur%/}" entry name murl host
  for entry in "$@"; do
    IFS='|' read -r name murl host <<<"${entry}"
    if [ "${murl%/}" = "${nc}" ]; then
      printf '%s (%s)\n' "${name}" "${cur}"
      return
    fi
  done
  if [ "${nc}" = "${official%/}" ]; then
    printf 'official (%s)\n' "${cur}"
  else
    printf 'custom (%s)\n' "${cur}"
  fi
}

show_status() {
  echo ""
  echo -e "${CYAN}─── Current Configuration ───────────────────────────${NC}"

  if command -v npm &>/dev/null; then
    echo "  npm:      $(label_for "$(npm config get registry 2>/dev/null)" "https://registry.npmjs.org" "${NPM_MIRRORS[@]}")"
  else
    echo "  npm:      not installed"
  fi

  if command -v composer &>/dev/null; then
    local composer_url
    composer_url=$(composer config -g --list 2>/dev/null | sed -n 's/^\[repositories\.[^]]*\.url\] //p' | head -1)
    echo "  Composer: $(label_for "${composer_url}" "https://repo.packagist.org" "${COMPOSER_MIRRORS[@]}")"
  else
    echo "  Composer: not installed"
  fi

  if [ -n "${PIP_CMD}" ]; then
    local pip_url
    pip_url=$("${PIP_CMD}" config get global.index-url 2>/dev/null || true)
    echo "  pip:      $(label_for "${pip_url}" "https://pypi.org/simple" "${PIP_MIRRORS[@]}")"
  else
    echo "  pip:      not installed"
  fi

  if command -v go &>/dev/null; then
    echo "  Go:       $(label_for "$(go env GOPROXY 2>/dev/null)" "https://proxy.golang.org,direct" "${GO_MIRRORS[@]}")"
  else
    echo "  Go:       not installed"
  fi

  if command -v dotnet &>/dev/null; then
    local nuget_url
    nuget_url=$(dotnet nuget list source 2>/dev/null | grep -A1 -i "${NUGET_SRC}" | grep -Eo 'https?://[^ ]+' | head -1 || true)
    echo "  NuGet:    $(label_for "${nuget_url}" "https://api.nuget.org/v3/index.json" "${NUGET_MIRRORS[@]}")"
  else
    echo "  NuGet:    not installed"
  fi

  echo -e "${CYAN}───────────────────────────────────────────────────────${NC}"
}

show_status

while true; do
  echo ""
  echo -e "${BOLD}${CYAN}Iran Dev Mirrors${NC}"
  echo -e "${CYAN}================${NC}"
  echo "1) npm"
  echo "2) Composer"
  echo "3) pip"
  echo "4) Go"
  echo "5) NuGet"
  echo "6) Show current status"
  echo "0) Exit"
  printf '%s' "${YELLOW}Your choice [0-6]: ${NC}"
  read -r MAIN_CHOICE < /dev/tty

  case "${MAIN_CHOICE}" in
    1) npm_menu ;;
    2) composer_menu ;;
    3) pip_menu ;;
    4) go_menu ;;
    5) nuget_menu ;;
    6) show_status ;;
    0) echo "Bye."; exit 0 ;;
    *) echo -e "${RED}Invalid choice.${NC}" ;;
  esac
done
