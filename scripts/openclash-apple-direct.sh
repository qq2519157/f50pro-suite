#!/bin/sh
# ==============================================================================
# Apple / iCloud "DIRECT" fix for ZTE F50 Pro (OpenWrt + OpenClash / Mihomo)
#
# Symptom this fixes: iPhones joined to the hotspot show「无互联网连接」, iOS keeps
# dropping the Wi-Fi back to cellular, and APNs push never connects on Wi-Fi.
# Cause (verified on device, mihomo v1.19 fake-ip mode): the subscription routes
# *.apple.com to a proxy node that cannot reach Apple at all, and mihomo itself
# cannot resolve non-CN domains for a DIRECT outbound (it dials the fake IP
# 198.18.x.x and times out). Apple has a China CDN, so direct access works.
#
# What it does (idempotent, marker "f50pro-apple-direct"):
#   1. /etc/dnsmasq.conf  -> resolve apple.com / icloud.com / ... with 223.5.5.5
#      and 119.29.29.29 so clients receive REAL IPs instead of fake-ip answers
#      (dnsmasq.conf is included by OpenWrt's generated config and is never
#      rewritten by OpenClash).
#   2. OpenClash custom rules (prepended) -> DOMAIN-SUFFIX apple.com/icloud.com/...
#      DIRECT and IP-CIDR 17.0.0.0/8 DIRECT (Apple push uses port 5223, which the
#      sniffer cannot see, so Apple's whole /8 is matched by IP), and enables
#      openclash.config.enable_custom_clash_rules=1.
#   3. Best effort: selects DIRECT for the「🍎 苹果服务」and「☁️ iCloud」groups.
#
# Usage (run on the F50 Pro over SSH, or: ssh root@192.168.77.1 'sh -s' < scripts/openclash-apple-direct.sh --check)
#   sh openclash-apple-direct.sh             # Apply (backs up originals first, restarts dnsmasq + OpenClash)
#   sh openclash-apple-direct.sh --check     # Read-only audit (changes nothing)
#   sh openclash-apple-direct.sh --rollback  # Restore the pre-fix backup
#   sh openclash-apple-direct.sh --no-restart # Apply without restarting services
# ===============================================================================

set -eu

MODE="apply"
NO_RESTART=0
R="${F50_AD_ROOT:-}"                      # test hook: prefix for all device paths
DNSMASQ_CONF="$R/etc/dnsmasq.conf"
DNSMASQ_INIT="$R/etc/init.d/dnsmasq"
CUSTOM_RULES="$R/etc/openclash/custom/openclash_custom_rules.list"
OPENCLASH_INIT="$R/etc/init.d/openclash"
BACKUP_DIR="${F50_AD_BACKUP_DIR:-$R/root/f50pro-apple-direct-backup}"
MARKER="f50pro-apple-direct"

for arg in "$@"; do
  case "$arg" in
    --check|-c)     MODE="check" ;;
    --apply|-a)     MODE="apply" ;;
    --rollback|-r)  MODE="rollback" ;;
    --no-restart)   NO_RESTART=1 ;;
    --help|-h)      sed -n '2,25p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg (use --check, --apply, --rollback or --no-restart)" >&2; exit 2 ;;
  esac
done

say()  { printf '%s\n' "$*"; }
ok()   { printf '  [OK]   %s\n' "$*"; }
miss() { printf '  [MISS] %s\n' "$*"; }

have() { command -v "$1" >/dev/null 2>&1; }

uci_get() { uci -q get "$1" 2>/dev/null || true; }

# ----------------------------------------------------------------- state probes

dnsmasq_has_fix()   { grep -q "$MARKER" "$DNSMASQ_CONF" 2>/dev/null; }
rules_have_fix()    { grep -q "$MARKER" "$CUSTOM_RULES" 2>/dev/null; }
rules_enabled()     { [ "$(uci_get openclash.config.enable_custom_clash_rules)" = "1" ]; }
dnsmasq_includes_conf() {
  # OpenWrt's generated dnsmasq config must include /etc/dnsmasq.conf for our lines to apply.
  grep -qs "^conf-file=/etc/dnsmasq.conf" /var/etc/dnsmasq.conf.* 2>/dev/null
}

dns_answer_for() {  # $1 = domain ; prints first A record the router resolver returns
  nslookup "$1" 127.0.0.1 2>/dev/null | awk '/^Address: /{print $2}' | grep -vE '^(127\.|::1)' | head -1
}

is_fake_ip() { case "$1" in 198.18.*|198.19.*) return 0 ;; *) return 1 ;; esac; }

mihomo_api() {  # $1 = API path, rest = extra curl args ; prints body
  local path="$1" port sec
  shift
  port="$(uci_get openclash.config.cn_port)"; [ -n "$port" ] || port=9090
  sec="$(uci_get openclash.config.dashboard_password)"
  curl -s -m 6 -H "Authorization: Bearer $sec" "$@" "http://127.0.0.1:$port$path" 2>/dev/null
}

selector_now() {  # $1 = group name (url-encoded by python3 when available)
  local enc="$1"
  if have python3; then enc="$(python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1]))' "$1")"; fi
  mihomo_api "/proxies/$enc" | sed -n 's/.*"now"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1
}

# ----------------------------------------------------------------- audit

audit() {
  say "==> 只读体检（不改任何配置）"
  say ""
  say "1) dnsmasq：Apple 域名是否绕过 fake-ip"
  if dnsmasq_has_fix; then ok "$DNSMASQ_CONF 含 $MARKER"; else miss "$DNSMASQ_CONF 缺少 $MARKER"; fi
  if [ -n "$R" ]; then :; elif dnsmasq_includes_conf; then ok "生成的 dnsmasq 配置包含 /etc/dnsmasq.conf"; else miss "/etc/dnsmasq.conf 未被包含（改动不会生效）"; fi
  if [ -z "$R" ] && have nslookup; then
    local ip; ip="$(dns_answer_for captive.apple.com)"
    if [ -z "$ip" ]; then miss "captive.apple.com 无法解析（mihomo/dnsmasq 未运行？）"
    elif is_fake_ip "$ip"; then miss "captive.apple.com 仍是 fake-ip（$ip）"
    else ok "captive.apple.com -> $ip（真实 IP）"; fi
  fi
  say ""
  say "2) OpenClash：自定义直连规则"
  if rules_have_fix; then ok "$CUSTOM_RULES 含 $MARKER"; else miss "$CUSTOM_RULES 缺少 $MARKER"; fi
  if rules_enabled; then ok "enable_custom_clash_rules=1"; else miss "enable_custom_clash_rules 不是 1（规则不会生效）"; fi
  if [ -z "$R" ] && have curl; then
    local first; first="$(mihomo_api /rules | tr '{' '\n' | grep -m1 '"type"' | sed -n 's/.*"type":[[:space:]]*"\([^"]*\)",[[:space:]]*"payload":[[:space:]]*"\([^"]*\)",[[:space:]]*"proxy":[[:space:]]*"\([^"]*\)".*/\1(\2) -> \3/p')"
    if [ -n "$first" ]; then ok "mihomo 运行时第一条规则：$first"; else miss "mihomo API 不可达（未运行或端口/密钥不同）"; fi
    say "    分组：🍎 苹果服务 -> $(selector_now '🍎 苹果服务')  |  ☁️ iCloud -> $(selector_now '☁️ iCloud')"
  fi
  if [ -z "$R" ] && have curl; then
    say ""
    say "3) 实测 iOS 联网探测端点（经路由器当前路径）"
    local code; code="$(curl -s -m 8 -o /dev/null -w '%{http_code}' http://captive.apple.com/hotspot-detect.html || true)"
    if [ "$code" = "200" ]; then ok "http://captive.apple.com/hotspot-detect.html -> 200"; else miss "captive.apple.com 返回 '$code'（非 200，iOS 会提示无互联网连接）"; fi
  fi
  say ""
  if dnsmasq_has_fix && rules_have_fix && rules_enabled; then say "结论：已应用。"; return 0; fi
  say "结论：未完全应用（运行不带参数即可应用，--rollback 可回滚）。"; return 1
}

# ----------------------------------------------------------------- backup / rollback

backup_once() {
  [ -d "$BACKUP_DIR" ] && return 0
  mkdir -p "$BACKUP_DIR"
  [ -f "$DNSMASQ_CONF" ] && cp -p "$DNSMASQ_CONF" "$BACKUP_DIR/dnsmasq.conf"
  [ -f "$CUSTOM_RULES" ] && cp -p "$CUSTOM_RULES" "$BACKUP_DIR/openclash_custom_rules.list"
  printf '%s\n' "$(uci_get openclash.config.enable_custom_clash_rules)" > "$BACKUP_DIR/enable_custom_clash_rules"
  say "==> 已备份原文件到 $BACKUP_DIR"
}

rollback() {
  if [ ! -d "$BACKUP_DIR" ]; then say "没有备份目录 $BACKUP_DIR，无可回滚"; exit 1; fi
  say "==> 回滚 Apple 直连修复"
  [ -f "$BACKUP_DIR/dnsmasq.conf" ] && cp -p "$BACKUP_DIR/dnsmasq.conf" "$DNSMASQ_CONF"
  if [ -f "$BACKUP_DIR/openclash_custom_rules.list" ]; then
    cp -p "$BACKUP_DIR/openclash_custom_rules.list" "$CUSTOM_RULES"
  else
    rm -f "$CUSTOM_RULES"
  fi
  local prev; prev="$(cat "$BACKUP_DIR/enable_custom_clash_rules" 2>/dev/null || true)"
  if [ -n "$prev" ]; then uci set "openclash.config.enable_custom_clash_rules=$prev"; else uci -q delete openclash.config.enable_custom_clash_rules; fi
  uci commit openclash
  restart_services
  say "✅ 已回滚（备份保留在 $BACKUP_DIR，可再次 apply）"
}

restart_services() {
  [ "$NO_RESTART" = "1" ] && { say "==> --no-restart：跳过服务重启"; return 0; }
  [ -n "$R" ] && { say "==> 测试根目录：跳过服务重启"; return 0; }
  say "==> 重启 dnsmasq 与 OpenClash（代理中断约 10～30 秒）"
  "$DNSMASQ_INIT" restart >/dev/null 2>&1 || true
  "$OPENCLASH_INIT" restart >/dev/null 2>&1 &
  local i=0
  while [ $i -lt 45 ]; do
    if mihomo_api /version | grep -q version; then break; fi
    sleep 2; i=$((i + 2))
  done
  if mihomo_api /version | grep -q version; then ok "mihomo 已恢复"; else say "  [WARN] mihomo 45 秒内未恢复，请稍后手动执行 /etc/init.d/openclash restart"; fi
}

# ----------------------------------------------------------------- apply

apply_dnsmasq() {
  if dnsmasq_has_fix; then ok "/etc/dnsmasq.conf 已有 $MARKER，跳过"; return 0; fi
  cat >> "$DNSMASQ_CONF" <<EOF

# $MARKER: resolve Apple/iCloud domains with domestic DNS so clients get REAL IPs instead of
# OpenClash fake-ip (mihomo cannot resolve non-CN domains for DIRECT; iOS shows 无互联网连接).
server=/apple.com/223.5.5.5
server=/icloud.com/223.5.5.5
server=/icloud-content.com/223.5.5.5
server=/mzstatic.com/223.5.5.5
server=/apple-dns.net/223.5.5.5
server=/cdn-apple.com/223.5.5.5
server=/me.com/223.5.5.5
server=/aaplimg.com/223.5.5.5
server=/apple.com/119.29.29.29
server=/icloud.com/119.29.29.29
server=/icloud-content.com/119.29.29.29
server=/mzstatic.com/119.29.29.29
server=/apple-dns.net/119.29.29.29
server=/cdn-apple.com/119.29.29.29
server=/me.com/119.29.29.29
server=/aaplimg.com/119.29.29.29
EOF
  ok "已向 /etc/dnsmasq.conf 追加 Apple 域名直连解析"
}

apply_rules() {
  mkdir -p "$(dirname "$CUSTOM_RULES")"
  [ -f "$CUSTOM_RULES" ] || : > "$CUSTOM_RULES"
  if rules_have_fix; then ok "自定义规则已有 $MARKER，跳过"; else
    # Insert our items at the TOP of the existing rules: list (OpenClash loads this file as YAML).
    if grep -qE '^rules:' "$CUSTOM_RULES"; then
      awk -v block="$RULE_BLOCK" '
        !done && /^rules:/ { print; n = split(block, L, "\n"); for (i = 1; i <= n; i++) if (L[i] != "") print "  " L[i]; done = 1; next }
        { print }' "$CUSTOM_RULES" > "$CUSTOM_RULES.tmp"
    else
      { cat "$CUSTOM_RULES"; printf '\nrules:\n'; printf '%s\n' "$RULE_BLOCK" | sed 's/^/  /'; } > "$CUSTOM_RULES.tmp"
    fi
    mv -f "$CUSTOM_RULES.tmp" "$CUSTOM_RULES"
    ok "已在自定义规则顶部插入 Apple 直连规则"
  fi
  if rules_enabled; then ok "enable_custom_clash_rules 已是 1"; else
    uci set openclash.config.enable_custom_clash_rules=1; uci commit openclash
    ok "已启用 enable_custom_clash_rules=1"
  fi
}

select_direct() {  # best effort: make the Apple / iCloud groups DIRECT too (persisted by store-selected)
  have curl || return 0
  for g in '🍎 苹果服务' '☁️ iCloud'; do
    local enc="$g"
    if have python3; then enc="$(python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1]))' "$g")"; fi
    mihomo_api "/proxies/$enc" -X PUT -H 'Content-Type: application/json' -d '{"name":"DIRECT"}' >/dev/null 2>&1 || true
  done
}

RULE_BLOCK="- DOMAIN-SUFFIX,apple.com,DIRECT
- DOMAIN-SUFFIX,icloud.com,DIRECT
- DOMAIN-SUFFIX,icloud-content.com,DIRECT
- DOMAIN-SUFFIX,mzstatic.com,DIRECT
- DOMAIN-SUFFIX,cdn-apple.com,DIRECT
- DOMAIN-SUFFIX,apple-dns.net,DIRECT
- IP-CIDR,17.0.0.0/8,DIRECT,no-resolve
# $MARKER: Apple push uses port 5223 (not sniffable) -> Apple whole /8 goes DIRECT"

apply() {
  say "==> 应用 Apple / iCloud 直连修复"
  [ -f "$OPENCLASH_INIT" ] || { say "  [WARN] 未找到 OpenClash（$OPENCLASH_INIT），仍会写入 dnsmasq 规则"; }
  backup_once
  apply_dnsmasq
  apply_rules
  restart_services
  select_direct
  say ""
  audit || true
}

case "$MODE" in
  check)    audit ;;
  apply)    apply ;;
  rollback) rollback ;;
esac
