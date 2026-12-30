#!/bin/sh
# ==============================================================================
# ZTE F50 Pro (OpenWrt + OpenClash) 5G Network Optimizer
# Battle-tested on China Unicom / Mobile / Telecom 5G SA + OpenWrt 25.12 + Mihomo
#
# Usage (run on F50 Pro over SSH):
#   sh f50pro-net-optimize.sh             # Apply all 5 optimizations (with backup)
#   sh f50pro-net-optimize.sh --check     # Read-only audit (changes nothing)
#   sh f50pro-net-optimize.sh --rollback  # Restore pre-optimization backup
#   sh f50pro-net-optimize.sh --no-restart # Apply configs without restarting services
# ==============================================================================

set -eu

MODE="apply"
NO_RESTART=0
BACKUP_DIR="${F50_OPT_BACKUP_DIR:-/root/f50pro-optimize-backup}"
OPENCLASH_HOOK="${F50_OPT_HOOK_PATH:-/etc/openclash/custom/openclash_custom_overwrite.sh}"
OPENWRT_RELEASE="${F50_OPT_RELEASE_FILE:-/etc/openwrt_release}"
OPENCLASH_CFG="${F50_OPT_OPENCLASH_CFG:-/etc/config/openclash}"
OPENCLASH_INIT="${F50_OPT_OPENCLASH_INIT:-/etc/init.d/openclash}"
DHCP_CFG="${F50_OPT_DHCP_CFG:-/etc/config/dhcp}"
OPENCLASH_CHANGE_MARKER="${F50_OPT_CHANGE_MARKER:-/tmp/openclash.change}"
SYSINFO_MODEL="${F50_OPT_MODEL_FILE:-/tmp/sysinfo/model}"

for arg in "$@"; do
  case "$arg" in
    --check|-c)      MODE="check" ;;
    --apply|-a)      MODE="apply" ;;
    --rollback|-r)   MODE="rollback" ;;
    --no-restart)    NO_RESTART=1 ;;
    --help|-h)
      sed -n '2,12p' "$0"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg (use --check, --apply, --rollback, or --no-restart)" >&2
      exit 2
      ;;
  esac
done

say()  { printf '%s\n' "$*"; }
pass() { printf '[PASS] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*"; }
info() { printf '[INFO] %s\n' "$*"; }
err()  { printf '[ERR ] %s\n' "$*" >&2; }

uci_get() {
  uci -q get "$1" 2>/dev/null || true
}

check_environment() {
  if [ ! -f "$OPENWRT_RELEASE" ]; then
    err "This script must run on an OpenWrt router (missing $OPENWRT_RELEASE)."
    err "From your PC, run: ssh root@192.168.77.1 'sh -s' < scripts/f50pro-net-optimize.sh"
    exit 1
  fi
  if ! command -v uci >/dev/null 2>&1; then
    err "uci command not found; aborting."
    exit 1
  fi
  if [ ! -f "$OPENCLASH_CFG" ]; then
    err "OpenClash config ($OPENCLASH_CFG) not found. Please install OpenClash first."
    exit 1
  fi
}

run_audit() {
  say "============================================================"
  say " F50 Pro OpenWrt + OpenClash 5G 网络体检 (只读模式)"
  say "============================================================"

  # Identify board / model
  if [ -f "$SYSINFO_MODEL" ]; then
    info "设备型号: $(cat "$SYSINFO_MODEL" 2>/dev/null || echo unknown)"
  fi
  HAS_F50_KEYS=0
  if command -v ubus >/dev/null 2>&1 && ubus list 2>/dev/null | grep -qx "f50pro-keys"; then
    HAS_F50_KEYS=1
    info "检测到 F50 Pro 专属固件 (f50pro-keys)"
  else
    warn "未检测到 f50pro-keys（非 F50 Pro 专精固件，执行写入前请确认已备份）"
  fi

  ISSUES=0

  # 0. External SIM 1 (card 4) priority check (read-only hint)
  if [ "$HAS_F50_KEYS" -eq 1 ]; then
    keys_json="$(ubus call f50pro-keys get_config 2>/dev/null || true)"
    active_card="$(printf '%s' "$keys_json" | sed -n 's/.*"active_card"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' | head -n 1)"
    if [ "$active_card" = "0" ] || [ "$active_card" = "1" ]; then
      warn "当前默认上网卡为内置 SIM（卡 ${active_card}）-> 若已插外置实体 SIM 卡请切到「外置 SIM 1（卡 4）」"
      ISSUES=$((ISSUES + 1))
    elif [ -n "$active_card" ]; then
      pass "SIM 卡槽状态正常（当前卡 ${active_card}）"
    fi
  fi

  # 1. LAN IPv6 leak
  ra="$(uci_get dhcp.lan.ra)"
  dhcpv6="$(uci_get dhcp.lan.dhcpv6)"
  ndp="$(uci_get dhcp.lan.ndp)"
  if [ "$ra" = "disabled" ] && [ "$dhcpv6" = "disabled" ] && [ "$ndp" = "disabled" ]; then
    pass "LAN IPv6 广播已关闭（无 5G IPv6 直连泄露）"
  else
    warn "LAN IPv6 仍在广播 (ra=${ra:-unset}, dhcpv6=${dhcpv6:-unset}, ndp=${ndp:-unset}) -> 手机刷 YouTube/X 易转圈"
    ISSUES=$((ISSUES + 1))
  fi

  # 2. AAAA DNS filtering
  dns_aaaa="$(uci_get dhcp.@dnsmasq[0].filter_aaaa)"
  oc_aaaa="$(uci_get openclash.config.filter_aaaa_dns)"
  if [ "$oc_aaaa" = "1" ] && [ "$dns_aaaa" = "1" ]; then
    pass "dnsmasq 与 OpenClash 已双端开启 AAAA 过滤"
  else
    warn "AAAA 过滤未完整开启 (dnsmasq=${dns_aaaa:-0}, openclash=${oc_aaaa:-0})"
    ISSUES=$((ISSUES + 1))
  fi

  # 3. Low-heat & speed options
  cn_ip="$(uci_get openclash.config.china_ip_route)"
  sniffer="$(uci_get openclash.config.enable_meta_sniffer)"
  sniffer_ip="$(uci_get openclash.config.enable_meta_sniffer_pure_ip)"
  tcp_cc="$(uci_get openclash.config.enable_tcp_concurrent)"
  u_delay="$(uci_get openclash.config.enable_unified_delay)"
  auto_up="$(uci_get openclash.config.auto_update)"
  if [ "$cn_ip" = "1" ] && [ "$sniffer" = "1" ] && [ "$sniffer_ip" = "1" ] && [ "$tcp_cc" = "1" ] && [ "$u_delay" = "1" ]; then
    pass "降发热与提速组合已全开 (china_ip_route + sniffer + pure_ip + tcp_concurrent + unified_delay)"
  else
    warn "性能与降发热项未全开 (china_ip=${cn_ip:-0}, sniffer=${sniffer:-0}, pure_ip=${sniffer_ip:-0}, tcp_concurrent=${tcp_cc:-0}, unified_delay=${u_delay:-0})"
    ISSUES=$((ISSUES + 1))
  fi
  if [ "$auto_up" = "1" ]; then
    pass "订阅定时自动更新已开启 (auto_update=1)"
  else
    warn "订阅自动更新未开启 (auto_update=${auto_up:-0})"
    ISSUES=$((ISSUES + 1))
  fi

  # 4. Permanent DNS deadlock & fake-node overwrite hook
  if [ -x "$OPENCLASH_HOOK" ] && grep -q "proxy-server-nameserver" "$OPENCLASH_HOOK" 2>/dev/null && grep -q "223.5.5.5" "$OPENCLASH_HOOK" 2>/dev/null; then
    pass "永久覆写钩子已安装（防 5G DNS 死锁 + 过滤 0.0.0.0/127.0.0.1 假节点 + 5 分钟自动测速自愈）"
  else
    warn "尚未安装防 DNS 死锁与假节点覆写钩子 ($OPENCLASH_HOOK)"
    ISSUES=$((ISSUES + 1))
  fi

  # 5. Stale /tmp/openclash.change marker & Ruby runtime check
  if [ -e "$OPENCLASH_CHANGE_MARKER" ]; then
    warn "检测到残留状态标记 $OPENCLASH_CHANGE_MARKER -> 切配置或重启时易跳过生成导致 0 节点空跑"
    ISSUES=$((ISSUES + 1))
  else
    pass "无残留状态标记 ($OPENCLASH_CHANGE_MARKER 干净)"
  fi

  if command -v ruby >/dev/null 2>&1; then
    pass "Ruby 运行时可用（OpenClash 覆写钩子可正常工作）"
  else
    warn "未检测到 ruby（覆写钩子需要 OpenClash 自带的 ruby 环境）"
    ISSUES=$((ISSUES + 1))
  fi

  say "------------------------------------------------------------"
  if [ "$ISSUES" -eq 0 ]; then
    say "体检结论: 全部检测项均已处于最佳状态！"
  else
    say "体检结论: 发现 $ISSUES 项可优化，运行不带参数的本脚本即可一键修复（自动备份，支持 --rollback 回滚）。"
  fi
}

backup_once() {
  if [ -f "$BACKUP_DIR/.backup_complete" ]; then
    info "已存在初始备份 ($BACKUP_DIR)，保留原始备份不被覆盖。"
    return 0
  fi
  mkdir -p "$BACKUP_DIR"
  [ -f "$DHCP_CFG" ] && cp -p "$DHCP_CFG" "$BACKUP_DIR/dhcp.orig"
  [ -f "$OPENCLASH_CFG" ] && cp -p "$OPENCLASH_CFG" "$BACKUP_DIR/openclash.orig"
  [ -f "$OPENCLASH_INIT" ] && cp -p "$OPENCLASH_INIT" "$BACKUP_DIR/init.openclash.orig"
  if [ -f "$OPENCLASH_HOOK" ]; then
    cp -p "$OPENCLASH_HOOK" "$BACKUP_DIR/openclash_custom_overwrite.sh.orig"
  else
    : > "$BACKUP_DIR/hook_was_absent"
  fi
  date -u +"%Y-%m-%dT%H:%M:%SZ" > "$BACKUP_DIR/.backup_complete"
  pass "原始配置已备份至 $BACKUP_DIR"
}

write_overwrite_hook() {
  mkdir -p "$(dirname "$OPENCLASH_HOOK")"
  cat <<'EOF' > "$OPENCLASH_HOOK"
#!/bin/sh
# F50 Pro OpenClash permanent overwrite hook:
# 1. Prevents China 5G DNS deadlock by ensuring domestic default/proxy-server-nameserver + respect-rules
# 2. Removes blackholed doh.dns.sb from fallback & nameserver lists
# 3. Strips bogus 0.0.0.0 / 127.0.0.1 / 127.x / localhost / ::1 info-banner nodes from proxies & groups
# 4. Tightens url-test / fallback / load-balance interval to 300s (5 min) with lazy:true & tolerance:80
CONFIG_FILE="$1"
[ -f "$CONFIG_FILE" ] || exit 0
command -v ruby >/dev/null 2>&1 || exit 0

ruby -ryaml -E UTF-8 -e '
  path = ARGV[0]
  cfg = YAML.load_file(path)
  exit 0 unless cfg.is_a?(Hash)

  def bogus_server?(srv)
    s = srv.to_s.strip.downcase.gsub(/\A\[|\]\z/, "")
    return true if ["0.0.0.0", "127.0.0.1", "localhost", "::1", "0:0:0:0:0:0:0:1"].include?(s)
    return true if s.start_with?("127.")
    false
  end

  # 1. Fix DNS deadlock for proxy server domain resolution on China 5G cellular
  cfg["dns"] ||= {}
  if cfg["dns"].is_a?(Hash)
    existing_def = cfg["dns"]["default-nameserver"].is_a?(Array) ? cfg["dns"]["default-nameserver"].map(&:to_s) : []
    cfg["dns"]["default-nameserver"] = (["223.5.5.5", "119.29.29.29"] + existing_def).uniq
    cfg["dns"]["proxy-server-nameserver"] = [
      "223.5.5.5",
      "119.29.29.29",
      "https://dns.alidns.com/dns-query",
      "https://doh.pub/dns-query"
    ]
    cfg["dns"]["respect-rules"] = true
    ["fallback", "nameserver"].each do |k|
      if cfg["dns"][k].is_a?(Array)
        cfg["dns"][k].reject! { |u| u.to_s.include?("doh.dns.sb") }
      end
    end
  end

  # 2. Strip bogus 0.0.0.0 / 127.0.0.1 / 127.x / localhost / ::1 nodes & tighten auto-heal interval
  if cfg["proxies"].is_a?(Array)
    bogus = cfg["proxies"]
      .select { |p| p.is_a?(Hash) && bogus_server?(p["server"]) }
      .map { |p| p["name"] }
      .compact
    real_proxies = cfg["proxies"].reject { |p| p.is_a?(Hash) && bogus_server?(p["server"]) }
    cfg["proxies"] = real_proxies unless real_proxies.empty?

    if cfg["proxy-groups"].is_a?(Array)
      cfg["proxy-groups"].each do |g|
        next unless g.is_a?(Hash) && g["proxies"].is_a?(Array)
        unless bogus.empty?
          filtered = g["proxies"].reject { |n| bogus.include?(n) }
          g["proxies"] = filtered unless filtered.empty?
        end
        gtype = g["type"].to_s
        if ["url-test", "fallback", "load-balance"].include?(gtype)
          if g["interval"].to_i > 300 || g["interval"].nil? || g["interval"].to_i <= 0
            g["interval"] = 300
          end
          g["lazy"] = true
          g["tolerance"] = 80 if gtype == "url-test"
        end
      end
    end
  end

  File.write(path, YAML.dump(cfg))
' "$CONFIG_FILE"
EOF
  chmod +x "$OPENCLASH_HOOK"
  pass "已写入永久覆写钩子: $OPENCLASH_HOOK"
}

run_apply() {
  say "============================================================"
  say " 开始执行 F50 Pro 5G 网络一键避坑调优"
  say "============================================================"

  backup_once

  # 1. Disable LAN IPv6 leak + enable dnsmasq AAAA filter
  uci set dhcp.lan.ra='disabled'
  uci set dhcp.lan.dhcpv6='disabled'
  uci set dhcp.lan.ndp='disabled'
  if uci -q get dhcp.@dnsmasq[0] >/dev/null 2>&1; then
    uci set dhcp.@dnsmasq[0].filter_aaaa='1'
  fi
  uci commit dhcp
  pass "1/4 已封堵 LAN IPv6 泄露并开启 dnsmasq AAAA 过滤"

  # 2. Tune OpenClash for lower SoC heat, China IP bypass, sniffer & fast auto-heal
  uci set openclash.config.filter_aaaa_dns='1'
  uci set openclash.config.china_ip_route='1'
  uci set openclash.config.enable_meta_sniffer='1'
  uci set openclash.config.enable_meta_sniffer_pure_ip='1'
  uci set openclash.config.enable_tcp_concurrent='1'
  uci set openclash.config.enable_unified_delay='1'
  uci set openclash.config.auto_update='1'
  uci set openclash.config.auto_update_time='4'
  uci commit openclash
  pass "2/4 已开启大陆 IP 绕过降发热、域名嗅探、TCP 并发、统一延迟与定时更新"

  # 3. Install permanent overwrite hook (DNS deadlock + fake 0.0.0.0 filter + 5m url-test)
  write_overwrite_hook
  pass "3/4 已启用防 5G DNS 死锁与广告假节点过滤钩子"

  # 4. Clear stale Quick Start marker & restart services cleanly
  rm -f "$OPENCLASH_CHANGE_MARKER"
  if [ "$NO_RESTART" -eq 0 ]; then
    info "4/4 正在重启 odhcpd / dnsmasq / openclash 使配置生效..."
    [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
    [ -x /etc/init.d/dnsmasq ] && /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
    if [ "$(uci_get openclash.config.enable)" = "1" ] && [ -x "$OPENCLASH_INIT" ]; then
      "$OPENCLASH_INIT" restart || warn "OpenClash 重启返回非零状态，请查看 /tmp/openclash.log"
    else
      info "OpenClash 当前未启用，配置已保存，下次开启代理时自动生效。"
    fi
  else
    info "4/4 已指定 --no-restart，跳过服务重启。"
  fi

  say "------------------------------------------------------------"
  say "全部优化完成！如遇异常可随时运行: sh $0 --rollback 恢复原状。"
}

run_rollback() {
  if [ ! -f "$BACKUP_DIR/.backup_complete" ]; then
    err "未找到备份目录 ($BACKUP_DIR)，无法回滚。"
    exit 1
  fi
  say "============================================================"
  say " 正在从 $BACKUP_DIR 恢复优化前的原始配置..."
  say "============================================================"

  [ -f "$BACKUP_DIR/dhcp.orig" ] && cp -p "$BACKUP_DIR/dhcp.orig" "$DHCP_CFG"
  [ -f "$BACKUP_DIR/openclash.orig" ] && cp -p "$BACKUP_DIR/openclash.orig" "$OPENCLASH_CFG"
  [ -f "$BACKUP_DIR/init.openclash.orig" ] && cp -p "$BACKUP_DIR/init.openclash.orig" "$OPENCLASH_INIT"
  if [ -f "$BACKUP_DIR/hook_was_absent" ]; then
    rm -f "$OPENCLASH_HOOK"
  elif [ -f "$BACKUP_DIR/openclash_custom_overwrite.sh.orig" ]; then
    cp -p "$BACKUP_DIR/openclash_custom_overwrite.sh.orig" "$OPENCLASH_HOOK"
    chmod +x "$OPENCLASH_HOOK"
  fi
  rm -f "$OPENCLASH_CHANGE_MARKER"

  if [ "$NO_RESTART" -eq 0 ]; then
    [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
    [ -x /etc/init.d/dnsmasq ] && /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
    [ -x "$OPENCLASH_INIT" ] && "$OPENCLASH_INIT" restart >/dev/null 2>&1 || true
  fi
  pass "已完整回滚至优化前状态。"
}

check_environment

case "$MODE" in
  check)    run_audit ;;
  apply)    run_apply ;;
  rollback) run_rollback ;;
esac
