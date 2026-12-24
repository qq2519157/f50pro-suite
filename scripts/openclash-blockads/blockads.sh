#!/bin/sh
# ==============================================================================
# 广告拦截规则集（Surge blockAds.module → mihomo）for ZTE F50 Pro（OpenWrt + OpenClash / Mihomo）
#
# 把手机上 Surge 的 fmz200/wool_scripts「blockAds.module」[Rule] 段里**网络层拦得住的部分**
# （域名 / IP / 可表达的 AND 逻辑规则）转换成 OpenClash / mihomo 的 classical 规则集，挂在
# OpenClash 自定义规则最前面（RULE-SET,blockAds,REJECT），连 F50 热点的所有设备共享，手机不用开 Surge。
# 主要覆盖番茄小说 / 抖音 / 头条系（穿山甲 pangolin、pglstatp-toutiao、snssdk、byteimg…）广告域名。
#
# 做不了的事（诚实声明）：模块里 [URL Rewrite] / [Script] / [MITM] 的路径级规则需要 MITM 解密
# HTTPS，路由器无法执行，这类（例如 /api/ad/ 路径）请在手机上继续用 Surge 模块。
#
# 流程（幂等，标记 "f50pro-blockads"）：
#   1. 取规则：--list=FILE 直接用；--module=FILE 或 --url=URL（默认从 GitHub 下载）后用
#      surge_rules_to_mihomo.py 转换
#   2. 先用**临时 mihomo 实例**（127.0.0.1:19099）真实加载这份规则集，核对 ruleCount
#      （`-t` 只校验配置结构、不读 file 类型规则集的内容，所以必须真跑一次）
#   3. 备份 → 安装到 /etc/openclash/rule_provider/blockAds.list → 自定义规则接线 → 重启 OpenClash
#   4. 重启后核对运行时 ruleCount、首条规则，并用代理端口实测 ad.toutiao.com 被 502 拒绝
#
# 用法（在 F50 上执行；从电脑一键部署用同目录的 deploy.sh）：
#   sh blockads.sh --list=blockAds.list      # 应用（默认），已接线则只更新规则文件
#   sh blockads.sh --module=blockAds.module  # 设备上转换（同目录需有 surge_rules_to_mihomo.py）
#   sh blockads.sh                           # 从 GitHub 下载；BLOCKADS_PROXY=http://host:port 指定代理
#   sh blockads.sh --check                   # 只读体检（不改任何配置）
#   sh blockads.sh --rollback                # 恢复接线前的自定义规则并删除规则集
#   sh blockads.sh --no-restart ...          # 应用但不重启 OpenClash（下次重启后生效）
# ==============================================================================

set -eu

MODE="apply"; NO_RESTART=0; SRC_KIND=""; SRC=""
R="${F50_BA_ROOT:-}"                       # test hook: prefix for all device paths
OC="$R/etc/openclash"
CUSTOM_RULES="$OC/custom/openclash_custom_rules.list"
PROVIDER_DIR="$OC/rule_provider"
PROVIDER_FILE="$PROVIDER_DIR/blockAds.list"
CORE="$OC/core/clash_meta"
OPENCLASH_INIT="$R/etc/init.d/openclash"
LOG_FILE="${F50_BA_LOG:-/tmp/openclash.log}"
BACKUP_DIR="${F50_BA_BACKUP_DIR:-$R/root/f50pro-blockads-backup}"
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
CONVERTER="$SCRIPT_DIR/surge_rules_to_mihomo.py"
MARKER="f50pro-blockads"
NAME="blockAds"
MODULE_URL="https://raw.githubusercontent.com/fmz200/wool_scripts/refs/heads/main/Surge/module/blockAds.module"
TEST_PORT=19099
TEST_SECRET="ba-$$"
PROBE_HOST="ad.toutiao.com"                # DOMAIN-SUFFIX in the list; REJECT answers 502
PROBE_CTRL="www.toutiao.com"               # same family, not in the list; must get a real HTTP code
TMP=""

for arg in "$@"; do
  case "$arg" in
    --check|-c)      MODE="check" ;;
    --apply|-a)      MODE="apply" ;;
    --rollback|-r)   MODE="rollback" ;;
    --no-restart)    NO_RESTART=1 ;;
    --list=*)        SRC_KIND="list";   SRC="${arg#--list=}" ;;
    --module=*)      SRC_KIND="module"; SRC="${arg#--module=}" ;;
    --url=*)         SRC_KIND="url";    SRC="${arg#--url=}" ;;
    --help|-h)       sed -n '2,31p' "$0"; exit 0 ;;
    *) printf '未知参数: %s（--check / --apply / --rollback / --no-restart / --list= / --module= / --url=）\n' "$arg" >&2; exit 2 ;;
  esac
done
[ -n "$SRC_KIND" ] || { SRC_KIND="url"; SRC="$MODULE_URL"; }

say()  { printf '%s\n' "$*"; }
ok()   { printf '  [OK]   %s\n' "$*"; }
miss() { printf '  [MISS] %s\n' "$*"; }
warn() { printf '  [WARN] %s\n' "$*"; }
die()  { printf '  [ERR]  %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

uci_get() {
  # in the test root there is no uci: let the sandbox script answer through F50_BA_UCI_*
  if [ -n "$R" ]; then
    case "$1" in
      openclash.config.enable_custom_clash_rules) printf '%s' "${F50_BA_UCI_CUSTOM:-1}" ;;
      openclash.config.cn_port)                  printf '%s' "${F50_BA_UCI_PORT:-}" ;;
    esac
    return 0
  fi
  uci -q get "$1" 2>/dev/null || true
}

count_rules() { [ -f "$1" ] || { echo 0; return 0; }; grep -cv '^#' "$1" || true; }
rules_sig()    { grep -v '^#' "$1" 2>/dev/null | md5sum 2>/dev/null | cut -d' ' -f1; }

# ----------------------------------------------------------------- runtime probes

mihomo_api() {  # $1 = API path, rest = extra curl args
  local path="$1" port sec
  shift
  port="$(uci_get openclash.config.cn_port)"; [ -n "$port" ] || port=9090
  sec="$(uci_get openclash.config.dashboard_password)"
  curl -s -m 25 -H "Authorization: Bearer $sec" "$@" "http://127.0.0.1:$port$path" 2>/dev/null || true
}

runtime_first_rule() {  # "Type(payload) -> proxy" of rule index 0 (anchored: a greedy match would return the last rule in the window)
  mihomo_api /rules | head -c 700 \
    | sed -n 's/^{"rules":\[{"index":0,"type":"\([^"]*\)","payload":"\([^"]*\)","proxy":"\([^"]*\)".*/\1(\2) -> \3/p' | head -1
}

runtime_rule_count() {  # ruleCount of provider $NAME in the RUNNING mihomo, or empty
  # mihomo v1.19: /providers/rules/<name> answers nothing and /rules reports size -1, only the list endpoint works
  mihomo_api /providers/rules | head -c 4000 \
    | sed -n "s/.*\"$NAME\":{[^}]*\"ruleCount\"[: ]*\([0-9][0-9]*\).*/\1/p" | head -1
}

proxy_auth() {  # "user:pass" when OpenClash's proxy authentication is enabled, else empty
  local u p
  [ "$(uci_get 'openclash.@authentication[0].enabled')" = "1" ] || return 0
  u="$(uci_get 'openclash.@authentication[0].username')"; p="$(uci_get 'openclash.@authentication[0].password')"
  [ -n "$u" ] && printf '%s:%s' "$u" "$p"
}

probe_code() {  # $1 = host -> http_code through OpenClash's http port; 000 = no answer
  local port auth
  port="$(uci_get openclash.config.http_port)"; [ -n "$port" ] || port=7890
  auth="$(proxy_auth)"
  curl -s -o /dev/null -m 10 -w '%{http_code}' -x "http://${auth:+$auth@}127.0.0.1:$port" "http://$1/" 2>/dev/null || true
}

probe_log_hit() {  # $1 = host: did mihomo log a $NAME match for it just now?
  [ -f "$LOG_FILE" ] || return 1
  tail -n 400 "$LOG_FILE" | grep -F -- "--> $1:" | grep -q "RuleSet($NAME)"
}

# ----------------------------------------------------------------- audit

wired() { grep -qs "$MARKER" "$CUSTOM_RULES" && grep -qs "RULE-SET,$NAME,REJECT" "$CUSTOM_RULES"; }

audit() {
  local installed=0 file_n="" first="" cnt=""
  say "==> 只读体检（不改任何配置）"
  say ""
  say "1) 规则集文件"
  if [ -f "$PROVIDER_FILE" ]; then
    file_n="$(count_rules "$PROVIDER_FILE")"
    ok "$PROVIDER_FILE：$file_n 条规则"
    say "    来源：$(sed -n 's/^# source: //p' "$PROVIDER_FILE" | head -1)"
    say "    生成：$(sed -n 's/^# generated: //p' "$PROVIDER_FILE" | head -1)"
    installed=1
  else
    miss "$PROVIDER_FILE 不存在"
  fi
  say ""
  say "2) OpenClash 自定义规则接线"
  if grep -qs "$MARKER" "$CUSTOM_RULES"; then ok "$CUSTOM_RULES 含 $MARKER"; else miss "$CUSTOM_RULES 缺少 $MARKER"; fi
  if grep -qs "^  $NAME:" "$CUSTOM_RULES"; then ok "rule-providers 定义了 $NAME"; else miss "rule-providers 没有定义 $NAME"; fi
  if grep -qs "RULE-SET,$NAME,REJECT" "$CUSTOM_RULES"; then ok "rules 引用 RULE-SET,$NAME,REJECT"; else miss "rules 没有 RULE-SET,$NAME,REJECT"; fi
  if [ "$(uci_get openclash.config.enable_custom_clash_rules)" = "1" ]; then ok "enable_custom_clash_rules=1"; else miss "enable_custom_clash_rules 不是 1（自定义规则不会生效）"; fi
  say ""
  if [ -n "$R" ] || ! have curl; then
    say "3) 运行时 / 实测：测试根目录或没有 curl，跳过"
  else
    say "3) 运行时（mihomo API）"
    first="$(runtime_first_rule)"
    if [ -z "$first" ]; then
      miss "mihomo API 不可达（OpenClash 未运行或端口 / 密钥不同）"
    elif [ "$first" = "RuleSet($NAME) -> REJECT" ]; then
      ok "首条规则：$first（最先匹配）"
    else
      miss "首条规则是 $first，不是 RuleSet($NAME) -> REJECT"
    fi
    cnt="$(runtime_rule_count)"
    if [ -z "$cnt" ]; then
      miss "运行时没有 $NAME 规则集"
    else
      ok "运行时 $NAME 规则数：$cnt"
      if [ "$installed" = 1 ] && [ "$cnt" != "$file_n" ]; then
        miss "与文件（$file_n 条）不一致：规则更新后还没重启 OpenClash？"
      fi
    fi
    say ""
    say "4) 实测（经 OpenClash 代理端口 127.0.0.1，被 REJECT 的请求会得到 502）"
    local c1 c2
    c1="$(probe_code "$PROBE_HOST")"
    c2="$(probe_code "$PROBE_CTRL")"
    case "$c1" in
      502) ok "http://$PROBE_HOST/ -> 502（已拒绝）"; probe_log_hit "$PROBE_HOST" && say "    日志：match RuleSet($NAME) using REJECT" || true ;;
      000) miss "http://$PROBE_HOST/ 无响应（代理端口没开？）" ;;
      *)   miss "http://$PROBE_HOST/ -> $c1（没被拒绝）" ;;
    esac
    case "$c2" in
      000|502) warn "对照组 http://$PROBE_CTRL/ -> $c2（上游不通？不影响拦截判断）" ;;
      *)       ok "对照组 http://$PROBE_CTRL/ -> $c2（正常放行）" ;;
    esac
  fi
  say ""
  if [ "$installed" = 1 ] && wired && [ "$(uci_get openclash.config.enable_custom_clash_rules)" = "1" ]; then
    say "结论：已应用。"
    return 0
  fi
  say "结论：未完全应用（不带参数即可应用，--rollback 可回滚）。"
  return 1
}

# ----------------------------------------------------------------- source / validate

build_list() {  # -> $TMP/blockAds.list
  local src_file="" url_for_header="$MODULE_URL"
  case "$SRC_KIND" in
    list)
      [ -f "$SRC" ] || die "找不到规则文件 $SRC"
      cp "$SRC" "$TMP/blockAds.list"
      ;;
    module|url)
      if [ "$SRC_KIND" = "url" ]; then
        have curl || die "需要 curl 才能下载 $SRC"
        say "==> 下载 Surge 模块：$SRC"
        curl -fsSL -m 180 ${BLOCKADS_PROXY:+-x "$BLOCKADS_PROXY"} "$SRC" -o "$TMP/blockAds.module" \
          || die "下载失败：国内直连 GitHub 常被拦，可 BLOCKADS_PROXY=http://127.0.0.1:6152 指定代理，或 --module= 用本地文件，或在电脑上跑 deploy.sh"
        src_file="$TMP/blockAds.module"; url_for_header="$SRC"
      else
        [ -f "$SRC" ] || die "找不到模块文件 $SRC"
        src_file="$SRC"
      fi
      have python3 || die "需要 python3 运行转换器"
      [ -f "$CONVERTER" ] || die "找不到转换器 $CONVERTER（与 blockads.sh 放在同一目录）"
      say "==> 转换 [Rule] → mihomo classical 规则集"
      python3 "$CONVERTER" "$src_file" -o "$TMP/blockAds.list" --source-url "$url_for_header" 1>&2 || die "转换失败"
      ;;
  esac
  [ -s "$TMP/blockAds.list" ] || die "规则文件为空"
}

validate_list() {  # $1 = list; prints the ruleCount a throwaway mihomo really loaded, or dies
  local t pid i c=""
  [ -x "$CORE" ] || { warn "没有 mihomo 核心（$CORE），跳过预校验" >&2; return 0; }
  [ "${F50_BA_SKIP_VALIDATE:-}" = "1" ] && return 0
  if netstat -ltn 2>/dev/null | grep -q "127.0.0.1:$TEST_PORT "; then die "端口 $TEST_PORT 已被占用，无法预校验"; fi
  t="$(mktemp -d /tmp/blockads-validate.XXXXXX)"
  cp "$1" "$t/blockAds.list"
  cat > "$t/config.yaml" <<EOF
mixed-port: 0
allow-lan: false
external-controller: 127.0.0.1:$TEST_PORT
secret: "$TEST_SECRET"
log-level: warning
mode: rule
proxies: []
rule-providers:
  $NAME:
    type: file
    behavior: classical
    format: text
    path: "$t/blockAds.list"
rules:
  - RULE-SET,$NAME,REJECT
  - MATCH,DIRECT
EOF
  "$CORE" -t -d "$t" -f "$t/config.yaml" >/dev/null 2>&1 || { rm -rf "$t"; die "mihomo -t 校验失败（配置结构）"; }
  "$CORE" -d "$t" -f "$t/config.yaml" >"$t/run.log" 2>&1 &
  pid=$!
  i=0
  while [ $i -lt 25 ]; do
    c="$(curl -s -m 5 -H "Authorization: Bearer $TEST_SECRET" "http://127.0.0.1:$TEST_PORT/providers/rules" 2>/dev/null \
         | head -c 4000 | sed -n "s/.*\"$NAME\":{[^}]*\"ruleCount\"[: ]*\([0-9][0-9]*\).*/\1/p" | head -1 || true)"
    [ -n "$c" ] && break
    sleep 1; i=$((i + 1))
  done
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  if [ -z "$c" ]; then
    warn "临时实例日志末尾："; tail -n 5 "$t/run.log" | sed 's/^/    /' >&2
    rm -rf "$t"
    die "临时 mihomo 实例没有加载到规则集（见上方日志），未改动任何配置"
  fi
  rm -rf "$t"
  printf '%s' "$c"
}

# ----------------------------------------------------------------- install / wiring

backup_once() {
  [ -d "$BACKUP_DIR" ] && return 0
  mkdir -p "$BACKUP_DIR"
  if [ -f "$CUSTOM_RULES" ]; then cp -p "$CUSTOM_RULES" "$BACKUP_DIR/openclash_custom_rules.list"; fi
  say "==> 已备份原自定义规则到 $BACKUP_DIR"
}

install_provider() {
  mkdir -p "$PROVIDER_DIR"
  if [ -f "$PROVIDER_FILE" ] && [ "$(rules_sig "$PROVIDER_FILE")" = "$(rules_sig "$TMP/blockAds.list")" ]; then
    ok "规则集内容未变，跳过写入"
    return 1
  fi
  cp "$TMP/blockAds.list" "$PROVIDER_FILE.tmp"
  mv -f "$PROVIDER_FILE.tmp" "$PROVIDER_FILE"
  ok "已安装 $PROVIDER_FILE（$(count_rules "$PROVIDER_FILE") 条）"
  return 0
}

wire_precheck() {  # refuse before touching anything if the file layout is not what wire_rules can handle
  [ -f "$CUSTOM_RULES" ] || return 0
  grep -q '^rules:' "$CUSTOM_RULES" || die "$CUSTOM_RULES 没有 rules: 键，不是 OpenClash 自定义规则格式，未改动"
  if grep -q '^rule-providers:' "$CUSTOM_RULES" && \
     [ "$(grep -n '^rule-providers:' "$CUSTOM_RULES" | head -1 | cut -d: -f1)" -gt "$(grep -n '^rules:' "$CUSTOM_RULES" | head -1 | cut -d: -f1)" ]; then
    die "$CUSTOM_RULES 里 rule-providers: 在 rules: 之后，无法安全插入，请手动把 $NAME 加进 rule-providers"
  fi
}

wire_rules() {
  if wired; then ok "自定义规则已接线（$MARKER），跳过"; return 1; fi
  [ -f "$CUSTOM_RULES" ] || : > "$CUSTOM_RULES"
  wire_precheck
  awk -v marker="$MARKER" -v name="$NAME" -v path="./rule_provider/$NAME.list" '
    BEGIN {
      prov = "  " name ":\n    type: file\n    behavior: classical\n    format: text\n    path: " path "\n  # " marker
      doneProv = 0; doneRule = 0
    }
    !doneProv && /^rule-providers:/ { print; print prov; doneProv = 1; next }
    !doneProv && /^rules:/ { print "rule-providers:"; print prov; print ""; doneProv = 1; print; print "  - RULE-SET," name ",REJECT  # " marker; doneRule = 1; next }
    !doneRule && /^rules:/ { print; print "  - RULE-SET," name ",REJECT  # " marker; doneRule = 1; next }
    { print }
    END { if (!doneRule) { print ""; print "rules:"; print "  - RULE-SET," name ",REJECT  # " marker } }
  ' "$CUSTOM_RULES" > "$CUSTOM_RULES.tmp"
  mv -f "$CUSTOM_RULES.tmp" "$CUSTOM_RULES"
  ok "已接线：rule-providers.$NAME（file / classical / text）+ rules 顶部 RULE-SET,$NAME,REJECT"
  return 0
}

strip_wiring() {  # remove our block + RULE-SET line without a backup
  [ -f "$CUSTOM_RULES" ] || return 0
  awk -v marker="$MARKER" '
    skip && /^[[:space:]]+# f50pro-blockads[[:space:]]*$/ { skip = 0; next }
    skip { next }
    /^  blockAds:[[:space:]]*$/ { skip = 1; next }
    /RULE-SET,blockAds,REJECT/ && index($0, marker) { next }
    { print }
  ' "$CUSTOM_RULES" > "$CUSTOM_RULES.tmp"
  mv -f "$CUSTOM_RULES.tmp" "$CUSTOM_RULES"
}

# ----------------------------------------------------------------- restart / rollback

restart_openclash() {
  [ "$NO_RESTART" = "1" ] && { say "==> --no-restart：跳过重启（规则在下次 OpenClash 重启后生效）"; return 0; }
  [ -n "$R" ] && { say "==> 测试根目录：跳过重启"; return 0; }
  [ -x "$OPENCLASH_INIT" ] || { warn "未找到 $OPENCLASH_INIT，请手动重启 OpenClash"; return 0; }
  say "==> 重启 OpenClash（代理中断约 10～30 秒）"
  "$OPENCLASH_INIT" restart >/dev/null 2>&1 &
  local i c=""
  i=0
  while [ $i -lt 15 ]; do      # phase 1: wait for the OLD instance to go away
    mihomo_api /version | grep -q version || break
    sleep 1; i=$((i + 1))
  done
  i=0
  while [ $i -lt 120 ]; do     # phase 2: wait for the NEW instance to load the rule set
    c="$(runtime_rule_count)"
    [ -n "$c" ] && break
    sleep 3; i=$((i + 3))
  done
  if [ -z "$c" ]; then warn "mihomo 120 秒内没有加载 $NAME 规则集"; return 1; fi
  ok "mihomo 已恢复，$NAME 已加载 $c 条"
  return 0
}

rollback_files() {
  if [ -f "$BACKUP_DIR/openclash_custom_rules.list" ]; then
    cp -p "$BACKUP_DIR/openclash_custom_rules.list" "$CUSTOM_RULES"
    ok "已恢复接线前的 $CUSTOM_RULES（备份 $BACKUP_DIR）"
  else
    strip_wiring
    ok "已移除 $CUSTOM_RULES 里的 $MARKER 接线（没有备份可恢复）"
  fi
  rm -f "$PROVIDER_FILE"
  ok "已删除 $PROVIDER_FILE"
}

rollback() {
  say "==> 回滚广告拦截规则集"
  if ! wired && [ ! -f "$PROVIDER_FILE" ]; then say "没有安装（无 $MARKER 接线、无规则文件），无可回滚"; return 0; fi
  rollback_files
  if [ "$NO_RESTART" = "1" ]; then say "--no-restart：请手动重启 OpenClash 使其生效"; return 0; fi
  if [ -n "$R" ]; then say "==> 测试根目录：跳过重启"; return 0; fi
  if [ -x "$OPENCLASH_INIT" ]; then
    "$OPENCLASH_INIT" restart >/dev/null 2>&1
    say "✅ 已回滚并重启 OpenClash（备份保留在 $BACKUP_DIR，可再次 apply）"
  else
    say "✅ 已回滚文件（未找到 $OPENCLASH_INIT，请手动重启 OpenClash）"
  fi
}

# ----------------------------------------------------------------- apply

apply() {
  local want got changed=0
  say "==> 应用广告拦截规则集（Surge blockAds → mihomo）"
  [ -x "$CORE" ] || warn "未找到 mihomo 核心 $CORE：跳过临时实例预校验"
  [ -f "$CUSTOM_RULES" ] || warn "未找到 $CUSTOM_RULES：将新建（OpenClash 会读取它）"
  TMP="$(mktemp -d /tmp/f50pro-blockads.XXXXXX)"
  trap 'rm -rf "$TMP"' EXIT
  build_list
  want="$(count_rules "$TMP/blockAds.list")"
  [ "$want" -ge 100 ] || die "规则只有 $want 条，模块格式可能变了，未改动任何配置"
  got="$(validate_list "$TMP/blockAds.list")"
  if [ -n "$got" ] && [ "$got" != "$want" ]; then die "临时实例加载到 $got 条，文件有 $want 条，未改动任何配置"; fi
  [ -z "$got" ] || ok "临时 mihomo 实例预校验通过：加载 $got 条（含 AND 逻辑规则）"
  wire_precheck
  backup_once
  install_provider && changed=1
  wire_rules && changed=1
  if [ -z "$R" ] && [ "$(uci_get openclash.config.enable_custom_clash_rules)" != "1" ]; then
    uci set openclash.config.enable_custom_clash_rules=1; uci commit openclash
    ok "已启用 enable_custom_clash_rules=1"; changed=1
  fi
  if [ "$changed" = 0 ] && [ -n "$(runtime_rule_count)" ]; then
    ok "没有任何变化，规则集已在运行，跳过重启"
  else
    if ! restart_openclash; then
      warn "OpenClash 没有正常恢复，自动回滚到应用前状态"
      rollback_files
      if [ -z "$R" ] && [ -x "$OPENCLASH_INIT" ]; then "$OPENCLASH_INIT" restart >/dev/null 2>&1 & fi
      die "已回滚。请查看 /tmp/openclash.log 排查后重试"
    fi
  fi
  say ""
  audit || true
}

case "$MODE" in
  check)    audit ;;
  apply)    apply ;;
  rollback) rollback ;;
esac
