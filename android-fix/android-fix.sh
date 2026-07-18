#!/usr/bin/env bash

# =============================================================================
# Android Fix — unbreak Gradle/Android/Flutter builds on Iranian networks.
# dl.google.com, maven.google.com and pub.dev storage reject Iranian IPs, so
# Gradle sync and 'flutter pub get' fail with 403. This script installs a
# USER-LEVEL Gradle init script (~/.gradle/init.d/iran-mirrors.gradle) that
# adds Iranian/Aliyun mirrors to every project on the machine without touching
# any project files, and can point Flutter at an Iranian pub mirror via the
# PUB_HOSTED_URL / FLUTTER_STORAGE_BASE_URL environment variables.
# Also offers: pointing a project's gradle-wrapper.properties at a
# distribution mirror (Myket/TarazERP), a Gradle-only proxy
# (~/.gradle/gradle.properties), and a Maven (~/.m2/settings.xml) central
# mirror. Everything is reversible.
# Usage: bash android-fix.sh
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

INIT_FILE="${HOME}/.gradle/init.d/iran-mirrors.gradle"
PROPS_FILE="${HOME}/.gradle/gradle.properties"
M2_FILE="${HOME}/.m2/settings.xml"
BACKUP_DIR="${HOME}/.android-fix-backups"
PROPS_MARK_S="# >>> android-fix proxy >>>"
PROPS_MARK_E="# <<< android-fix proxy <<<"
# proxy-switch manages the same file with its own markers — recognize and
# replace/remove its block too, so the two scripts stay in sync.
PROPS_PS_MARK_S="# >>> proxy-switch gradle >>>"
PROPS_PS_MARK_E="# <<< proxy-switch gradle <<<"
WRAPPER_OFFICIAL="services.gradle.org/distributions"
MAVEN_MIRRORS=(
  "Kargadan|https://mirror.kargadan.ir/repository/maven-central-group/"
  "Runflare|https://mirror-maven.runflare.com/maven2"
  "TarazERP|https://maven.tarazerp.ir"
  "PUB-AZS|https://pub-azs.ir/api/mavens/"
)

MIRRORS=(
  "Myket|https://maven.myket.ir"
  "DevNeeds|https://maven.devneeds.ir"
  "IranRepo|https://gradle.iranrepo.ir"
  "Kargadan|https://mirror.kargadan.ir/repository/gradle-group/"
  "Runflare|https://mirror-maven.runflare.com/maven2"
  "TarazERP|https://maven.tarazerp.ir"
  "PUB-AZS|https://pub-azs.ir/api/mavens/"
  "ITO|https://archive.ito.gov.ir/gradle/maven-plugin/"
  "Aliyun-public|https://maven.aliyun.com/repository/public"
  "Aliyun-google|https://maven.aliyun.com/repository/google"
  "Aliyun-plugin|https://maven.aliyun.com/repository/gradle-plugin"
)

PUB_MIRRORS=(
  "Runflare-pub|https://mirror-flutter.runflare.com|https://storage.flutter-io.cn"
  "TarazERP|https://pub.tarazerp.ir|https://flutter.tarazerp.ir"
  "PUB-AZS|https://pub-azs.ir|https://pub-azs.ir"
)
FLUTTER_MARK_S="# >>> android-fix flutter >>>"
FLUTTER_MARK_E="# <<< android-fix flutter <<<"
STORAGE_DEFAULT="https://storage.flutter-io.cn"

WRAPPER_MIRRORS=(
  "Myket|maven.myket.ir/gradle/distributions"
  "TarazERP|flutter.tarazerp.ir/gradle/distributions"
)

confirm() {
  local ans
  printf '%s' "${YELLOW}$1 [y/N]: ${NC}"
  read -r ans < /dev/tty
  case "${ans}" in
    y|Y) return 0 ;;
    *) return 1 ;;
  esac
}

ask() {
  local var
  printf '%s' "${YELLOW}$1: ${NC}" > /dev/tty
  read -r var < /dev/tty
  echo "${var}"
}

backup_file() {
  local src="$1" label="$2" stamp dest
  mkdir -p "${BACKUP_DIR}"
  stamp=$(date +%Y%m%d-%H%M%S)
  dest="${BACKUP_DIR}/${label}.${stamp}.bak"
  cp "${src}" "${dest}"
  echo -e "${GREEN}Backed up your existing file to: ${dest}${NC}"
}

list_backups() {
  local pattern="$1" f base stamp i n
  local matches=()
  [ -d "${BACKUP_DIR}" ] || return 1
  for f in "${BACKUP_DIR}/${pattern}".*.bak; do
    [ -f "${f}" ] || continue
    matches+=("${f}")
  done
  n="${#matches[@]}"
  [ "${n}" -gt 0 ] || return 1
  # filenames embed a sortable timestamp and the glob returns them oldest
  # first; walk it backwards so option 1 is always the most recent backup
  for ((i = n - 1; i >= 0; i--)); do
    base=$(basename "${matches[$i]}")
    stamp="${base%.bak}"; stamp="${stamp##*.}"
    printf '%d) %s  (%s-%s-%s %s:%s)\n' "$((n - i))" "${base}" \
      "${stamp:0:4}" "${stamp:4:2}" "${stamp:6:2}" "${stamp:9:2}" "${stamp:11:2}"
  done
  return 0
}

restore_backup() {
  local label="$1" dest="$2" f choice n picked=""
  local matches=()
  if ! list_backups "${label}"; then
    echo -e "${GREEN}No backups found for ${label}.${NC}"
    return 0
  fi
  choice=$(ask "Backup number to restore (0 = cancel)")
  [ "${choice}" = "0" ] && return 0
  [[ "${choice}" =~ ^[0-9]+$ ]] || { echo -e "${RED}Invalid choice.${NC}"; return 0; }
  for f in "${BACKUP_DIR}/${label}".*.bak; do
    [ -f "${f}" ] || continue
    matches+=("${f}")
  done
  n="${#matches[@]}"
  if [ "${choice}" -ge 1 ] && [ "${choice}" -le "${n}" ]; then
    picked="${matches[$((n - choice))]}"
  fi
  [ -n "${picked}" ] || { echo -e "${RED}No such backup.${NC}"; return 0; }
  mkdir -p "$(dirname "${dest}")"
  cp "${picked}" "${dest}"
  echo -e "${GREEN}Restored ${dest} from $(basename "${picked}").${NC}"
}

show_status() {
  echo ""
  echo -e "${CYAN}─── Status ──────────────────────────────────────────${NC}"
  if [ -f "${INIT_FILE}" ]; then
    echo -e "  Gradle mirrors (init script):  ${GREEN}installed${NC}"
  else
    echo "  Gradle mirrors (init script):  not installed"
  fi
  if [ -n "$(sed -n 's/^systemProp.https.proxyHost=\(.*\)$/\1/p' "${PROPS_FILE}" 2>/dev/null | head -1)" ]; then
    echo -e "  Gradle proxy:                  ${GREEN}on${NC}  ($(sed -n 's/^systemProp.https.proxyHost=\(.*\)$/\1/p' "${PROPS_FILE}" | head -1):$(sed -n 's/^systemProp.https.proxyPort=\(.*\)$/\1/p' "${PROPS_FILE}" | head -1))"
  else
    echo "  Gradle proxy:                  off"
  fi
  if grep -qF "android-fix-central" "${M2_FILE}" 2>/dev/null; then
    echo -e "  Maven central mirror:          ${GREEN}installed${NC}"
  else
    echo "  Maven central mirror:          not installed"
  fi
  local fl
  fl=$(flutter_current)
  if [ -n "${fl}" ]; then
    echo -e "  Flutter pub mirror:            ${GREEN}on${NC}  (${fl})"
  else
    echo "  Flutter pub mirror:            off"
  fi
  echo -e "${CYAN}─────────────────────────────────────────────────────${NC}"
}

flutter_current() {
  local f
  for f in "${HOME}/.bashrc" "${HOME}/.zshrc"; do
    [ -f "${f}" ] || continue
    if grep -qF "${FLUTTER_MARK_S}" "${f}"; then
      sed -n 's/^export PUB_HOSTED_URL="\(.*\)"$/\1/p' "${f}" | head -1
      return 0
    fi
  done
  echo ""
}

install_mirrors() {
  mkdir -p "$(dirname "${INIT_FILE}")"
  {
    printf 'def MIRRORS = [\n'
    local entry name url
    for entry in "${MIRRORS[@]}"; do
      IFS='|' read -r name url <<<"${entry}"
      printf "    '%s',\n" "${url}"
    done
    printf ']\n'
    cat <<'GROOVY'

// mirrors first, project's own repos as fallback
def injectFirst = { repos ->
    def added = []
    MIRRORS.each { m ->
        added << repos.maven { setUrl(m) }
    }
    repos.removeAll(added)
    repos.addAll(0, added)
}

settingsEvaluated { settings ->
    injectFirst(settings.pluginManagement.repositories)
    try {
        // adding any repository to pluginManagement removes the implicit
        // plugin-portal default, so re-add the portal as a fallback
        settings.pluginManagement.repositories.gradlePluginPortal()
    } catch (Throwable ignored) {
        // the build already declares it
    }
    try {
        injectFirst(settings.dependencyResolutionManagement.repositories)
    } catch (Throwable ignored) {
        // Gradle < 6.8 has no dependencyResolutionManagement
    }
}

// old-style builds without dependencyResolutionManagement
allprojects {
    buildscript {
        repositories {
            MIRRORS.each { m ->
                maven { setUrl(m) }
            }
        }
    }
}
GROOVY
  } > "${INIT_FILE}"
  echo -e "${GREEN}Installed: ${INIT_FILE}${NC}"
  echo "Applies to every Gradle project on this machine on the next sync/build."
  echo "Mirrors are tried first; whatever they don't have falls back to the"
  echo "repositories each project already declares."
  echo -e "${YELLOW}Old projects that declare repositories directly in build.gradle (no"
  echo -e "dependencyResolutionManagement) only get the buildscript/plugin part; add the"
  echo -e "mirrors to that project's repositories block manually if it still 403s.${NC}"
}

remove_mirrors() {
  if [ ! -f "${INIT_FILE}" ]; then
    echo -e "${GREEN}Init script is not installed.${NC}"
    return 0
  fi
  rm -f "${INIT_FILE}"
  echo -e "${GREEN}Removed ${INIT_FILE}.${NC}"
}

patch_wrapper() {
  local proj f i name url choice
  proj=$(ask "Project path (the folder that contains gradlew)")
  [ -n "${proj}" ] || return 0
  f="${proj}/gradle/wrapper/gradle-wrapper.properties"
  if [ ! -f "${f}" ]; then
    echo -e "${RED}${f} not found.${NC}"
    return 0
  fi
  for i in "${!WRAPPER_MIRRORS[@]}"; do
    IFS='|' read -r name url <<<"${WRAPPER_MIRRORS[$i]}"
    if grep -q "${url}" "${f}"; then
      echo -e "${GREEN}Wrapper already points at the ${name} mirror.${NC}"
      return 0
    fi
  done
  if ! grep -q "${WRAPPER_OFFICIAL}" "${f}"; then
    echo -e "${YELLOW}distributionUrl does not point at services.gradle.org — left unchanged:${NC}"
    grep '^distributionUrl' "${f}" || true
    return 0
  fi
  echo "Pick a distribution mirror:"
  for i in "${!WRAPPER_MIRRORS[@]}"; do
    IFS='|' read -r name url <<<"${WRAPPER_MIRRORS[$i]}"
    printf '%d) %-10s https://%s\n' "$((i + 1))" "${name}" "${url}"
  done
  printf '%s' "${YELLOW}Your choice [1-${#WRAPPER_MIRRORS[@]}]: ${NC}"
  read -r choice < /dev/tty
  if ! [[ "${choice}" =~ ^[0-9]+$ ]] || [ "${choice}" -lt 1 ] || [ "${choice}" -gt ${#WRAPPER_MIRRORS[@]} ]; then
    echo -e "${RED}Invalid choice.${NC}"
    return 0
  fi
  IFS='|' read -r name url <<<"${WRAPPER_MIRRORS[$((choice - 1))]}"
  sed -i.bak "s|${WRAPPER_OFFICIAL}|${url}|" "${f}"
  rm -f "${f}.bak"
  echo -e "${GREEN}Done (${name}):${NC}"
  grep '^distributionUrl' "${f}"
}

restore_wrapper() {
  local proj f i name url found=""
  proj=$(ask "Project path (the folder that contains gradlew)")
  [ -n "${proj}" ] || return 0
  f="${proj}/gradle/wrapper/gradle-wrapper.properties"
  if [ ! -f "${f}" ]; then
    echo -e "${RED}${f} not found.${NC}"
    return 0
  fi
  for i in "${!WRAPPER_MIRRORS[@]}"; do
    IFS='|' read -r name url <<<"${WRAPPER_MIRRORS[$i]}"
    if grep -q "${url}" "${f}"; then
      found="yes"
      sed -i.bak "s|${url}|${WRAPPER_OFFICIAL}|" "${f}"
      rm -f "${f}.bak"
    fi
  done
  if [ -z "${found}" ]; then
    echo -e "${GREEN}Wrapper does not use a known mirror; nothing to restore.${NC}"
    return 0
  fi
  echo -e "${GREEN}Restored to services.gradle.org:${NC}"
  grep '^distributionUrl' "${f}"
}

proxy_on() {
  local url bare host port
  echo "This makes Gradle itself use a proxy (covers whatever the mirrors don't,"
  echo "e.g. jitpack or SDK component downloads that go through Gradle)."
  url=$(ask "Proxy URL (e.g. http://127.0.0.1:10809)")
  [ -n "${url}" ] || return 0
  bare="${url#*://}"
  host="${bare%%:*}"
  port="${bare##*:}"
  if [ -z "${host}" ] || [ -z "${port}" ] || ! [[ "${port}" =~ ^[0-9]+$ ]]; then
    echo -e "${RED}Could not parse host:port from '${url}'.${NC}"
    return 0
  fi
  mkdir -p "$(dirname "${PROPS_FILE}")"
  touch "${PROPS_FILE}"
  sed -i.bak "\|^${PROPS_MARK_S}\$|,\|^${PROPS_MARK_E}\$|d; \|^${PROPS_PS_MARK_S}\$|,\|^${PROPS_PS_MARK_E}\$|d" "${PROPS_FILE}"
  rm -f "${PROPS_FILE}.bak"
  {
    printf '%s\n' "${PROPS_MARK_S}"
    printf 'systemProp.http.proxyHost=%s\n' "${host}"
    printf 'systemProp.http.proxyPort=%s\n' "${port}"
    printf 'systemProp.https.proxyHost=%s\n' "${host}"
    printf 'systemProp.https.proxyPort=%s\n' "${port}"
    printf 'systemProp.http.nonProxyHosts=localhost|127.0.0.1|*.ir\n'
    printf 'systemProp.https.nonProxyHosts=localhost|127.0.0.1|*.ir\n'
    printf '%s\n' "${PROPS_MARK_E}"
  } >> "${PROPS_FILE}"
  echo -e "${GREEN}Gradle proxy set (${host}:${port}). Takes effect on the next build; if a"
  echo -e "Gradle daemon is running: ./gradlew --stop${NC}"
  case "${url}" in
    socks*) echo -e "${YELLOW}Note: Gradle's systemProp proxy is HTTP-only; give it your proxy app's HTTP port.${NC}" ;;
  esac
}

proxy_off() {
  if ! grep -qE "^(${PROPS_MARK_S}|${PROPS_PS_MARK_S})\$" "${PROPS_FILE}" 2>/dev/null; then
    if grep -q '^systemProp.https.proxyHost=' "${PROPS_FILE}" 2>/dev/null; then
      echo -e "${YELLOW}Gradle proxy lines exist in ${PROPS_FILE} but weren't added by android-fix or proxy-switch — remove them manually.${NC}"
    else
      echo -e "${GREEN}Gradle proxy is not set.${NC}"
    fi
    return 0
  fi
  sed -i.bak "\|^${PROPS_MARK_S}\$|,\|^${PROPS_MARK_E}\$|d; \|^${PROPS_PS_MARK_S}\$|,\|^${PROPS_PS_MARK_E}\$|d" "${PROPS_FILE}"
  rm -f "${PROPS_FILE}.bak"
  echo -e "${GREEN}Gradle proxy removed. If a Gradle daemon is running: ./gradlew --stop${NC}"
}

maven_mirror() {
  local i name url choice murl installed existing
  installed=""
  grep -qF "android-fix-central" "${M2_FILE}" 2>/dev/null && installed="yes"
  echo ""
  if [ -n "${installed}" ]; then
    existing=$(sed -n 's|.*<url>\(.*\)</url>.*|\1|p' "${M2_FILE}" | head -1)
    echo -e "${CYAN}central is currently mirrored to: ${existing}${NC}"
  fi
  echo -e "${YELLOW}Maven allows only ONE mirror per repository — it redirects 'central' to the"
  echo -e "chosen URL with no fallback (unlike Gradle, which tries a list). Pick one:${NC}"
  for i in "${!MAVEN_MIRRORS[@]}"; do
    IFS='|' read -r name url <<<"${MAVEN_MIRRORS[$i]}"
    printf '%d) %-10s %s\n' "$((i + 1))" "${name}" "${url}"
  done
  echo "m) Enter a mirror URL manually"
  echo "0) Back"
  printf '%s' "${YELLOW}Your choice: ${NC}"
  read -r choice < /dev/tty
  case "${choice}" in
    0) return 0 ;;
    m|M)
      murl=$(ask "Mirror URL for central")
      [ -n "${murl}" ] || return 0
      ;;
    *)
      if [[ "${choice}" =~ ^[0-9]+$ ]] && [ "${choice}" -ge 1 ] && [ "${choice}" -le ${#MAVEN_MIRRORS[@]} ]; then
        IFS='|' read -r name murl <<<"${MAVEN_MIRRORS[$((choice - 1))]}"
      else
        echo -e "${RED}Invalid choice.${NC}"
        return 0
      fi
      ;;
  esac
  if [ -n "${installed}" ]; then
    if [ "$(grep -c '<mirror>' "${M2_FILE}")" = "1" ]; then
      _maven_write "${murl}"
      echo -e "${GREEN}Switched central mirror to ${murl}.${NC}"
    else
      backup_file "${M2_FILE}" "m2-settings"
      _maven_write "${murl}"
      echo -e "${GREEN}central mirror set to ${murl}. Your other <mirror> entries were in the"
      echo -e "backed-up file; restore it with option 9 if you need them back.${NC}"
    fi
    return 0
  fi
  if [ -f "${M2_FILE}" ]; then
    echo -e "${YELLOW}~/.m2/settings.xml already exists and was not created by this script.${NC}"
    confirm "Back it up and replace it with a clean android-fix settings.xml?" || return 0
    backup_file "${M2_FILE}" "m2-settings"
    _maven_write "${murl}"
    echo -e "${GREEN}central mirror set to ${murl}. Restore your old file anytime with option 9.${NC}"
    return 0
  fi
  confirm "Create ~/.m2/settings.xml pointing central at ${murl}?" || return 0
  _maven_write "${murl}"
  echo -e "${GREEN}Created ${M2_FILE} (central -> ${murl}).${NC}"
}

_maven_write() {
  mkdir -p "$(dirname "${M2_FILE}")"
  cat > "${M2_FILE}" <<XML
<settings xmlns="http://maven.apache.org/SETTINGS/1.0.0">
  <mirrors>
    <mirror>
      <id>android-fix-central</id>
      <mirrorOf>central</mirrorOf>
      <url>$1</url>
    </mirror>
  </mirrors>
</settings>
XML
}

maven_mirror_off() {
  if grep -qF "android-fix-central" "${M2_FILE}" 2>/dev/null; then
    if [ "$(grep -c '<mirror>' "${M2_FILE}")" = "1" ]; then
      rm -f "${M2_FILE}"
      echo -e "${GREEN}Removed ${M2_FILE} (it only contained the android-fix mirror).${NC}"
    else
      echo -e "${YELLOW}settings.xml has other <mirror> entries too. Backing it up before"
      echo -e "removing, so nothing is lost:${NC}"
      backup_file "${M2_FILE}" "m2-settings"
      rm -f "${M2_FILE}"
      echo -e "${GREEN}Removed. Restore the backup below if you need those entries.${NC}"
    fi
  else
    echo -e "${GREEN}Maven central mirror is not installed.${NC}"
  fi
  if list_backups "m2-settings" >/dev/null 2>&1; then
    echo ""
    confirm "Restore a previously backed-up settings.xml?" || return 0
    restore_backup "m2-settings" "${M2_FILE}"
  fi
}

flutter_on() {
  local i name url st choice pub storage sdef f rc
  echo ""
  echo "Pick a pub mirror ('flutter pub get' downloads through it):"
  for i in "${!PUB_MIRRORS[@]}"; do
    IFS='|' read -r name url st <<<"${PUB_MIRRORS[$i]}"
    printf '%d) %-13s %s\n' "$((i + 1))" "${name}" "${url}"
  done
  echo "m) Enter a pub mirror URL manually"
  echo "0) Back"
  printf '%s' "${YELLOW}Your choice: ${NC}"
  read -r choice < /dev/tty
  sdef="${STORAGE_DEFAULT}"
  case "${choice}" in
    0) return 0 ;;
    m|M)
      pub=$(ask "Pub mirror URL")
      [ -n "${pub}" ] || return 0
      ;;
    *)
      if [[ "${choice}" =~ ^[0-9]+$ ]] && [ "${choice}" -ge 1 ] && [ "${choice}" -le ${#PUB_MIRRORS[@]} ]; then
        IFS='|' read -r name pub sdef <<<"${PUB_MIRRORS[$((choice - 1))]}"
      else
        echo -e "${RED}Invalid choice.${NC}"
        return 0
      fi
      ;;
  esac
  storage=$(ask "Storage mirror for SDK/engine artifacts (Enter = ${sdef})")
  [ -n "${storage}" ] || storage="${sdef}"
  local wrote=""
  for f in "${HOME}/.bashrc" "${HOME}/.zshrc"; do
    [ -f "${f}" ] || continue
    sed -i.bak "\|^${FLUTTER_MARK_S}\$|,\|^${FLUTTER_MARK_E}\$|d" "${f}"
    rm -f "${f}.bak"
    {
      printf '%s\n' "${FLUTTER_MARK_S}"
      printf 'export PUB_HOSTED_URL="%s"\n' "${pub}"
      printf 'export FLUTTER_STORAGE_BASE_URL="%s"\n' "${storage}"
      printf '%s\n' "${FLUTTER_MARK_E}"
    } >> "${f}"
    wrote="yes"
  done
  if [ -z "${wrote}" ]; then
    # neither rc file exists yet — create the one for the user's shell
    case "$(basename "${SHELL:-}")" in
      zsh) f="${HOME}/.zshrc" ;;
      *) f="${HOME}/.bashrc" ;;
    esac
    {
      printf '%s\n' "${FLUTTER_MARK_S}"
      printf 'export PUB_HOSTED_URL="%s"\n' "${pub}"
      printf 'export FLUTTER_STORAGE_BASE_URL="%s"\n' "${storage}"
      printf '%s\n' "${FLUTTER_MARK_E}"
    } >> "${f}"
  fi
  case "$(basename "${SHELL:-}")" in
    zsh) rc="~/.zshrc" ;;
    *) rc="~/.bashrc" ;;
  esac
  echo -e "${GREEN}Flutter mirror set:${NC}"
  echo "  PUB_HOSTED_URL=${pub}"
  echo "  FLUTTER_STORAGE_BASE_URL=${storage}"
  echo -e "${YELLOW}Open a new terminal, or run: source ${rc}${NC}"
  echo -e "${YELLOW}Packages already fetched from pub.dev stay cached; only new fetches use the mirror.${NC}"
}

flutter_off() {
  local f found=""
  for f in "${HOME}/.bashrc" "${HOME}/.zshrc"; do
    [ -f "${f}" ] || continue
    if grep -qF "${FLUTTER_MARK_S}" "${f}"; then
      found="yes"
      sed -i.bak "\|^${FLUTTER_MARK_S}\$|,\|^${FLUTTER_MARK_E}\$|d" "${f}"
      rm -f "${f}.bak"
    fi
  done
  if [ -z "${found}" ]; then
    echo -e "${GREEN}Flutter mirror is not set.${NC}"
    return 0
  fi
  echo -e "${GREEN}Flutter mirror removed.${NC}"
  echo -e "${YELLOW}Open a new terminal, or in terminals already open run this to clear the"
  echo -e "current shell too (child processes can't unset a parent shell's env):${NC}"
  echo "  unset PUB_HOSTED_URL FLUTTER_STORAGE_BASE_URL"
}

clean_backups() {
  local f base label l keep count drop i found
  local labels=() to_delete=() matches=()
  [ -d "${BACKUP_DIR}" ] || { echo -e "${GREEN}No backups to clean.${NC}"; return 0; }
  for f in "${BACKUP_DIR}"/*.bak; do
    [ -f "${f}" ] || continue
    base=$(basename "${f}")
    label="${base%.bak}"; label="${label%.*}"
    found=""
    for l in "${labels[@]}"; do
      [ "${l}" = "${label}" ] && { found=1; break; }
    done
    [ -n "${found}" ] || labels+=("${label}")
  done
  if [ "${#labels[@]}" -eq 0 ]; then
    echo -e "${GREEN}No backups to clean.${NC}"
    return 0
  fi
  keep=$(ask "Backups to keep per type, most recent first (Enter = 3, 0 = delete all)")
  [ -n "${keep}" ] || keep=3
  [[ "${keep}" =~ ^[0-9]+$ ]] || { echo -e "${RED}Invalid number.${NC}"; return 0; }
  for label in "${labels[@]}"; do
    matches=()
    for f in "${BACKUP_DIR}/${label}".*.bak; do
      [ -f "${f}" ] || continue
      matches+=("${f}")
    done
    count="${#matches[@]}"
    if [ "${count}" -gt "${keep}" ]; then
      drop=$((count - keep))
      for ((i = 0; i < drop; i++)); do
        to_delete+=("${matches[$i]}")
      done
    fi
  done
  if [ "${#to_delete[@]}" -eq 0 ]; then
    echo -e "${GREEN}Nothing to clean — every backup type has ${keep} or fewer backups.${NC}"
    return 0
  fi
  echo "Will delete:"
  for f in "${to_delete[@]}"; do
    echo "  $(basename "${f}")"
  done
  confirm "Delete these ${#to_delete[@]} backup file(s)? This cannot be undone." || { echo "Skipped."; return 0; }
  for f in "${to_delete[@]}"; do
    rm -f "${f}"
  done
  echo -e "${GREEN}Deleted ${#to_delete[@]} backup file(s).${NC}"
}

test_one() {
  local name="$1" url="$2" out="$3" res code t
  res=$(curl -sS --insecure -o /dev/null -m 8 -w '%{http_code} %{time_total}' "${url}" 2>/dev/null) || res=""
  code="${res%% *}"; t="${res##* }"
  printf -v t '%.2f' "${t}" 2>/dev/null || t="?"
  if [ -n "${code}" ] && [ "${code}" != "000" ]; then
    printf '  %b%-14s reachable%b   %ss  (HTTP %s)\n' "${GREEN}" "${name}" "${NC}" "${t}" "${code}" > "${out}"
  else
    printf '  %b%-14s unreachable%b\n' "${RED}" "${name}" "${NC}" > "${out}"
  fi
}

test_mirrors() {
  command -v curl &>/dev/null || { echo -e "${YELLOW}curl not found — cannot test reachability.${NC}"; return; }
  echo ""
  echo -e "${BOLD}Testing mirror reachability...${NC}"
  local tmpdir i name url
  local ALL=("${MIRRORS[@]}" "${PUB_MIRRORS[@]}")
  tmpdir=$(mktemp -d)
  for i in "${!ALL[@]}"; do
    IFS='|' read -r name url _ <<<"${ALL[$i]}"
    test_one "${name}" "${url}" "${tmpdir}/${i}" &
  done
  wait
  for i in "${!ALL[@]}"; do
    cat "${tmpdir}/${i}" 2>/dev/null
  done
  rm -rf "${tmpdir}"
}

show_status

while true; do
  echo ""
  echo -e "${BOLD}${CYAN}Android Fix${NC}"
  echo -e "${CYAN}===========${NC}"
  echo "1) Show status"
  echo "2) Install Gradle mirrors (all projects, no project files touched)"
  echo "3) Remove Gradle mirrors"
  echo "4) Point a project's gradle-wrapper at a distribution mirror"
  echo "5) Restore a project's gradle-wrapper to official"
  echo "6) Set Gradle proxy (~/.gradle/gradle.properties)"
  echo "7) Remove Gradle proxy"
  echo "8) Maven central mirror (~/.m2/settings.xml)"
  echo "9) Remove Maven central mirror"
  echo "10) Set Flutter pub mirror (PUB_HOSTED_URL)"
  echo "11) Remove Flutter pub mirror"
  echo "12) Clean old backups"
  echo "t) Test mirror reachability"
  echo "0) Exit"
  printf '%s' "${YELLOW}Your choice [0-12, t]: ${NC}"
  read -r MAIN_CHOICE < /dev/tty

  case "${MAIN_CHOICE}" in
    1) show_status ;;
    2) install_mirrors || true ;;
    3) remove_mirrors || true ;;
    4) patch_wrapper || true ;;
    5) restore_wrapper || true ;;
    6) proxy_on || true ;;
    7) proxy_off || true ;;
    8) maven_mirror || true ;;
    9) maven_mirror_off || true ;;
    10) flutter_on || true ;;
    11) flutter_off || true ;;
    12) clean_backups || true ;;
    t|T) test_mirrors ;;
    0) echo "Bye."; exit 0 ;;
    *) echo -e "${RED}Invalid choice.${NC}" ;;
  esac
done
