#!/usr/bin/env bash

# =============================================================================
# Proxy Switch — one place to turn a local proxy on/off for every dev tool.
# Detects the local proxy app (v2rayN, Nekoray, Clash, ...) by scanning common
# ports and verifying each with a real request, then applies or removes it
# for: shell environment (curl/wget/composer/gh/go/cargo/flutter), git, npm,
# pip, yarn (classic v1), VS Code (settings.json), Gradle (gradle.properties),
# Maven (settings.xml), any installed JetBrains IDE / Android Studio
# (proxy.settings.xml, auto-discovered), SSH (ProxyCommand for
# github.com/gitlab.com/etc, needs ncat or corkscrew), apt/dnf/yum (sudo,
# whichever is present), the Docker client, and the Docker daemon (sudo;
# restarting the daemon is confirmed separately). Everything is idempotent
# and reversible.
# Usage: bash proxy-switch.sh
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

command -v curl &>/dev/null || { echo -e "${RED}curl is required but not installed.${NC}"; exit 1; }

CONF_DIR="${HOME}/.config/proxy-switch"
CONF="${CONF_DIR}/config"
MARK_S="# >>> proxy-switch >>>"
MARK_E="# <<< proxy-switch <<<"
NOPROXY="localhost,127.0.0.1,::1,.ir"
DOCKER_DROPIN="/etc/systemd/system/docker.service.d/proxy-switch.conf"
PROBE_URL="https://api.github.com"
GRADLE_PROPS="${HOME}/.gradle/gradle.properties"
GRADLE_MARK_S="# >>> proxy-switch gradle >>>"
GRADLE_MARK_E="# <<< proxy-switch gradle <<<"
# android-fix manages the same file with its own markers — recognize and
# replace/remove its block too, so the two scripts stay in sync.
GRADLE_AF_MARK_S="# >>> android-fix proxy >>>"
GRADLE_AF_MARK_E="# <<< android-fix proxy <<<"
APT_CONF="/etc/apt/apt.conf.d/99proxy-switch"
MAVEN_SETTINGS="${HOME}/.m2/settings.xml"
SSH_CONFIG="${HOME}/.ssh/config"
SSH_MARK_S="# >>> proxy-switch ssh >>>"
SSH_MARK_E="# <<< proxy-switch ssh <<<"
SSH_HOSTS="github.com gitlab.com bitbucket.org codeberg.org ssh.dev"

PKG_MGR=""
if command -v apt-get &>/dev/null; then
  PKG_MGR="apt"
elif command -v dnf &>/dev/null; then
  PKG_MGR="dnf"
elif command -v yum &>/dev/null; then
  PKG_MGR="yum"
fi

if [ "$(uname)" = "Darwin" ]; then
  APP_CFG_BASE="${HOME}/Library/Application Support"
else
  APP_CFG_BASE="${HOME}/.config"
fi

VSCODE_SETTINGS=(
  "VS Code|${APP_CFG_BASE}/Code/User/settings.json"
  "VS Code Insiders|${APP_CFG_BASE}/Code - Insiders/User/settings.json"
  "VSCodium|${APP_CFG_BASE}/VSCodium/User/settings.json"
)

PROXY_URL=""
if [ -f "${CONF}" ]; then
  PROXY_URL=$(grep -E '^PROXY_URL=' "${CONF}" 2>/dev/null | head -1 | cut -d= -f2- || true)
fi

PIP_CMD=""
if command -v pip3 &>/dev/null; then
  PIP_CMD="pip3"
elif command -v pip &>/dev/null; then
  PIP_CMD="pip"
fi

CANDIDATES=(
  "10809|http|v2rayN (http)"
  "10808|socks|v2rayN (socks)"
  "2080|mixed|Nekoray"
  "7890|mixed|Clash / Mihomo"
  "1080|socks|generic SOCKS"
  "8118|http|Privoxy"
  "9050|socks|Tor"
)

save_conf() {
  mkdir -p "${CONF_DIR}"
  printf 'PROXY_URL=%s\n' "${PROXY_URL}" > "${CONF}"
}

confirm() {
  local ans
  printf '%s' "${YELLOW}$1 [y/N]: ${NC}"
  read -r ans < /dev/tty
  case "${ans}" in
    y|Y) return 0 ;;
    *) return 1 ;;
  esac
}

is_socks() {
  case "${PROXY_URL}" in
    socks*) return 0 ;;
    *) return 1 ;;
  esac
}

need_url() {
  if [ -z "${PROXY_URL}" ]; then
    echo -e "${YELLOW}No proxy address is set yet. Run 'Detect / set proxy address' first.${NC}"
    return 1
  fi
}

port_open() {
  (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null
}

probe() {
  local code
  code=$(curl -sS -m 8 -o /dev/null -x "$1" -w '%{http_code}' "${PROBE_URL}" 2>/dev/null) || code="000"
  [ -n "${code}" ] && [ "${code}" != "000" ]
}

proxy_public_ip() {
  local ip
  ip=$(curl -sS -m 6 -x "${PROXY_URL}" https://icanhazip.com 2>/dev/null | tr -d '[:space:]')
  [ -n "${ip}" ] && printf '%s' "${ip}" || printf 'unreachable'
}

env_state() {
  local f
  for f in "${HOME}/.bashrc" "${HOME}/.zshrc"; do
    [ -f "${f}" ] || continue
    if grep -qF "${MARK_S}" "${f}"; then
      sed -n 's/^export HTTPS_PROXY="\(.*\)"$/\1/p' "${f}" | head -1
      return 0
    fi
  done
}

env_off_file() {
  [ -f "$1" ] || return 0
  sed -i "\|^${MARK_S}\$|,\|^${MARK_E}\$|d" "$1"
}

env_on() {
  local f rc
  for f in "${HOME}/.bashrc" "${HOME}/.zshrc"; do
    [ -f "${f}" ] || continue
    env_off_file "${f}"
    {
      printf '%s\n' "${MARK_S}"
      printf 'export http_proxy="%s"\n' "${PROXY_URL}"
      printf 'export https_proxy="%s"\n' "${PROXY_URL}"
      printf 'export HTTP_PROXY="%s"\n' "${PROXY_URL}"
      printf 'export HTTPS_PROXY="%s"\n' "${PROXY_URL}"
      printf 'export all_proxy="%s"\n' "${PROXY_URL}"
      printf 'export ALL_PROXY="%s"\n' "${PROXY_URL}"
      printf 'export no_proxy="%s"\n' "${NOPROXY}"
      printf 'export NO_PROXY="%s"\n' "${NOPROXY}"
      printf '%s\n' "${MARK_E}"
    } >> "${f}"
  done
  case "$(basename "${SHELL:-}")" in
    zsh) rc="~/.zshrc" ;;
    *) rc="~/.bashrc" ;;
  esac
  echo -e "${GREEN}Shell env proxy enabled (covers curl, wget, composer, gh, ...).${NC}"
  echo -e "${YELLOW}Open a new terminal, or in terminals already open run this to apply it to"
  echo -e "the current shell too (child processes can't change a parent shell's env):${NC}"
  echo "  source ${rc}"
}

env_off() {
  local f
  for f in "${HOME}/.bashrc" "${HOME}/.zshrc"; do
    env_off_file "${f}"
  done
  echo -e "${GREEN}Shell env proxy removed.${NC}"
  echo -e "${YELLOW}Open a new terminal, or in terminals already open run this to clear the"
  echo -e "current shell too (child processes can't unset a parent shell's env):${NC}"
  echo "  unset http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY no_proxy NO_PROXY"
}

git_state() {
  command -v git &>/dev/null || return 0
  git config --global --get http.proxy 2>/dev/null || true
}

git_on() {
  command -v git &>/dev/null || { echo -e "${YELLOW}git not found — skipped.${NC}"; return 0; }
  git config --global http.proxy "${PROXY_URL}"
  git config --global https.proxy "${PROXY_URL}"
  echo -e "${GREEN}git proxy set (immediate — no new terminal needed).${NC}"
}

git_off() {
  command -v git &>/dev/null || return 0
  git config --global --unset http.proxy 2>/dev/null || true
  git config --global --unset https.proxy 2>/dev/null || true
  echo -e "${GREEN}git proxy removed.${NC}"
}

npm_state() {
  command -v npm &>/dev/null || return 0
  local v
  v=$(npm config get proxy 2>/dev/null || true)
  case "${v}" in
    null|undefined) v="" ;;
  esac
  echo "${v}"
}

npm_on() {
  command -v npm &>/dev/null || { echo -e "${YELLOW}npm not found — skipped.${NC}"; return 0; }
  if is_socks; then
    echo -e "${YELLOW}npm does not support SOCKS proxies — skipped. Use your proxy app's HTTP port.${NC}"
    return 0
  fi
  npm config set proxy "${PROXY_URL}"
  npm config set https-proxy "${PROXY_URL}"
  echo -e "${GREEN}npm proxy set (immediate — no new terminal needed).${NC}"
}

npm_off() {
  command -v npm &>/dev/null || return 0
  npm config delete proxy 2>/dev/null || true
  npm config delete https-proxy 2>/dev/null || true
  echo -e "${GREEN}npm proxy removed.${NC}"
}

pip_state() {
  [ -n "${PIP_CMD}" ] || return 0
  "${PIP_CMD}" config --user get global.proxy 2>/dev/null || true
}

pip_on() {
  [ -n "${PIP_CMD}" ] || { echo -e "${YELLOW}pip not found — skipped.${NC}"; return 0; }
  if is_socks; then
    echo -e "${YELLOW}pip needs the PySocks package for SOCKS proxies — skipped. Use your proxy app's HTTP port.${NC}"
    return 0
  fi
  "${PIP_CMD}" config --user set global.proxy "${PROXY_URL}" >/dev/null
  echo -e "${GREEN}pip proxy set (immediate — no new terminal needed).${NC}"
}

pip_off() {
  [ -n "${PIP_CMD}" ] || return 0
  "${PIP_CMD}" config --user unset global.proxy &>/dev/null || true
  echo -e "${GREEN}pip proxy removed.${NC}"
}

yarn_state() {
  command -v yarn &>/dev/null || return 0
  local v
  v=$(yarn config get proxy 2>/dev/null || true)
  case "${v}" in
    null|undefined) v="" ;;
  esac
  echo "${v}"
}

yarn_on() {
  command -v yarn &>/dev/null || { echo -e "${YELLOW}yarn not found — skipped.${NC}"; return 0; }
  local ver
  ver=$(yarn --version 2>/dev/null || echo "")
  case "${ver}" in
    1.*)
      if is_socks; then
        echo -e "${YELLOW}yarn v1 does not support SOCKS proxies — skipped. Use your proxy app's HTTP port.${NC}"
        return 0
      fi
      yarn config set proxy "${PROXY_URL}" >/dev/null 2>&1
      yarn config set https-proxy "${PROXY_URL}" >/dev/null 2>&1
      echo -e "${GREEN}yarn proxy set (immediate — no new terminal needed).${NC}"
      ;;
    *)
      echo -e "${YELLOW}yarn ${ver} (berry) keeps config per-project — run inside the project:"
      echo -e "  yarn config set httpProxy ${PROXY_URL}"
      echo -e "Skipped here.${NC}"
      ;;
  esac
}

yarn_off() {
  command -v yarn &>/dev/null || return 0
  case "$(yarn --version 2>/dev/null || echo "")" in
    1.*)
      yarn config delete proxy >/dev/null 2>&1 || true
      yarn config delete https-proxy >/dev/null 2>&1 || true
      echo -e "${GREEN}yarn proxy removed.${NC}"
      ;;
    *) ;;
  esac
}

vscode_installed() {
  local entry nm f
  for entry in "${VSCODE_SETTINGS[@]}"; do
    IFS='|' read -r nm f <<<"${entry}"
    [ -d "$(dirname "${f}")" ] && return 0
  done
  return 1
}

vscode_state() {
  command -v python3 &>/dev/null || return 0
  local entry nm f v
  for entry in "${VSCODE_SETTINGS[@]}"; do
    IFS='|' read -r nm f <<<"${entry}"
    [ -f "${f}" ] || continue
    v=$(python3 - "${f}" <<'PY' 2>/dev/null
import json, sys
with open(sys.argv[1]) as f:
    text = f.read().strip()
data = json.loads(text) if text else {}
print(data.get("http.proxy", ""))
PY
) || v=""
    if [ -n "${v}" ]; then
      echo "${v}"
      return 0
    fi
  done
}

vscode_on() {
  vscode_installed || { echo -e "${YELLOW}VS Code not found — skipped.${NC}"; return 0; }
  command -v python3 &>/dev/null || { echo -e "${YELLOW}python3 is required to edit settings.json — skipped.${NC}"; return 0; }
  local entry nm f
  for entry in "${VSCODE_SETTINGS[@]}"; do
    IFS='|' read -r nm f <<<"${entry}"
    [ -d "$(dirname "${f}")" ] || continue
    if python3 - "${f}" "${PROXY_URL}" <<'PY'
import json, os, sys
path, url = sys.argv[1], sys.argv[2]
data = {}
if os.path.exists(path):
    with open(path) as f:
        text = f.read().strip()
    if text:
        data = json.loads(text)
data["http.proxy"] = url
data["http.proxySupport"] = "on"
with open(path, "w") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
PY
    then
      echo -e "${GREEN}${nm}: proxy set.${NC}"
    else
      echo -e "${RED}${nm}: could not parse settings.json (comments/trailing commas?) — add manually:"
      echo -e "  \"http.proxy\": \"${PROXY_URL}\",${NC}"
    fi
  done
  echo -e "${YELLOW}Restart the editor windows to apply.${NC}"
}

vscode_off() {
  vscode_installed || return 0
  command -v python3 &>/dev/null || { echo -e "${YELLOW}python3 is required to edit settings.json — skipped.${NC}"; return 0; }
  local entry nm f
  for entry in "${VSCODE_SETTINGS[@]}"; do
    IFS='|' read -r nm f <<<"${entry}"
    [ -f "${f}" ] || continue
    if python3 - "${f}" <<'PY'
import json, sys
path = sys.argv[1]
with open(path) as f:
    text = f.read().strip()
data = json.loads(text) if text else {}
data.pop("http.proxy", None)
data.pop("http.proxySupport", None)
with open(path, "w") as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
PY
    then
      echo -e "${GREEN}${nm}: proxy removed.${NC}"
    else
      echo -e "${RED}${nm}: could not parse settings.json — remove the \"http.proxy\" line manually.${NC}"
    fi
  done
  echo -e "${YELLOW}Restart the editor windows to apply.${NC}"
}

gradle_state() {
  # Marker-independent: report the actual systemProp lines, whoever set them
  # (this script, android-fix, or by hand).
  [ -f "${GRADLE_PROPS}" ] || return 0
  local h p
  h=$(sed -n 's/^systemProp.https.proxyHost=//p' "${GRADLE_PROPS}" | head -1)
  p=$(sed -n 's/^systemProp.https.proxyPort=//p' "${GRADLE_PROPS}" | head -1)
  [ -n "${h}" ] && echo "${h}:${p}"
}

gradle_strip_blocks() {
  sed -i "\|^${GRADLE_MARK_S}\$|,\|^${GRADLE_MARK_E}\$|d; \|^${GRADLE_AF_MARK_S}\$|,\|^${GRADLE_AF_MARK_E}\$|d" "${GRADLE_PROPS}"
}

gradle_on() {
  if is_socks; then
    echo -e "${YELLOW}Gradle's systemProp proxy is HTTP-only — skipped. Use your proxy app's HTTP port.${NC}"
    return 0
  fi
  local bare host port
  bare="${PROXY_URL#*://}"
  host="${bare%%:*}"
  port="${bare##*:}"
  if [ -z "${host}" ] || ! [[ "${port}" =~ ^[0-9]+$ ]]; then
    echo -e "${RED}Could not parse host:port from '${PROXY_URL}' — Gradle skipped.${NC}"
    return 0
  fi
  mkdir -p "$(dirname "${GRADLE_PROPS}")"
  touch "${GRADLE_PROPS}"
  gradle_strip_blocks
  {
    printf '%s\n' "${GRADLE_MARK_S}"
    printf 'systemProp.http.proxyHost=%s\n' "${host}"
    printf 'systemProp.http.proxyPort=%s\n' "${port}"
    printf 'systemProp.https.proxyHost=%s\n' "${host}"
    printf 'systemProp.https.proxyPort=%s\n' "${port}"
    printf 'systemProp.http.nonProxyHosts=localhost|127.0.0.1|*.ir\n'
    printf 'systemProp.https.nonProxyHosts=localhost|127.0.0.1|*.ir\n'
    printf '%s\n' "${GRADLE_MARK_E}"
  } >> "${GRADLE_PROPS}"
  echo -e "${GREEN}Gradle proxy set (takes effect on the next build; if a daemon is running: ./gradlew --stop).${NC}"
}

gradle_off() {
  if ! grep -qE "^(${GRADLE_MARK_S}|${GRADLE_AF_MARK_S})\$" "${GRADLE_PROPS}" 2>/dev/null; then
    if [ -n "$(gradle_state)" ]; then
      echo -e "${YELLOW}Gradle proxy lines exist in ${GRADLE_PROPS} but weren't added by proxy-switch or android-fix — remove them manually.${NC}"
    else
      echo -e "${GREEN}Gradle proxy already off.${NC}"
    fi
    return 0
  fi
  gradle_strip_blocks
  echo -e "${GREEN}Gradle proxy removed (next build; stop a running daemon with ./gradlew --stop).${NC}"
}

pkgmgr_conf_file() {
  case "${PKG_MGR}" in
    dnf) printf '%s' "/etc/dnf/dnf.conf" ;;
    yum) printf '%s' "/etc/yum.conf" ;;
  esac
}

pkgmgr_state() {
  case "${PKG_MGR}" in
    apt)
      [ -f "${APT_CONF}" ] || return 0
      sed -n 's/^Acquire::https::Proxy "\(.*\)";$/\1/p' "${APT_CONF}" | head -1
      ;;
    dnf|yum)
      sed -n 's/^proxy=\(.*\)$/\1/p' "$(pkgmgr_conf_file)" 2>/dev/null | head -1
      ;;
  esac
}

pkgmgr_on() {
  [ -n "${PKG_MGR}" ] || { echo -e "${YELLOW}No supported package manager (apt/dnf/yum) found — skipped.${NC}"; return 0; }
  case "${PKG_MGR}" in
    apt)
      printf 'Acquire::http::Proxy "%s";\nAcquire::https::Proxy "%s";\n' "${PROXY_URL}" "${PROXY_URL}" \
        | sudo tee "${APT_CONF}" >/dev/null
      ;;
    dnf|yum)
      local f; f="$(pkgmgr_conf_file)"
      if grep -q '^proxy=' "${f}" 2>/dev/null; then
        sudo sed -i "s|^proxy=.*|proxy=${PROXY_URL}|" "${f}"
      elif grep -q '^\[main\]' "${f}" 2>/dev/null; then
        sudo sed -i "/^\[main\]/a proxy=${PROXY_URL}" "${f}"
      else
        printf '[main]\nproxy=%s\n' "${PROXY_URL}" | sudo tee -a "${f}" >/dev/null
      fi
      ;;
  esac
  echo -e "${GREEN}${PKG_MGR} proxy set (immediate — no new terminal needed).${NC}"
}

pkgmgr_off() {
  [ -n "${PKG_MGR}" ] || return 0
  case "${PKG_MGR}" in
    apt)
      [ -f "${APT_CONF}" ] || { echo -e "${GREEN}apt proxy already off.${NC}"; return 0; }
      sudo rm -f "${APT_CONF}"
      echo -e "${GREEN}apt proxy removed.${NC}"
      ;;
    dnf|yum)
      local f; f="$(pkgmgr_conf_file)"
      if grep -q '^proxy=' "${f}" 2>/dev/null; then
        sudo sed -i '/^proxy=/d' "${f}"
        echo -e "${GREEN}${PKG_MGR} proxy removed.${NC}"
      else
        echo -e "${GREEN}${PKG_MGR} proxy already off.${NC}"
      fi
      ;;
  esac
}

maven_state() {
  command -v python3 &>/dev/null || return 0
  [ -f "${MAVEN_SETTINGS}" ] || return 0
  python3 - "${MAVEN_SETTINGS}" <<'PY' 2>/dev/null
import sys
import xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except ET.ParseError:
    sys.exit(0)
for proxy in root.iter():
    if proxy.tag.rsplit('}', 1)[-1] != 'proxy':
        continue
    fields = {c.tag.rsplit('}', 1)[-1]: (c.text or '') for c in proxy}
    if fields.get('id') == 'proxy-switch':
        print(f"{fields.get('host','')}:{fields.get('port','')}")
        break
PY
}

maven_on() {
  if is_socks; then
    echo -e "${YELLOW}Maven's proxy is HTTP-only — skipped. Use your proxy app's HTTP port.${NC}"
    return 0
  fi
  command -v python3 &>/dev/null || { echo -e "${YELLOW}python3 is required to edit settings.xml — skipped.${NC}"; return 0; }
  local bare host port
  bare="${PROXY_URL#*://}"
  host="${bare%%:*}"
  port="${bare##*:}"
  if [ -z "${host}" ] || ! [[ "${port}" =~ ^[0-9]+$ ]]; then
    echo -e "${RED}Could not parse host:port from '${PROXY_URL}' — Maven skipped.${NC}"
    return 0
  fi
  mkdir -p "$(dirname "${MAVEN_SETTINGS}")"
  if python3 - "${MAVEN_SETTINGS}" "${host}" "${port}" "localhost|127.0.0.1|*.ir" <<'PY'
import sys
import xml.etree.ElementTree as ET

path, host, port, nonproxy = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]

try:
    with open(path) as f:
        text = f.read().strip()
except FileNotFoundError:
    text = ""

if text:
    root = ET.fromstring(text)
else:
    root = ET.Element("settings")

def local(tag):
    return tag.rsplit('}', 1)[-1]

proxies = next((c for c in root if local(c.tag) == 'proxies'), None)
if proxies is None:
    proxies = ET.SubElement(root, 'proxies')

for p in list(proxies):
    if local(p.tag) == 'proxy':
        idnode = next((c for c in p if local(c.tag) == 'id'), None)
        if idnode is not None and idnode.text == 'proxy-switch':
            proxies.remove(p)

proxy = ET.SubElement(proxies, 'proxy')
fields = {
    'id': 'proxy-switch',
    'active': 'true',
    'protocol': 'http',
    'host': host,
    'port': port,
    'nonProxyHosts': nonproxy,
}
for k, v in fields.items():
    ET.SubElement(proxy, k).text = v

ET.indent(root, space='  ')
ET.ElementTree(root).write(path, encoding='unicode', xml_declaration=False)
PY
  then
    echo -e "${GREEN}Maven proxy set (immediate — no new terminal needed).${NC}"
  else
    echo -e "${RED}Could not parse ${MAVEN_SETTINGS} — fix or remove it and retry.${NC}"
  fi
}

maven_off() {
  command -v python3 &>/dev/null || return 0
  [ -f "${MAVEN_SETTINGS}" ] || { echo -e "${GREEN}Maven proxy already off.${NC}"; return 0; }
  if python3 - "${MAVEN_SETTINGS}" <<'PY'
import sys
import xml.etree.ElementTree as ET

path = sys.argv[1]
with open(path) as f:
    text = f.read().strip()
if not text:
    sys.exit(0)
root = ET.fromstring(text)

def local(tag):
    return tag.rsplit('}', 1)[-1]

proxies = next((c for c in root if local(c.tag) == 'proxies'), None)
if proxies is not None:
    for p in list(proxies):
        if local(p.tag) == 'proxy':
            idnode = next((c for c in p if local(c.tag) == 'id'), None)
            if idnode is not None and idnode.text == 'proxy-switch':
                proxies.remove(p)
    if len(proxies) == 0:
        root.remove(proxies)

ET.indent(root, space='  ')
ET.ElementTree(root).write(path, encoding='unicode', xml_declaration=False)
PY
  then
    echo -e "${GREEN}Maven proxy removed.${NC}"
  else
    echo -e "${RED}Could not parse ${MAVEN_SETTINGS} — remove the proxy-switch <proxy> block manually.${NC}"
  fi
}

jetbrains_config_dirs() {
  local d
  for d in "${APP_CFG_BASE}/JetBrains"/*/ "${APP_CFG_BASE}/Google/AndroidStudio"*/; do
    [ -d "${d}" ] && printf '%s\n' "${d%/}"
  done
}

jetbrains_installed() {
  [ -n "$(jetbrains_config_dirs)" ]
}

# JetBrains IDEs load proxy.settings.xml once at startup and keep everything
# in memory from then on; a normal exit flushes that in-memory state back
# over the file, silently undoing edits made while the IDE was open.
jetbrains_running() {
  command -v pgrep &>/dev/null || return 1
  pgrep -if 'idea|pycharm|phpstorm|webstorm|clion|rider|goland|rubymine|datagrip|android-studio|studio64' &>/dev/null
}

jetbrains_warn_if_running() {
  jetbrains_running && echo -e "${YELLOW}A JetBrains IDE / Android Studio appears to be running — it will overwrite this change with its own settings when you exit it normally. Close it fully first, then reopen after this script finishes.${NC}"
}

jetbrains_state() {
  command -v python3 &>/dev/null || return 0
  local d f v
  while IFS= read -r d; do
    [ -n "${d}" ] || continue
    f="${d}/options/proxy.settings.xml"
    [ -f "${f}" ] || continue
    v=$(python3 - "${f}" <<'PY' 2>/dev/null
import sys
import xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except ET.ParseError:
    sys.exit(0)
for comp in root.findall('component'):
    if comp.get('name') != 'HttpConfigurable':
        continue
    opts = {o.get('name'): o.get('value') for o in comp.findall('option')}
    if opts.get('USE_HTTP_PROXY') == 'true':
        print(f"{opts.get('PROXY_HOST', '')}:{opts.get('PROXY_PORT', '')}")
    break
PY
)
    if [ -n "${v}" ]; then
      echo "${v}"
      return 0
    fi
  done < <(jetbrains_config_dirs)
}

jetbrains_on() {
  jetbrains_installed || { echo -e "${YELLOW}No JetBrains IDE / Android Studio found — skipped.${NC}"; return 0; }
  command -v python3 &>/dev/null || { echo -e "${YELLOW}python3 is required to edit proxy.settings.xml — skipped.${NC}"; return 0; }
  jetbrains_warn_if_running
  local bare host port socks_flag d f ok=1 names
  bare="${PROXY_URL#*://}"
  host="${bare%%:*}"
  port="${bare##*:}"
  if [ -z "${host}" ] || ! [[ "${port}" =~ ^[0-9]+$ ]]; then
    echo -e "${RED}Could not parse host:port from '${PROXY_URL}' — JetBrains skipped.${NC}"
    return 0
  fi
  socks_flag="false"
  is_socks && socks_flag="true"
  while IFS= read -r d; do
    [ -n "${d}" ] || continue
    f="${d}/options/proxy.settings.xml"
    mkdir -p "$(dirname "${f}")"
    if ! python3 - "${f}" "${host}" "${port}" "${socks_flag}" "${NOPROXY}" <<'PY'
import sys
import xml.etree.ElementTree as ET

path, host, port, is_socks, exceptions = sys.argv[1:6]

try:
    with open(path) as fh:
        text = fh.read().strip()
except FileNotFoundError:
    text = ""

root = ET.fromstring(text) if text else ET.Element("application")

comp = next((c for c in root.findall('component') if c.get('name') == 'HttpConfigurable'), None)
if comp is None:
    comp = ET.SubElement(root, 'component')
    comp.set('name', 'HttpConfigurable')

def set_option(name, value):
    opt = next((o for o in comp.findall('option') if o.get('name') == name), None)
    if opt is None:
        opt = ET.SubElement(comp, 'option')
        opt.set('name', name)
    opt.set('value', value)

set_option('USE_HTTP_PROXY', 'true')
set_option('PROXY_HOST', host)
set_option('PROXY_PORT', port)
set_option('PROXY_EXCEPTIONS', exceptions)
set_option('PROXY_TYPE_IS_SOCKS', is_socks)

ET.indent(root, space='  ')
ET.ElementTree(root).write(path, encoding='unicode', xml_declaration=False)
PY
    then
      echo -e "${RED}Could not parse ${f} — fix or remove it and retry.${NC}"
      ok=0
    fi
  done < <(jetbrains_config_dirs)
  [ "${ok}" -eq 1 ] || return 0
  names=$(jetbrains_config_dirs | xargs -n1 basename | paste -sd, - | sed 's/,/, /g')
  echo -e "${GREEN}JetBrains/Android Studio proxy set (${names}). Restart the IDE to apply.${NC}"
}

jetbrains_off() {
  command -v python3 &>/dev/null || return 0
  jetbrains_warn_if_running
  local d f any=0
  while IFS= read -r d; do
    [ -n "${d}" ] || continue
    f="${d}/options/proxy.settings.xml"
    [ -f "${f}" ] || continue
    any=1
    python3 - "${f}" <<'PY' 2>/dev/null || echo -e "${RED}Could not parse ${f} — set USE_HTTP_PROXY to false manually.${NC}"
import sys
import xml.etree.ElementTree as ET

path = sys.argv[1]
with open(path) as fh:
    text = fh.read().strip()
if not text:
    sys.exit(0)
root = ET.fromstring(text)
for comp in root.findall('component'):
    if comp.get('name') != 'HttpConfigurable':
        continue
    opt = next((o for o in comp.findall('option') if o.get('name') == 'USE_HTTP_PROXY'), None)
    if opt is not None:
        opt.set('value', 'false')

ET.indent(root, space='  ')
ET.ElementTree(root).write(path, encoding='unicode', xml_declaration=False)
PY
  done < <(jetbrains_config_dirs)
  if [ "${any}" -eq 1 ]; then
    echo -e "${GREEN}JetBrains/Android Studio proxy removed.${NC}"
  else
    echo -e "${GREEN}JetBrains/Android Studio proxy already off.${NC}"
  fi
}

ssh_proxy_tool() {
  if command -v ncat &>/dev/null; then
    echo "ncat"
  elif ! is_socks && command -v corkscrew &>/dev/null; then
    echo "corkscrew"
  fi
}

ssh_state() {
  [ -f "${SSH_CONFIG}" ] || return 0
  grep -qF "${SSH_MARK_S}" "${SSH_CONFIG}" 2>/dev/null || return 0
  sed -n 's/^  # proxy-switch: \(.*\)$/\1/p' "${SSH_CONFIG}" | head -1
}

ssh_off_block() {
  [ -f "${SSH_CONFIG}" ] || return 0
  sed -i "\|^${SSH_MARK_S}\$|,\|^${SSH_MARK_E}\$|d" "${SSH_CONFIG}"
}

ssh_on() {
  local tool; tool="$(ssh_proxy_tool)"
  if [ -z "${tool}" ]; then
    echo -e "${YELLOW}Neither ncat nor corkscrew found — SSH proxy skipped. Install ncat (nmap) for" \
            "HTTP/SOCKS support, or corkscrew for HTTP-only.${NC}"
    return 0
  fi
  local bare host port cmd
  bare="${PROXY_URL#*://}"
  host="${bare%%:*}"
  port="${bare##*:}"
  if [ -z "${host}" ] || ! [[ "${port}" =~ ^[0-9]+$ ]]; then
    echo -e "${RED}Could not parse host:port from '${PROXY_URL}' — SSH skipped.${NC}"
    return 0
  fi
  if [ "${tool}" = "ncat" ]; then
    if is_socks; then
      cmd="ncat --proxy-type socks5 --proxy ${host}:${port} %h %p"
    else
      cmd="ncat --proxy-type http --proxy ${host}:${port} %h %p"
    fi
  else
    cmd="corkscrew ${host} ${port} %h %p"
  fi
  mkdir -p "$(dirname "${SSH_CONFIG}")"
  touch "${SSH_CONFIG}"
  ssh_off_block
  {
    printf '%s\n' "${SSH_MARK_S}"
    printf '  # proxy-switch: %s\n' "${PROXY_URL}"
    printf 'Host %s\n' "${SSH_HOSTS}"
    printf '  ProxyCommand %s\n' "${cmd}"
    printf '%s\n' "${SSH_MARK_E}"
  } >> "${SSH_CONFIG}"
  chmod 600 "${SSH_CONFIG}"
  echo -e "${GREEN}SSH proxy set for: ${SSH_HOSTS}.${NC}"
}

ssh_off() {
  grep -qF "${SSH_MARK_S}" "${SSH_CONFIG}" 2>/dev/null || { echo -e "${GREEN}SSH proxy already off.${NC}"; return 0; }
  ssh_off_block
  echo -e "${GREEN}SSH proxy removed.${NC}"
}

docker_client_state() {
  command -v python3 &>/dev/null || return 0
  [ -f "${HOME}/.docker/config.json" ] || return 0
  python3 - "${HOME}/.docker/config.json" <<'PY' 2>/dev/null || true
import json, sys
with open(sys.argv[1]) as f:
    data = json.load(f)
print(data.get("proxies", {}).get("default", {}).get("httpsProxy", ""))
PY
}

docker_client_on() {
  command -v docker &>/dev/null || { echo -e "${YELLOW}docker not found — skipped.${NC}"; return 0; }
  command -v python3 &>/dev/null || { echo -e "${YELLOW}python3 is required to edit ~/.docker/config.json — skipped.${NC}"; return 0; }
  mkdir -p "${HOME}/.docker"
  if python3 - "${HOME}/.docker/config.json" "${PROXY_URL}" "${NOPROXY}" <<'PY'
import json, os, sys
path, url, noproxy = sys.argv[1], sys.argv[2], sys.argv[3]
data = {}
if os.path.exists(path):
    with open(path) as f:
        text = f.read().strip()
    if text:
        data = json.loads(text)
data.setdefault("proxies", {})["default"] = {
    "httpProxy": url,
    "httpsProxy": url,
    "noProxy": noproxy,
}
with open(path, "w") as f:
    json.dump(data, f, indent=2)
PY
  then
    echo -e "${GREEN}Docker client proxy set (immediate; applies to new containers and builds, not pulls).${NC}"
  else
    echo -e "${RED}Could not parse ~/.docker/config.json — fix or remove it and retry.${NC}"
  fi
}

docker_client_off() {
  command -v python3 &>/dev/null || return 0
  [ -f "${HOME}/.docker/config.json" ] || { echo -e "${GREEN}Docker client proxy already off.${NC}"; return 0; }
  if python3 - "${HOME}/.docker/config.json" <<'PY'
import json, sys
path = sys.argv[1]
with open(path) as f:
    data = json.load(f)
data.get("proxies", {}).pop("default", None)
if not data.get("proxies"):
    data.pop("proxies", None)
with open(path, "w") as f:
    json.dump(data, f, indent=2)
PY
  then
    echo -e "${GREEN}Docker client proxy removed.${NC}"
  else
    echo -e "${RED}Could not parse ~/.docker/config.json — fix or remove it and retry.${NC}"
  fi
}

docker_daemon_state() {
  [ -f "${DOCKER_DROPIN}" ] || return 0
  sed -n 's/^Environment="HTTPS_PROXY=\(.*\)"$/\1/p' "${DOCKER_DROPIN}" 2>/dev/null | head -1
}

docker_daemon_on() {
  command -v systemctl &>/dev/null || { echo -e "${YELLOW}systemd not found — skipped.${NC}"; return 0; }
  command -v docker &>/dev/null || { echo -e "${YELLOW}docker not found — skipped.${NC}"; return 0; }
  echo -e "${RED}This restarts the Docker daemon: running containers stop; those with a"
  echo -e "restart policy come back automatically.${NC}"
  confirm "Set daemon proxy and restart Docker?" || { echo "Skipped."; return 0; }
  sudo mkdir -p /etc/systemd/system/docker.service.d
  printf '[Service]\nEnvironment="HTTP_PROXY=%s"\nEnvironment="HTTPS_PROXY=%s"\nEnvironment="NO_PROXY=%s"\n' \
    "${PROXY_URL}" "${PROXY_URL}" "${NOPROXY}" | sudo tee "${DOCKER_DROPIN}" >/dev/null
  sudo systemctl daemon-reload
  sudo systemctl restart docker
  echo -e "${GREEN}Docker daemon now pulls through the proxy.${NC}"
}

docker_daemon_off() {
  [ -f "${DOCKER_DROPIN}" ] || { echo -e "${GREEN}Docker daemon proxy already off.${NC}"; return 0; }
  echo -e "${RED}Removing the daemon proxy also restarts Docker (containers stop; restart"
  echo -e "policies bring them back).${NC}"
  confirm "Remove daemon proxy and restart Docker?" || { echo "Skipped."; return 0; }
  sudo rm -f "${DOCKER_DROPIN}"
  sudo systemctl daemon-reload
  sudo systemctl restart docker
  echo -e "${GREEN}Docker daemon proxy removed.${NC}"
}

fmt_state() {
  local v="$1"
  if [ -n "${v}" ]; then
    printf '%bon%b  (%s)' "${GREEN}" "${NC}" "${v}"
  else
    printf 'off'
  fi
}

show_status() {
  echo ""
  echo -e "${CYAN}─── Proxy Status ────────────────────────────────────${NC}"
  echo -e "  Saved proxy:    ${PROXY_URL:-none (run Detect first)}"
  if [ -n "${PROXY_URL}" ]; then
    echo -e "  Public IP:      $(proxy_public_ip)"
  fi
  echo -e "  Shell env:      $(fmt_state "$(env_state)")"
  if command -v git &>/dev/null; then
    echo -e "  git:            $(fmt_state "$(git_state)")"
  else
    echo "  git:            not installed"
  fi
  if command -v npm &>/dev/null; then
    echo -e "  npm:            $(fmt_state "$(npm_state)")"
  else
    echo "  npm:            not installed"
  fi
  if [ -n "${PIP_CMD}" ]; then
    echo -e "  pip:            $(fmt_state "$(pip_state)")"
  else
    echo "  pip:            not installed"
  fi
  if command -v yarn &>/dev/null; then
    echo -e "  yarn:           $(fmt_state "$(yarn_state)")"
  else
    echo "  yarn:           not installed"
  fi
  if vscode_installed; then
    echo -e "  VS Code:        $(fmt_state "$(vscode_state)")"
  else
    echo "  VS Code:        not installed"
  fi
  echo -e "  Gradle:         $(fmt_state "$(gradle_state)")"
  if command -v python3 &>/dev/null; then
    echo -e "  Maven:          $(fmt_state "$(maven_state)")"
  else
    echo "  Maven:          not installed (needs python3)"
  fi
  if jetbrains_installed && command -v python3 &>/dev/null; then
    echo -e "  JetBrains/AS:   $(fmt_state "$(jetbrains_state)")"
  else
    echo "  JetBrains/AS:   not installed"
  fi
  if [ -n "${PKG_MGR}" ]; then
    printf '  %-15s %s\n' "${PKG_MGR}:" "$(fmt_state "$(pkgmgr_state)")"
  else
    echo "  Package mgr:    not installed"
  fi
  if command -v ssh &>/dev/null; then
    echo -e "  SSH git hosts:  $(fmt_state "$(ssh_state)")"
  else
    echo "  SSH:            not installed"
  fi
  if command -v docker &>/dev/null; then
    echo -e "  Docker client:  $(fmt_state "$(docker_client_state)")"
    echo -e "  Docker daemon:  $(fmt_state "$(docker_daemon_state)")"
  else
    echo "  Docker:         not installed"
  fi
  echo -e "${CYAN}─────────────────────────────────────────────────────${NC}"
}

detect_menu() {
  echo ""
  echo -e "${BOLD}Scanning common local proxy ports (each hit is verified with a real request)...${NC}"
  local found=() entry port type app url choice i
  for entry in "${CANDIDATES[@]}"; do
    IFS='|' read -r port type app <<<"${entry}"
    port_open "${port}" || continue
    case "${type}" in
      socks) url="socks5h://127.0.0.1:${port}" ;;
      *) url="http://127.0.0.1:${port}" ;;
    esac
    if probe "${url}"; then
      found+=("${url}|${app}")
      printf '  %bworks%b          %-30s %s\n' "${GREEN}" "${NC}" "${url}" "(${app})"
    elif [ "${type}" = "mixed" ] && probe "socks5h://127.0.0.1:${port}"; then
      found+=("socks5h://127.0.0.1:${port}|${app}")
      printf '  %bworks%b          %-30s %s\n' "${GREEN}" "${NC}" "socks5h://127.0.0.1:${port}" "(${app})"
    else
      printf '  %bopen, no reply%b 127.0.0.1:%-19s %s\n' "${YELLOW}" "${NC}" "${port}" "(${app})"
    fi
  done
  if [ ${#found[@]} -eq 0 ]; then
    echo -e "${YELLOW}No working proxy found on the usual ports.${NC}"
  fi
  echo ""
  if [ ${#found[@]} -gt 0 ]; then
    for i in "${!found[@]}"; do
      IFS='|' read -r url app <<<"${found[$i]}"
      printf '%d) Use %s (%s)\n' "$((i + 1))" "${url}" "${app}"
    done
  fi
  echo "m) Enter a proxy address manually"
  echo "0) Back"
  printf '%s' "${YELLOW}Your choice: ${NC}"
  read -r choice < /dev/tty
  if [ "${choice}" = "0" ]; then
    return 0
  elif [ "${choice}" = "m" ] || [ "${choice}" = "M" ]; then
    printf '%s' "${YELLOW}Proxy URL (e.g. http://127.0.0.1:10809 or socks5h://127.0.0.1:10808): ${NC}"
    read -r url < /dev/tty
    [ -n "${url}" ] || return 0
    if probe "${url}"; then
      echo -e "${GREEN}Verified: proxy responds.${NC}"
    else
      echo -e "${YELLOW}Warning: no response through this proxy right now; saving anyway.${NC}"
    fi
    PROXY_URL="${url}"
    save_conf
    echo -e "${GREEN}Saved: ${PROXY_URL}${NC}"
  elif [[ "${choice}" =~ ^[0-9]+$ ]] && [ "${choice}" -ge 1 ] && [ "${choice}" -le ${#found[@]} ]; then
    IFS='|' read -r url app <<<"${found[$((choice - 1))]}"
    PROXY_URL="${url}"
    save_conf
    echo -e "${GREEN}Saved: ${PROXY_URL}${NC}"
    if is_socks; then
      echo -e "${YELLOW}Note: npm and pip cannot use SOCKS; if your app also has an HTTP port,"
      echo -e "prefer that one for full coverage.${NC}"
    fi
  else
    echo -e "${RED}Invalid choice.${NC}"
  fi
}

enable_all() {
  need_url || return 0
  env_on
  git_on
  npm_on
  pip_on
  yarn_on
  vscode_on
  gradle_on
  maven_on
  jetbrains_on
  ssh_on
  docker_client_on
  if [ -n "${PKG_MGR}" ]; then
    if confirm "Also set the system ${PKG_MGR} proxy (needs sudo)?"; then
      pkgmgr_on
    else
      echo "${PKG_MGR} left unchanged."
    fi
  fi
  if command -v docker &>/dev/null && command -v systemctl &>/dev/null; then
    if confirm "Also set the Docker DAEMON proxy (needs sudo, restarts Docker)?"; then
      docker_daemon_on
    else
      echo "Docker daemon left unchanged."
    fi
  fi
}

disable_all() {
  env_off
  git_off
  npm_off
  pip_off
  yarn_off
  vscode_off
  gradle_off
  maven_off
  jetbrains_off
  ssh_off
  docker_client_off
  if [ -n "${PKG_MGR}" ]; then
    pkgmgr_off
  fi
  if [ -f "${DOCKER_DROPIN}" ]; then
    docker_daemon_off
  fi
}

per_tool_menu() {
  local t a pkg_label
  pkg_label="$(printf '%-13s' "${PKG_MGR:-pkg mgr}")"
  while true; do
    echo ""
    echo -e "${BOLD}Per-tool control:${NC}"
    echo "1)  Shell env     [$(fmt_state "$(env_state)")]  (terminals, CLI tools)"
    echo "2)  git           [$(fmt_state "$(git_state)")]"
    echo "3)  npm           [$(fmt_state "$(npm_state)")]"
    echo "4)  pip           [$(fmt_state "$(pip_state)")]"
    echo "5)  yarn          [$(fmt_state "$(yarn_state)")]"
    echo "6)  VS Code       [$(fmt_state "$(vscode_state)")]"
    echo "7)  Gradle        [$(fmt_state "$(gradle_state)")]"
    echo "8)  Maven         [$(fmt_state "$(maven_state)")]"
    echo "9)  JetBrains/AS  [$(fmt_state "$(jetbrains_state)")]"
    echo "10) ${pkg_label} [$(fmt_state "$(pkgmgr_state)")]"
    echo "11) SSH git hosts [$(fmt_state "$(ssh_state)")]"
    echo "12) Docker client [$(fmt_state "$(docker_client_state)")]"
    echo "13) Docker daemon [$(fmt_state "$(docker_daemon_state)")]"
    echo "0)  Back"
    printf '%s' "${YELLOW}Tool [0-13]: ${NC}"
    read -r t < /dev/tty
    [ "${t}" = "0" ] && return 0
    case "${t}" in
      1|2|3|4|5|6|7|8|9|10|11|12|13) ;;
      *) echo -e "${RED}Invalid choice.${NC}"; continue ;;
    esac
    printf '%s' "${YELLOW}1) enable  2) disable  0) back: ${NC}"
    read -r a < /dev/tty
    [ "${a}" = "0" ] && continue
    case "${t}:${a}" in
      1:1) need_url && env_on || true ;;
      1:2) env_off ;;
      2:1) need_url && git_on || true ;;
      2:2) git_off ;;
      3:1) need_url && npm_on || true ;;
      3:2) npm_off ;;
      4:1) need_url && pip_on || true ;;
      4:2) pip_off ;;
      5:1) need_url && yarn_on || true ;;
      5:2) yarn_off ;;
      6:1) need_url && vscode_on || true ;;
      6:2) vscode_off ;;
      7:1) need_url && gradle_on || true ;;
      7:2) gradle_off ;;
      8:1) need_url && maven_on || true ;;
      8:2) maven_off ;;
      9:1) need_url && jetbrains_on || true ;;
      9:2) jetbrains_off ;;
      10:1) need_url && pkgmgr_on || true ;;
      10:2) pkgmgr_off ;;
      11:1) need_url && ssh_on || true ;;
      11:2) ssh_off ;;
      12:1) need_url && docker_client_on || true ;;
      12:2) docker_client_off ;;
      13:1) need_url && docker_daemon_on || true ;;
      13:2) docker_daemon_off ;;
      *) echo -e "${RED}Invalid choice.${NC}" ;;
    esac
  done
}

test_menu() {
  need_url || return 0
  local url res code t
  echo -e "${BOLD}Testing through ${PROXY_URL}...${NC}"
  for url in "https://registry-1.docker.io" "https://pypi.org" "https://registry.npmjs.org" "https://www.youtube.com" "https://web.telegram.org"; do
    res=$(curl -sS -m 10 -o /dev/null -x "${PROXY_URL}" -w '%{http_code} %{time_total}' "${url}" 2>/dev/null) || res=""
    code="${res%% *}"
    t="${res##* }"
    if [ -n "${code}" ] && [ "${code}" != "000" ]; then
      printf '  %b%-35s reachable%b   %ss  (HTTP %s)\n' "${GREEN}" "${url}" "${NC}" "${t}" "${code}"
    else
      printf '  %b%-35s unreachable%b\n' "${RED}" "${url}" "${NC}"
    fi
  done
}

show_status

while true; do
  echo ""
  echo -e "${BOLD}${CYAN}Proxy Switch${NC}"
  echo -e "${CYAN}============${NC}"
  echo "1) Detect / set proxy address"
  echo "2) Show status"
  echo "3) Per-tool enable/disable"
  echo "4) Enable proxy for all tools"
  echo "5) Disable proxy for all tools"
  echo "t) Test proxy connectivity"
  echo "0) Exit"
  printf '%s' "${YELLOW}Your choice [0-5, t]: ${NC}"
  read -r MAIN_CHOICE < /dev/tty

  case "${MAIN_CHOICE}" in
    1) detect_menu || true ;;
    2) show_status ;;
    3) per_tool_menu || true ;;
    4) enable_all || true ;;
    5) disable_all || true ;;
    t|T) test_menu || true ;;
    0) echo "Bye."; exit 0 ;;
    *) echo -e "${RED}Invalid choice.${NC}" ;;
  esac
done
