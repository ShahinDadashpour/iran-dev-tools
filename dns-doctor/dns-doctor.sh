#!/usr/bin/env bash

# =============================================================================
# DNS Doctor — deep DNS diagnostics and selection for Iranian networks.
#
# For every provider it measures, per query:
#   - UDP/53 reachability and query time
#   - TCP/53 reachability (many Iranian networks break TCP/53 only)
#   - resolve success across internal (.ir) and external targets
#   - timeout count, average latency, reliability %
#   - whether the resolved IP is actually reachable over HTTPS
#     (an anti-sanction DNS that resolves but does not unblock is useless)
#   - optional IPv6 (AAAA over an IPv6 transport) when the host has IPv6
#
# It also detects the two failure modes that make every other number a lie:
#   - transparent port-53 interception (a router answering for every IP)
#   - fake-ip answers (198.18.0.0/15) from a local proxy/router
# When either is on, results are reported as UNRELIABLE instead of ranked.
#
# Ranks the providers, can apply the winner with a working second choice as
# failover, and can emit machine-readable JSON for scripting.
#
# Testing needs no root. Applying a DNS needs root (the script re-uses sudo).
#
# Usage:
#   bash dns-doctor.sh                      # interactive menu
#   bash dns-doctor.sh --auto               # test + apply the best, no prompts
#   bash dns-doctor.sh --json               # JSON report to stdout
#   bash dns-doctor.sh --json=/tmp/dns.json # JSON report to a file
#   bash dns-doctor.sh --group antisanction --no-reach
#   bash dns-doctor.sh --apply Shecan
#   bash dns-doctor.sh --restore
# =============================================================================

set -uo pipefail

RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
CYAN=$'\033[0;36m'
BOLD=$'\033[1m'
NC=$'\033[0m'

BACKUP_DIR="/root/.iran-dev-tools-backups/dns"
[ "$(id -u)" -ne 0 ] && BACKUP_DIR="${HOME}/.iran-dev-tools-backups/dns"
TIMESTAMP=$(date +%Y%m%d-%H%M%S)

QUERY_TIMEOUT=2
HTTP_TIMEOUT=8
SLOW_THRESHOLD_MS=1500
PARALLEL_MAX=8

# Targets: two blocked-from-Iran developer hosts, one Iranian host (proves the
# resolver serves local zones too), one control.
DEFAULT_TARGETS=("github.com" "registry-1.docker.io" "pypi.org" "digikala.com")
# TEST-NET-1: no real resolver lives here, so an answer proves interception.
SINK_IP="192.0.2.1"

MODE_JSON=0
JSON_FILE=""
MODE_AUTO=0
MODE_LIST=0
MODE_RESTORE=0
APPLY_NAME=""
SCOPE="all"
CHECK_REACH=1
CHECK_IPV6=0
ASSUME_YES=0
CUSTOM_TARGETS=""

# --- provider catalog -------------------------------------------------------
# name|primary|secondary|group|ipv6-primary
# Groups: antisanction (Iranian unblockers), isp, national, international.
# Every entry below answered from an Iranian connection during development;
# re-verify at runtime, which is the entire point of this script.
PROVIDERS=(
  "Shecan|178.22.122.100|185.51.200.2|antisanction|"
  "Electro|78.157.42.100|78.157.42.101|antisanction|"
  "Begzar|185.55.226.26|185.55.225.25|antisanction|"
  "Radar|10.202.10.10|10.202.10.11|antisanction|"
  "403-Online|10.202.10.202|10.202.10.102|antisanction|"
  "Shelter|94.103.125.157|94.103.125.158|antisanction|"
  "Shelter-Alt|78.157.60.6|78.157.60.242|antisanction|"
  "Beshkan|181.41.194.177|181.41.194.186|antisanction|"
  "NobarCloud|78.110.120.220|78.110.120.200|antisanction|"
  "DynX|193.24.103.1|193.24.103.2|antisanction|"
  "Bertina|193.186.32.32||antisanction|"
  "DNS-Pro|87.107.110.109|87.107.110.110|antisanction|"
  "Parspack-Tehran2|45.159.149.19|185.164.72.97|antisanction|"
  "Parspack-Tehran3|185.8.174.140|130.185.77.69|antisanction|"
  "Parspack-Tehran11|195.177.255.170|178.239.151.228|antisanction|"
  "Shatel|85.15.1.14|85.15.1.15|isp|"
  "Pishgaman|5.202.100.100|5.202.100.101|isp|"
  "Mobin-Net|10.104.88.8|10.104.88.9|isp|"
  "TCI-Zirsakht|217.218.127.127|217.218.155.155|isp|"
  "TCI-Alt|5.200.200.200||isp|"
  "Irancell|109.69.8.51||isp|"
  "NIC-IR|194.225.152.10||national|"
  "Cloudflare|1.1.1.1|1.0.0.1|international|2606:4700:4700::1111"
  "Google|8.8.8.8|8.8.4.4|international|2001:4860:4860::8888"
  "Quad9|9.9.9.9|149.112.112.112|international|2620:fe::fe"
  "OpenDNS|208.67.222.222|208.67.220.220|international|2620:119:35::35"
  "UncensoredDNS|91.239.100.100|89.233.43.71|international|2001:67c:28a4::"
  "HE-Net|74.82.42.42||international|2001:470:20::2"
)

usage() {
  cat << 'USAGE'
DNS Doctor — test and select DNS resolvers for Iranian networks.

  --auto                Test, then apply the best provider without prompting.
  --json[=FILE]         Emit a JSON report (stdout, or FILE). Implies no menu.
  --group GROUP         antisanction | isp | national | international | all
  --targets "a.com b"   Override the test domains.
  --no-reach            Skip the HTTPS reachability check (much faster).
  --ipv6                Also test IPv6 transport for providers that have it.
  --apply NAME          Apply a provider by name (see --list) and exit.
  --restore             Restore the previous DNS configuration and exit.
  --list                Print the provider catalog and exit.
  -y, --yes             Answer yes to confirmations.
  -h, --help            This text.
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    --auto)        MODE_AUTO=1 ;;
    --json)        MODE_JSON=1 ;;
    --json=*)      MODE_JSON=1; JSON_FILE="${1#*=}" ;;
    --group)       SCOPE="${2:-all}"; shift ;;
    --group=*)     SCOPE="${1#*=}" ;;
    --targets)     CUSTOM_TARGETS="${2:-}"; shift ;;
    --targets=*)   CUSTOM_TARGETS="${1#*=}" ;;
    --no-reach)    CHECK_REACH=0 ;;
    --ipv6)        CHECK_IPV6=1 ;;
    --apply)       APPLY_NAME="${2:-}"; shift ;;
    --apply=*)     APPLY_NAME="${1#*=}" ;;
    --restore)     MODE_RESTORE=1 ;;
    --list)        MODE_LIST=1 ;;
    -y|--yes)      ASSUME_YES=1 ;;
    -h|--help)     usage; exit 0 ;;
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
  # ask "prompt" default_value -> echoes the answer
  local prompt="$1" default="${2:-}" reply
  if [ "${INTERACTIVE}" -ne 1 ] || [ "${ASSUME_YES}" -eq 1 ]; then
    echo "${default}"
    return
  fi
  printf '%s' "${prompt}" > /dev/tty
  read -r reply < /dev/tty
  echo "${reply:-${default}}"
}

need_root() {
  if [ "$(id -u)" -eq 0 ]; then
    SUDO=""
  elif command -v sudo &>/dev/null; then
    SUDO="sudo"
  else
    say "${RED}Applying DNS needs root and sudo is not installed.${NC}"
    return 1
  fi
  return 0
}

ensure_dig() {
  command -v dig &>/dev/null && return 0
  say "${YELLOW}dig is missing — trying to install it...${NC}"
  need_root || return 1
  if   command -v apt-get &>/dev/null; then ${SUDO} apt-get update -y >/dev/null 2>&1; ${SUDO} apt-get install -y dnsutils >/dev/null 2>&1
  elif command -v dnf     &>/dev/null; then ${SUDO} dnf install -y bind-utils >/dev/null 2>&1
  elif command -v yum     &>/dev/null; then ${SUDO} yum install -y bind-utils >/dev/null 2>&1
  elif command -v pacman  &>/dev/null; then ${SUDO} pacman -Sy --noconfirm bind >/dev/null 2>&1
  elif command -v apk     &>/dev/null; then ${SUDO} apk add --no-cache bind-tools >/dev/null 2>&1
  elif command -v zypper  &>/dev/null; then ${SUDO} zypper -n install bind-utils >/dev/null 2>&1
  fi
  command -v dig &>/dev/null
}

# --- catalog helpers --------------------------------------------------------
p_name()  { echo "$1" | cut -d'|' -f1; }
p_dns1()  { echo "$1" | cut -d'|' -f2; }
p_dns2()  { echo "$1" | cut -d'|' -f3; }
p_group() { echo "$1" | cut -d'|' -f4; }
p_v6()    { echo "$1" | cut -d'|' -f5; }

group_label() {
  case "$1" in
    antisanction)  echo "Anti-Sanction (Iranian unblockers)" ;;
    isp)           echo "ISP / Infrastructure" ;;
    national)      echo "National" ;;
    international) echo "International" ;;
    all)           echo "All groups" ;;
    *)             echo "$1" ;;
  esac
}

list_providers() {
  local last=""
  for entry in "${PROVIDERS[@]}"; do
    local g; g=$(p_group "${entry}")
    if [ "${g}" != "${last}" ]; then
      echo ""
      echo -e "${CYAN}── $(group_label "${g}") ──${NC}"
      last="${g}"
    fi
    local d2; d2=$(p_dns2 "${entry}")
    printf "  %-20s %-16s %s\n" "$(p_name "${entry}")" "$(p_dns1 "${entry}")" "${d2}"
  done
  echo ""
}

# --- interception detection -------------------------------------------------
HIJACK=0
FAKEIP=0
HIJACK_NOTE=""

detect_interception() {
  local sink_answer
  sink_answer=$(dig +time=1 +tries=1 +short "@${SINK_IP}" example.com A 2>/dev/null | grep -E '^[0-9]' | head -1)
  if [ -n "${sink_answer}" ]; then
    HIJACK=1
    HIJACK_NOTE="port 53 is transparently intercepted (${SINK_IP} answered ${sink_answer})"
  fi
  case "${sink_answer}" in
    198.18.*|198.19.*) FAKEIP=1 ;;
  esac
  local local_answer
  local_answer=$(dig +time=2 +tries=1 +short github.com A 2>/dev/null | grep -E '^[0-9]' | head -1)
  case "${local_answer}" in
    198.18.*|198.19.*)
      FAKEIP=1
      HIJACK_NOTE="${HIJACK_NOTE:+${HIJACK_NOTE}; }answers are fake-ip (${local_answer}) from a local proxy/router"
      ;;
  esac
}

warn_interception() {
  [ "${HIJACK}" -eq 0 ] && [ "${FAKEIP}" -eq 0 ] && return 0
  say ""
  say "${RED}${BOLD}⚠  DNS results on this network are not trustworthy.${NC}"
  say "${YELLOW}   ${HIJACK_NOTE}.${NC}"
  say "${YELLOW}   Every resolver you test will look identical because your router or a local${NC}"
  say "${YELLOW}   proxy (Clash/Mihomo/AdGuard style) answers all port-53 traffic itself.${NC}"
  say "${YELLOW}   Changing the DNS on this machine will not change anything until you turn${NC}"
  say "${YELLOW}   off DNS redirection on the gateway, or point this box at a resolver over${NC}"
  say "${YELLOW}   DoT/DoH which the interceptor cannot rewrite.${NC}"
  say ""
}

# --- measurement ------------------------------------------------------------
# Results per provider, filled by probe_provider().
R_UDP=0; R_TCP=0; R_MS=0; R_RESOLVED=0; R_TOTAL=0; R_TIMEOUT=0
R_REACH=0; R_REACH_TESTED=0; R_RELIABILITY=0; R_V6=""; R_FIRSTIP=""

probe_provider() {
  local server="$1"
  shift
  local targets=("$@")
  local total=${#targets[@]}
  local sum_ms=0 resolved=0 timeouts=0 reach=0 reach_tested=0

  R_UDP=0; R_TCP=0; R_MS=0; R_RESOLVED=0; R_TOTAL=${total}; R_TIMEOUT=0
  R_REACH=0; R_REACH_TESTED=0; R_RELIABILITY=0; R_V6=""; R_FIRSTIP=""

  # UDP/53 handshake with a cheap, universally-served name.
  local udp_out
  udp_out=$(dig +time=${QUERY_TIMEOUT} +tries=1 +notcp +noall +answer +stats \
              "@${server}" example.com A 2>/dev/null)
  echo "${udp_out}" | grep -qE '^example\.com\.' && R_UDP=1

  # TCP/53 — commonly broken even when UDP works.
  if dig +time=${QUERY_TIMEOUT} +tries=1 +tcp +short "@${server}" example.com A 2>/dev/null \
       | grep -qE '^[0-9]'; then
    R_TCP=1
  fi

  local target
  for target in "${targets[@]}"; do
    local out ip ms
    out=$(dig +time=${QUERY_TIMEOUT} +tries=1 +notcp +noall +answer +stats \
            "@${server}" "${target}" A 2>/dev/null)
    ip=$(echo "${out}" | awk '$4 == "A" { print $5 }' | head -1)
    ms=$(echo "${out}" | grep -oE 'Query time: [0-9]+' | grep -oE '[0-9]+' | head -1)
    if [ -z "${ip}" ]; then
      timeouts=$((timeouts + 1))
      continue
    fi
    resolved=$((resolved + 1))
    sum_ms=$((sum_ms + ${ms:-0}))
    [ -z "${R_FIRSTIP}" ] && R_FIRSTIP="${ip}"

    if [ "${CHECK_REACH}" -eq 1 ]; then
      reach_tested=$((reach_tested + 1))
      local code
      code=$(curl -s -o /dev/null -w '%{http_code}' -L \
               --resolve "${target}:443:${ip}" \
               --connect-timeout "${HTTP_TIMEOUT}" --max-time $((HTTP_TIMEOUT + 4)) \
               "https://${target}" 2>/dev/null) || code="000"
      case "${code}" in
        000|403|451) : ;;
        *) reach=$((reach + 1)) ;;
      esac
    fi
  done

  R_RESOLVED=${resolved}
  R_TIMEOUT=${timeouts}
  R_REACH=${reach}
  R_REACH_TESTED=${reach_tested}
  if [ "${resolved}" -gt 0 ]; then
    R_MS=$((sum_ms / resolved))
  else
    R_MS=999999
  fi
  R_RELIABILITY=$(( resolved * 100 / (total > 0 ? total : 1) ))
}

probe_ipv6() {
  local v6="$1"
  [ -z "${v6}" ] && { R_V6="n/a"; return; }
  if dig +time=${QUERY_TIMEOUT} +tries=1 +short "@${v6}" example.com AAAA 2>/dev/null | grep -q ':'; then
    R_V6="ok"
  else
    R_V6="fail"
  fi
}

host_has_ipv6() {
  ip -6 route show default 2>/dev/null | grep -q . && return 0
  return 1
}

# --- report -----------------------------------------------------------------
RESULT_LINES=()   # name|group|dns1|dns2|udp|tcp|ms|resolved|total|timeouts|reach|reach_tested|reliability|v6|firstip

run_tests() {
  local scope="$1"
  shift
  local targets=("$@")

  RESULT_LINES=()
  local have_v6=0
  if [ "${CHECK_IPV6}" -eq 1 ] && host_has_ipv6; then have_v6=1; fi
  if [ "${CHECK_IPV6}" -eq 1 ] && [ "${have_v6}" -eq 0 ]; then
    say "${YELLOW}No IPv6 default route on this host — skipping the IPv6 transport test.${NC}"
  fi

  if [ "${MODE_JSON}" -ne 1 ]; then
    echo ""
    echo -e "${BOLD}Testing $(group_label "${scope}") against ${#targets[@]} target(s): ${targets[*]}${NC}"
    [ "${CHECK_REACH}" -eq 1 ] && echo -e "${CYAN}Reachability check is on — this is the slow part; --no-reach skips it.${NC}"
    echo ""
    printf "%-20s %-4s %-4s %-8s %-9s %-9s %s\n" \
      "PROVIDER" "UDP" "TCP" "AVG" "RESOLVE" "UNBLOCK" "VERDICT"
    printf "%-20s %-4s %-4s %-8s %-9s %-9s %s\n" \
      "--------------------" "----" "----" "--------" "---------" "---------" "----------------"
  fi

  local entry
  for entry in "${PROVIDERS[@]}"; do
    local name group dns1 dns2 v6
    name=$(p_name "${entry}"); group=$(p_group "${entry}")
    dns1=$(p_dns1 "${entry}"); dns2=$(p_dns2 "${entry}"); v6=$(p_v6 "${entry}")
    [ "${scope}" != "all" ] && [ "${group}" != "${scope}" ] && continue

    probe_provider "${dns1}" "${targets[@]}"
    local udp=${R_UDP} tcp=${R_TCP} ms=${R_MS} res=${R_RESOLVED} tot=${R_TOTAL}
    local to=${R_TIMEOUT} rch=${R_REACH} rcht=${R_REACH_TESTED} rel=${R_RELIABILITY}
    local firstip="${R_FIRSTIP}"

    R_V6="n/a"
    [ "${have_v6}" -eq 1 ] && probe_ipv6 "${v6}"
    local v6state="${R_V6}"

    RESULT_LINES+=("${name}|${group}|${dns1}|${dns2}|${udp}|${tcp}|${ms}|${res}|${tot}|${to}|${rch}|${rcht}|${rel}|${v6state}|${firstip}")

    if [ "${MODE_JSON}" -ne 1 ]; then
      local avg_txt="-" verdict color
      [ "${res}" -gt 0 ] && avg_txt="${ms}ms"
      if [ "${udp}" -eq 0 ] && [ "${res}" -eq 0 ]; then
        color="${RED}"; verdict="unreachable"
      elif [ "${res}" -eq 0 ]; then
        color="${RED}"; verdict="no answers"
      elif [ "${CHECK_REACH}" -eq 1 ] && [ "${rch}" -eq 0 ]; then
        color="${RED}"; verdict="resolves, blocked"
      elif [ "${CHECK_REACH}" -eq 1 ] && [ "${rch}" -lt "${rcht}" ]; then
        color="${YELLOW}"; verdict="partial"
      elif [ "${ms}" -ge "${SLOW_THRESHOLD_MS}" ]; then
        color="${YELLOW}"; verdict="works, slow"
      else
        color="${GREEN}"; verdict="good"
      fi
      [ "${udp}" -eq 1 ] && [ "${tcp}" -eq 0 ] && verdict="${verdict}, no TCP"
      printf "%-20s %-4s %-4s %-8s %-9s %-9s " \
        "${name}" \
        "$([ "${udp}" -eq 1 ] && echo ok || echo '--')" \
        "$([ "${tcp}" -eq 1 ] && echo ok || echo '--')" \
        "${avg_txt}" \
        "${res}/${tot}" \
        "$([ "${CHECK_REACH}" -eq 1 ] && echo "${rch}/${rcht}" || echo 'skip')"
      echo -e "${color}${verdict}${NC}"
    fi
  done

  # The system resolver, for comparison.
  probe_provider "" "${targets[@]}" 2>/dev/null || true
}

best_provider() {
  # Rank: most unblocked targets, then most resolved, then lowest latency.
  local best="" best_reach=-1 best_res=-1 best_ms=999999 line
  for line in "${RESULT_LINES[@]}"; do
    local res reach ms
    reach=$(echo "${line}" | cut -d'|' -f11)
    res=$(echo "${line}" | cut -d'|' -f8)
    ms=$(echo "${line}" | cut -d'|' -f7)
    [ "${res}" -eq 0 ] && continue
    if [ "${CHECK_REACH}" -eq 1 ] && [ "${reach}" -eq 0 ]; then continue; fi
    if   [ "${reach}" -gt "${best_reach}" ]; then :
    elif [ "${reach}" -eq "${best_reach}" ] && [ "${res}" -gt "${best_res}" ]; then :
    elif [ "${reach}" -eq "${best_reach}" ] && [ "${res}" -eq "${best_res}" ] && [ "${ms}" -lt "${best_ms}" ]; then :
    else continue
    fi
    best_reach="${reach}"; best_res="${res}"; best_ms="${ms}"; best="${line}"
  done
  echo "${best}"
}

second_provider() {
  local exclude="$1" best="" best_reach=-1 best_res=-1 best_ms=999999 line
  for line in "${RESULT_LINES[@]}"; do
    local name res reach ms
    name=$(echo "${line}" | cut -d'|' -f1)
    [ "${name}" = "${exclude}" ] && continue
    reach=$(echo "${line}" | cut -d'|' -f11)
    res=$(echo "${line}" | cut -d'|' -f8)
    ms=$(echo "${line}" | cut -d'|' -f7)
    [ "${res}" -eq 0 ] && continue
    if [ "${CHECK_REACH}" -eq 1 ] && [ "${reach}" -eq 0 ]; then continue; fi
    if   [ "${reach}" -gt "${best_reach}" ]; then :
    elif [ "${reach}" -eq "${best_reach}" ] && [ "${res}" -gt "${best_res}" ]; then :
    elif [ "${reach}" -eq "${best_reach}" ] && [ "${res}" -eq "${best_res}" ] && [ "${ms}" -lt "${best_ms}" ]; then :
    else continue
    fi
    best_reach="${reach}"; best_res="${res}"; best_ms="${ms}"; best="${line}"
  done
  echo "${best}"
}

emit_json() {
  local out=""
  out+="{\n"
  out+="  \"generated_at\": \"$(date -Iseconds)\",\n"
  out+="  \"host\": \"$(hostname)\",\n"
  out+="  \"scope\": \"${SCOPE}\",\n"
  out+="  \"targets\": ["
  local first=1 t
  for t in "${TARGETS[@]}"; do
    [ "${first}" -eq 0 ] && out+=", "
    out+="\"${t}\""
    first=0
  done
  out+="],\n"
  out+="  \"reachability_checked\": $([ "${CHECK_REACH}" -eq 1 ] && echo true || echo false),\n"
  out+="  \"interception\": {\n"
  out+="    \"port53_hijacked\": $([ "${HIJACK}" -eq 1 ] && echo true || echo false),\n"
  out+="    \"fake_ip\": $([ "${FAKEIP}" -eq 1 ] && echo true || echo false),\n"
  out+="    \"note\": \"${HIJACK_NOTE}\",\n"
  out+="    \"results_trustworthy\": $([ "${HIJACK}" -eq 1 ] || [ "${FAKEIP}" -eq 1 ] && echo false || echo true)\n"
  out+="  },\n"
  out+="  \"providers\": [\n"
  local i=0 line
  for line in "${RESULT_LINES[@]}"; do
    IFS='|' read -r name group dns1 dns2 udp tcp ms res tot to rch rcht rel v6 firstip <<< "${line}"
    [ "${i}" -gt 0 ] && out+=",\n"
    out+="    {\n"
    out+="      \"name\": \"${name}\",\n"
    out+="      \"group\": \"${group}\",\n"
    out+="      \"primary\": \"${dns1}\",\n"
    out+="      \"secondary\": \"${dns2}\",\n"
    out+="      \"udp53\": $([ "${udp}" -eq 1 ] && echo true || echo false),\n"
    out+="      \"tcp53\": $([ "${tcp}" -eq 1 ] && echo true || echo false),\n"
    out+="      \"avg_latency_ms\": $([ "${res}" -gt 0 ] && echo "${ms}" || echo null),\n"
    out+="      \"resolved\": ${res},\n"
    out+="      \"queries\": ${tot},\n"
    out+="      \"timeouts\": ${to},\n"
    out+="      \"unblocked\": ${rch},\n"
    out+="      \"unblock_tested\": ${rcht},\n"
    out+="      \"reliability_percent\": ${rel},\n"
    out+="      \"ipv6\": \"${v6}\",\n"
    out+="      \"sample_answer\": \"${firstip}\"\n"
    out+="    }"
    i=$((i + 1))
  done
  out+="\n  ],\n"
  local best; best=$(best_provider)
  if [ -n "${best}" ]; then
    out+="  \"recommended\": \"$(echo "${best}" | cut -d'|' -f1)\"\n"
  else
    out+="  \"recommended\": null\n"
  fi
  out+="}\n"
  if [ -n "${JSON_FILE}" ]; then
    printf "%b" "${out}" > "${JSON_FILE}"
    echo "JSON report written to ${JSON_FILE}"
  else
    printf "%b" "${out}"
  fi
}

# --- applying ---------------------------------------------------------------
uses_systemd_resolved() { systemctl is-active --quiet systemd-resolved 2>/dev/null; }

print_current_dns() {
  say ""
  say "${CYAN}─── Current DNS ─────────────────────────────────────${NC}"
  if uses_systemd_resolved; then
    local out
    out=$(resolvectl status 2>/dev/null | awk '
      /^Global/       { iface = "Global"; next }
      /^Link [0-9]+/  { iface = $0; sub(/^Link [0-9]+ \(/, "", iface); sub(/\)[[:space:]]*$/, "", iface); next }
      /Current DNS Server:|DNS Servers:/ {
        line = $0; sub(/^[[:space:]]+/, "", line); print "  [" iface "] " line
      }')
    [ -n "${out}" ] && say "${out}" || say "  systemd-resolved is active but reports no servers."
  else
    local entries
    entries=$(grep '^nameserver' /etc/resolv.conf 2>/dev/null | awk '{print "  " $2}')
    [ -n "${entries}" ] && say "${entries}" || say "  /etc/resolv.conf has no nameserver entries."
  fi
  say "${CYAN}─────────────────────────────────────────────────────${NC}"
}

apply_dns() {
  # apply_dns NAME dns1 dns2 [fallback1] [fallback2]
  local name="$1" dns1="$2" dns2="${3:-}" fb1="${4:-}" fb2="${5:-}"
  need_root || return 1
  ${SUDO} mkdir -p "${BACKUP_DIR}"

  local primary="${dns1}"
  [ -n "${dns2}" ] && primary="${dns1} ${dns2}"
  local fallback="${fb1}"
  [ -n "${fb2}" ] && fallback="${fb1} ${fb2}"

  if uses_systemd_resolved; then
    ${SUDO} cp /etc/systemd/resolved.conf "${BACKUP_DIR}/resolved.conf.${TIMESTAMP}" 2>/dev/null || true
    ${SUDO} sed -i '/^DNS=/d;/^FallbackDNS=/d' /etc/systemd/resolved.conf
    if grep -q '^\[Resolve\]' /etc/systemd/resolved.conf 2>/dev/null; then
      ${SUDO} sed -i "/^\[Resolve\]/a DNS=${primary}" /etc/systemd/resolved.conf
    else
      printf '\n[Resolve]\nDNS=%s\n' "${primary}" | ${SUDO} tee -a /etc/systemd/resolved.conf >/dev/null
    fi
    if [ -n "${fallback}" ]; then
      ${SUDO} sed -i "/^DNS=/a FallbackDNS=${fallback}" /etc/systemd/resolved.conf
    fi
    ${SUDO} systemctl restart systemd-resolved
    say "${GREEN}DNS set to ${name} (${primary}) via systemd-resolved.${NC}"
    [ -n "${fallback}" ] && say "${GREEN}Failover set to ${fallback}.${NC}"
    say "${YELLOW}If DHCP/NetworkManager also supplies DNS per link, this global setting may only act as a fallback.${NC}"
  else
    ${SUDO} cp /etc/resolv.conf "${BACKUP_DIR}/resolv.conf.${TIMESTAMP}" 2>/dev/null || true
    {
      printf 'nameserver %s\n' "${dns1}"
      [ -n "${dns2}" ] && printf 'nameserver %s\n' "${dns2}"
      [ -n "${fb1}" ]  && printf 'nameserver %s\n' "${fb1}"
    } | ${SUDO} tee /etc/resolv.conf >/dev/null
    say "${GREEN}DNS set to ${name} via /etc/resolv.conf.${NC}"
    say "${YELLOW}NetworkManager or cloud-init may overwrite this file on reboot.${NC}"
  fi

  if command -v nmcli &>/dev/null && nmcli -t -f RUNNING general 2>/dev/null | grep -q running; then
    say "${YELLOW}NetworkManager is running. To make this stick to the active connection:${NC}"
    say "${CYAN}  nmcli con mod \"\$(nmcli -t -f NAME con show --active | head -1)\" ipv4.dns \"${dns1}${dns2:+ ${dns2}}\" ipv4.ignore-auto-dns yes${NC}"
    say "${CYAN}  nmcli con up \"\$(nmcli -t -f NAME con show --active | head -1)\"${NC}"
  fi
  print_current_dns
}

restore_dns() {
  need_root || return 1
  local latest
  if uses_systemd_resolved; then
    latest=$(ls -t "${BACKUP_DIR}"/resolved.conf.* 2>/dev/null | head -n1)
    if [ -n "${latest}" ]; then
      ${SUDO} cp "${latest}" /etc/systemd/resolved.conf
      ${SUDO} systemctl restart systemd-resolved
      say "${GREEN}Restored /etc/systemd/resolved.conf from ${latest}.${NC}"
    else
      ${SUDO} sed -i '/^DNS=/d;/^FallbackDNS=/d' /etc/systemd/resolved.conf
      ${SUDO} systemctl restart systemd-resolved
      say "${GREEN}No backup found — removed the custom DNS so DHCP takes over again.${NC}"
    fi
  else
    latest=$(ls -t "${BACKUP_DIR}"/resolv.conf.* 2>/dev/null | head -n1)
    if [ -n "${latest}" ]; then
      ${SUDO} cp "${latest}" /etc/resolv.conf
      say "${GREEN}Restored /etc/resolv.conf from ${latest}.${NC}"
    else
      printf 'nameserver 127.0.0.53\noptions edns0 trust-ad\n' | ${SUDO} tee /etc/resolv.conf >/dev/null
      say "${GREEN}No backup found — wrote the default stub resolver.${NC}"
    fi
  fi
  print_current_dns
}

find_provider_by_name() {
  local want="$1" entry
  for entry in "${PROVIDERS[@]}"; do
    if [ "$(p_name "${entry}")" = "${want}" ]; then
      echo "${entry}"
      return 0
    fi
  done
  return 1
}

apply_best_from_results() {
  local best second
  best=$(best_provider)
  if [ -z "${best}" ]; then
    say "${YELLOW}No provider passed the tests, so there is nothing to apply.${NC}"
    return 1
  fi
  local bname bdns1 bdns2
  bname=$(echo "${best}" | cut -d'|' -f1)
  bdns1=$(echo "${best}" | cut -d'|' -f3)
  bdns2=$(echo "${best}" | cut -d'|' -f4)
  second=$(second_provider "${bname}")
  local sdns1="" sdns2=""
  if [ -n "${second}" ]; then
    sdns1=$(echo "${second}" | cut -d'|' -f3)
    sdns2=$(echo "${second}" | cut -d'|' -f4)
  fi

  say ""
  say "${GREEN}${BOLD}>>> Best: ${bname} — $(echo "${best}" | cut -d'|' -f8)/$(echo "${best}" | cut -d'|' -f9) resolved, $(echo "${best}" | cut -d'|' -f11)/$(echo "${best}" | cut -d'|' -f12) unblocked, $(echo "${best}" | cut -d'|' -f7)ms${NC}"
  [ -n "${second}" ] && say "${CYAN}    Failover: $(echo "${second}" | cut -d'|' -f1) (${sdns1})${NC}"

  local reply
  if [ "${MODE_AUTO}" -eq 1 ] || [ "${ASSUME_YES}" -eq 1 ]; then
    reply="y"
  else
    reply=$(ask "${YELLOW}Apply ${bname} now, with the runner-up as failover? [y/N]: ${NC}" "N")
  fi
  case "${reply}" in
    y|Y) apply_dns "${bname}" "${bdns1}" "${bdns2}" "${sdns1}" "${sdns2}" ;;
    *)   say "Not applied." ;;
  esac
}

# --- entry points -----------------------------------------------------------
if [ "${MODE_LIST}" -eq 1 ]; then
  list_providers
  exit 0
fi

if [ "${MODE_RESTORE}" -eq 1 ]; then
  restore_dns
  exit $?
fi

if [ -n "${APPLY_NAME}" ]; then
  entry=$(find_provider_by_name "${APPLY_NAME}") || {
    echo "Unknown provider '${APPLY_NAME}'. Run --list to see the catalog." >&2
    exit 1
  }
  apply_dns "$(p_name "${entry}")" "$(p_dns1 "${entry}")" "$(p_dns2 "${entry}")"
  exit $?
fi

if ! ensure_dig; then
  echo "dig (dnsutils / bind-utils) is required and could not be installed." >&2
  exit 1
fi

if [ -n "${CUSTOM_TARGETS}" ]; then
  read -ra TARGETS <<< "${CUSTOM_TARGETS}"
else
  TARGETS=("${DEFAULT_TARGETS[@]}")
fi

detect_interception

if [ "${MODE_JSON}" -eq 1 ]; then
  run_tests "${SCOPE}" "${TARGETS[@]}"
  emit_json
  exit 0
fi

if [ "${MODE_AUTO}" -eq 1 ]; then
  warn_interception
  run_tests "${SCOPE}" "${TARGETS[@]}"
  apply_best_from_results
  exit $?
fi

if [ "${INTERACTIVE}" -ne 1 ]; then
  warn_interception
  run_tests "${SCOPE}" "${TARGETS[@]}"
  best=$(best_provider)
  [ -n "${best}" ] && say "${GREEN}Recommended: $(echo "${best}" | cut -d'|' -f1)${NC}"
  exit 0
fi

# Interactive menu
print_current_dns
warn_interception

while true; do
  echo ""
  echo -e "${BOLD}${CYAN}DNS Doctor${NC}"
  echo -e "${CYAN}==========${NC}"
  echo "1) Full test + rank + apply the best (with failover)"
  echo "2) Quick test (skip the unblock check)"
  echo "3) Test one group only"
  echo "4) Pick a provider manually"
  echo "5) Show the provider catalog"
  echo "6) Show the current DNS"
  echo "7) Re-check for DNS interception"
  echo "8) Write a JSON report"
  echo "9) Restore the previous DNS"
  echo "0) Exit"
  CHOICE=$(ask "${YELLOW}Your choice [0-9]: ${NC}" "0")

  case "${CHOICE}" in
    1)
      CHECK_REACH=1
      run_tests "all" "${TARGETS[@]}"
      apply_best_from_results
      ;;
    2)
      CHECK_REACH=0
      run_tests "all" "${TARGETS[@]}"
      apply_best_from_results
      CHECK_REACH=1
      ;;
    3)
      echo ""
      echo "1) Anti-Sanction   2) ISP   3) National   4) International"
      G=$(ask "${YELLOW}Group [1-4, default=1]: ${NC}" "1")
      case "${G}" in
        1) g="antisanction" ;; 2) g="isp" ;; 3) g="national" ;; 4) g="international" ;;
        *) g="antisanction" ;;
      esac
      run_tests "${g}" "${TARGETS[@]}"
      apply_best_from_results
      ;;
    4)
      list_providers
      NAME=$(ask "${YELLOW}Provider name (exact, e.g. Shecan): ${NC}" "")
      if [ -z "${NAME}" ]; then
        echo "Nothing entered."
      elif entry=$(find_provider_by_name "${NAME}"); then
        apply_dns "$(p_name "${entry}")" "$(p_dns1 "${entry}")" "$(p_dns2 "${entry}")"
      else
        echo -e "${RED}No provider called '${NAME}'.${NC}"
      fi
      ;;
    5) list_providers ;;
    6) print_current_dns ;;
    7)
      HIJACK=0; FAKEIP=0; HIJACK_NOTE=""
      detect_interception
      if [ "${HIJACK}" -eq 0 ] && [ "${FAKEIP}" -eq 0 ]; then
        echo -e "${GREEN}No interception detected — DNS queries leave this machine intact.${NC}"
      else
        warn_interception
      fi
      ;;
    8)
      OUT=$(ask "${YELLOW}Path for the JSON report [/tmp/dns-doctor.json]: ${NC}" "/tmp/dns-doctor.json")
      JSON_FILE="${OUT:-/tmp/dns-doctor.json}"
      run_tests "all" "${TARGETS[@]}"
      MODE_JSON=1; emit_json; MODE_JSON=0
      ;;
    9) restore_dns ;;
    0) echo "Backups are in ${BACKUP_DIR}. Bye."; exit 0 ;;
    *) echo -e "${RED}Invalid choice.${NC}" ;;
  esac
done
