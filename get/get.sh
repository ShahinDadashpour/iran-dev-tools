#!/usr/bin/env bash

# =============================================================================
# Get — download the latest version of common dev tools in one command.
# Resolves the newest release from each tool's official source, follows
# redirects to the real file, downloads with resume support (a dropped
# connection continues where it stopped — re-run the same choice), and prints
# the SHA-256 of the finished file. Honors http_proxy/https_proxy from the
# environment (curl does this automatically), which matters for the sources
# that reject Iranian IPs — those entries are marked and the script reminds
# you to turn the proxy on first. Files land in the current directory.
# Usage: bash get.sh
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

# arm64-aware: resolvers that have an official arm64 build use ${ARCH} to pick
# it (Node, Go, JDK, Zed, lazygit, sing-box, Cursor, Bruno, Beekeeper, GitHub
# CLI, 7-Zip; Maven/Gradle are arch-independent Java). Everything else only
# ships x64.
ARCH=x64
case "$(uname -m)" in
  aarch64|arm64)
    ARCH=arm64
    echo -e "${YELLOW}Note: arm64 machine detected — arm64 builds are used where the tool ships"
    echo -e "one; the rest of the list only publishes x64.${NC}"
    ;;
  x86_64) ;;
  *)
    echo -e "${YELLOW}Note: this machine is $(uname -m), but every download here is x64 or arm64.${NC}"
    ;;
esac

# Fields: id|name|resolver|iran|category. Entries are grouped by category and
# the menu prints a header whenever it changes, so the array order IS the menu
# order — keep new tools next to their category's existing entries.
TOOLS=(
  "node|Node.js (LTS, tar.xz)|res_node||Languages & runtimes"
  "go|Go (tar.gz)|res_go|iran|Languages & runtimes"
  "jdk|Java JDK (Temurin LTS, tar.gz)|res_jdk||Languages & runtimes"
  "maven|Maven (tar.gz)|res_maven||Languages & runtimes"
  "gradle|Gradle (zip)|res_gradle||Languages & runtimes"
  "flutter|Flutter SDK (tar.xz)|res_flutter|iran|Languages & runtimes"
  "vscode|VS Code (deb)|res_vscode||Editors & IDEs"
  "idea|IntelliJ IDEA Community (tar.gz)|res_idea||Editors & IDEs"
  "phpstorm|PhpStorm (tar.gz)|res_phpstorm||Editors & IDEs"
  "webstorm|WebStorm (tar.gz)|res_webstorm||Editors & IDEs"
  "pycharm|PyCharm Community (tar.gz)|res_pycharm||Editors & IDEs"
  "studio|Android Studio (tar.gz)|res_androidstudio|iran|Editors & IDEs"
  "toolbox|JetBrains Toolbox (tar.gz)|res_toolbox||Editors & IDEs"
  "zed|Zed (tar.gz)|res_zed||Editors & IDEs"
  "sublime|Sublime Text (deb)|res_sublime||Editors & IDEs"
  "cursor|Cursor (deb)|res_cursor|iran|Editors & IDEs"
  "eclipse|Eclipse IDE installer (tar.gz)|res_eclipse|iran|Editors & IDEs"
  "atom|Atom (deb, discontinued)|res_atom||Editors & IDEs"
  "v2rayn|v2rayN (deb)|res_v2rayn||VPN & proxy"
  "hiddify|Hiddify (deb)|res_hiddify||VPN & proxy"
  "singbox|sing-box (tar.gz)|res_singbox||VPN & proxy"
  "nekoray|nekoray (deb, discontinued)|res_nekoray||VPN & proxy"
  "chrome|Google Chrome (deb)|res_chrome||Browsers"
  "firefox|Firefox (tar.xz)|res_firefox||Browsers"
  "brave|Brave Browser (deb)|res_brave||Browsers"
  "dbeaver|DBeaver CE (deb)|res_dbeaver||Databases, servers & APIs"
  "beekeeper|Beekeeper Studio (deb)|res_beekeeper||Databases, servers & APIs"
  "compass|MongoDB Compass (deb)|res_compass||Databases, servers & APIs"
  "postman|Postman (tar.gz)|res_postman||Databases, servers & APIs"
  "bruno|Bruno (deb)|res_bruno||Databases, servers & APIs"
  "insomnia|Insomnia (deb)|res_insomnia||Databases, servers & APIs"
  "xampp|XAMPP (installer)|res_xampp|iran|Databases, servers & APIs"
  "lazygit|lazygit (tar.gz)|res_lazygit||Terminal & CLI"
  "gh|GitHub CLI (deb)|res_gh||Terminal & CLI"
  "tabby|Tabby terminal (deb)|res_tabby||Terminal & CLI"
  "adb|Android platform-tools (zip)|res_adb|iran|Terminal & CLI"
  "telegram|Telegram Desktop (tar.xz)|res_telegram|iran|Other apps"
  "slack|Slack (deb)|res_slack||Other apps"
  "discord|Discord (deb)|res_discord|iran|Other apps"
  "bitwarden|Bitwarden (deb)|res_bitwarden||Other apps"
  "obsidian|Obsidian (deb)|res_obsidian||Other apps"
  "7zip|7-Zip (7zz CLI, tar.xz)|res_7zip||Other apps"
  "rar|RAR / UNRAR CLI (tar.gz)|res_rar||Other apps"
)
# PHP and Python are not in the Linux list on purpose: php.net/python.org only
# ship source tarballs for Linux — install them with apt/dnf instead. pgAdmin is
# Windows-only here for the same reason: postgresql.org's FTP carries no linux
# directory, since pgAdmin ships Linux through its own apt/yum repo.

res_node() {
  # index.tab column 10 is the LTS codename ("-" for non-LTS releases);
  # /dist/latest/ would give the *current* line, not LTS.
  local ver
  ver=$(curl -fsSL -m 30 "https://nodejs.org/dist/index.tab" \
    | awk -F'\t' 'NR>1 && $10 != "-" {print $1; exit}') || return 1
  [ -n "${ver}" ] || return 1
  echo "https://nodejs.org/dist/${ver}/node-${ver}-linux-${ARCH}.tar.xz"
}

sha_node() {
  curl -fsSL -m 30 "${1%/*}/SHASUMS256.txt" | grep -F " ${1##*/}" | head -1 | grep -oE '^[a-f0-9]{64}'
}

res_go() {
  local ver a=amd64
  [ "${ARCH}" = "arm64" ] && a=arm64
  ver=$(curl -fsSL -m 30 "https://go.dev/dl/?mode=json" | grep -o '"version": *"go[0-9.]*"' | head -1 | grep -o 'go[0-9.]*') || return 1
  [ -n "${ver}" ] || return 1
  echo "https://go.dev/dl/${ver}.linux-${a}.tar.gz"
}

sha_go() {
  # The same JSON the resolver reads carries a per-file sha256.
  curl -fsSL -m 30 "https://go.dev/dl/?mode=json" | grep -A 5 "\"${1##*/}\"" \
    | grep -o '"sha256": *"[a-f0-9]*"' | head -1 | grep -oE '[a-f0-9]{64}'
}

res_vscode() {
  echo "https://update.code.visualstudio.com/latest/linux-deb-x64/stable"
}

res_dbeaver() {
  echo "https://dbeaver.io/files/dbeaver-ce_latest_amd64.deb"
}

res_postman() {
  echo "https://dl.pstmn.io/download/latest/linux_64"
}

res_bruno() {
  local p='amd64_linux\.deb$'
  [ "${ARCH}" = "arm64" ] && p='arm64_linux\.deb$'
  gh_latest_asset "usebruno/bruno" "${p}"
}

res_insomnia() {
  # x64 only on Linux — the .deb carries no arch in its name. The same release
  # also ships Insomnia.Core-nsis-<ver>.exe, which the .deb pattern excludes.
  gh_latest_asset "Kong/insomnia" '/Insomnia\.Core-[0-9.]+\.deb$'
}

res_beekeeper() {
  # The same release ships .snap next to .deb; the $ anchor keeps them apart.
  local p='_amd64\.deb$'
  [ "${ARCH}" = "arm64" ] && p='_arm64\.deb$'
  gh_latest_asset "beekeeper-studio/beekeeper-studio" "${p}"
}

res_compass() {
  # The download-center feed lists the readonly and isolated editions plus the
  # next beta alongside the stable build; only the stable one has a plain
  # numeric _id. The download URL is predictable from that version.
  local v
  v=$(curl -fsSL -m 30 "https://info-mongodb-com.s3.amazonaws.com/com-download-center/compass.json" \
    | grep -oE '"_id":"[0-9]+\.[0-9]+\.[0-9]+"' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | sort -V | tail -1) || return 1
  [ -n "${v}" ] || return 1
  echo "https://downloads.mongodb.com/compass/mongodb-compass_${v}_amd64.deb"
}

res_telegram() {
  echo "https://telegram.org/dl/desktop/linux"
}

res_toolbox() {
  curl -fsSL -m 30 "https://data.services.jetbrains.com/products/releases?code=TBA&latest=true&type=release" \
    | grep -o '"linux":{"link":"[^"]*"' | head -1 | cut -d'"' -f6
}

# $1 = owner/repo, $2 = extended-regex the asset URL must match
gh_latest_asset() {
  curl -fsSL -m 30 "https://api.github.com/repos/$1/releases/latest" \
    | grep -o '"browser_download_url": *"[^"]*"' | cut -d'"' -f4 | grep -E "$2" | head -1
}

# $1 = JetBrains product code (IIC, PS, WS, ...)
jb_linux() {
  curl -fsSL -m 30 "https://data.services.jetbrains.com/products/releases?code=$1&latest=true&type=release" \
    | grep -o '"linux":{"link":"[^"]*"' | head -1 | cut -d'"' -f6
}

res_lazygit() {
  local p='[Ll]inux_x86_64\.tar\.gz$'
  [ "${ARCH}" = "arm64" ] && p='[Ll]inux_arm64\.tar\.gz$'
  gh_latest_asset "jesseduffield/lazygit" "${p}"
}

res_chrome() {
  echo "https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb"
}

res_idea() { jb_linux IIC; }
res_phpstorm() { jb_linux PS; }
res_webstorm() { jb_linux WS; }
res_pycharm() { jb_linux PCC; }

res_zed() {
  local a=x86_64
  [ "${ARCH}" = "arm64" ] && a=aarch64
  gh_latest_asset "zed-industries/zed" "zed-linux-${a}\.tar\.gz$"
}

res_sublime() {
  # The download page carries the build number in the .deb link; the same
  # number names every platform's file.
  local b
  b=$(curl -fsSL -m 30 "https://www.sublimetext.com/download" \
    | grep -oE 'sublime-text_build-[0-9]+_amd64\.deb' | grep -oE '[0-9]+' | head -1) || return 1
  [ -n "${b}" ] || return 1
  echo "https://download.sublimetext.com/sublime-text_build-${b}_amd64.deb"
}

res_cursor() {
  local plat="linux-x64"
  [ "${ARCH}" = "arm64" ] && plat="linux-arm64"
  curl -fsSL -m 30 "https://www.cursor.com/api/download?platform=${plat}&releaseTrack=stable" \
    | grep -o '"debUrl": *"[^"]*"' | head -1 | cut -d'"' -f4
}

res_jdk() {
  # Adoptium API: newest LTS, then that release's package link. The "package"
  # block pairs the archive link with its checksum (the "installer" block that
  # follows is a different file) — sed to the block so they can't mismatch.
  local lts a=x64
  [ "${ARCH}" = "arm64" ] && a=aarch64
  lts=$(curl -fsSL -m 30 "https://api.adoptium.net/v3/info/available_releases" \
    | grep -o '"most_recent_lts": *[0-9]*' | grep -o '[0-9]*$') || return 1
  [ -n "${lts}" ] || return 1
  curl -fsSL -m 30 "https://api.adoptium.net/v3/assets/latest/${lts}/hotspot?os=linux&architecture=${a}&image_type=jdk" \
    | sed -n '/"package"/,/}/p' | grep -o '"link": *"[^"]*"' | head -1 | cut -d'"' -f4
}

sha_jdk() {
  local lts a=x64
  [ "${ARCH}" = "arm64" ] && a=aarch64
  lts=$(curl -fsSL -m 30 "https://api.adoptium.net/v3/info/available_releases" \
    | grep -o '"most_recent_lts": *[0-9]*' | grep -o '[0-9]*$') || return 1
  curl -fsSL -m 30 "https://api.adoptium.net/v3/assets/latest/${lts}/hotspot?os=linux&architecture=${a}&image_type=jdk" \
    | sed -n '/"package"/,/}/p' | grep -o '"checksum": *"[a-f0-9]*"' | head -1 | grep -oE '[a-f0-9]{64}'
}

res_maven() {
  # GitHub releases/latest can return an RC (hit live: maven-3.10.0-rc-1);
  # dlcdn only carries real releases, so parse its directory listing.
  local v
  v=$(curl -fsSL -m 30 "https://dlcdn.apache.org/maven/maven-3/" \
    | grep -oE 'href="3\.[0-9.]+/"' | grep -oE '3\.[0-9.]+' | sort -V | tail -1) || return 1
  [ -n "${v}" ] || return 1
  echo "https://dlcdn.apache.org/maven/maven-3/${v}/binaries/apache-maven-${v}-bin.tar.gz"
}

sha_maven() {
  # Apache publishes .sha512 next to the archive.
  curl -fsSL -m 30 "$1.sha512" | grep -oE '[a-f0-9]{128}' | head -1
}

res_gradle() {
  curl -fsSL -m 30 "https://services.gradle.org/versions/current" \
    | grep -o '"downloadUrl" *: *"[^"]*"' | head -1 | cut -d'"' -f4
}

sha_gradle() {
  curl -fsSL -m 30 "https://services.gradle.org/versions/current" \
    | grep -o '"checksum" *: *"[a-f0-9]*"' | head -1 | grep -oE '[a-f0-9]{64}'
}

res_hiddify() {
  gh_latest_asset "hiddify/hiddify-app" 'Hiddify-Debian-x64\.deb$'
}

res_singbox() {
  # Plain -linux-<arch>.tar.gz only; the same release also ships -glibc/-musl
  # variants the $ anchor excludes.
  local a=amd64
  [ "${ARCH}" = "arm64" ] && a=arm64
  gh_latest_asset "SagerNet/sing-box" "linux-${a}\.tar\.gz$"
}

res_adb() {
  echo "https://dl.google.com/android/repository/platform-tools-latest-linux.zip"
}

res_slack() {
  # Slack has no scrapeable Linux release page (it's JS-rendered), but the
  # Windows download redirect carries the current version and both platforms
  # ship in lockstep — construct the deb URL from it (verified live).
  local v
  v=$(curl -fsIL -m 30 -o /dev/null -w '%{url_effective}' "https://slack.com/ssb/download-win64" \
    | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1) || return 1
  [ -n "${v}" ] || return 1
  echo "https://downloads.slack-edge.com/desktop-releases/linux/x64/${v}/slack-desktop-${v}-amd64.deb"
}

res_discord() {
  echo "https://discord.com/api/download?platform=linux&format=deb"
}

res_eclipse() {
  # Stable "latest" path for the Eclipse Installer (bundled JRE).
  echo "https://download.eclipse.org/oomph/products/latest/eclipse-inst-jre-linux64.tar.gz"
}

res_atom() {
  # Upstream sunset Dec 2022; the archived repo still serves the last release.
  gh_latest_asset "atom/atom" 'atom-amd64\.deb$'
}

res_firefox() {
  echo "https://download.mozilla.org/?product=firefox-latest-ssl&os=linux64&lang=en-US"
}

res_brave() {
  gh_latest_asset "brave/brave-browser" 'brave-browser_[0-9.]+_amd64\.deb$'
}

res_bitwarden() {
  # bitwarden/clients releases several products from one repo; "latest" may be
  # a browser/CLI release, so scan the list for the newest desktop- tag.
  curl -fsSL -m 30 "https://api.github.com/repos/bitwarden/clients/releases?per_page=20" \
    | grep -o '"browser_download_url": *"[^"]*"' | cut -d'"' -f4 \
    | grep -E 'desktop-v[^/]*/Bitwarden-[0-9.]+-amd64\.deb$' | head -1
}

res_obsidian() {
  gh_latest_asset "obsidianmd/obsidian-releases" 'obsidian_[0-9.]+_amd64\.deb$'
}

res_gh() {
  local p='linux_amd64\.deb$'
  [ "${ARCH}" = "arm64" ] && p='linux_arm64\.deb$'
  gh_latest_asset "cli/cli" "${p}"
}

sha_gh() {
  # checksums.txt sits in the same release, named with the version.
  local name="${1##*/}" ver
  ver=$(echo "${name}" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
  [ -n "${ver}" ] || return 1
  curl -fsSL -m 30 "${1%/*}/gh_${ver}_checksums.txt" \
    | grep -F " ${name}" | head -1 | grep -oE '^[a-f0-9]{64}'
}

res_7zip() {
  # The download page lists the newest version first and keeps older ones
  # below it, so the first match is the current release.
  local f
  f=$(curl -fsSL -m 30 "https://www.7-zip.org/download.html" \
    | grep -oE "7z[0-9]+-linux-${ARCH}\.tar\.xz" | head -1) || return 1
  [ -n "${f}" ] || return 1
  echo "https://www.7-zip.org/a/${f}"
}

res_rar() {
  # WinRAR's GUI is Windows-only; on Linux RARLAB ships the rar/unrar
  # command-line tools, x64 only.
  local f
  f=$(curl -fsSL -m 30 "https://www.rarlab.com/download.htm" \
    | grep -oE 'rarlinux-x64-[0-9]+\.tar\.gz' | head -1) || return 1
  [ -n "${f}" ] || return 1
  echo "https://www.rarlab.com/rar/${f}"
}

res_tabby() {
  gh_latest_asset "Eugeny/tabby" 'linux-x64\.deb$'
}

res_xampp() {
  command -v python3 &>/dev/null || { echo -e "${RED}python3 is required to parse the XAMPP releases feed.${NC}" > /dev/tty; return 1; }
  curl -fsSL -m 30 "https://sourceforge.net/projects/xampp/best_release.json" | python3 -c '
import json, sys
u = json.load(sys.stdin)["platform_releases"]["linux"]["url"]
print(u.replace("http://", "https://", 1))
' 2>/dev/null
}

res_v2rayn() {
  gh_latest_asset "2dust/v2rayN" 'v2rayN-linux-64\.deb$'
}

res_nekoray() {
  gh_latest_asset "MatsuriDayo/nekoray" 'debian-x64\.deb$'
}

res_androidstudio() {
  local path
  path=$(curl -fsSL -m 30 "https://developer.android.com/studio" \
    | grep -o 'ide-zips/[^"]*-linux\.tar\.gz' | head -1) || return 1
  [ -n "${path}" ] || return 1
  echo "https://dl.google.com/dl/android/studio/${path}"
}

res_flutter() {
  command -v python3 &>/dev/null || { echo -e "${RED}python3 is required to parse the Flutter releases feed.${NC}" > /dev/tty; return 1; }
  curl -fsSL -m 30 "https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json" | python3 -c '
import json, sys
d = json.load(sys.stdin)
h = d["current_release"]["stable"]
r = next(x for x in d["releases"] if x["hash"] == h and x["channel"] == "stable")
print(d["base_url"] + "/" + r["archive"])
' 2>/dev/null
}

sha_flutter() {
  command -v python3 &>/dev/null || return 1
  curl -fsSL -m 30 "https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json" | python3 -c '
import json, sys
u = sys.argv[1]
d = json.load(sys.stdin)
for r in d["releases"]:
    if u.endswith(r["archive"]):
        print(r.get("sha256", ""))
        break
' "$1" 2>/dev/null
}

human_size() {
  local b="$1"
  if [ -z "${b}" ] || ! [[ "${b}" =~ ^[0-9]+$ ]]; then
    echo "unknown size"
  elif [ "${b}" -ge 1048576 ]; then
    echo "$((b / 1048576)) MB"
  else
    echo "$((b / 1024)) KB"
  fi
}

# $1 = file, $2 = official checksum (64 hex = SHA-256, 128 hex = SHA-512)
verify_sum() {
  local actual algo=SHA-256 sum=sha256sum
  if [ "${#2}" -eq 128 ]; then algo=SHA-512; sum=sha512sum; fi
  actual=$(${sum} "$1" | cut -d' ' -f1)
  if [ "${actual}" = "$2" ]; then
    echo -e "  ${GREEN}${algo} verified against the official checksum${NC}"
  else
    echo -e "  ${RED}${algo} MISMATCH against the official checksum!${NC}"
    echo -e "  ${RED}expected: $2${NC}"
    echo -e "  ${RED}got:      ${actual}${NC}"
    echo -e "  ${RED}The file is corrupt or tampered with — delete it and re-download.${NC}"
  fi
}

# $1 = url, $2 = official checksum to verify against ("" = none published)
download() {
  local url="$1" expected="${2:-}" final headers file size rc
  DL_FILE=""
  echo "Resolving final URL..."
  final=$(curl -fsIL -m 30 -o /dev/null -w '%{url_effective}' "${url}" 2>/dev/null) || final="${url}"
  headers=$(curl -fsIL -m 30 "${final}" 2>/dev/null) || headers=""
  # Content-Disposition wins: GitHub asset redirects end in an opaque UUID
  # path, with the real filename only in this header.
  file=$(printf '%s' "${headers}" | grep -i 'content-disposition:' | tail -1 \
    | sed -n 's/.*filename="\{0,1\}\([^";]*\).*/\1/p' | tr -d '\r')
  [ -n "${file}" ] || file=$(basename "${final%%\?*}")
  [ -n "${file}" ] && [ "${file}" != "/" ] || file="download.bin"
  size=$(printf '%s' "${headers}" | grep -i '^content-length:' | tail -1 | tr -dc '0-9') || size=""
  echo -e "  URL:  ${final}"
  echo -e "  File: ${file}  ($(human_size "${size}"))"
  if [ -f "${file}" ] && [ -n "${size}" ] && [ "$(stat -c%s "${file}" 2>/dev/null)" = "${size}" ]; then
    echo -e "${GREEN}Already fully downloaded: $(pwd)/${file}${NC}"
    echo "  SHA-256: $(sha256sum "${file}" | cut -d' ' -f1)"
    [ -n "${expected}" ] && verify_sum "${file}" "${expected}"
    DL_FILE="${file}"
    return 0
  fi
  set +e
  curl -fL -C - --retry 3 --retry-delay 2 -o "${file}" "${final}"
  rc=$?
  set -e
  if [ ${rc} -eq 33 ] && [ -f "${file}" ]; then
    echo -e "${GREEN}File was already complete.${NC}"
    rc=0
  fi
  if [ ${rc} -ne 0 ]; then
    echo -e "${RED}Download failed (curl exit ${rc}). Re-running the same choice resumes"
    echo -e "from where it stopped. If the host rejects your IP, turn your proxy on first.${NC}"
    return 0
  fi
  echo -e "${GREEN}Saved: $(pwd)/${file}${NC}"
  echo "  SHA-256: $(sha256sum "${file}" | cut -d' ' -f1)"
  [ -n "${expected}" ] && verify_sum "${file}" "${expected}"
  DL_FILE="${file}"
}

# One-line "now what?" per tool — the downloaded formats differ (deb, tar
# to extract and run, tar to put on PATH, .run installer), so say how to
# install this particular file. $1 = tool id, uses ${DL_FILE} from download().
install_hint() {
  local f="${DL_FILE}"
  echo ""
  echo -e "${BOLD}To install:${NC}"
  case "$1" in
    vscode|chrome|brave|dbeaver|tabby|v2rayn|nekoray|bitwarden|obsidian|atom|sublime|cursor|hiddify|slack|discord|bruno|insomnia|compass|beekeeper|gh)
      echo "  sudo apt install ./${f}" ;;
    jdk)
      echo "  sudo mkdir -p /opt/java && sudo tar -xzf '${f}' -C /opt/java"
      echo "  then set JAVA_HOME=/opt/java/<unpacked dir> and add \$JAVA_HOME/bin to your PATH" ;;
    maven)
      echo "  sudo tar -xzf '${f}' -C /opt"
      echo "  then add /opt/apache-maven-*/bin to your PATH (needs a JDK)" ;;
    gradle)
      echo "  sudo unzip -d /opt '${f}'"
      echo "  then add /opt/gradle-*/bin to your PATH (needs a JDK)" ;;
    singbox)
      echo "  tar -xzf '${f}' && sudo install sing-box-*/sing-box /usr/local/bin" ;;
    adb)
      echo "  unzip '${f}' -d ~/Android"
      echo "  then add ~/Android/platform-tools to your PATH (adb, fastboot)" ;;
    node)
      echo "  sudo tar -C /opt -xf '${f}'"
      echo "  then add /opt/node-*/bin to your PATH" ;;
    go)
      echo "  sudo rm -rf /usr/local/go && sudo tar -C /usr/local -xzf '${f}'"
      echo "  then add /usr/local/go/bin to your PATH" ;;
    flutter)
      echo "  tar -xf '${f}' -C ~/   (somewhere without spaces, not /opt)"
      echo "  then add ~/flutter/bin to your PATH" ;;
    idea|phpstorm|webstorm|pycharm)
      echo "  sudo tar -xzf '${f}' -C /opt"
      echo "  then run /opt/<unpacked dir>/bin/*.sh (it offers a desktop entry on first run)" ;;
    studio)
      echo "  sudo tar -xzf '${f}' -C /opt"
      echo "  then run /opt/android-studio/bin/studio.sh" ;;
    toolbox)
      echo "  tar -xzf '${f}' && run the extracted jetbrains-toolbox binary once"
      echo "  (it installs itself into ~/.local and adds a menu entry)" ;;
    zed)
      echo "  tar -xf '${f}' && run zed.app/bin/zed"
      echo "  (or move zed.app to ~/.local/ and symlink the binary onto your PATH)" ;;
    eclipse)
      echo "  tar -xzf '${f}' && run eclipse-installer/eclipse-inst"
      echo "  (the installer then lets you pick the Eclipse package to install)" ;;
    postman)
      echo "  sudo tar -xzf '${f}' -C /opt"
      echo "  then run /opt/Postman/Postman" ;;
    firefox)
      echo "  sudo tar -xf '${f}' -C /opt"
      echo "  then run /opt/firefox/firefox" ;;
    telegram)
      echo "  sudo tar -xf '${f}' -C /opt"
      echo "  then run /opt/Telegram/Telegram (it adds a desktop entry itself)" ;;
    lazygit)
      echo "  tar -xzf '${f}' lazygit && sudo install lazygit /usr/local/bin" ;;
    7zip)
      echo "  tar -xf '${f}' 7zz && sudo install 7zz /usr/local/bin"
      echo "  (7zz is the standalone CLI - 7-Zip has no Linux GUI)" ;;
    rar)
      echo "  tar -xzf '${f}' && cd rar && sudo make"
      echo "  (installs the rar and unrar binaries; unrar is free, rar is trialware)" ;;
    xampp)
      echo "  chmod +x '${f}' && sudo ./'${f}'" ;;
    *)
      echo "  (no hint for this tool)" ;;
  esac
}

# One probe per distinct download host, so you can see up front which sources
# need the proxy. curl honors http_proxy/https_proxy from the environment, so
# this tests whatever path a real download would take.
test_menu() {
  local url res code t
  echo -e "${BOLD}Testing download sources (proxy env vars honored, if set)...${NC}"
  for url in \
    "https://nodejs.org" \
    "https://go.dev" \
    "https://update.code.visualstudio.com/api/releases/stable" \
    "https://dbeaver.io" \
    "https://dl.pstmn.io" \
    "https://telegram.org" \
    "https://download.jetbrains.com" \
    "https://api.github.com" \
    "https://dl.google.com" \
    "https://storage.googleapis.com" \
    "https://download.mozilla.org" \
    "https://download.eclipse.org" \
    "https://dlcdn.apache.org" \
    "https://services.gradle.org" \
    "https://download.sublimetext.com" \
    "https://downloads.cursor.com" \
    "https://downloads.slack-edge.com" \
    "https://discord.com" \
    "https://downloads.mongodb.com" \
    "https://www.7-zip.org" \
    "https://www.rarlab.com" \
    "https://downloads.sourceforge.net"; do
    res=$(curl -sS -m 10 -o /dev/null -w '%{http_code} %{time_total}' "${url}" 2>/dev/null) || res=""
    code="${res%% *}"
    t="${res##* }"
    if [ -n "${code}" ] && [ "${code}" != "000" ]; then
      printf '  %b%-45s reachable%b   %ss  (HTTP %s)\n' "${GREEN}" "${url}" "${NC}" "${t}" "${code}"
    else
      printf '  %b%-45s unreachable%b\n' "${RED}" "${url}" "${NC}"
    fi
  done
}

fetch_tool() {
  local resolver="$1" name="$2" iran="$3" id="$4" url expected=""
  echo ""
  echo -e "${BOLD}${name}${NC}"
  if [ "${iran}" = "iran" ]; then
    echo -e "${YELLOW}This source rejects Iranian IPs. If the download 403s, enable your proxy"
    echo -e "first (proxy-switch → shell env), then re-run.${NC}"
  fi
  echo "Finding the latest version..."
  url=$("${resolver}") || url=""
  if [ -z "${url}" ]; then
    echo -e "${RED}Could not resolve the latest version. The source may be unreachable from"
    echo -e "your network — try again with the proxy enabled.${NC}"
    return 0
  fi
  # Tools whose source publishes an official checksum have a sha_<id> function;
  # verify against it instead of just printing the hash.
  if declare -F "sha_${id}" >/dev/null; then
    echo "Fetching the official checksum..."
    expected=$("sha_${id}" "${url}" 2>/dev/null) || expected=""
    if ! [[ "${expected}" =~ ^[a-f0-9]{64}$|^[a-f0-9]{128}$ ]]; then
      expected=""
      echo -e "${YELLOW}Could not fetch the official checksum — downloading without verification.${NC}"
    fi
  fi
  download "${url}" "${expected}"
  if [ -n "${DL_FILE}" ]; then
    install_hint "${id}"
  fi
}

while true; do
  echo ""
  echo -e "${BOLD}${CYAN}Get — dev tool downloader${NC}"
  echo -e "${CYAN}=========================${NC}"
  PREV_CAT=""
  for i in "${!TOOLS[@]}"; do
    IFS='|' read -r id name resolver iran cat <<<"${TOOLS[$i]}"
    if [ "${cat}" != "${PREV_CAT}" ]; then
      echo -e "\n${BOLD}${cat}${NC}"
      PREV_CAT="${cat}"
    fi
    if [ "${iran}" = "iran" ]; then
      printf '  %2d) %-32s %b(needs proxy from Iran)%b\n' "$((i + 1))" "${name}" "${YELLOW}" "${NC}"
    else
      printf '  %2d) %s\n' "$((i + 1))" "${name}"
    fi
  done
  echo ""
  echo "t) Test source reachability"
  echo "0) Exit"
  printf '%s' "${YELLOW}Your choice [0-${#TOOLS[@]},t]: ${NC}"
  read -r CHOICE < /dev/tty

  if [ "${CHOICE}" = "0" ]; then
    echo "Bye."
    exit 0
  elif [ "${CHOICE}" = "t" ] || [ "${CHOICE}" = "T" ]; then
    test_menu || true
  elif [[ "${CHOICE}" =~ ^[0-9]+$ ]] && [ "${CHOICE}" -ge 1 ] && [ "${CHOICE}" -le ${#TOOLS[@]} ]; then
    IFS='|' read -r id name resolver iran cat <<<"${TOOLS[$((CHOICE - 1))]}"
    fetch_tool "${resolver}" "${name}" "${iran}" "${id}" || true
    # Pause before redrawing the menu, so the install hint and SHA-256
    # don't scroll out of view.
    echo ""
    echo "1) Download another tool"
    echo "0) Exit"
    printf '%s' "${YELLOW}Your choice [0-1]: ${NC}"
    read -r NEXT < /dev/tty
    if [ "${NEXT}" = "0" ]; then
      echo "Bye."
      exit 0
    fi
  else
    echo -e "${RED}Invalid choice.${NC}"
  fi
done
